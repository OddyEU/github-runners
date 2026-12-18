# Self-hosted GitHub Actions runners on Oddy, with Terraform or OpenTofu 1.11 or later: the setup Oddy runs its own CI
# on. Every setting of the three services is here; the scripts the runners run are in ../hooks.
# Switch on vCluster mode for the organization first (README.md): Terraform doesn't manage it.

terraform {
  required_providers {
    oddy = {
      source  = "oddy.dev/oddy/oddy"
      version = "~> 0.27"
    }
  }
}

# Reads the API token from ODDY_TOKEN.
provider "oddy" {}

locals {
  runner_image = "summerwind/actions-runner:v2.339.1-ubuntu-24.04"
  namespace    = oddy_app.runners.first_track.namespace
}

# An image app: its services are Helm charts and images, nothing is built from a repository.
resource "oddy_app" "runners" {
  org  = var.org
  name = var.app
  kind = "image"
}

# cert-manager issues the certificate of the runner controller's webhook. Two of everything, so a node going away
# doesn't stop it.
resource "oddy_service" "cert_manager" {
  app_id       = oddy_app.runners.id
  name         = "cert-manager"
  kind         = "helm"
  reachability = "internal"
  chart_repo   = "https://charts.jetstack.io"
  chart        = "cert-manager"
  version      = "v1.21.4"
  values = yamlencode({
    crds                = { enabled = true, keep = true }
    replicaCount        = 2
    podDisruptionBudget = { enabled = true }
    # Leader election in the track's namespace: it may not use kube-system.
    global    = { leaderElection = { namespace = local.namespace } }
    resources = { requests = { cpu = "10m", memory = "64Mi" } }
    webhook = {
      replicaCount        = 2
      podDisruptionBudget = { enabled = true }
      resources           = { requests = { cpu = "10m", memory = "32Mi" } }
    }
    cainjector = {
      replicaCount        = 2
      podDisruptionBudget = { enabled = true }
      resources           = { requests = { cpu = "10m", memory = "64Mi" } }
    }
    startupapicheck = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
  })
}

# The community actions-runner-controller: it registers runners with GitHub and scales them with the queue.
resource "oddy_service" "arc" {
  app_id       = oddy_app.runners.id
  name         = "arc"
  kind         = "helm"
  reachability = "internal"
  chart_repo   = "https://actions-runner-controller.github.io/actions-runner-controller"
  chart        = "actions-runner-controller"
  version      = "0.23.7"
  values = yamlencode({
    replicaCount = 2
    # The GitHub token: the key github_token of the service's own secrets (oddy_secret.github_token).
    authSecret = { enabled = true, create = false, name = "oddy-service-arc-secrets" }
    syncPeriod = "30s"
    # An idle runner goes 15 minutes after the last scale-up, so jobs that follow each other find a runner waiting.
    defaultScaleDownDelay = "15m"
    scope                 = { singleNamespace = true }
    metrics               = { proxy = { enabled = false } }
    resources = {
      requests = { cpu = "50m", memory = "128Mi" }
      limits   = { memory = "256Mi" }
    }
  })
}

resource "oddy_secret" "github_token" {
  app_id           = oddy_app.runners.id
  track_id         = oddy_app.runners.first_track.id
  service_id       = oddy_service.arc.id
  key              = "github_token"
  value_wo         = var.github_token
  value_wo_version = var.github_token_version
}

# The runners, through the OddyEU/helm-raw chart. A runner takes one job after another; the autoscaler adds runners for
# queued jobs and removes idle ones 15 minutes after the last scale-up. Oddy runs no privileged pods, so there is no
# Docker-in-Docker: every runner pod has a kubedock sidecar, a Docker API on 127.0.0.1:2375 whose containers run as
# pods in this namespace. Changing the runner template while the organization's quota is full stalls (the old runners
# stay until new ones are ready): rename the RunnerDeployment instead, so the old runners go first.
resource "oddy_service" "runners" {
  app_id       = oddy_app.runners.id
  name         = "runners"
  kind         = "helm"
  reachability = "internal"
  chart_repo   = "https://oddyeu.github.io/helm-raw"
  chart        = "raw"
  version      = "2.0.2"
  values = yamlencode({
    resources = [
      {
        apiVersion = "v1"
        kind       = "ServiceAccount"
        metadata   = { name = "runner" }
      },
      # What kubedock needs to run a job's containers as pods in this namespace.
      {
        apiVersion = "rbac.authorization.k8s.io/v1"
        kind       = "Role"
        metadata   = { name = "kubedock" }
        rules = [{
          apiGroups = [""]
          resources = ["pods", "pods/log", "pods/exec", "pods/attach", "pods/portforward", "services", "configmaps"]
          verbs     = ["get", "list", "watch", "create", "update", "patch", "delete"]
        }]
      },
      {
        apiVersion = "rbac.authorization.k8s.io/v1"
        kind       = "RoleBinding"
        metadata   = { name = "runner-kubedock" }
        roleRef    = { apiGroup = "rbac.authorization.k8s.io", kind = "Role", name = "kubedock" }
        subjects   = [{ kind = "ServiceAccount", name = "runner" }]
      },
      # The job-started hooks install tools and wait for kubedock, the job-completed hook removes a job's containers,
      # and kubedock.sh runs the sidecar.
      {
        apiVersion = "v1"
        kind       = "ConfigMap"
        metadata   = { name = "runner-hooks" }
        data = { for hook in ["tools.sh", "kubedock.sh", "kubedock-ready.sh", "kubedock-cleanup.sh"] :
          hook => file("${path.module}/../hooks/${hook}")
        }
      },
      {
        apiVersion = "actions.summerwind.dev/v1alpha1"
        kind       = "RunnerDeployment"
        metadata   = { name = "runners" }
        spec = {
          template = {
            metadata = {
              # The cluster autoscaler must not take a node away under a running job.
              annotations = { "cluster-autoscaler.kubernetes.io/safe-to-evict" = "false" }
            }
            spec = {
              repository = "${var.github_owner}/${var.github_repo}"
              labels     = [var.runner_label]
              # A runner takes one job after another, so jobs that follow each other start in seconds.
              ephemeral          = false
              dockerEnabled      = false
              serviceAccountName = "runner"
              # A runner the autoscaler removes finishes its job first, for up to 2 hours.
              terminationGracePeriodSeconds = 7260
              image                         = local.runner_image
              # Oddy's arm64 workers have the most room; use amd64 if your jobs need it.
              nodeSelector = { "kubernetes.io/arch" = "arm64" }
              # Runners spread over nodes, so one node going away takes at most one runner.
              topologySpreadConstraints = [{
                maxSkew           = 1
                topologyKey       = "kubernetes.io/hostname"
                whenUnsatisfiable = "ScheduleAnyway"
                labelSelector     = { matchLabels = { "runner-deployment-name" = "runners" } }
              }]
              env = [
                { name = "DOCKER_HOST", value = "tcp://127.0.0.1:2375" },
                # kubedock removes a job's containers itself, and their ports are on this pod's loopback.
                { name = "TESTCONTAINERS_RYUK_DISABLED", value = "true" },
                { name = "TESTCONTAINERS_HOST_OVERRIDE", value = "127.0.0.1" },
                { name = "RUNNER_GRACEFUL_STOP_TIMEOUT", value = "7200" },
              ]
              # defaultMode 0755.
              volumes = [{ name = "hooks", configMap = { name = "runner-hooks", defaultMode = 493 } }]
              volumeMounts = [
                { name = "hooks", mountPath = "/etc/arc/hooks/job-started.d/tools.sh", subPath = "tools.sh" },
                { name = "hooks", mountPath = "/etc/arc/hooks/job-started.d/kubedock-ready.sh", subPath = "kubedock-ready.sh" },
                { name = "hooks", mountPath = "/etc/arc/hooks/job-completed.d/kubedock-cleanup.sh", subPath = "kubedock-cleanup.sh" },
              ]
              # Oddy sets a pod's limits to its requests. 3.5 GiB fits Pulumi (2.4 GiB with GOMEMLIMIT, GOGC and a Node
              # heap limit set, 3.7 GiB without); the job's containers are pods of their own and don't count here.
              resources = {
                requests = { cpu = "1650m", memory = "3584Mi" }
                limits   = { cpu = "1650m", memory = "3584Mi" }
              }
              sidecarContainers = [{
                name    = "kubedock"
                image   = local.runner_image
                command = ["/etc/kubedock/kubedock.sh"]
                env = [
                  { name = "NAMESPACE", valueFrom = { fieldRef = { fieldPath = "metadata.namespace" } } },
                  # The job's containers are named after the runner.
                  { name = "POD_NAME_PREFIX", valueFrom = { fieldRef = { fieldPath = "metadata.name" } } },
                ]
                volumeMounts = [
                  { name = "hooks", mountPath = "/etc/kubedock/kubedock.sh", subPath = "kubedock.sh" },
                  # The runner's work directory, where the jobs' bind mounts come from.
                  { name = "runner", mountPath = "/runner" },
                ]
                # It used at most 0.08 CPU and 90 MiB building images and running integration tests.
                resources = {
                  requests = { cpu = "100m", memory = "256Mi" }
                  limits   = { cpu = "100m", memory = "256Mi" }
                }
              }]
            }
          }
        }
      },
      {
        apiVersion = "actions.summerwind.dev/v1alpha1"
        kind       = "HorizontalRunnerAutoscaler"
        metadata   = { name = "runners" }
        spec = {
          scaleTargetRef = { kind = "RunnerDeployment", name = "runners" }
          # Runners waiting for jobs at all times, and at most this many when jobs queue.
          minReplicas = var.min_runners
          maxReplicas = var.max_runners
          # An idle runner goes 15 minutes after the last scale-up.
          scaleDownDelaySecondsAfterScaleOut = 900
          metrics = [{
            type            = "TotalNumberOfQueuedAndInProgressWorkflowRuns"
            repositoryNames = [var.github_repo]
          }]
        }
      },
    ]
  })

  # The runners need the controller's custom resource definitions.
  depends_on = [oddy_service.cert_manager, oddy_secret.github_token]
}

output "namespace" {
  value = local.namespace
}
