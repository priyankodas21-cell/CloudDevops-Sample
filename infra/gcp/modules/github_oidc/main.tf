# Workload Identity Federation: GitHub Actions logs in with its short-lived OIDC token, so there
# is no service account key to store or leak.
terraform {
  required_version = ">= 1.10"
  required_providers {
    google = { source = "hashicorp/google", version = "~> 8.12" }
  }
}

variable "repository" {
  description = "GitHub repo (owner/name) that may log in"
  type        = string
}

variable "service_account_id" {
  description = "Full resource name of the service account it becomes"
  type        = string
}

resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
}

resource "google_iam_workload_identity_pool_provider" "github" {
  #checkov:skip=CKV_GCP_125:It only recognises assertion.sub; the condition below checks repository and ref exactly
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-main"
  display_name                       = "GitHub Actions, main branch"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }
  # Every GitHub repo in the world gets tokens from this issuer. This line is the lock.
  attribute_condition = "assertion.repository == '${var.repository}' && assertion.ref == 'refs/heads/main'"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account_iam_member" "github" {
  service_account_id = var.service_account_id
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.repository}"
}

output "provider_name" {
  description = "Full provider name, for google-github-actions/auth"
  value       = google_iam_workload_identity_pool_provider.github.name
}
