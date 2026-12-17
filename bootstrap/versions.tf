terraform {
  required_version = ">= 1.6"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }

  # Stap 1: eerste apply draait met lokale state.
  # Stap 2: zet dit blok aan en draai `terraform init -migrate-state`.
  # backend "gcs" {
  #   bucket = "<project-id>-tfstate"
  #   prefix = "bootstrap"
  # }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
