#!/bin/bash
# After each job: remove the containers and networks it left, and tell the sidecar the job is over.
docker ps -aq | xargs -r docker rm -f >/dev/null 2>&1 || true
docker network ls -q --filter type=custom | xargs -r docker network rm >/dev/null 2>&1 || true
rm -f /runner/.job-running
exit 0
