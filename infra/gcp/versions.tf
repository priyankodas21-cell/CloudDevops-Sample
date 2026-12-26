# The GCP design. Checked in CI but NOT deployed: there is no cloud project yet.
terraform {
  required_version = ">= 1.10"
  required_providers {
    google = { source = "hashicorp/google", version = "~> 8.12" }
  }
  # Before the first real apply, add a `backend "gcs"` block here (see DAY6.md).
}

provider "google" {
  project = var.project_id
  region  = var.region
}
