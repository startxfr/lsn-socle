# Offline test root of the role tofu: no provider, no cloud. The role writes its backend (local here).
# The test refuses any provider or non-local backend under tests/tofu.
terraform {
  required_version = ">= 1.10"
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
