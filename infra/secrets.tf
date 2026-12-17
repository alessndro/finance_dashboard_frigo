# Terraform maakt alleen de "lege" secrets en IAM. Waarden zet een admin er
# handmatig in (gcloud), zodat Exact-geheimen nooit in Git of Terraform-state staan.

locals {
  exact_secrets = {
    exact-client-id     = "Exact app client id"
    exact-client-secret = "Exact app client secret"
    # JSON: {access_token, refresh_token, expires_at}. Wordt bij elke run
    # door de sync job zelf vervangen (Exact roteert de refresh token).
    exact-oauth-token = "Exact OAuth token-keten"
  }
}

resource "google_secret_manager_secret" "exact" {
  for_each  = local.exact_secrets
  secret_id = each.key
  labels    = { app = "exact-dashboard" }

  replication {
    user_managed {
      replicas {
        location = var.region # data blijft in NL
      }
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_iam_member" "sync_read" {
  for_each  = google_secret_manager_secret.exact
  secret_id = each.value.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.sync.email}"
}

# Alleen op de token-secret: nieuwe versies toevoegen en oude uitschakelen.
resource "google_secret_manager_secret_iam_member" "sync_rotate" {
  secret_id = google_secret_manager_secret.exact["exact-oauth-token"].id
  role      = "roles/secretmanager.secretVersionManager"
  member    = "serviceAccount:${google_service_account.sync.email}"
}

# Entra client secret voor de Microsoft-login (Identity Platform).
# Waarde handmatig toevoegen. Let op: Terraform leest hem en hij komt
# daardoor in de (afgeschermde, versleutelde) state te staan.
resource "google_secret_manager_secret" "entra_client_secret" {
  secret_id = "entra-oidc-client-secret"
  labels    = { app = "exact-dashboard" }
  replication {
    user_managed {
      replicas {
        location = var.region
      }
    }
  }
  depends_on = [google_project_service.apis]
}

data "google_secret_manager_secret_version" "entra_client_secret" {
  count  = var.enable_microsoft_login ? 1 : 0
  secret = google_secret_manager_secret.entra_client_secret.id
}

# Terraform plan (PR's) moet deze waarde kunnen lezen voor de data source.
resource "google_secret_manager_secret_iam_member" "plan_reads_entra" {
  secret_id = google_secret_manager_secret.entra_client_secret.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:tf-plan@${var.project_id}.iam.gserviceaccount.com"
}
