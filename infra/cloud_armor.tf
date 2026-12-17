# IP-allowlist aan de rand van Google. Wordt geëvalueerd vóór IAP: van buiten
# de allowlist zie je zelfs de loginpagina van het dashboard niet.
resource "google_compute_security_policy" "ip_allowlist" {
  name        = "dashboard-ip-allowlist"
  description = "Alleen kantoor/VPN"
  type        = "CLOUD_ARMOR"

  rule {
    action      = "allow"
    priority    = 1000
    description = "Toegestane bedrijfs-IP's"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = var.allowed_ip_ranges
      }
    }
  }

  rule {
    action      = "deny(403)"
    priority    = 2147483647
    description = "Default: alles weigeren"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
  }

  depends_on = [google_project_service.apis]
}
