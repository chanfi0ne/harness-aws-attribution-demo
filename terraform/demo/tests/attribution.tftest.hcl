mock_provider "aws" {}

variables {
  demo_role_arn = "arn:aws:iam::111122223333:role/attribution-demo"
}

run "baseline" {
  command = plan

  assert {
    condition     = output.ran_as == "harness-session" && !var.set_source_identity
    error_message = "The baseline must not enable source identity."
  }
  assert {
    condition     = aws_kms_key.sample.deletion_window_in_days == 30 && aws_kms_key.sample.tags.Purpose == "attribution-demo"
    error_message = "The sample must match the bootstrap policy."
  }
}

run "attributed" {
  command = plan
  variables {
    harness_user         = "demo.user@example.com"
    set_source_identity  = true
    harness_execution_id = "demo-execution"
  }
  assert {
    condition     = output.ran_as == "demo.user@example.com" && var.set_source_identity
    error_message = "The Harness principal must be preserved."
  }
  assert {
    condition     = aws_kms_key.sample.tags.HarnessExecutionId == "demo-execution"
    error_message = "Record the execution for correlation."
  }
}

run "longest_identity" {
  command = plan
  variables {
    harness_user        = "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz@example.com"
    set_source_identity = true
  }
}

run "empty_identity" {
  command = plan
  variables {
    harness_user = ""
  }
  expect_failures = [var.harness_user]
}

run "unresolved_identity" {
  command = plan
  variables {
    harness_user = "<+pipeline.triggeredBy.email>"
  }
  expect_failures = [var.harness_user]
}

run "oversized_identity" {
  command = plan
  variables {
    harness_user = "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz1@example.com"
  }
  expect_failures = [var.harness_user]
}
