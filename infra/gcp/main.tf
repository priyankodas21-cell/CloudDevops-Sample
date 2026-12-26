resource "google_project_service" "this" {
  for_each = toset([
    "artifactregistry.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "pubsub.googleapis.com",
    "run.googleapis.com",
    "secretmanager.googleapis.com",
    "sts.googleapis.com",
  ])
  service            = each.key
  disable_on_destroy = false
}

# One identity per job, each with only the access it needs.
resource "google_service_account" "api" {
  account_id   = "quickorder-api"
  display_name = "QuickOrder API"
}

resource "google_service_account" "worker" {
  account_id   = "quickorder-worker"
  display_name = "QuickOrder worker"
}

resource "google_service_account" "deployer" {
  account_id   = "quickorder-deployer"
  display_name = "GitHub Actions, main branch"
}

module "registry" {
  source  = "./modules/artifact_registry"
  region  = var.region
  labels  = var.labels
  writers = { deployer = google_service_account.deployer.member }

  depends_on = [google_project_service.this]
}

module "database_url" {
  source = "./modules/secret"
  name   = "quickorder-database-url"
  labels = var.labels
  readers = {
    api    = google_service_account.api.member
    worker = google_service_account.worker.member
  }

  depends_on = [google_project_service.this]
}

module "orders_events" {
  source        = "./modules/pubsub"
  name          = "orders"
  worker_member = google_service_account.worker.member
  labels        = var.labels

  depends_on = [google_project_service.this]
}

module "api" {
  source                 = "./modules/cloud_run"
  name                   = "quickorder-api"
  region                 = var.region
  image                  = var.app_image
  service_account_id     = google_service_account.api.name
  service_account_email  = google_service_account.api.email
  database_url_secret_id = module.database_url.secret_id
  deployer_member        = google_service_account.deployer.member
  labels                 = var.labels

  # Cloud Run checks at deploy time that it can read the secret.
  depends_on = [google_project_service.this, module.database_url]
}

module "github" {
  source             = "./modules/github_oidc"
  repository         = var.github_repository
  service_account_id = google_service_account.deployer.name

  depends_on = [google_project_service.this]
}
