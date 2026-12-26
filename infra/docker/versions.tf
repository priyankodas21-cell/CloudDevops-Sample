# A small stack to learn Terraform on: network, Postgres and the API as plain Docker containers.
# Its state is separate from infra/local, so `terraform destroy` here can't touch the kind platform.
terraform {
  required_version = ">= 1.10"
  required_providers {
    docker = { source = "kreuzwerker/docker", version = "~> 4.7" }
    random = { source = "hashicorp/random", version = "~> 3.9" }
  }
  # State stays on this laptop. It contains the database password, so it is gitignored.
}

provider "docker" {}
