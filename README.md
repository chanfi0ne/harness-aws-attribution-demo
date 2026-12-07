# Harness → AWS attribution demo

Shows how to get the Harness user who ran a pipeline into AWS CloudTrail, using a
sample KMS key as the thing being created and deleted.

Two pipelines run the same Terraform against the same IAM role:

| Pipeline | Session name in CloudTrail | Source identity |
|---|---|---|
| `01-before.yaml` | `harness-session` | (none) |
| `02-after.yaml` | the Harness user's email | the Harness user's email |

Each pipeline creates a tagged KMS key and then schedules it for deletion with a
30-day waiting period. `scripts/cloudtrail-before-after.sh` prints the resulting
`CreateKey` and `ScheduleKeyDeletion` events side by side.

## Layout

```
terraform/bootstrap/   One-time: the demo role the pipelines assume
terraform/demo/        What the pipelines run: provider + one sample KMS key
harness/pipelines/     01-before.yaml and 02-after.yaml
scripts/               CloudTrail before/after query
```

## 1. Create the demo role (once)

The role can only create KMS keys tagged `Purpose=attribution-demo`, and can only
read or schedule deletion of keys carrying that tag, with a waiting period of at
least 30 days. It cannot touch any other key.

```bash
cd terraform/bootstrap
terraform init
terraform apply \
  -var 'trusted_principal_arn=arn:aws:iam::111122223333:role/your-harness-delegate-role'
```

`trusted_principal_arn` is whatever identity Terraform runs as inside Harness
before it assumes a role (the delegate's role, or the role behind the AWS
connector). That identity also needs this in its own permission policy:

```json
{
  "Effect": "Allow",
  "Action": ["sts:AssumeRole", "sts:SetSourceIdentity", "sts:TagSession"],
  "Resource": "<demo_role_arn output>"
}
```

Note the `demo_role_arn` output; both pipelines take it as a variable.

## 2. Import the pipelines

In `harness/pipelines/*.yaml`, replace the `<ORG_ID>`, `<PROJECT_ID>`,
`<GIT_CONNECTOR>` and `<REPO_NAME>` placeholders, then import both files into a
Harness project. Each has one runtime input, `demo_role_arn`.

The only difference between the two files is the `environmentVariables` block on
the Terraform Apply step. That diff is the whole change.

## 3. Run and compare

1. Run **Attribution Demo – Before**.
2. Run **Attribution Demo – After**.
3. Wait about 5–15 minutes for CloudTrail to deliver the events, then:

```bash
./scripts/cloudtrail-before-after.sh attribution-demo us-east-1
```

Expected shape of the output:

```
TIME                  EVENT                SESSION_NAME            SOURCE_IDENTITY         USER_AGENT
2026-12-03T15:02:11Z  CreateKey            harness-session         -                       ...terraform-provider-aws...
2026-12-03T15:02:40Z  ScheduleKeyDeletion  harness-session         -                       ...terraform-provider-aws...
2026-12-03T15:09:03Z  CreateKey            first.last@agency.gov   first.last@agency.gov   ...terraform-provider-aws...
2026-12-03T15:09:31Z  ScheduleKeyDeletion  first.last@agency.gov   first.last@agency.gov   ...terraform-provider-aws...
```

## How it works

`terraform/demo/main.tf` has the only code that matters:

```hcl
assume_role {
  role_arn        = var.demo_role_arn
  session_name    = var.harness_user
  source_identity = var.set_source_identity ? var.harness_user : null
}
```

`harness_user` defaults to `harness-session` and `set_source_identity` defaults
to `false`, so a pipeline that passes nothing behaves exactly as pipelines do
today. The "after" pipeline passes:

```yaml
- name: TF_VAR_harness_user
  value: <+pipeline.triggeredBy.email>
- name: TF_VAR_set_source_identity
  value: "true"
```

## Things to check on first run

This repo was written from documentation and has not been run against a live
Harness account or AWS account. Verify these before demoing:

- **Step YAML schema.** Field names in the Terraform Apply/Destroy steps can
  differ between Harness versions. If import fails, build one step in the UI and
  compare its YAML.
- **State between Apply and Destroy.** The demo has no remote backend and relies
  on Harness keeping state for the `provisionerIdentifier`. If Destroy finds
  nothing to delete, add an S3 backend to `terraform/demo/versions.tf`.
- **Environment variables on Destroy.** Destroy uses `InheritFromApply`. Confirm
  the `ScheduleKeyDeletion` event carries the same session name as `CreateKey`.
  If it shows `harness-session`, switch Destroy to an inline configuration with
  the same `environmentVariables` block.
- **AWS credentials.** The steps use whatever credentials the delegate has. If
  you authenticate through an AWS connector, set it on each Terraform step.
- **Triggered runs.** `<+pipeline.triggeredBy.email>` may be empty for webhook
  or scheduled executions. Run the demo manually.

## Cost and cleanup

Each run leaves one KMS key in `PendingDeletion` for 30 days. Keys pending
deletion are not billed, and they are removed automatically when the window
ends. To remove the role: `terraform destroy` in `terraform/bootstrap`.
