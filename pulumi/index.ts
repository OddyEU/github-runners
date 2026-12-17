// Self-hosted GitHub Actions runners on Oddy. Switch on vCluster mode for the organization first (README.md):
// Pulumi doesn't manage it. The provider reads the API token from ODDY_TOKEN.
import * as fs from "node:fs";
import * as path from "node:path";
import * as oddy from "@pulumi/oddy";
import * as pulumi from "@pulumi/pulumi";

const config = new pulumi.Config();
const githubToken = config.requireSecret("githubToken");

// Fills in the ${NAME} placeholders of a values file.
const values = (file: string, vars: Record<string, pulumi.Input<string>>) =>
  pulumi.all(vars).apply((resolved) =>
    fs
      .readFileSync(path.join(__dirname, "..", "values", file), "utf8")
      .replace(/\$\{([A-Z_]+)\}/g, (placeholder, name: string) => resolved[name] ?? placeholder),
  );

const app = new oddy.App("runners", {
  org: config.require("org"),
  name: config.get("app") ?? "github-runners",
  kind: "image",
});

const certManager = new oddy.Service("cert-manager", {
  appId: app.id,
  name: "cert-manager",
  kind: "helm",
  reachability: "internal",
  chartRepo: "https://charts.jetstack.io",
  chart: "cert-manager",
  version: "v1.21.4",
  values: values("cert-manager.yaml", { NAMESPACE: app.firstTrack.namespace }),
});

const arc = new oddy.Service("arc", {
  appId: app.id,
  name: "arc",
  kind: "helm",
  reachability: "internal",
  chartRepo: "https://actions-runner-controller.github.io/actions-runner-controller",
  chart: "actions-runner-controller",
  version: "0.23.7",
  values: values("arc.yaml", {}),
});

// The controller reads the token from the key github_token of the Secret oddy-service-arc-secrets.
const token = new oddy.Secret("github-token", {
  appId: app.id,
  trackId: app.firstTrack.id,
  serviceId: arc.id,
  key: "github_token",
  valueWo: githubToken,
  valueWoVersion: config.getNumber("githubTokenVersion") ?? 1,
});

new oddy.Service(
  "runners",
  {
    appId: app.id,
    name: "runners",
    kind: "helm",
    reachability: "internal",
    chartRepo: "https://bedag.github.io/helm-charts",
    chart: "raw",
    version: "2.0.2",
    values: values("runners.yaml", {
      GITHUB_OWNER: config.require("githubOwner"),
      GITHUB_REPO: config.require("githubRepo"),
      RUNNER_LABEL: config.get("runnerLabel") ?? "oddy",
    }),
  },
  // The runners need the controller's custom resource definitions.
  { dependsOn: [certManager, token] },
);

export const namespace = app.firstTrack.namespace;
