variable "config_repo_dir" {
  description = "Absolute path of the bare config repo that Argo CD reads"
  type        = string
}

variable "host_uid" {
  description = "Owner of config_repo_dir; git refuses to serve a repo owned by someone else"
  type        = string
  default     = "1000"
}
