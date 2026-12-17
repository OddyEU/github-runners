#!/bin/bash
# Installs what GitHub's ubuntu-24.04 image has and workflows often use, once per runner (the image's
# job-started hook runs every file in /etc/arc/hooks/job-started.d before each job). Node on Arm needs
# libatomic1. Add what your workflows need.
set -euo pipefail
[ -f /tmp/.tools-installed ] && exit 0
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  libatomic1 build-essential shellcheck zstd xz-utils unzip gh openssh-client >/dev/null
arch=$(dpkg --print-architecture)
case "$arch" in
  amd64) sum=129534601871538efe0ba4c5e62a34fb1d5f469bcb975c4fddeb467d82974973 ;;
  arm64) sum=89f69310b61b68d1245065a1241d1fc843f7a36cd6103ffd77ad987613bd1b67 ;;
esac
sudo curl -fsSL --retry 5 -o /usr/local/bin/yq "https://github.com/mikefarah/yq/releases/download/v4.54.3/yq_linux_$arch"
echo "$sum  /usr/local/bin/yq" | sha256sum -c --quiet
sudo chmod +x /usr/local/bin/yq
touch /tmp/.tools-installed
