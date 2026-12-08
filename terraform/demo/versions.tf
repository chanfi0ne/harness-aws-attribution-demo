terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Demo only: Harness persists local state by provisionerIdentifier.
  # Requires delegate 812xx+ with Skip state storage disabled.
  # Use a remote backend for production.
}
