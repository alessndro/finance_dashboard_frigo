resource "google_storage_bucket" "data" {
  name                        = "${var.project_id}-exact-data"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced" # bucket kan nooit publiek worden
  force_destroy               = false

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      age            = var.archive_retention_days
      matches_prefix = ["archive/"]
    }
    action {
      type = "Delete"
    }
  }

  lifecycle_rule {
    condition {
      num_newer_versions = 30
      with_state         = "ARCHIVED"
    }
    action {
      type = "Delete"
    }
  }

  depends_on = [google_project_service.apis]
}

# Sync schrijft (latest.json overschrijven = delete-recht nodig) + lock-object.
resource "google_storage_bucket_iam_member" "sync_writer" {
  bucket = google_storage_bucket.data.name
  role   = "roles/storage.objectUser"
  member = "serviceAccount:${google_service_account.sync.email}"
}

# Dashboard leest alleen.
resource "google_storage_bucket_iam_member" "dashboard_reader" {
  bucket = google_storage_bucket.data.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.dashboard.email}"
}
