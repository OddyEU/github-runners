Set up self-hosted GitHub Actions runners on Oddy with the Oddy MCP server (https://apps.oddy.dev/mcp), from the
files of https://github.com/OddyEU/github-runners, and make the repository's workflows run on them. This is the setup
Oddy runs its own CI on. Ask me for anything below that you don't know.

- Oddy organization: <org slug>
- GitHub repository the runners take jobs of: <owner>/<repo>
- Runner label: oddy
- GitHub token: I will give you a fine-grained token for that repository with the permissions Administration (read and
  write) and Actions (read), or a classic token with the `repo` scope. Never print it back to me.

## What you are building

One Oddy app, `github-runners`, with three Helm services in its track `main`, all `reachability: internal`:

| Service        | Chart                                                                                         | What it does                                                |
| -------------- | --------------------------------------------------------------------------------------------- | ----------------------------------------------------------- |
| `cert-manager` | `cert-manager` `v1.21.4` from `https://charts.jetstack.io`                                    | Certificates for the controller's admission webhook         |
| `arc`          | `actions-runner-controller` `0.23.7` from `https://actions-runner-controller.github.io/actions-runner-controller` | Registers runners with GitHub, scales them with the queue |
| `runners`      | `raw` `2.0.2` from `https://bedag.github.io/helm-charts`                                      | The RunnerDeployment, its autoscaler, hooks and kubedock    |

The runners are persistent: each takes one job after another. Two always wait, up to eight run when jobs queue, and an
idle one goes 15 minutes after the last scale-up. Each runner pod has 1.65 CPUs and 3.5 GiB, plus a `kubedock` sidecar
(0.1 CPU, 256 MiB): a Docker API on 127.0.0.1:2375 whose containers run as pods in the namespace, because Oddy runs no
privileged containers and so no Docker-in-Docker. They run on Arm (arm64) nodes.

## Steps

1. Call `get_org_cluster`. The controller installs custom resource definitions, which need vCluster mode. If it is
   off, tell me that switching it on moves every app of the organization into its own cluster, one track at a time,
   each down for about a minute, and ask me first. Then call `set_org_cluster` and call `get_org_cluster` every 30
   seconds until its state is `running`. Don't create the services before: they would start outside the cluster and
   have to move.
2. Call `get_org_limits`. The services and two runners need about 4 CPUs; eight busy runners with their job
   containers need about 20. If the organization's limits are lower, tell me what fits.
3. Call `create_app` with `org`, `name: github-runners` and `kind: image`, and no services. Note `firstTrack.namespace`
   and `firstTrack.id`.
4. Read `values/cert-manager.yaml`, `values/arc.yaml` and `values/runners.yaml` from the repository, as they are.
   Replace only these placeholders, nothing else (the scripts in the values contain `$` on purpose):
   - `${NAMESPACE}` in cert-manager.yaml: the namespace from step 3.
   - `${GITHUB_OWNER}` and `${GITHUB_REPO}` in runners.yaml: the repository's owner and name.
   - `${RUNNER_LABEL}` in runners.yaml: the label.
5. Call `create_service` for `cert-manager` and for `arc`, each with `kind: helm`, `reachability: internal`, the
   chart, `chart_repo`, `version` and the values. Give `arc` `secrets: { "github_token": "<the token>" }`: Oddy
   writes it into the Secret `oddy-service-arc-secrets`, which values/arc.yaml names.
6. Call `get_app` every 30 seconds until both are `live`. If one is `deploy_failed` or `degraded`, read
   `get_deployment` and `get_deployment_logs` for its blockers. A cert-manager whose webhook never gets its CA after
   a vCluster restart is fixed with `restart_service` on `cert-manager`.
7. Call `create_service` for `runners` the same way, with values/runners.yaml.
8. When `get_app` shows `runners` live, check with `kubernetes_get` (resource `pods` in the namespace) that two
   `runners-...` pods are `2/2 Running`: the runner and its `kubedock` sidecar. Custom resources such as the
   RunnerDeployment can't be read with `kubernetes_get`; read the controller's logs instead (`kubernetes_get` with
   resource `pods`, the `arc-actions-runner-controller-...` pod, `subresource: log`, container `manager`). `401 Bad
   credentials` there means the token is wrong; `403` means it lacks a permission.
9. Ask me before you change the repository's workflows. Then, in `.github/workflows/`, follow
   `examples/ci.yml` of the repository:
   - `runs-on: <label>` for the jobs that should run on Oddy.
   - `concurrency` with `cancel-in-progress: true`, so a newer push stops the old run and frees its runner.
   - A `max-parallel` on matrices: every job and its containers share the organization's CPU quota.
   - Containers: `docker run`, `docker compose` and Testcontainers work. The runner reaches a container's published
     ports on `127.0.0.1`. Containers reach each other by network alias, which becomes a Kubernetes Service, and all
     jobs share one namespace: give every container name and alias `$GITHUB_RUN_ID` and the job. There is no Docker
     DNS server at 127.0.0.11 (an nginx `resolver` pointing there fails), and `--add-host` and `docker exec -w/-e` are
     ignored. A container gets 500m CPU unless it has the label `com.joyrex2001.kubedock.request-cpu`; one container
     may have at most 2 CPUs and 4 GiB.
   - `docker build` and buildx don't work: build images with kaniko in a container, as `examples/ci.yml` does.
   - Raise test timeouts: a job's containers are pods, which may wait a minute or two for a node.
   - Keep a job below the runner's 3.5 GiB: `NODE_OPTIONS=--max-old-space-size=2048`, and for Pulumi
     `GOMEMLIMIT=400MiB GOGC=50`.
   - Tools that GitHub's image has and the runners don't: add them to `tools.sh` in values/runners.yaml (with
     `update_service`) or install them in a step. Downloads must be for `$(dpkg --print-architecture)`.
   - Leave on GitHub's runners: jobs that publish to npm with trusted publishing (it accepts GitHub-hosted runners only)
     and jobs that need privileged containers or a real Docker daemon.
   - Don't add a deploy job: Oddy deploys every push of a track's branch by itself.
10. Tell me the label, which jobs now run on Oddy, and what you left on GitHub's runners and why.
