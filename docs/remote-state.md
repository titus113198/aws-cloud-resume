# Phase 6.1 · Private Terraform state and locking

**Deployed January 1, 2027 UTC.** S3 is authoritative for the portfolio and account security roots. Only the separate bucket bootstrap still uses local state. Do not reuse the local pre-migration snapshots or old plans for routine operations.

[Project](../README.md) · [Original imports](terraform-migration.md) · [Bucket configuration](../state-bootstrap/main.tf) · [Mock tests](../state-bootstrap/tests/bucket.tftest.hcl)

## Verified deployment

| Root | State location | Verified inventory |
| --- | --- | --- |
| [Portfolio](../infra/backend.tf) | `state/portfolio/terraform.tfstate` | 18 managed instances |
| [Account security](../account-security/backend.tf) | `state/account-security/terraform.tfstate` | 30 managed instances, including private contact data |
| [Bucket bootstrap](../state-bootstrap/) | Separate local state with a verified encrypted off-device backup | Seven S3 resources |

Both roots had clean plans before migration. Each S3 version was downloaded independently and compared with the original and final Terraform snapshots. Resource addresses, contents and outputs matched. Terraform assigned new lineage and serial values. The verifier sorts independent validation records because their order can change between state pulls.

For each key, an overlapping plan failed specifically on the active state lock. The first plan finished successfully and released the lock. A fresh plan acquired and released its own lock and reported no changes. The bootstrap plan was also clean. S3 showed two current encrypted state objects and no active locks. The 90-day lifecycle rule was verified by configuration. Actual expiration has not yet been observed.

## Routine access

Use the MFA-backed state administrator profile and the default workspace. On an already initialized workstation retain the backend cache. On a fresh checkout, first verify both active `backend.tf` files are present. Obtain the private `state.tfbackend` from the approved recovery kit. It contains the bucket name and allowed account ID. Supply the application inputs separately. Stop if state is empty or the expected inventory is missing.

```bash
set -euo pipefail
umask 077
: "${PRIVATE:?Set the absolute private recovery directory}"
: "${EXPECTED_ADMIN_ARN:?Set the independently verified administrator ARN}"
export AWS_PROFILE=greeneteck-terraform AWS_REGION=us-east-1 AWS_PAGER=""
test "$(aws sts get-caller-identity --query Arn --output text)" = "$EXPECTED_ADMIN_ARN"
for root in infra account-security; do
  test -s "$root/backend.tf"
  terraform -chdir="$root" init -input=false -lockfile=readonly -backend-config="$PRIVATE/state.tfbackend"
  test "$(terraform -chdir="$root" workspace show)" = default
  terraform -chdir="$root" state list > "$PRIVATE/$root.current.addresses"
  test -s "$PRIVATE/$root.current.addresses"
done
```

Do not initialize a new bootstrap over the existing bucket. For bootstrap work, recover the latest private local bootstrap state first and set `TF_VAR_administrator_arn` to the verified administrator ARN. After migration, I created an AES-256 encrypted backup of the bootstrap state, tested a local restore against the original byte for byte, and confirmed the encrypted file synced off-device. This is a one-time snapshot. Refresh it after any bootstrap change and keep the recovery key separate. Verify the latest inventory before restoring.

## Bucket controls

- Use one new private S3 Standard bucket in `us-east-1` with a generated name. Keep the site and CloudTrail buckets separate. Enable all four public access blocks, bucket-owner-enforced ownership, SSE-S3 encryption, TLS and versioning.
- Each [S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3) uses native locking on its own adjacent `.tflock` object. No DynamoDB lock table is needed. Locks serialize cooperating Terraform writers per key. Use only the `default` workspace.
- Keep the current state and active locks indefinitely. [S3 Lifecycle](https://docs.aws.amazon.com/AmazonS3/latest/userguide/lifecycle-expire-general-considerations.html) permanently removes noncurrent versions under `state/` after 90 days, including old lock versions. The timer starts when a version is superseded. This is not immutable storage.
- The bucket policy grants nothing. It denies access to principals other than the approved IAM user, including the GitHub publisher. That administrator needs existing IAM permissions to manage the bucket, list it, read and write each key and read, write and delete each lock. Recovery also needs version listing and reads. Explicit denies protect the bucket and state keys from API deletion, while allowing lock release. Lifecycle still works. Terraform also sets `prevent_destroy` and disables forced deletion.
- This is a single-administrator design. Before retiring or changing that identity, review a policy transition while the old identity still works. If access is lost, stop and follow the account's authorized [bucket policy recovery process](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PutBucketPolicy.html). Keep an encrypted independent backup of each root off the Mac.
- Estimated [S3 cost](https://aws.amazon.com/s3/pricing/) is about $0.008/month at 100 MB retained, 1,000 writes/list requests and 1,000 reads in Northern Virginia. Version growth and lock operations affect the total.

### Test the bootstrap in isolation

These commands copy only the new bootstrap source, dependency lock and tests to a fresh directory. They do not activate a backend template or require AWS credentials. Provider installation may need registry access.

```bash
(
  set -eu
  qa="$(mktemp -d)"
  cp state-bootstrap/main.tf state-bootstrap/.terraform.lock.hcl "$qa/"
  cp -R state-bootstrap/tests "$qa/"
  export AWS_EC2_METADATA_DISABLED=true AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null
  unset AWS_PROFILE AWS_DEFAULT_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
  unset TF_DATA_DIR TF_WORKSPACE TF_VAR_administrator_arn
  terraform -chdir="$qa" fmt -check -recursive
  terraform -chdir="$qa" init -backend=false -input=false -lockfile=readonly
  terraform -chdir="$qa" validate
  terraform -chdir="$qa" test
)
```

## Historical migration procedure

Sections 1–3 record the original cutover from local state with inactive `backend.tf.example` files. **Do not repeat them on the deployed roots.** For a separately authorized reversal use the rollback section. Use the same private configuration, input and identity checks, but never repeat the bootstrap or local-source steps.

### 1. Prepare and protect the local sources

Use Bash from the repository root with Terraform 1.17.3, the committed provider locks, AWS CLI v2 and Python 3. Freeze Terraform writers and infrastructure changes for the entire window. Invalidate any old saved plans. Keep output and snapshots private. Never print raw state, plan JSON or contact values in a terminal transcript or CI log.

Set `EXPECTED_ADMIN_ARN` from the independently verified account record for the dedicated IAM administrator. Set `CONTACT_FILE` to the absolute path of the existing owner-only account-security variable file outside Git. Do not derive the expected identity from the active session.

```bash
set -euo pipefail
umask 077
: "${EXPECTED_ADMIN_ARN:?Set the approved IAM user ARN privately}"
: "${CONTACT_FILE:?Set the absolute private contact file path}"
test -s "$CONTACT_FILE"
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_SECURITY_TOKEN
unset AWS_DEFAULT_PROFILE AWS_ROLE_ARN AWS_WEB_IDENTITY_TOKEN_FILE
unset TF_DATA_DIR TF_WORKSPACE TF_CLI_ARGS TF_CLI_ARGS_init TF_CLI_ARGS_plan TF_CLI_ARGS_apply
unset TF_LOG TF_LOG_PATH TF_VAR_contact TF_VAR_account_id
export AWS_PROFILE=greeneteck-terraform AWS_REGION=us-east-1 AWS_PAGER=""
test "$(aws sts get-caller-identity --query Arn --output text)" = "$EXPECTED_ADMIN_ARN"
ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
PRIVATE="$(mktemp -d "$HOME/.resume-state.XXXXXXXX")"
git rev-parse HEAD > "$PRIVATE/source-commit"
for root in infra account-security; do
  test ! -e "$root/backend.tf"
  test ! -e "$root/.terraform/terraform.tfstate"
  test -s "$root/terraform.tfstate"
  test "$(terraform -chdir="$root" workspace show)" = default
  mkdir "$PRIVATE/$root"
  chmod 600 "$root"/terraform.tfstate*
  cp "$root"/terraform.tfstate* "$PRIVATE/$root/"
  chmod 600 "$PRIVATE/$root"/terraform.tfstate*
done
cp infra/site.auto.tfvars.json infra/local_override.tf "$PRIVATE/infra/"
cp "$CONTACT_FILE" "$PRIVATE/account-security/contact.tfvars.json"
```

Record the private directory location securely. Include any other active overrides, variable files and the exact source revision in the encrypted backup. Restrict local snapshots and old backups to the owner. Verify backup readability before proceeding.

The existing ignored `infra/local_override.tf` pins an inventory profile. After backing it up, change **only** the provider profile to `greeneteck-terraform` in that local file. Keep its account restriction. The backend uses the shell identity independently of the provider. Verify both point to the same approved account. Use an authenticated MFA session with enough remaining time. Do not use root, the inventory identity or the publisher.

Use these helpers for one root at a time. If a command fails, stop and inspect it privately. A detailed plan exit of 2 means changes and is a stop condition just like an error.

```bash
select_state_root() {
  ROOT="$1"
  case "$ROOT" in
    infra) KEY=state/portfolio/terraform.tfstate; COUNT=18
           INPUT=(-var=cloudfront_stage=free) ;;
    account-security) KEY=state/account-security/terraform.tfstate; COUNT=30
           INPUT=(-var-file="$CONTACT_FILE") ;;
    *) return 1 ;;
  esac
  DIR="$PRIVATE/$ROOT"
}
check_state_root() {
  test "$(aws sts get-caller-identity --query Arn --output text)" = "$EXPECTED_ADMIN_ARN"
  test "$(terraform -chdir="$ROOT" workspace show)" = default
  terraform -chdir="$ROOT" state list > "$DIR/$1.addresses"
  terraform -chdir="$ROOT" state pull > "$DIR/$1.tfstate"
  test -s "$DIR/$1.tfstate"
  terraform -chdir="$ROOT" plan -input=false -lock-timeout=60s -detailed-exitcode \
    -no-color "${INPUT[@]}" > "$DIR/$1.plan.log" 2>&1
}
for app in infra account-security; do
  select_state_root "$app"
  check_state_root before
  python3 scripts/verify-state-copy.py "$DIR/terraform.tfstate" "$DIR/before.tfstate" --managed "$COUNT" --same-backend
done
```

Require two clean plans. If the inventory changed legitimately, reconcile it before revising these counts. Do not apply a portfolio or account-security plan during migration.

### 2. Bootstrap the destination

First confirm this is a new bootstrap. If a bucket or local bootstrap state already exists, reconcile it before continuing. Never create another bucket just because the bootstrap state is missing.

```bash
export TF_VAR_administrator_arn="$EXPECTED_ADMIN_ARN"
terraform -chdir=state-bootstrap init -input=false -lockfile=readonly
terraform -chdir=state-bootstrap validate
terraform -chdir=state-bootstrap test
terraform -chdir=state-bootstrap plan -input=false -out="$PRIVATE/bootstrap.tfplan" \
  > "$PRIVATE/bootstrap.plan.log" 2>&1
```

**Approval gate.** Review the plan privately. Expect exactly seven additions, zero updates and zero deletions. The resources are one bucket, ownership controls, public access block, encryption, versioning, policy and lifecycle configuration. Reject any IAM, DNS, site, counter, existing bucket or CloudTrail change. Only after explicit approval of that plan:

```bash
terraform -chdir=state-bootstrap apply "$PRIVATE/bootstrap.tfplan"
cp state-bootstrap/terraform.tfstate "$PRIVATE/bootstrap.tfstate"
terraform -chdir=state-bootstrap output -raw backend_config > "$PRIVATE/state.tfbackend"
BUCKET="$(terraform -chdir=state-bootstrap output -raw bucket_name)"
S3_ARGS=(--bucket "$BUCKET" --expected-bucket-owner "$ACCOUNT")
aws s3api head-bucket "${S3_ARGS[@]}" > "$PRIVATE/head-bucket.json"
for op in get-bucket-versioning get-bucket-encryption get-public-access-block \
          get-bucket-ownership-controls get-bucket-policy get-bucket-policy-status \
          get-bucket-lifecycle-configuration; do
  aws s3api "$op" "${S3_ARGS[@]}" > "$PRIVATE/$op.json"
done
```

Confirm the actual bucket owner, Region, enabled versioning, AES256, all public blocks, ownership, deny statements, nonpublic status and 90-day rule. Verify the private partial configuration contains just the exact bucket and the pinned account ID. Back up the bootstrap state and destination settings off-device. [Wait at least 15 minutes](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PutBucketVersioning.html) after enabling versioning before the first write. If bootstrap fails, keep its local state and inspect a fresh plan. Leave both original roots local.

### 3. Migrate one root and verify it

Start with `select_state_root infra`. Repeat the entire section with `select_state_root account-security` only after the portfolio passes every check. Do not combine the two migrations into a loop. Confirm the chosen template has the expected key, encryption and native locking.

```bash
test "$(aws sts get-caller-identity --query Arn --output text)" = "$EXPECTED_ADMIN_ARN"
test "$(terraform -chdir="$ROOT" workspace show)" = default
test ! -e "$ROOT/backend.tf"
grep -Fq "\"$KEY\"" "$ROOT/backend.tf.example"
aws s3api list-object-versions "${S3_ARGS[@]}" --prefix "$KEY" --output json \
  > "$DIR/destination.json"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(int(bool(d.get("Versions") or d.get("DeleteMarkers"))))' "$DIR/destination.json"
terraform -chdir="$ROOT" state pull > "$DIR/immediate.tfstate"
python3 scripts/verify-state-copy.py "$DIR/before.tfstate" "$DIR/immediate.tfstate" --managed "$COUNT" --same-backend
mv "$ROOT/backend.tf.example" "$ROOT/backend.tf"
terraform -chdir="$ROOT" init -migrate-state -lock-timeout=60s \
  -lockfile=readonly -backend-config="$PRIVATE/state.tfbackend"
```

If there is any existing state, lock, older version or delete marker, stop. [Migration is interactive](https://developer.hashicorp.com/terraform/cli/commands/init). Confirm only the expected copy from local to the empty S3 destination. Decline any unexpected workspace or overwrite. Do not use `-force-copy`, `-reconfigure` or `-lock=false` for this cutover. A zero-length former local state after a successful copy is possible. Keep the independent backup.

```bash
check_state_root remote
cmp "$DIR/before.addresses" "$DIR/remote.addresses"
python3 scripts/verify-state-copy.py "$DIR/before.tfstate" "$DIR/remote.tfstate" --managed "$COUNT"
aws s3api head-object "${S3_ARGS[@]}" --key "$KEY" \
  --query '[VersionId,ServerSideEncryption,ContentLength]' --output json > "$DIR/object.json"
aws s3api list-object-versions "${S3_ARGS[@]}" --prefix "$KEY.tflock" \
  --output json > "$DIR/locks.json"
```

Require a nonempty object, a real version ID, AES256 and a clean plan. Verify a lock version was created and its latest entry is a delete marker after release. The [comparison tool](../scripts/verify-state-copy.py) checks the full state content, including outputs, without displaying values. A new backend can assign a different lineage and serial. Record the new baseline and reject any other difference. A clean plan alone cannot prove that the right state was copied.

For a controlled contention test, use two authenticated shells with the same root, backend and inputs. Start a normal read-only plan in the first shell. While it is refreshing resources and the lock is present, run the same plan with `-lock-timeout=0s` in the second. The overlapping plan should fail specifically on lock acquisition. If the first plan already finished, the test is inconclusive. Confirm the first plan finishes normally, the lock is released and a subsequent plan is clean. Do not use an open Terraform console as a lock holder. Investigate a persistent lock with the writer. Never delete a live lock or use a force unlock as a routine retry.

After both roots pass, review and commit the two template renames separately before allowing other writers. Keep `*.tfbackend`, the bootstrap state, plans, private variables, raw logs and `.terraform/` out of Git. Update operational documentation to mark S3 authoritative. Fresh checkouts must use the activated configuration and the correct private backend file with `init -backend-config=...` and verify the inventory before planning. Never migrate an empty checkout over an existing key. CI continues using `init -backend=false` with mocked providers.

## 4. Stop and rollback

Freeze writers first. Decide authority independently for each root. Record the account, workspace, backend metadata, state serial and S3 version IDs privately. Do not destroy the bucket or overwrite a newer snapshot to undo a migration.

| Failure point | Response |
| --- | --- |
| Before any state copy | If the local state still matches the backup and no destination version exists, undo the template rename. Keep the bootstrap bucket private. |
| Copy interrupted or destination already populated | Stop both writers. Inspect local files, backend cache and all S3 versions privately. Identify the latest valid copy before choosing a direction. Do not accept an overwrite prompt. |
| Only one root migrated | Leave the verified root on S3 and the other local, or reverse only the migrated root below. Do not rerun a completed copy. |
| S3 temporarily inaccessible | Restore access first. Avoid a second local writer based on an old backup. |
| Corrupted state | Retrieve a specific version privately with `aws s3api get-object --version-id`, check its provenance and compare it to the last verified snapshot. Review infrastructure drift and any lost changes before authorizing a repair. Preserve the current version. A state restore cannot restore deleted infrastructure. |

### Controlled return to local state

With S3 healthy, run the following **per migrated root**, in reverse order. Use the same shell settings, the correct `select_state_root` and an unused backup location. If the migration was already committed, coordinate the matching backend reversal across all checkouts before resuming writes.

```bash
check_state_root latest
test -s "$ROOT/backend.tf"
test ! -e "$ROOT/backend.tf.example"
mkdir "$DIR/pre-rollback"
for file in "$ROOT/terraform.tfstate" "$ROOT/terraform.tfstate.backup"; do
  if test -f "$file"; then mv "$file" "$DIR/pre-rollback/"; fi
done
mv "$ROOT/backend.tf" "$ROOT/backend.tf.example"
terraform -chdir="$ROOT" init -migrate-state -lock-timeout=60s -lockfile=readonly
```

Keep `.terraform/` in place so Terraform knows the source backend. Confirm only the copy from the expected S3 key to an empty local destination. Stop on any unexpected prompt or failure.

```bash
test -s "$ROOT/terraform.tfstate"
chmod 600 "$ROOT/terraform.tfstate"
check_state_root restored
cmp "$DIR/latest.addresses" "$DIR/restored.addresses"
python3 scripts/verify-state-copy.py "$DIR/latest.tfstate" "$DIR/restored.tfstate" --managed "$COUNT"
```

Require a clean plan and a fresh encrypted backup. Mark the retained S3 copy inactive, suspend use by other writers and record the new local authority. Do not restore the pre-migration file over later changes. Restore the prior local provider profile only when it is appropriate for the intended read-only work.

## Rehearsal evidence

Terraform 1.17.3 passed the four bootstrap tests and the existing eight portfolio and five security tests in isolated copies. A local Moto rehearsal used synthetic `terraform_data` resources and loopback S3 and STS. Both templates copied state, blocked a concurrent plan, released the lock and returned the latest state to local storage after a simulated update. The rehearsal did not exercise actual AWS authorization, policy propagation or lifecycle deletion.
