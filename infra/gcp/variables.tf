variable "project_id" {
  description = "GCP project to deploy into"
  type        = string
}

variable "region" {
  description = "Region for every resource"
  type        = string
  default     = "europe-west1"
}

variable "github_repository" {
  description = "The only GitHub repo (owner/name) that may deploy, and only from main"
  type        = string
  default     = "priyankodas21-cell/CloudDevops-Sample"
}

variable "app_image" {
  description = "First image to run, by digest, from Artifact Registry. CI deploys the later ones."
  type        = string

  validation {
    condition     = can(regex("@sha256:[0-9a-f]{64}$", var.app_image))
    error_message = "Use a digest (name@sha256:...), not a tag, so the image can't change."
  }
}

variable "labels" {
  description = "Labels for every resource that supports them"
  type        = map(string)
  default     = { app = "quickorder", managed-by = "terraform" }
}
