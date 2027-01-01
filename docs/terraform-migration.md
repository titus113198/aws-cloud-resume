# Bringing a running AWS site under Terraform management

[Project overview](../README.md) · [AWS architecture and resource inventory](architecture.md#what-terraform-owns)

The résumé was already serving traffic when I started the migration. My acceptance test was straightforward. Terraform had to recognize the existing resources and propose **zero changes** after refreshing their configuration from AWS.

| Checkpoint | Add | Change | Destroy |
| --- | ---: | ---: | ---: |
| All nine resources imported, Lambda package difference unresolved | 0 | 1 | 0 |
| Final refreshed plan | 0 | 0 | 0 |

These are the recorded migration results. They describe the environment at the time of import. No `terraform apply` or Lambda redeployment was needed.

## Importing the existing resources

I used the existing local backend in `infra/` and the `default` workspace. Before each group of imports I checked the AWS identity and state inventory, inspected the deployed settings and matched the Terraform configuration to them. I kept state backups outside version control and used targeted plans to isolate differences.

| Group | Imported | Decision |
| --- | --- | --- |
| Runtime | IAM execution role, custom policy, role-policy attachment, Lambda function and function URL | Preserve the runtime and endpoint. Leave the additional managed policy attachment untouched |
| Counter | DynamoDB table | Match the string partition key, provisioned capacity and tags. Keep the live view count in the table |
| Delivery | S3 bucket and CloudFront distribution | Preserve the existing bucket tag, regional origin, access control, cache policy and certificate reference |
| DNS | Route 53 A alias for `resume.greeneteck.com` | Limit ownership to the one record pointing at CloudFront |

Knowing the public hosted zone ID let me avoid listing every hosted zone in the account. I used two read permissions scoped to that zone, `route53:GetHostedZone` and `route53:ListResourceRecordSets`. The record stayed pointed at the same distribution throughout the import.

## Why Lambda still showed a change

The first full plan proposed updating the function. I compared the ZIP from the original release with Lambda’s `CodeSha256`. They matched. The locally rebuilt archive differed even though the handler logic was unchanged.

Two details explained the difference between the original Windows package and the macOS rebuild.

| ZIP detail | Original | Local rebuild | Fix |
| --- | --- | --- | --- |
| Line endings in `func.py` | CRLF | LF | [Git attributes](../.gitattributes) enforce CRLF for this file only |
| File mode stored in the archive | `0666` | `0644` | The [archive data source](../infra/main.tf) sets `output_file_mode = "0666"` |

The mode applies to the file entry inside the ZIP. The original archive data source read the source file directly and supplied its Base64 SHA-256 digest to `source_code_hash`. This reproduced the deployed package byte for byte and kept future code changes detectable.

## Resolving the last difference

Matching the ZIP hash removed the packaging discrepancy, but the plan still showed a function update. The imported state lacked two local deployment values. Terraform expected `filename` to be `./lambda/func.zip` and `publish` to be `false`. Both were null in state.

I backed up the state, reconciled those two values in an isolated copy and tested the plan against that copy. After confirming the only other difference was the state serial, I used `terraform state push` to write the verified copy back to the local backend without forcing it. This was a one-time recovery for this import. It did not upload code to Lambda.

## Verification and limits

I ran `terraform validate` and a full, refreshed `terraform plan -detailed-exitcode` with no resource targets. The plan returned **exit code 0**. The final check covered all nine [managed resources](architecture.md#what-terraform-owns), including the dependencies between the S3 origin, distribution and DNS alias.

The migration used Terraform 1.17.3 with the [locked providers](../infra/.terraform.lock.hcl) for AWS 5.48.0 and Archive 2.4.2. The archive data source generates a local file and is separate from the nine AWS resources.

**State handling** — The original imports used local state. [Phase 6.1](remote-state.md) moved the portfolio and account security states to separate S3 keys. Only the bucket bootstrap retains authoritative local state. Keep state, backups, saved plans, local overrides and credentials private. Before any future infrastructure change, verify the backend, workspace, AWS identity and resource inventory. An unexpectedly empty state is a reason to stop and locate the existing state.

## Later counter release

The clean import established a baseline. The later security release intentionally changed the handler and package hash. AWS rejected an environment update with a KMS key error. The [archive configuration](../infra/main.tf) instead includes a small `counter.json` file alongside `func.py`. It holds the public origin and DynamoDB table name only. The existing Lambda environment was preserved and the deployed code digest matched the tested ZIP.
