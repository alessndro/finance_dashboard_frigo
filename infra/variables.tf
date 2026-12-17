variable "project_id" {
  type = string
}

variable "region" {
  type    = string
  default = "europe-west4"
}

variable "domain" {
  type        = string
  description = "Domein van het dashboard, bijv. dashboard.frigogroup.nl (A-record naar output lb_ip)."
}

variable "allowed_ip_ranges" {
  type        = list(string)
  description = "Publieke IP's/CIDR's van kantoor/VPN. Alles daarbuiten krijgt 403 aan de rand (Cloud Armor), nog vóór de login."
  validation {
    condition     = length(var.allowed_ip_ranges) > 0 && length(var.allowed_ip_ranges) <= 10
    error_message = "Geef 1 tot 10 ranges op (Cloud Armor basic rule limiet per regel is 10)."
  }
  validation {
    condition     = alltrue([for r in var.allowed_ip_ranges : !contains(["0.0.0.0/0", "::/0"], r)])
    error_message = "0.0.0.0/0 of ::/0 is niet toegestaan: dat zet de IP-restrictie uit."
  }
}

# --- Microsoft Entra ID (login) ---
variable "entra_tenant_id" {
  type        = string
  description = "Directory (tenant) ID van jullie Microsoft Entra. Login wordt hard aan deze tenant gekoppeld."
}

variable "entra_client_id" {
  type        = string
  description = "Application (client) ID van de Entra app registration voor het dashboard. Niet geheim."
}

variable "enable_microsoft_login" {
  type        = bool
  default     = false
  description = "Pas op true zetten nadat het Entra client secret in Secret Manager staat (README stap 5)."
}

variable "iap_login_page_uri" {
  type        = string
  default     = ""
  description = "URL van de IAP-loginpagina (eenmalig via console aangemaakt, zie README stap 6). Leeg = IAP nog niet aan externe identiteiten gekoppeld."
}

variable "allowed_email_domain" {
  type        = string
  description = "Extra check in de dashboard-app op het e-maildomein uit de IAP-header, bijv. frigogroup.nl."
}

# --- Exact sync ---
variable "exact_division" {
  type        = string
  description = "Exact Online division (administratie) code."
}

variable "exact_base_url" {
  type    = string
  default = "https://start.exactonline.nl"
}

variable "sync_schedule" {
  type        = string
  default     = "0 7 * * *"
  description = "Cron (Europe/Amsterdam). Elke run ververst het Exact token en houdt de 30-dagen-refreshtoken in leven."
}

variable "sync_image" {
  type        = string
  description = "Container image van de Exact sync job (Artifact Registry)."
}

variable "dashboard_image" {
  type        = string
  description = "Container image van het dashboard (statische front-end + /api/data)."
}

variable "archive_retention_days" {
  type    = number
  default = 400
}

variable "alert_email" {
  type        = string
  description = "Mailadres voor alerts (sync faalt, token-keten breekt)."
}
