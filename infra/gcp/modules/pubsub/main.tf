# Topic and subscription, plus a dead-letter topic for events that keep failing.
terraform {
  required_version = ">= 1.10"
  required_providers {
    google = { source = "hashicorp/google", version = "~> 8.12" }
  }
}

variable "name" {
  description = "Topic name"
  type        = string
}

variable "worker_member" {
  description = "The worker, which both publishes and receives"
  type        = string
}

variable "labels" {
  description = "Resource labels"
  type        = map(string)
}

data "google_project" "this" {}

locals {
  # Pub/Sub itself moves failed messages, using this Google-managed account.
  pubsub_agent = "serviceAccount:service-${data.google_project.this.number}@gcp-sa-pubsub.iam.gserviceaccount.com"
}

resource "google_pubsub_topic" "this" {
  #checkov:skip=CKV_GCP_83:Google-managed encryption is enough here; own keys add cost and key management
  name   = var.name
  labels = var.labels
}

resource "google_pubsub_topic" "dead_letter" {
  #checkov:skip=CKV_GCP_83:Google-managed encryption is enough here; own keys add cost and key management
  name   = "${var.name}-dead-letter"
  labels = var.labels
}

resource "google_pubsub_subscription" "worker" {
  name                 = "${var.name}-worker"
  topic                = google_pubsub_topic.this.id
  ack_deadline_seconds = 30
  labels               = var.labels

  retry_policy {
    minimum_backoff = "10s"
    maximum_backoff = "600s"
  }
  dead_letter_policy {
    dead_letter_topic     = google_pubsub_topic.dead_letter.id
    max_delivery_attempts = 5
  }
  expiration_policy {
    ttl = "" # never delete it for being idle
  }
}

# Without a subscription, the dead-letter topic would throw the messages away.
resource "google_pubsub_subscription" "dead_letter" {
  name                       = "${var.name}-dead-letter"
  topic                      = google_pubsub_topic.dead_letter.id
  message_retention_duration = "604800s" # 7 days to look into them
  labels                     = var.labels

  expiration_policy {
    ttl = ""
  }
}

resource "google_pubsub_topic_iam_member" "worker" {
  topic  = google_pubsub_topic.this.id
  role   = "roles/pubsub.publisher"
  member = var.worker_member
}

resource "google_pubsub_subscription_iam_member" "worker" {
  subscription = google_pubsub_subscription.worker.id
  role         = "roles/pubsub.subscriber"
  member       = var.worker_member
}

resource "google_pubsub_topic_iam_member" "dead_letter_agent" {
  topic  = google_pubsub_topic.dead_letter.id
  role   = "roles/pubsub.publisher"
  member = local.pubsub_agent
}

resource "google_pubsub_subscription_iam_member" "dead_letter_agent" {
  subscription = google_pubsub_subscription.worker.id
  role         = "roles/pubsub.subscriber"
  member       = local.pubsub_agent
}
