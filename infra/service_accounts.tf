# Elke component een eigen identiteit, met alleen de rechten die hij nodig heeft.
resource "google_service_account" "sync" {
  account_id   = "exact-sync"
  display_name = "Exact sync job (schrijft JSON, beheert Exact token)"
}

resource "google_service_account" "dashboard" {
  account_id   = "dashboard"
  display_name = "Dashboard (alleen lezen van latest.json)"
}

resource "google_service_account" "scheduler" {
  account_id   = "sync-scheduler"
  display_name = "Cloud Scheduler (mag alleen de sync job starten)"
}

resource "google_project_service_identity" "iap" {
  provider   = google-beta
  service    = "iap.googleapis.com"
  depends_on = [google_project_service.apis]
}
