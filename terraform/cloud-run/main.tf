resource "temporalns_worker_deployment" "worker" {}

# Each pool runs one build. Keep the old pool until its pinned Workflows finish.
resource "google_cloud_run_v2_worker_pool" "worker" {
  for_each = var.worker_images

  name                = "temporal-${local.deployment_suffix}-${substr(sha256(each.key), 0, 10)}"
  location            = var.google_region
  deletion_protection = false

  scaling {
    manual_instance_count = 0
  }

  # Temporal adjusts the pool size after creation. Preserve that count on later applies.
  lifecycle {
    ignore_changes = [scaling[0].manual_instance_count]
  }

  template {
    service_account = google_service_account.runner.email

    containers {
      image = each.value

      dynamic "env" {
        for_each = {
          TEMPORAL_ADDRESS         = var.temporal_address
          TEMPORAL_NAMESPACE       = var.temporal_namespace
          TEMPORAL_DEPLOYMENT_NAME = temporalns_worker_deployment.worker.name
          TEMPORAL_BUILD_ID        = each.key
          TEMPORAL_TASK_QUEUE      = local.task_queue
          TEMPORAL_TLS             = "true"
        }

        content {
          name  = env.key
          value = env.value
        }
      }

      env {
        name = "TEMPORAL_API_KEY"
        value_source {
          secret_key_ref {
            secret  = var.google_secret_manager_secret_name
            version = "latest"
          }
        }
      }
    }
  }

  depends_on = [google_secret_manager_secret_iam_member.runner]
}

resource "temporalns_worker_deployment_version" "worker" {
  for_each = google_cloud_run_v2_worker_pool.worker

  deployment_name = temporalns_worker_deployment.worker.name
  build_id        = each.key

  cloud_run = {
    project_id              = var.google_project_id
    region                  = each.value.location
    worker_pool             = each.value.name
    invoker_service_account = google_service_account.invoker.email
    min_instances           = 0
    max_instances           = 1
    initial_instances       = 0
  }

  # Temporal checks pool access during registration.
  depends_on = [
    google_service_account_iam_member.impersonator,
    google_service_account_iam_member.invoker_runner,
    google_project_iam_member.invoker_run,
  ]
}

# Switch new Workflows to the selected pool. A pool at zero instances has no pollers.
resource "temporalns_worker_deployment_current" "worker" {
  deployment_name  = temporalns_worker_deployment_version.worker[var.current_build_id].deployment_name
  build_id         = temporalns_worker_deployment_version.worker[var.current_build_id].build_id
  allow_no_pollers = true
}
