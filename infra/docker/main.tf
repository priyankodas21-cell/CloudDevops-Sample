resource "docker_network" "this" {
  name = "quickorder-tf"
}

module "postgres" {
  source       = "./modules/postgres"
  name         = "quickorder-tf-db"
  network_name = docker_network.this.name
}

resource "docker_image" "app" {
  name         = var.app_image
  keep_locally = true
}

resource "docker_container" "app" {
  name    = "quickorder-tf-app"
  image   = docker_image.app.image_id
  restart = "unless-stopped"
  env     = ["DATABASE_URL=${module.postgres.database_url}"]

  ports {
    internal = 3000
    external = var.app_port
    ip       = "127.0.0.1"
  }
  networks_advanced {
    name = docker_network.this.name
  }

  # The image has no shell or curl, so node makes the request. `wait` makes apply finish only
  # once the API can reach the database.
  healthcheck {
    test     = ["CMD", "/nodejs/bin/node", "-e", "fetch('http://127.0.0.1:3000/readyz').then(r => process.exit(r.ok ? 0 : 1), () => process.exit(1))"]
    interval = "2s"
    timeout  = "3s"
    retries  = 15
  }
  wait         = true
  wait_timeout = 60
}
