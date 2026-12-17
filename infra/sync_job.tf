resource "google_artifact_registry_repository" "images" {
  location      = var.region
  repository_id = "exact-dashboard"
  format        = "DOCKER"
  depends_on    = [google_project_service.apis]
}

resource "google_cloud_run_v2_job" "sync" {
  name                = "exact-sync"
  location            = var.region
  deletion_protection = true

  template {
    # Precies één taak: Exact staat geen parallelle calls toe en de
    # token-keten breekt bij gelijktijdige refreshes.
    task_count  = 1
    parallelism = 1

    template {
      service_account = google_service_account.sync.email
      timeout         = "900s"
      # Geen automatische retry: een retry binnen 9,5 min na een refresh
      # faalt bij Exact ("access_token not expired") en kan de keten breken.
      # De job hergebruikt daarom het opgeslagen access token als dat nog geldig is.
      max_retries = 0

      containers {
        image = var.sync_image

        resources {
          limits = {
            cpu    = "1"
            memory = "512Mi"
          }
        }

        env {
          name  = "EXACT_BASE_URL"
          value = var.exact_base_url
        }
        env {
          name  = "EXACT_DIVISION"
          value = var.exact_division
        }
        env {
          name  = "DATA_BUCKET"
          value = google_storage_bucket.data.name
        }
        env {
          name  = "TOKEN_SECRET"
          value = google_secret_manager_secret.exact["exact-oauth-token"].id
        }
        env {
          name = "EXACT_CLIENT_ID"
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.exact["exact-client-id"].secret_id
              version = "latest"
            }
          }
        }
        env {
          name = "EXACT_CLIENT_SECRET"
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.exact["exact-client-secret"].secret_id
              version = "latest"
            }
          }
        }
      }
    }
  }

  depends_on = [google_secret_manager_secret_iam_member.sync_read]
}

# Scheduler mag alleen deze ene job starten.
resource "google_cloud_run_v2_job_iam_member" "scheduler_invoker" {
  name     = google_cloud_run_v2_job.sync.name
  location = google_cloud_run_v2_job.sync.location
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.scheduler.email}"
}

resource "google_cloud_scheduler_job" "sync" {
  name             = "exact-sync-daily"
  region           = var.region
  schedule         = var.sync_schedule
  time_zone        = "Europe/Amsterdam"
  attempt_deadline = "60s"

  retry_config {
    retry_count = 0
  }

  http_target {
    http_method = "POST"
    uri         = "https://run.googleapis.com/v2/projects/${var.project_id}/locations/${var.region}/jobs/${google_cloud_run_v2_job.sync.name}:run"

    oauth_token {
      service_account_email = google_service_account.scheduler.email
      scope                 = "https://www.googleapis.com/auth/cloud-platform"
    }
  }

  depends_on = [google_cloud_run_v2_job_iam_member.scheduler_invoker]
}
