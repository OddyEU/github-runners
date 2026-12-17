# Self-hosted GitHub Actions runners on Oddy

Self-hosted GitHub Actions runners for one repository, as an app on [Oddy](https://oddy.dev): the setup Oddy runs its
own CI on. Runners are persistent and take one job after another; two always wait, up to eight run when jobs queue, and
an idle one goes 15 minutes after the last scale-up. Every runner can run containers: `docker run`, `docker compose`
and Testcontainers work through a [kubedock](https://github.com/joyrex2001/kubedock) sidecar, since Oddy runs no
privileged containers, and images build with kaniko.

The guide that explains every step: [docs.oddy.dev/guides/github-actions-runners](https://docs.oddy.dev/guides/github-actions-runners/).

| Path                                     | What it is                                                         |
| ---------------------------------------- | ------------------------------------------------------------------ |
| [PROMPT.md](PROMPT.md)                   | A prompt for an agent connected to Oddy's MCP server               |
| [setup.sh](setup.sh)                     | The same with the `oddy` CLI                                       |
| [terraform/](terraform/)                 | The same with Terraform or OpenTofu                                |
| [pulumi/](pulumi/)                       | The same with Pulumi, in TypeScript                                |
| [values/](values/)                       | The Helm values of the three services, for the prompt and the CLI  |
| [hooks/](hooks/)                         | The scripts the runners run: tools, the kubedock sidecar, job hooks |
| [kubedock/](kubedock/)                   | Oddy's kubedock patch, built and published by a workflow           |
| [examples/ci.yml](examples/ci.yml)       | A workflow for these runners: tests with a database, a kaniko build |

## Before you start

1. Switch on **vCluster mode** for your organization in the [organization settings](https://apps.oddy.dev/org/settings),
   or with `oddy clusters set --org <org>`. The runner controller installs custom resource definitions, which only an
   organization's own cluster may have. Terraform and Pulumi don't manage it.
2. Create a GitHub token for the repository: a fine-grained token with the repository permissions **Administration:
   read and write** (to register runners) and **Actions: read** (the autoscaler counts queued runs), or a classic
   token with the `repo` scope.
3. Check the organization's limits (`oddy orgs get-limits --org <org>`): the services and two waiting runners need
   about 4 CPUs, eight busy runners with their jobs' containers about 20.

## With an agent

Connect your agent to `https://apps.oddy.dev/mcp` and give it [PROMPT.md](PROMPT.md) with your organization,
repository and label filled in.

## With the CLI

```sh
ODDY_ORG=acme GITHUB_OWNER=acme GITHUB_REPO=shop RUNNER_LABEL=oddy GITHUB_TOKEN=github_pat_... ./setup.sh
```

Needs [`oddy`](https://docs.oddy.dev/getting-started/install-the-cli/), `jq` and `envsubst`.

Terraform and Pulumi spell out every setting of the three services in [terraform/main.tf](terraform/main.tf) and
[pulumi/values.ts](pulumi/values.ts). A check compares them with [values/](values/) on every push, so all four ways set
up the same runners.

## With Terraform

```sh
cd terraform
export ODDY_TOKEN=athc_... TF_VAR_github_token=github_pat_...
terraform init
terraform apply -var org=acme -var github_owner=acme -var github_repo=shop
```

`min_runners` (default 2) and `max_runners` (default 8) set how many runners wait and how many run at most.

`ODDY_TOKEN` is an [API token](https://apps.oddy.dev/settings/agents/api-tokens/new) with `apps:read`, `apps:write`,
`secrets:write` and `deploys:write`.

## With Pulumi

```sh
cd pulumi
pulumi install
pulumi stack init dev
pulumi config set org acme
pulumi config set githubOwner acme
pulumi config set githubRepo shop
pulumi config set --secret githubToken github_pat_...
# optional: pulumi config set minRunners 2 / maxRunners 8
ODDY_TOKEN=athc_... pulumi up
```

## Use the runners

Start from [examples/ci.yml](examples/ci.yml). What differs from GitHub's hosted runners:

- **Label and architecture.** `runs-on: oddy` (the label you chose). The runners are Arm (arm64): setup actions pick
  the right build; download tools for `$(dpkg --print-architecture)`.
- **Size.** A runner has 1.65 CPUs and 3.5 GiB, and Oddy sets limits equal to requests. Keep memory-hungry jobs below
  it: `NODE_OPTIONS=--max-old-space-size=2048`; Pulumi needs `GOMEMLIMIT=400MiB GOGC=50` (2.4 GiB instead of 3.7).
- **Tools.** The image is `summerwind/actions-runner` (Ubuntu 24.04 with git, curl, jq, sudo and the Docker CLI);
  `tools.sh` in [values/runners.yaml](values/runners.yaml) adds build-essential, shellcheck, zstd, xz-utils, unzip,
  gh, openssh-client and yq once per runner. There is no toolcache like GitHub's.
- **Containers are pods.** The runner reaches published ports on `127.0.0.1`. Containers reach each other by network
  alias, which is a Kubernetes Service, and every job shares one namespace: put `$GITHUB_RUN_ID` and the job in every
  container name and alias. There is no Docker DNS server at 127.0.0.11. A container gets 500m CPU unless it has the
  label `com.joyrex2001.kubedock.request-cpu` (and `...request-memory`); one container may have at most 2 CPUs and
  4 GiB. kubedock runs with [Oddy's patch](kubedock/kubedock.patch), so files copied into a container before it
  starts stay writable, and `--add-host`, `docker exec -w/-e`, tmpfs mounts and image references with both a tag and
  a digest work.
- **Images.** No `docker build` or buildx (they need privileges): build with kaniko in a container, from the
  checkout as a bind mount, as the example does.
- **Time.** A container may wait a minute or two for a node, so raise test timeouts.
- **Concurrency.** Use `concurrency` with `cancel-in-progress`, and `max-parallel` on matrices: all jobs and their
  containers share the organization's CPU quota. A cancelled job's containers are removed by the job-completed hook.
- **Stay on GitHub's runners:** npm trusted publishing (GitHub-hosted runners only) and anything that needs a real
  Docker daemon or privileged containers.
- **No deploy job.** Oddy deploys every push of a track's branch by itself.

## License

[MIT](LICENSE)
