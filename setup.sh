#!/usr/bin/env bash
# shellcheck disable=SC2016 # envsubst gets the names of the variables to replace, not their values
# Sets up self-hosted GitHub Actions runners on Oddy with the oddy CLI (https://docs.oddy.dev/getting-started/install-the-cli/).
#
#   ODDY_ORG=acme GITHUB_OWNER=acme GITHUB_REPO=shop RUNNER_LABEL=oddy GITHUB_TOKEN=github_pat_... ./setup.sh
#
# GITHUB_TOKEN may register runners on the repository: a fine-grained token with the repository permission
# "Administration: read and write", or a classic token with the repo scope.
set -euo pipefail

: "${ODDY_ORG:?the Oddy organization, such as acme}"
: "${GITHUB_OWNER:?the repository owner, such as acme}"
: "${GITHUB_REPO:?the repository name, such as shop}"
: "${GITHUB_TOKEN:?a GitHub token that may register runners on the repository}"
export ODDY_ORG GITHUB_OWNER GITHUB_REPO RUNNER_LABEL="${RUNNER_LABEL:-oddy}"
APP=${APP:-github-runners}
cd "$(dirname "$0")"

# 1. vCluster mode: the runner controller installs custom resource definitions, which only the organization's own
#    cluster may have. It takes about a minute to start.
oddy clusters set --org "$ODDY_ORG" > /dev/null
until [ "$(oddy clusters get --org "$ODDY_ORG" -o json | jq -r .state)" = running ]; do sleep 10; done

# 2. The app. Its first track's namespace goes into cert-manager's values.
NAMESPACE=$(oddy apps create --org "$ODDY_ORG" --name "$APP" --kind image -o json | jq -r .firstTrack.namespace)
export NAMESPACE

# 3. Its three services, all Helm charts.
oddy services create --org "$ODDY_ORG" --app "$APP" --name cert-manager --kind helm --reachability internal \
  --chart-repo https://charts.jetstack.io --chart cert-manager --version v1.21.4 \
  --values "$(envsubst '$NAMESPACE' < values/cert-manager.yaml)"

oddy services create --org "$ODDY_ORG" --app "$APP" --name arc --kind helm --reachability internal \
  --chart-repo https://actions-runner-controller.github.io/actions-runner-controller \
  --chart actions-runner-controller --version 0.23.7 \
  --values "$(cat values/arc.yaml)" --secrets "github_token=$GITHUB_TOKEN"

# The runners need the controller's custom resource definitions: wait until cert-manager and arc are live.
until oddy apps get "$APP" --org "$ODDY_ORG" -o json |
  jq -e '[.tracks[0].services[] | select(.service == "cert-manager" or .service == "arc")] | length == 2 and all(.state == "live")' > /dev/null; do
  sleep 10
done

oddy services create --org "$ODDY_ORG" --app "$APP" --name runners --kind helm --reachability internal \
  --chart-repo https://bedag.github.io/helm-charts --chart raw --version 2.0.2 \
  --values "$(envsubst '$GITHUB_OWNER $GITHUB_REPO $RUNNER_LABEL' < values/runners.yaml)"

echo "Runners with the label $RUNNER_LABEL register on https://github.com/$GITHUB_OWNER/$GITHUB_REPO/settings/actions/runners"
