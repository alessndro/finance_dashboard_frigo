resource "google_compute_global_address" "lb" {
  name       = "dashboard-ip"
  depends_on = [google_project_service.apis]
}

resource "google_compute_region_network_endpoint_group" "dashboard" {
  name                  = "dashboard-neg"
  region                = var.region
  network_endpoint_type = "SERVERLESS"
  cloud_run {
    service = local.dashboard_service_name
  }
}

resource "google_compute_backend_service" "dashboard" {
  name                  = "dashboard-backend"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  protocol              = "HTTPS"
  enable_cdn            = false # financiële data nooit in een CDN-cache
  security_policy       = google_compute_security_policy.ip_allowlist.id

  backend {
    group = google_compute_region_network_endpoint_group.dashboard.id
  }

  iap {
    enabled = true
  }

  log_config {
    enable      = true
    sample_rate = 1.0
  }

  custom_response_headers = [
    "Strict-Transport-Security: max-age=31536000; includeSubDomains",
    "X-Content-Type-Options: nosniff",
    "X-Frame-Options: DENY",
    "Referrer-Policy: no-referrer",
    "Cache-Control: no-store",
    "Permissions-Policy: camera=(), microphone=(), geolocation=()",
  ]
}

resource "google_compute_url_map" "https" {
  name            = "dashboard-https"
  default_service = google_compute_backend_service.dashboard.id
}

resource "google_compute_managed_ssl_certificate" "dashboard" {
  name = "dashboard-cert"
  managed {
    domains = [var.domain]
  }
}

resource "google_compute_ssl_policy" "modern" {
  name            = "tls12-modern"
  profile         = "MODERN"
  min_tls_version = "TLS_1_2"
}

resource "google_compute_target_https_proxy" "dashboard" {
  name             = "dashboard-https-proxy"
  url_map          = google_compute_url_map.https.id
  ssl_certificates = [google_compute_managed_ssl_certificate.dashboard.id]
  ssl_policy       = google_compute_ssl_policy.modern.id
}

resource "google_compute_global_forwarding_rule" "https" {
  name                  = "dashboard-https"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.lb.id
  port_range            = "443"
  target                = google_compute_target_https_proxy.dashboard.id
}

# HTTP -> HTTPS redirect, verder niets.
resource "google_compute_url_map" "http_redirect" {
  name = "dashboard-http-redirect"
  default_url_redirect {
    https_redirect         = true
    redirect_response_code = "MOVED_PERMANENTLY_DEFAULT"
    strip_query            = false
  }
}

resource "google_compute_target_http_proxy" "redirect" {
  name    = "dashboard-http-proxy"
  url_map = google_compute_url_map.http_redirect.id
}

resource "google_compute_global_forwarding_rule" "http" {
  name                  = "dashboard-http"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.lb.id
  port_range            = "80"
  target                = google_compute_target_http_proxy.redirect.id
}
