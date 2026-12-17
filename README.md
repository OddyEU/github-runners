# Self-hosted GitHub Actions runners on Oddy

Self-hosted GitHub Actions runners for one repository, as an app on [Oddy](https://oddy.dev). Two runners always wait
for jobs and more start when jobs queue. Every runner can run Docker containers: `docker run`, `docker compose` and
Testcontainers work as on GitHub's runners, through a [kubedock](https://github.com/joyrex2001/kubedock) sidecar,
since Oddy runs no privileged containers.

The guide that explains every step: [docs.oddy.dev/guides/github-actions-runners](https://docs.oddy.dev/guides/github-actions-runners/).

| Path                                     | What it is                                                         |
| ---------------------------------------- | ------------------------------------------------------------------ |
| [PROMPT.md](PROMPT.md)                   | A prompt for an agent connected to Oddy's MCP server               |
| [setup.sh](setup.sh)                     | The same with the `oddy` CLI                                       |
| [terraform/](terraform/)                 | The same with Terraform or OpenTofu                                |
| [pulumi/](pulumi/)                       | The same with Pulumi, in TypeScript                                |
| [values/](values/)                       | The Helm values of the three services, shared by all of the above  |

## Before you start

1. Switch on **vCluster mode** for your organization in the [organization settings](https://apps.oddy.dev/org/settings),
   or with `oddy clusters set --org <org>`. The runner controller installs custom resource definitions, which only an
   organization's own cluster may have. Terraform and Pulumi don't manage it.
2. Create a GitHub token that may register runners on the repository: a fine-grained token with the repository
   permission **Administration: read and write**, or a classic token with the `repo` scope.

## With an agent

Connect your agent to `https://apps.oddy.dev/mcp` and give it [PROMPT.md](PROMPT.md) with your organization,
repository and label filled in.

## With the CLI

```sh
ODDY_ORG=acme GITHUB_OWNER=acme GITHUB_REPO=shop RUNNER_LABEL=oddy GITHUB_TOKEN=github_pat_... ./setup.sh
```

Needs [`oddy`](https://docs.oddy.dev/getting-started/install-the-cli/), `jq` and `envsubst`.

## With Terraform

```sh
cd terraform
export ODDY_TOKEN=athc_... TF_VAR_github_token=github_pat_...
terraform init
terraform apply -var org=acme -var github_owner=acme -var github_repo=shop
```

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
ODDY_TOKEN=athc_... pulumi up
```

## Use the runners

```yaml
jobs:
  test:
    runs-on: oddy
    steps:
      - uses: actions/checkout@v7
      - run: docker run --rm alpine echo hello
```

## License

[MIT](LICENSE)
