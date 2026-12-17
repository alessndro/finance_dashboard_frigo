output "lb_ip" {
  description = "Zet een A-record van var.domain naar dit IP. Het certificaat wordt pas actief als DNS klopt."
  value       = google_compute_global_address.lb.address
}

output "data_bucket" {
  value = google_storage_bucket.data.name
}

output "artifact_registry" {
  value = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.images.repository_id}"
}

output "backend_service_name" {
  description = "Nodig bij het aanmaken van de IAP-loginpagina"
  value       = google_compute_backend_service.dashboard.name
}
