terraform {
  required_version = ">= 1.11.0"
  required_providers {
    # Versión fijada (rango menor). `make tf-init` genera .terraform.lock.hcl: versiónalo en Git.
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.20"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
  }
}
