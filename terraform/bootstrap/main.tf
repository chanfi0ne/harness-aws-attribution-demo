terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "role_name" {
  type    = string
  default = "attribution-demo"
}

variable "trusted_principal_arn" {
  description = "The identity Terraform runs as inside Harness before it assumes this role (delegate role or connector role)."
  type        = string
}

variable "demo_tag_value" {
  description = "Keys must carry Purpose=<this value> for the role to create, read or delete them."
  type        = string
  default     = "attribution-demo"

}

# Source identity is optional so the same role supports both pipelines.
data "aws_iam_policy_document" "trust" {
  statement {
    effect = "Allow"
    principals {
      type        = "AWS"
      identifiers = [var.trusted_principal_arn]
    }
    actions = [
      "sts:AssumeRole",
      "sts:SetSourceIdentity",
    ]
  }
}

data "aws_iam_policy_document" "kms_demo" {
  # Create a key only if it is tagged as a demo key.
  statement {
    sid       = "CreateTaggedDemoKey"
    effect    = "Allow"
    actions   = ["kms:CreateKey", "kms:TagResource"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Purpose"
      values   = [var.demo_tag_value]
    }
  }

  # Read/manage the policy as required by Terraform and KMS's safety check.
  statement {
    sid    = "ManageDemoKeyMetadata"
    effect = "Allow"
    actions = [
      "kms:DescribeKey",
      "kms:GetKeyPolicy",
      # Required by KMS's policy lockout safety check when creating a key.
      "kms:PutKeyPolicy",
      "kms:GetKeyRotationStatus",
      "kms:ListResourceTags",
    ]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Purpose"
      values   = [var.demo_tag_value]
    }
  }

  # Schedule deletion of demo keys only, and never with less than 30 days.
  statement {
    sid       = "DeleteDemoKeysWith30DayFloor"
    effect    = "Allow"
    actions   = ["kms:ScheduleKeyDeletion"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Purpose"
      values   = [var.demo_tag_value]
    }
    condition {
      test     = "NumericGreaterThanEquals"
      variable = "kms:ScheduleKeyDeletionPendingWindowInDays"
      values   = ["30"]
    }
  }
}

resource "aws_iam_role" "demo" {
  name               = var.role_name
  description        = "Harness attribution demo: create and delete one tagged sample KMS key"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

resource "aws_iam_role_policy" "kms_demo" {
  name   = "kms-demo-keys-only"
  role   = aws_iam_role.demo.id
  policy = data.aws_iam_policy_document.kms_demo.json
}

output "demo_role_arn" {
  value = aws_iam_role.demo.arn
}
