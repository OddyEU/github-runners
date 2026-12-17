# The services' values here must be the same as in ../values, which setup.sh and agents use: `tofu test`.
mock_provider "oddy" {
  mock_resource "oddy_app" {
    defaults = {
      id = "00000000-0000-4000-8000-000000000001"
      first_track = {
        id         = "00000000-0000-4000-8000-000000000002"
        app_id     = "00000000-0000-4000-8000-000000000001"
        name       = "main"
        namespace  = "p-test-github-runners-main"
        branch     = "main"
        autodeploy = false
        preview    = null
        status     = "active"
        created_at = "2026-12-17T00:00:00Z"
        updated_at = "2026-12-17T00:00:00Z"
      }
    }
  }

  mock_resource "oddy_service" {
    defaults = { id = "00000000-0000-4000-8000-000000000003" }
  }
}

variables {
  org          = "acme"
  github_owner = "acme"
  github_repo  = "shop"
  runner_label = "oddy"
  github_token = "token"
}

run "values_match_the_values_files" {
  command = apply

  assert {
    condition = yamldecode(oddy_service.cert_manager.values) == yamldecode(templatefile("${path.module}/../values/cert-manager.yaml", {
      NAMESPACE = "p-test-github-runners-main"
    }))
    error_message = "cert-manager's values differ from values/cert-manager.yaml"
  }

  assert {
    condition     = yamldecode(oddy_service.arc.values) == yamldecode(file("${path.module}/../values/arc.yaml"))
    error_message = "arc's values differ from values/arc.yaml"
  }

  assert {
    condition = yamldecode(oddy_service.runners.values) == yamldecode(templatefile("${path.module}/../values/runners.yaml", {
      GITHUB_OWNER = "acme", GITHUB_REPO = "shop", RUNNER_LABEL = "oddy"
    }))
    error_message = "the runners' values differ from values/runners.yaml"
  }
}
