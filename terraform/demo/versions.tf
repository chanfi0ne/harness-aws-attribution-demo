terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }

  # No backend on purpose: the demo relies on Harness keeping state for the
  # step's provisionerIdentifier. If Destroy cannot find the key, add an S3
  # backend here.
}
