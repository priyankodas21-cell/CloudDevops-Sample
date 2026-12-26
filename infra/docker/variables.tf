variable "app_image" {
  description = "The API image from GHCR, by digest. Take it from the latest GitHub Release."
  type        = string
  default     = "ghcr.io/priyankodas21-cell/clouddevops-sample@sha256:0abfc8817e68a15c911445989fe87eecf43dd00d69c29895032cdb87e103aad2"

  validation {
    condition     = can(regex("@sha256:[0-9a-f]{64}$", var.app_image))
    error_message = "Use a digest (name@sha256:...), not a tag, so the image can't change."
  }
}

variable "app_port" {
  description = "Port on this laptop for the API. Not 3000, which Docker Compose uses."
  type        = number
  default     = 3100
}
