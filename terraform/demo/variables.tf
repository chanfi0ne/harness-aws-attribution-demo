variable "region" {
  type    = string
  default = "us-east-1"
}

variable "demo_role_arn" {
  description = "ARN of the role created by terraform/bootstrap."
  type        = string
}

variable "demo_tag_value" {
  description = "Must match demo_tag_value in terraform/bootstrap."
  type        = string
  default     = "attribution-demo"
}

# --- The attribution inputs -------------------------------------------------
# Defaults reproduce today's behavior, so a pipeline that passes nothing shows
# up in CloudTrail as "harness-session" with no source identity.

variable "harness_user" {
  description = "Who ran the pipeline. Becomes the AWS role session name."
  type        = string
  default     = "harness-session"
  nullable    = false

  validation {
    condition     = can(regex("^[\\w+=,.@-]{2,64}$", var.harness_user))
    error_message = "harness_user must be 2-64 characters from letters, digits and _+=,.@-. Run manually with a valid Harness email; empty, unresolved, or longer identities cannot be used as STS session names."
  }
}

variable "set_source_identity" {
  description = "Also set the STS source identity to harness_user. Requires sts:SetSourceIdentity in the role's trust policy."
  type        = bool
  default     = false
  nullable    = false
}

variable "harness_execution_id" {
  description = "Harness pipeline execution ID, recorded on the key for cross-reference."
  type        = string
  default     = "unknown"
}
