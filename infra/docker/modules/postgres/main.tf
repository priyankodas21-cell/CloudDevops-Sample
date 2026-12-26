# Postgres with a generated password and a named volume.
terraform {
  required_version = ">= 1.10"
  required_providers {
    docker = { source = "kreuzwerker/docker", version = "~> 4.7" }
    random = { source = "hashicorp/random", version = "~> 3.9" }
  }
}

variable "name" {
  description = "Container name, which is also its hostname on the network"
  type        = string
}

variable "network_name" {
  description = "Docker network to join"
  type        = string
}

resource "random_password" "this" {
  length  = 32
  special = false # it goes into a URL
}

resource "docker_image" "this" {
  name         = "postgres:17@sha256:00bac32e99d4924150fa2a55aa5ae7ef0cea493b04f9484af55219ca20152a57"
  keep_locally = true # Compose uses it too
}

resource "docker_volume" "data" {
  name = "${var.name}-data"
}

resource "docker_container" "this" {
  name    = var.name
  image   = docker_image.this.image_id
  restart = "unless-stopped"
  env = [
    "POSTGRES_USER=quickorder",
    "POSTGRES_PASSWORD=${random_password.this.result}",
    "POSTGRES_DB=quickorder",
  ]

  volumes {
    volume_name    = docker_volume.data.name
    container_path = "/var/lib/postgresql/data"
  }
  networks_advanced {
    name = var.network_name
  }

  # Over TCP: during first-time init Postgres only listens on its Unix socket.
  healthcheck {
    test     = ["CMD", "pg_isready", "-h", "127.0.0.1", "-U", "quickorder"]
    interval = "2s"
    timeout  = "3s"
    retries  = 30
  }
  wait         = true
  wait_timeout = 90
}

output "database_url" {
  description = "Connection string, usable from containers on the same network"
  value       = "postgres://quickorder:${random_password.this.result}@${docker_container.this.name}:5432/quickorder"
  sensitive   = true
}
