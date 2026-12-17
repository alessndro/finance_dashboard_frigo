output "workload_identity_provider" {
  description = "Zet als GitHub repository variable GCP_WIF_PROVIDER"
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "tf_plan_service_account" {
  description = "Zet als GitHub repository variable GCP_PLAN_SA"
  value       = google_service_account.tf_plan.email
}

output "tf_apply_service_account" {
  description = "Zet als GitHub environment variable GCP_APPLY_SA"
  value       = google_service_account.tf_apply.email
}

output "tfstate_bucket" {
  value = google_storage_bucket.tfstate.name
}
