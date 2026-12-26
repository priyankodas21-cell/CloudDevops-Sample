# Docker images. Tags are immutable, so a tag can't be moved to another image.
terraform {
  required_version = ">= 1.10"
  required_providers {
    google = { source = "hashicorp/google", version = "~> 8.12" }
  }
}

variable "region" {
  description = "Region of the repository"
  type        = string
}

variable "labels" {
  description = "Resource labels"
  type        = map(string)
}

variable "writers" {
  description = "Members that may push images, by a fixed name"
  type        = map(string)
}

resource "google_artifact_registry_repository" "this" {
  #checkov:skip=CKV_GCP_84:Google-managed encryption is enough here; own keys add cost and key management
  repository_id = "quickorder"
  description   = "QuickOrder images"
  location      = var.region
  format        = "DOCKER"
  labels        = var.labels

  docker_config {
    immutable_tags = true
  }
}

resource "google_artifact_registry_repository_iam_member" "writer" {
  for_each   = var.writers
  repository = google_artifact_registry_repository.this.name
  location   = google_artifact_registry_repository.this.location
  role       = "roles/artifactregistry.writer"
  member     = each.value
}

output "url" {
  description = "Prefix for image names"
  value       = "${var.region}-docker.pkg.dev/${google_artifact_registry_repository.this.project}/${google_artifact_registry_repository.this.repository_id}"
}
