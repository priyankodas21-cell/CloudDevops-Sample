output "api_url" {
  description = "Cloud Run URL of the API"
  value       = module.api.url
}

output "registry_url" {
  description = "Where CI pushes images"
  value       = module.registry.url
}

output "github_provider" {
  description = "workload_identity_provider input for google-github-actions/auth"
  value       = module.github.provider_name
}

output "deployer_email" {
  description = "service_account input for google-github-actions/auth"
  value       = google_service_account.deployer.email
}
