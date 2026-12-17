#!/bin/bash
# Before each job: tell the sidecar a job runs, and wait until its Docker API answers.
touch /runner/.job-running
for _ in $(seq 1 120); do curl -fsS -o /dev/null http://127.0.0.1:2375/version && exit 0; sleep 1; done
echo "kubedock is not answering on 127.0.0.1:2375" >&2
exit 1
