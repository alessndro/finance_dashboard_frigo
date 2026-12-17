data "google_project" "this" {}

locals {
  bootstrap_apis = [
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "sts.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "serviceusage.googleapis.com",
    "storage.googleapis.com",
  ]
  wif_pool_path = "projects/${data.google_project.this.number}/locations/global/workloadIdentityPools/${google_iam_workload_identity_pool.github.workload_identity_pool_id}"
}

resource "google_project_service" "bootstrap" {
  for_each           = toset(local.bootstrap_apis)
  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# Terraform state bucket. Let op: state bevat gevoelige waarden (o.a. het
# Entra client secret). Alleen de deploy-identiteiten en admins krijgen toegang.
# ---------------------------------------------------------------------------
resource "google_storage_bucket" "tfstate" {
  name                        = "${var.project_id}-tfstate"
  location                    = "EU"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      num_newer_versions = 20
    }
    action {
      type = "Delete"
    }
  }
}

# ---------------------------------------------------------------------------
# Keyless GitHub -> GCP via Workload Identity Federation. Geen JSON-sleutels.
# ---------------------------------------------------------------------------
resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
  depends_on                = [google_project_service.bootstrap]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-oidc"
  display_name                       = "GitHub OIDC"

  attribute_mapping = {
    "google.subject"             = "assertion.sub"
    "attribute.repository"       = "assertion.repository"
    "attribute.repository_owner" = "assertion.repository_owner_id"
    "attribute.ref"              = "assertion.ref"
    "attribute.event_name"       = "assertion.event_name"
  }

  # Alleen tokens van exact deze repo (owner-id voorkomt naam-kaping).
  attribute_condition = "assertion.repository == '${var.github_repository}' && assertion.repository_owner_id == '${var.github_repository_owner_id}'"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

# Plan-identiteit: alleen lezen (PR's). Apply-identiteit: alleen vanuit de
# beschermde GitHub Environment (vereist goedkeuring van een reviewer).
resource "google_service_account" "tf_plan" {
  account_id   = "tf-plan"
  display_name = "Terraform plan (GitHub PR, read-only)"
}

resource "google_service_account" "tf_apply" {
  account_id   = "tf-apply"
  display_name = "Terraform apply (GitHub environment ${var.github_environment})"
}

resource "google_service_account_iam_member" "plan_wif" {
  service_account_id = google_service_account.tf_plan.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${local.wif_pool_path}/attribute.repository/${var.github_repository}"
}

resource "google_service_account_iam_member" "apply_wif" {
  service_account_id = google_service_account.tf_apply.name
  role               = "roles/iam.workloadIdentityUser"
  # Subject is alleen deze waarde als de job `environment: production` gebruikt.
  member = "principal://iam.googleapis.com/${local.wif_pool_path}/subject/repo:${var.github_repository}:environment:${var.github_environment}"
}

# Plan: lezen + state-lock schrijven.
resource "google_project_iam_member" "plan_roles" {
  for_each = toset([
    "roles/viewer",
    "roles/iam.securityReviewer",
  ])
  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.tf_plan.email}"
}

# Apply: beheerrollen per dienst i.p.v. Owner.
# Eerlijk: projectIamAdmin + serviceAccountUser zijn in de praktijk escalatie-
# rechten. Daarom draait apply alleen na goedkeuring in de GitHub Environment.
resource "google_project_iam_member" "apply_roles" {
  for_each = toset([
    "roles/serviceusage.serviceUsageAdmin",
    "roles/run.admin",
    "roles/cloudscheduler.admin",
    "roles/storage.admin",
    "roles/secretmanager.admin",
    "roles/compute.loadBalancerAdmin",
    "roles/compute.securityAdmin",
    "roles/compute.networkAdmin",
    "roles/iap.admin",
    "roles/identityplatform.admin",
    "roles/artifactregistry.admin",
    "roles/iam.serviceAccountAdmin",
    "roles/iam.serviceAccountUser",
    "roles/resourcemanager.projectIamAdmin",
    "roles/monitoring.admin",
    "roles/logging.configWriter",
  ])
  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.tf_apply.email}"
}

resource "google_storage_bucket_iam_member" "state_access" {
  for_each = {
    plan  = google_service_account.tf_plan.email
    apply = google_service_account.tf_apply.email
  }
  bucket = google_storage_bucket.tfstate.name
  role   = "roles/storage.objectAdmin" # plan moet een lock-bestand kunnen schrijven
  member = "serviceAccount:${each.value}"
}
