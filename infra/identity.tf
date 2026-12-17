# Microsoft-login via Identity Platform, hard gekoppeld aan jullie Entra-tenant.
# Bewust GEEN generieke "microsoft.com"-provider: die accepteert elk
# Microsoft-account (ook privé/andere bedrijven).

resource "google_identity_platform_config" "this" {
  provider = google-beta
  project  = var.project_id

  autodelete_anonymous_users = true
  authorized_domains = [
    var.domain,
    "${var.project_id}.firebaseapp.com",
  ]

  sign_in {
    allow_duplicate_emails = false
    # Alle andere inlogmethodes uit.
    email {
      enabled           = false
      password_required = false
    }
    phone_number {
      enabled = false
    }
    anonymous {
      enabled = false
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_identity_platform_oauth_idp_config" "entra" {
  count         = var.enable_microsoft_login ? 1 : 0
  name          = "oidc.entra"
  display_name  = "Microsoft (Frigo)"
  enabled       = true
  issuer        = "https://login.microsoftonline.com/${var.entra_tenant_id}/v2.0"
  client_id     = var.entra_client_id
  client_secret = data.google_secret_manager_secret_version.entra_client_secret[0].secret_data

  response_type {
    code     = true # authorization code flow (met secret), geen implicit flow
    id_token = false
  }

  depends_on = [google_identity_platform_config.this]
}

# Koppel IAP aan Identity Platform (externe identiteiten).
# Pas aanzetten zodra de loginpagina bestaat (README stap 6).
resource "google_iap_settings" "dashboard" {
  count = var.enable_microsoft_login && var.iap_login_page_uri != "" ? 1 : 0
  name  = "projects/${data.google_project.this.number}/iap_web/compute/services/${google_compute_backend_service.dashboard.name}"

  access_settings {
    gcip_settings {
      # Geen multi-tenancy: project-level providers -> "_<projectnummer>".
      tenant_ids     = ["_${data.google_project.this.number}"]
      login_page_uri = var.iap_login_page_uri
    }
  }

  depends_on = [google_identity_platform_oauth_idp_config.entra]
}
