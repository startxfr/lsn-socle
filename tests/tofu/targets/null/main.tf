# Offline test root of the role tofu: no provider, no cloud, local backend.
terraform {
  required_version = ">= 1.10"
  backend "local" {}
}

variable "cluster_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "tags" {
  type = map(string)
}

resource "terraform_data" "run" {
  input = {
    cluster     = var.cluster_name
    environment = var.environment
    tags        = var.tags
  }
}

output "cluster" {
  value = var.cluster_name
}

output "token" {
  value     = "not-a-secret-test-value"
  sensitive = true
}
