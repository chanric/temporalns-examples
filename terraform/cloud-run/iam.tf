# Worker containers use this identity to read the Temporal API key.
resource "google_service_account" "runner" {
  account_id = "temporal-runner-${local.deployment_suffix}"
}

resource "google_secret_manager_secret_iam_member" "runner" {
  secret_id = var.google_secret_manager_secret_name
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.runner.member
}

# Temporal Cloud impersonates this identity to resize the Worker Pools.
resource "google_service_account" "invoker" {
  account_id = "temporal-invoker-${local.deployment_suffix}"
}

resource "google_service_account_iam_member" "impersonator" {
  for_each = var.temporal_impersonator_service_account_emails

  service_account_id = google_service_account.invoker.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:${each.key}"
}

resource "google_service_account_iam_member" "invoker_runner" {
  service_account_id = google_service_account.runner.name
  role               = "roles/iam.serviceAccountUser"
  member             = google_service_account.invoker.member
}

resource "google_project_iam_member" "invoker_run" {
  project = var.google_project_id
  role    = "roles/run.developer"
  member  = google_service_account.invoker.member
}
