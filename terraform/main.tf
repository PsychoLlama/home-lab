terraform {
  required_providers {
    tailscale = {
      source  = "tailscale/tailscale"
      version = "~> 0.24"
    }
  }
}

provider "tailscale" {
  api_key = var.tailscale_api_key
}

variable "tailscale_api_key" {
  type      = string
  sensitive = true
}
