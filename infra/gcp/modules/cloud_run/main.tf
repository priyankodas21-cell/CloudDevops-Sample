# The API on Cloud Run, running as its own service account. Private: nobody gets
# roles/run.invoker here, so making it public is a separate, visible decision.
terraform {
  required_version = ">= 1.10"
  required_providers {
    google = { source = "hashicorp/google", version = "~> 8.12" }
  }
}

variable "name" {
  description = "Service name"
  type        = string
}

variable "region" {
  description = "Region of the service"
  type        = string
}

variable "image" {
  description = "First image to run, by digest"
  type        = string
}

variable "service_account_id" {
  description = "Full resource name of the API's service account"
  type        = string
}

variable "service_account_email" {
  description = "Email of the API's service account"
  type        = string
}

variable "database_url_secret_id" {
  description = "Secret that holds DATABASE_URL"
  type        = string
}

variable "deployer_member" {
  description = "CI identity that deploys new images"
  type        = string
}

variable "labels" {
  description = "Resource labels"
  type        = map(string)
}

resource "google_cloud_run_v2_service" "this" {
  name     = var.name
  location = var.region
  labels   = var.labels

  template {
    service_account = var.service_account_email

    scaling {
      min_instance_count = 0
      max_instance_count = 3 # each instance opens up to 10 database connections
    }

    containers {
      image = var.image
      ports {
        container_port = 3000
      }
      resources {
        limits = { cpu = "1", memory = "512Mi" }
      }

      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = var.database_url_secret_id
            version = "latest"
          }
        }
      }
      # Cloud Run stops traffic itself, then allows 10 s before it kills the container.
      env {
        name  = "SHUTDOWN_DELAY_MS"
        value = "0"
      }
      env {
        name  = "SHUTDOWN_TIMEOUT_MS"
        value = "8000"
      }

      startup_probe {
        http_get {
          path = "/readyz"
        }
        period_seconds    = 3
        timeout_seconds   = 2
        failure_threshold = 20
      }
      liveness_probe {
        http_get {
          path = "/healthz"
        }
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image] # CI deploys new images
  }
}

resource "google_cloud_run_v2_service_iam_member" "deployer" {
  name     = google_cloud_run_v2_service.this.name
  location = google_cloud_run_v2_service.this.location
  role     = "roles/run.developer"
  member   = var.deployer_member
}

# Deploying a service that runs as the API's account needs permission to use that account.
resource "google_service_account_iam_member" "deployer_acts_as_api" {
  service_account_id = var.service_account_id
  role               = "roles/iam.serviceAccountUser"
  member             = var.deployer_member
}

output "url" {
  description = "HTTPS URL of the service"
  value       = google_cloud_run_v2_service.this.uri
}
