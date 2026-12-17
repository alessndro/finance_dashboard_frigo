variable "project_id" {
  type        = string
  description = "GCP project id"
}

variable "region" {
  type    = string
  default = "europe-west4" # Nederland (Eemshaven)
}

variable "github_repository" {
  type        = string
  description = "owner/repo, bijv. frigo-group/exact-dashboard"
}

variable "github_repository_owner_id" {
  type        = string
  description = "Numeriek GitHub owner-id (gh api users/<owner> --jq .id). Beschermt tegen hergebruik van een repo-naam na verwijderen/hernoemen."
}

variable "github_environment" {
  type        = string
  default     = "production"
  description = "GitHub Environment waarin apply draait (met verplichte reviewer)."
}
