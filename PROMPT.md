Set up self-hosted GitHub Actions runners on Oddy with the Oddy MCP server (https://apps.oddy.dev/mcp), following
https://github.com/OddyEU/github-runners. Ask me for anything below that you don't know.

- Oddy organization: <org slug>
- GitHub repository the runners take jobs of: <owner>/<repo>
- Runner label: oddy
- GitHub token: I will give you a token that may register runners on that repository.

Steps:

1. Call `get_org_cluster` for the organization. If vCluster mode is off, tell me that switching it on moves every app
   of the organization into its own cluster, one track at a time, each down for about a minute, and ask me first.
   Then call `set_org_cluster` and wait until `get_org_cluster` says `running`.
2. Call `create_app` with `kind: image` and the name `github-runners`. Note `firstTrack.namespace`.
3. Read `values/cert-manager.yaml`, `values/arc.yaml` and `values/runners.yaml` from the repository. Replace
   `${NAMESPACE}` with the namespace from step 2, `${GITHUB_OWNER}` and `${GITHUB_REPO}` with the repository's owner
   and name, and `${RUNNER_LABEL}` with the label.
4. Call `create_service` three times, each with `kind: helm` and `reachability: internal`:
   - `cert-manager`: chart `cert-manager` version `v1.21.4` from `https://charts.jetstack.io`, values from
     `values/cert-manager.yaml`.
   - `arc`: chart `actions-runner-controller` version `0.23.7` from
     `https://actions-runner-controller.github.io/actions-runner-controller`, values from `values/arc.yaml`, and
     `secrets: { "github_token": "<the token>" }`.
   - `runners`: chart `raw` version `2.0.2` from `https://bedag.github.io/helm-charts`, values from
     `values/runners.yaml`. Create it once `get_app` shows `cert-manager` and `arc` as live.
5. Wait until `get_app` shows every service live, then check with `kubernetes_get` (resource `pods` in the namespace)
   that two `runners-...` pods run with their `kubedock` sidecar.
6. Tell me the runners' label, and that a workflow uses them with `runs-on: <label>`.

Never print the GitHub token back to me.
