# Self-hosted GitHub Actions runners on Oddy, with Terraform or OpenTofu 1.11 or later.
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

resource "oddy_app" "runners" {
  org  = var.org
  name = var.app
  kind = "image"
}

resource "oddy_service" "cert_manager" {
  app_id       = oddy_app.runners.id
  name         = "cert-manager"
  kind         = "helm"
  reachability = "internal"
  chart_repo   = "https://charts.jetstack.io"
  chart        = "cert-manager"
  version      = "v1.21.4"
  values = templatefile("${path.module}/../values/cert-manager.yaml", {
    NAMESPACE = oddy_app.runners.first_track.namespace
  })
}

resource "oddy_service" "arc" {
  app_id       = oddy_app.runners.id
  name         = "arc"
  kind         = "helm"
  reachability = "internal"
  chart_repo   = "https://actions-runner-controller.github.io/actions-runner-controller"
  chart        = "actions-runner-controller"
  version      = "0.23.7"
  values       = file("${path.module}/../values/arc.yaml")
}

# The controller reads the token from the key github_token of the Secret oddy-service-arc-secrets.
resource "oddy_secret" "github_token" {
  app_id           = oddy_app.runners.id
  track_id         = oddy_app.runners.first_track.id
  service_id       = oddy_service.arc.id
  key              = "github_token"
  value_wo         = var.github_token
  value_wo_version = var.github_token_version
}

resource "oddy_service" "runners" {
  app_id       = oddy_app.runners.id
  name         = "runners"
  kind         = "helm"
  reachability = "internal"
  chart_repo   = "https://bedag.github.io/helm-charts"
  chart        = "raw"
  version      = "2.0.2"
  values = templatefile("${path.module}/../values/runners.yaml", {
    GITHUB_OWNER = var.github_owner
    GITHUB_REPO  = var.github_repo
    RUNNER_LABEL = var.runner_label
  })

  # The runners need the controller's custom resource definitions.
  depends_on = [oddy_service.cert_manager, oddy_secret.github_token]
}
