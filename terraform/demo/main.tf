provider "aws" {
  region = var.region

  # The AWS provider, not the backend or Git connector, assumes the demo role.
  assume_role {
    role_arn        = var.demo_role_arn
    session_name    = var.harness_user
    source_identity = var.set_source_identity ? var.harness_user : null
  }
}

# The sample key. The Purpose tag is what the demo role's policy keys on, and
# 30 days mirrors the production floor on the deletion waiting period.
resource "aws_kms_key" "sample" {
  description             = "Attribution demo sample key (safe to delete)"
  deletion_window_in_days = 30

  tags = {
    Purpose            = var.demo_tag_value
    HarnessExecutionId = var.harness_execution_id
  }
}

output "key_id" {
  value = aws_kms_key.sample.key_id
}

output "ran_as" {
  value = var.harness_user
}
