# aws_iam_policy_document is evaluated locally; these credentials are never sent.
provider "aws" {
  region                      = "us-east-1"
  access_key                  = "testing"
  secret_key                  = "testing"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

variables {
  trusted_principal_arn = "arn:aws:iam::111122223333:role/harness-delegate"
}

run "demo_permissions" {
  command = plan

  assert {
    condition     = toset(jsondecode(data.aws_iam_policy_document.trust.json).Statement[0].Action) == toset(["sts:AssumeRole", "sts:SetSourceIdentity"])
    error_message = "Allow optional source identity without unused session-tag permissions."
  }
  assert {
    condition = anytrue([
      for statement in jsondecode(data.aws_iam_policy_document.kms_demo.json).Statement :
      try(contains(statement.Action, "kms:PutKeyPolicy") && statement.Condition.StringEquals["aws:ResourceTag/Purpose"] == "attribution-demo", false)
    ])
    error_message = "KMS policy safety checks need PutKeyPolicy on tagged demo keys."
  }
  assert {
    condition = anytrue([
      for statement in jsondecode(data.aws_iam_policy_document.kms_demo.json).Statement :
      try(statement.Action == "kms:ScheduleKeyDeletion" && statement.Condition.NumericGreaterThanEquals["kms:ScheduleKeyDeletionPendingWindowInDays"] == "30", false)
    ])
    error_message = "Keep the 30-day deletion floor."
  }
}
