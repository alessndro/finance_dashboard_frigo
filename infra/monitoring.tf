resource "google_monitoring_notification_channel" "email" {
  display_name = "Exact dashboard alerts"
  type         = "email"
  labels = {
    email_address = var.alert_email
  }
  depends_on = [google_project_service.apis]
}

# Sync faalt -> direct melden. Belangrijk: na 30 dagen zonder geslaagde
# refresh vervalt de Exact token en moet iemand opnieuw autoriseren.
resource "google_monitoring_alert_policy" "sync_failed" {
  display_name = "Exact sync mislukt"
  combiner     = "OR"

  conditions {
    display_name = "Error in exact-sync job"
    condition_matched_log {
      filter = <<-EOT
        resource.type="cloud_run_job"
        resource.labels.job_name="${google_cloud_run_v2_job.sync.name}"
        severity>=ERROR
      EOT
    }
  }

  alert_strategy {
    notification_rate_limit {
      period = "3600s"
    }
    auto_close = "86400s"
  }

  notification_channels = [google_monitoring_notification_channel.email.id]
}

# Iemand anders dan de sync job leest de Exact-secrets -> melden.
resource "google_monitoring_alert_policy" "unexpected_secret_access" {
  display_name = "Onverwachte toegang tot Exact secrets"
  combiner     = "OR"

  conditions {
    display_name = "AccessSecretVersion door andere identiteit"
    condition_matched_log {
      filter = <<-EOT
        protoPayload.serviceName="secretmanager.googleapis.com"
        protoPayload.methodName="google.cloud.secretmanager.v1.SecretManagerService.AccessSecretVersion"
        protoPayload.resourceName:"/secrets/exact-"
        protoPayload.authenticationInfo.principalEmail!="${google_service_account.sync.email}"
      EOT
    }
  }

  alert_strategy {
    notification_rate_limit {
      period = "300s"
    }
    auto_close = "86400s"
  }

  notification_channels = [google_monitoring_notification_channel.email.id]
}
