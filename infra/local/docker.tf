# Local stand-ins for GitHub: a registry (GHCR) and a read-only Git server (github.com).
# Both join the "kind" network, which `kind create cluster` makes.

resource "docker_image" "registry" {
  name         = "registry:3@sha256:b16f50434f3fc0f545c4b340b166b0d80f229c027859729bff1407396d006586"
  keep_locally = true
}

resource "docker_volume" "registry" {
  name = "quickorder-registry"
}

resource "docker_container" "registry" {
  name    = "quickorder-registry"
  image   = docker_image.registry.image_id
  restart = "unless-stopped"
  ports {
    internal = 5000
    external = 5001
    ip       = "127.0.0.1"
  }
  volumes {
    volume_name    = docker_volume.registry.name
    container_path = "/var/lib/registry"
  }
  networks_advanced {
    name = "kind"
  }
}

resource "docker_image" "git" {
  name = "quickorder-git:local"
  build {
    context = "${path.module}/git-server"
  }
  triggers = {
    dockerfile = filesha256("${path.module}/git-server/Dockerfile")
  }
}

resource "docker_container" "git" {
  name    = "quickorder-git"
  image   = docker_image.git.image_id
  restart = "unless-stopped"
  user    = var.host_uid
  volumes {
    host_path      = var.config_repo_dir
    container_path = "/repos/quickorder-config.git"
    read_only      = true
  }
  networks_advanced {
    name = "kind"
  }
}
