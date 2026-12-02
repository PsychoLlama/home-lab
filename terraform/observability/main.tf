terraform {
  required_providers {
    grafana = {
      source  = "grafana/grafana"
      version = "~> 4.0"
    }
  }
}

provider "grafana" {
  url  = local.config.dashboards.server.url
  auth = var.grafana_token
}

# A service account token that may write dashboards and folders.
variable "grafana_token" {
  type      = string
  sensitive = true
}

locals {
  config = jsondecode(file("${path.module}/../config.json"))
}
