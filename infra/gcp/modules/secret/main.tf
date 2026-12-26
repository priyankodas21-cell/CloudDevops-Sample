# A secret and who may read it. The VALUE is added by hand (gcloud secrets versions add), so it
# never appears in Git or in Terraform state.
terraform {
  required_version = ">= 1.10"
  required_providers {
    google = { source = "hashicorp/google", version = "~> 8.12" }
  }
}

variable "name" {
  description = "Secret name"
  type        = string
}

variable "labels" {
  description = "Resource labels"
  type        = map(string)
}

variable "readers" {
  description = "Members that may read the value, by a fixed name"
  type        = map(string)
}

resource "google_secret_manager_secret" "this" {
  secret_id = var.name
  labels    = var.labels

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_iam_member" "reader" {
  for_each  = var.readers
  secret_id = google_secret_manager_secret.this.id
  role      = "roles/secretmanager.secretAccessor"
  member    = each.value
}

output "secret_id" {
  description = "Secret name, for Cloud Run"
  value       = google_secret_manager_secret.this.secret_id
}
