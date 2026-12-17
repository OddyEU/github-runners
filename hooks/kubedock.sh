#!/bin/bash
# The sidecar: downloads kubedock with Oddy's patch (kubedock/ in this repository), checks it and serves the Docker API
# on 127.0.0.1:2375. Oddy caps a pod's CPU at its request, so job containers get 500m unless they ask for more with
# the label com.joyrex2001.kubedock.request-cpu. The annotation keeps the autoscaler from evicting busy pods. On
# SIGTERM kubedock deletes the pods and services it made, so the sidecar first waits (at most 2 hours) for the
# runner's job to end.
set -euo pipefail
release=kubedock-1
arch=$(dpkg --print-architecture)
case "$arch" in
  amd64) sum=f9361c7eef2a040483a9a80a01cc9525103938045c22349a81e469e7bc57dfae ;;
  arm64) sum=3b9bd013c944aa5c682486de082bbdcfe467bf9359f0e799d3dffbc600d6de15 ;;
esac
curl -fsSL --retry 10 --retry-all-errors -o /tmp/kubedock \
  "https://github.com/OddyEU/github-runners/releases/download/$release/kubedock-linux-$arch"
echo "$sum  /tmp/kubedock" | sha256sum -c --quiet
chmod +x /tmp/kubedock
/tmp/kubedock server --listen-addr 127.0.0.1:2375 --reverse-proxy --inspector \
  --pre-archive --pre-archive-max-configmaps 50 --initimage joyrex2001/kubedock:0.23.0 \
  --request-cpu 500m --request-memory 768Mi --timeout 15m \
  --annotation cluster-autoscaler.kubernetes.io/safe-to-evict=false &
pid=$!
drain() {
  waited=0
  while [ -e /runner/.job-running ] && [ "$waited" -lt 7200 ]; do sleep 5; waited=$((waited + 5)); done
  kill -TERM "$pid" 2>/dev/null || true
}
trap drain TERM INT
wait "$pid" || true
wait "$pid" || true
