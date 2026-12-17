// Checks that values.ts gives the same values as ../values, which setup.sh and agents use: node check.mts, in this
// directory.
import assert from "node:assert/strict";
import * as fs from "node:fs";
import { parse } from "yaml";
import { arcValues, certManagerValues, runnersValues } from "./values.ts";

const file = (name: string, vars: Record<string, string> = {}) =>
  parse(
    fs
      .readFileSync(new URL(`../values/${name}`, import.meta.url), "utf8")
      .replace(/\$\{([A-Z_]+)\}/g, (placeholder, key: string) => vars[key] ?? placeholder),
  );

assert.deepEqual(certManagerValues("ns"), file("cert-manager.yaml", { NAMESPACE: "ns" }));
assert.deepEqual(arcValues(), file("arc.yaml"));
assert.deepEqual(
  runnersValues({ githubOwner: "acme", githubRepo: "shop", runnerLabel: "oddy", minRunners: 2, maxRunners: 8 }),
  file("runners.yaml", { GITHUB_OWNER: "acme", GITHUB_REPO: "shop", RUNNER_LABEL: "oddy" }),
);
console.log("values.ts matches ../values");
