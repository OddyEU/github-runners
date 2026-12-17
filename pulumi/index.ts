// Self-hosted GitHub Actions runners on Oddy: the setup Oddy runs its own CI on. Every setting of the three services is
// in values.ts. Switch on vCluster mode for the organization first (README.md): Pulumi doesn't manage it. The provider
// reads the API token from ODDY_TOKEN.
import * as oddy from "@pulumi/oddy";
import * as pulumi from "@pulumi/pulumi";
import { stringify } from "yaml";
import { arcValues, certManagerValues, runnersValues } from "./values";

const config = new pulumi.Config();
const githubToken = config.requireSecret("githubToken");

// An image app: its services are Helm charts and images, nothing is built from a repository.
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
  values: app.firstTrack.namespace.apply((namespace) => stringify(certManagerValues(namespace))),
});

const arc = new oddy.Service("arc", {
  appId: app.id,
  name: "arc",
  kind: "helm",
  reachability: "internal",
  chartRepo: "https://actions-runner-controller.github.io/actions-runner-controller",
  chart: "actions-runner-controller",
  version: "0.23.7",
  values: stringify(arcValues()),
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
    values: stringify(
      runnersValues({
        githubOwner: config.require("githubOwner"),
        githubRepo: config.require("githubRepo"),
        runnerLabel: config.get("runnerLabel") ?? "oddy",
        minRunners: config.getNumber("minRunners") ?? 2,
        maxRunners: config.getNumber("maxRunners") ?? 8,
      }),
    ),
  },
  // The runners need the controller's custom resource definitions.
  { dependsOn: [certManager, token] },
);

export const namespace = app.firstTrack.namespace;
