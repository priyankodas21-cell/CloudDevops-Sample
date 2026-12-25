terraform {
  required_version = ">= 1.10"
  required_providers {
    docker     = { source = "kreuzwerker/docker", version = "~> 4.7" }
    helm       = { source = "hashicorp/helm", version = "~> 3.3" }
    kubernetes = { source = "hashicorp/kubernetes", version = "~> 3.6" }
    random     = { source = "hashicorp/random", version = "~> 3.9" }
  }
  # State stays on this laptop. It contains the generated passwords, so it is gitignored.
}

provider "docker" {}

# Pinned to the kind context, so this can never apply to another cluster.
provider "kubernetes" {
  config_path    = "~/.kube/config"
  config_context = "kind-quickorder"
}

provider "helm" {
  kubernetes = {
    config_path    = "~/.kube/config"
    config_context = "kind-quickorder"
  }
}
