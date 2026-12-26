output "app_url" {
  description = "Where the API answers"
  value       = "http://localhost:${var.app_port}"
}

output "database_url" {
  description = "Connection string, usable from containers on the same network"
  value       = module.postgres.database_url
  sensitive   = true
}
