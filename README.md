# Harness → Terraform → AWS attribution demo

Two Harness pipelines create the same tagged KMS key, then schedule its deletion
with a 30-day waiting period. Both use the same Terraform and IAM role.

| Pipeline | STS session name | STS source identity |
|---|---|---|
| `harness/pipelines/01-before.yaml` | `harness-session` | not supplied |
| `harness/pipelines/02-after.yaml` | triggering Harness user's email | triggering Harness user's email |

CloudTrail still records an **assumed IAM role**, not a human IAM principal.
The attributed run adds the Harness principal to the assumed-role ARN's session
name and `userIdentity.sessionContext.sourceIdentity`. AWS permissions do not
change between runs.

## 1. Bootstrap the demo role

Use an isolated demo account and an administrative identity to create the role:

```bash
cd terraform/bootstrap
terraform init
terraform apply \
  -var 'trusted_principal_arn=arn:aws:iam::111122223333:role/your-harness-delegate-role'
```

Save the `demo_role_arn` output. `trusted_principal_arn` must be the IAM role that
the selected Harness delegate uses as its **base AWS credentials**. This demo
uses the AWS SDK credential chain on the delegate; the Git connector does not
supply AWS credentials.

The base role also needs permission to assume the demo role:

```json
{
  "Effect": "Allow",
  "Action": ["sts:AssumeRole", "sts:SetSourceIdentity"],
  "Resource": "<demo_role_arn output>"
}
```

The demo role permits tagged key creation, Terraform's metadata reads,
`kms:PutKeyPolicy` (needed for KMS's key-policy lockout safety check), and
deletion scheduling with a 30-day floor. Keep the safety check enabled.

This is a demo policy, not a production security boundary: `kms:TagResource`
can label existing keys where their key policy permits it, and `kms:PutKeyPolicy`
can change permissions on tagged keys. Do not run it against production keys.
The pipelines use the default `Purpose=attribution-demo`; if you customize the
bootstrap's `demo_tag_value`, also pass the matching `TF_VAR_demo_tag_value`
to both steps of both pipelines.

## 2. Import both pipelines

Replace these placeholders in `harness/pipelines/*.yaml`:

- `<ORG_ID>` and `<PROJECT_ID>`: target Harness project.
- `<GIT_CONNECTOR>` and `<REPO_NAME>`: repository containing this configuration.
- `<DELEGATE_SELECTOR>`: delegate with Terraform installed and the base AWS role.

Import each file into Harness. Both use `main`; publish the configuration to
that branch before executing them. Supply `demo_role_arn` at runtime. Both
default to `us-east-1`; set the same `region` for both runs.

Both Apply and Destroy explicitly receive the role, region, principal, source
identity toggle, and execution ID. Destroy uses Inline configuration with the
same provisioner identifier, rather than relying on environment-variable
inheritance. The only functional attribution differences are:

```yaml
# Before, on both steps:
- name: TF_VAR_harness_user
  value: harness-session
  type: String
- name: TF_VAR_set_source_identity
  value: "false"
  type: String

# After, on both steps:
- name: TF_VAR_harness_user
  value: <+pipeline.triggeredBy.email>
  type: String
- name: TF_VAR_set_source_identity
  value: "true"
  type: String
```

### State and credentials prerequisites

- Use Harness delegate **812xx or later**, with **Skip state storage disabled**.
  Harness uploads local Terraform state and restores it using the project-wide
  provisioner identifier. No remote backend is required for this demo.
- Before and After have different state identifiers. Do not run overlapping
  executions of the **same** pipeline or change its identifier during recovery.
  If a run fails after creating a key, preserve its state and rerun that pipeline
  with the same role and region to complete cleanup.
- Both steps must have access to the same base AWS identity. A selector may
  match multiple delegates, so configure their credentials consistently.
- Use base credentials **without an existing source identity**. STS propagates
  source identity through role chaining and does not let a later session replace
  or clear it. `source_identity = null` means “do not supply it”, not “erase it”.

For production, use a remote backend with locking. Backend authentication is
separate from the AWS provider's `assume_role` configuration.

## 3. Run and compare

1. Manually run **Attribution Demo - Before**.
2. Manually run **Attribution Demo - After**.
3. Wait approximately 5–15 minutes for CloudTrail Event history, then:

```bash
./scripts/cloudtrail-before-after.sh attribution-demo us-east-1
```

The reader needs AWS CLI v2, `jq`, `column`, and `cloudtrail:LookupEvents`.
Use the configured role name and region if you changed them. Verify **both**
`CreateKey` and `ScheduleKeyDeletion` events:

```text
EVENT                SESSION_NAME           SOURCE_IDENTITY
CreateKey            harness-session        -
ScheduleKeyDeletion  harness-session        -
CreateKey            demo.user@example.com  demo.user@example.com
ScheduleKeyDeletion  demo.user@example.com  demo.user@example.com
```

The script queries the last 24 hours by default, so it may include earlier runs.
Check the event times and key's `HarnessExecutionId` tag to correlate executions.
If an event has `errorCode`/`errorMessage`, it records an attempted operation,
not successful creation or cleanup.

The attributed pipeline intentionally requires a manual user with an STS-valid
email: 2–64 characters using letters, digits, or `_+=,.@-`. Invalid, empty,
overlong, or unresolved identities fail validation rather than silently reverting
to `harness-session`. Webhook/scheduled triggers need a separately designed
service identity. This demo preserves the email exactly, without truncation.

## How Terraform passes the identity

```hcl
assume_role {
  role_arn        = var.demo_role_arn
  session_name    = var.harness_user
  source_identity = var.set_source_identity ? var.harness_user : null
}
```

The default inputs reproduce `harness-session` without supplying source identity.
`TF_VAR_*` values override those defaults in each pipeline. Session names and
source identity are caller-supplied attribution, not proof of human identity:
restrict who can edit/run these pipelines and who can assume the role.

## Local validation

Terraform configuration requires 1.5+; the mock-provider tests require **1.7+**.
The AWS provider is constrained to 5.x with committed dependency lock files.
No AWS credentials or cloud writes are needed for these checks:

```bash
terraform fmt -recursive -check
terraform -chdir=terraform/bootstrap init -backend=false
terraform -chdir=terraform/bootstrap validate
terraform -chdir=terraform/bootstrap test
terraform -chdir=terraform/demo init -backend=false
terraform -chdir=terraform/demo validate
terraform -chdir=terraform/demo test
ruby scripts/test-pipelines.rb
bash -n scripts/cloudtrail-before-after.sh
```

Tests check generated IAM permissions, baseline/attributed inputs, STS identity
boundaries, KMS tags/deletion window, explicit Apply/Destroy parity, and separate
pipeline state identifiers. They do **not** execute STS or KMS, validate a live
Harness import, or prove CloudTrail delivery. Run both pipelines in your account
and inspect all four events before presenting the demo.

References:
[Harness Terraform state storage](https://developer.harness.io/docs/continuous-delivery/cd-infrastructure/terraform-infra/run-a-terraform-plan-with-the-terraform-plan-step/),
[Harness step schema](https://github.com/harness/harness-schema/blob/main/v0/pipeline/steps/cd/terraform-execution-data.yaml),
[KMS CreateKey safety check](https://docs.aws.amazon.com/kms/latest/APIReference/API_CreateKey.html).

## Cost and cleanup

Each successful run leaves one key in `PendingDeletion` for 30 days. Such keys
are not billed and are deleted automatically. A failed cleanup can leave an
active, billable key, so confirm `PendingDeletion` before removing the demo role.
Then run `terraform destroy` in `terraform/bootstrap` using the bootstrap
administrator and the same original input values.
