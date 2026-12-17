locals {
  # Vaste naam: voorkomt een cyclus (service -> backend id -> NEG -> service).
  dashboard_service_name = "dashboard"
}

resource "google_cloud_run_v2_service" "dashboard" {
  name                = local.dashboard_service_name
  location            = var.region
  deletion_protection = true

  # Cruciaal: alleen bereikbaar via de load balancer (dus via Cloud Armor + IAP).
  # De *.run.app-URL weigert al het andere verkeer.
  ingress = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"

  template {
    service_account = google_service_account.dashboard.email

    scaling {
      min_instance_count = 0
      max_instance_count = 3
    }

    containers {
      image = var.dashboard_image

      resources {
        limits = {
          cpu    = "1"
          memory = "256Mi"
        }
        cpu_idle = true
      }

      env {
        name  = "DATA_BUCKET"
        value = google_storage_bucket.data.name
      }
      # De app valideert de x-goog-iap-jwt-assertion header (handtekening +
      # audience) en het e-maildomein. Tweede verdedigingslinie achter IAP.
      env {
        name  = "IAP_AUDIENCE"
        value = "/projects/${data.google_project.this.number}/global/backendServices/${google_compute_backend_service.dashboard.generated_id}"
      }
      env {
        name  = "ALLOWED_EMAIL_DOMAIN"
        value = var.allowed_email_domain
      }
    }
  }

  depends_on = [google_project_service.apis]
}

# Alleen IAP mag de service aanroepen. Geen allUsers.
resource "google_cloud_run_v2_service_iam_member" "iap_invoker" {
  name     = google_cloud_run_v2_service.dashboard.name
  location = google_cloud_run_v2_service.dashboard.location
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_project_service_identity.iap.email}"
}
