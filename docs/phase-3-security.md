# Phase 3 · Origin and legacy function security

**Deployed December 31, 2026.** The approved production plan adopted three settings, updated those settings in place and removed two grants. The refreshed Free-stage plan returned exit code 0. The original local provider override was restored. The [account monitoring deployment](phase-4-security.md) followed in Phase 4.

## Production checks

- After CloudFront finished invalidating all paths, both homepage URLs and all 40 release assets matched the private release backup. All 17 obsolete paths returned 403, including the earlier résumé. Unsigned S3 checks for the homepage, stylesheet and published PDF also returned 403.
- Chromium and WebKit downloaded the 76,751-byte original PDF with the correct filename, completed the architecture walkthrough and recorded one visit each. DynamoDB confirmed the displayed total after both visits.
- The old Lambda URL retained its identifier and now requires IAM. The public statement and DynamoDB attachment are gone. Its code, the production counter configuration, all 135 stored objects and the CloudFront distribution configuration were unchanged. The Free plan remained active.

## Deployed changes

| Item | Applied change | What stays available |
| --- | --- | --- |
| [Site bucket](../infra/origin-security.tf) | Replace the anonymous grant with a distribution-scoped GetObject grant on index.html and releases/*, then turn on all four bucket-level public access blocks | Existing signed S3 origin, current and prior versioned releases, publisher role and bucket contents |
| [Legacy URL](../infra/legacy-url.tf) | Require AWS_IAM on the existing cloud-resume-api URL and clear the old browser CORS settings | Function, URL identifier, logs and execution role |
| Legacy permissions | Remove just the public URL statement and detach AmazonDynamoDBFullAccess from the old role | The basic logging policy, the managed policy itself and the separate production myfunc role |

The legacy function can still be invoked by authorized IAM principals. It has no DynamoDB grant. Nothing reserves concurrency or deletes code. The live counter uses a different function and role. The function had no event source mappings or aliases and no invocation datapoints in the 90-day review. Across all 17 enabled Regions, only this function used the role. This cannot rule out infrequent external callers. Recheck dependencies and the role across Regions before detaching a global IAM policy.

CloudFront already signs both origins with SigV4 and always signs S3 reads. All 35 distinct first-party paths in the reviewed homepage fit the deployed scope. Of 135 stored objects, 17 legacy paths fall outside it, including an earlier PDF. Those paths stopped working after invalidation. Previous releases inside releases/* remain accessible through CloudFront. No uploaded file is deleted. The bucket policy is scoped to CloudFront. IAM permissions within the account still apply. This change does not switch on account-wide S3 settings.

## Original rollout runbook

1. Freeze uploads and Terraform writes. Verify the original checkout, default workspace, Terraform 1.17.3, the locked providers, the current Free subscription and the ARN of greeneteck in the intended account. Use MFA-backed temporary credentials. Keep the account guard. The existing ignored local provider override selects resume-terraform. For an approved deployment, back up that file first and temporarily select greeneteck-terraform in it. An environment variable alone does not override the explicit profile.
2. With umask 077, make a private backup outside Git of the state, lock file, local inputs, override, ZIP, current live homepage, versioned manifest and prior working release. Record the S3 policy, ownership and block settings, distribution configuration and OAC signing mode. Save the legacy URL configuration, Lambda resource policy, execution role, attached policies and permissions boundary. Keep the backup until all tests pass. Signed URL details and plan JSON belong outside the repository.
3. Confirm the website bucket and distribution are still paired, both origins sign requests, the application references only the approved paths, the legacy role is dedicated, and no parallel rollout is pending. Stop on unreviewed changes. The rehearsal saw only refresh metadata for the live counter guard (deployed status) and empty CloudFront signer lists. Neither needed an AWS write.

## First migration only — completed

Do not repeat the imports on the current state. These steps document the one-time migration from the earlier state.

The existing policy, public access block and URL are adopted by Terraform import blocks. Leave adopt_existing_controls at its default of true. The two retiring grants require a separate state-only import so Terraform can show their removal. The template is temporary and must never be applied. Run these commands from the project root **only after approval**, with a verified backup and an empty private review directory in REVIEW. If interrupted, inspect terraform state list before resuming and skip imports already present.

```bash
set -eu
umask 077
: "${REVIEW:?Set REVIEW to a new private directory outside Git}"
export TF_VAR_cloudfront_stage=free
test "$(terraform -chdir=infra workspace show)" = default
test ! -e infra/retiring.tf
cp scripts/legacy-grants.tf.example infra/retiring.tf
trap 'mv infra/retiring.tf "$REVIEW/retiring.tf.used"' EXIT
terraform -chdir=infra import -input=false aws_lambda_permission.legacy_url_public cloud-resume-api/FunctionURLAllowPublicAccess
terraform -chdir=infra import -input=false aws_iam_role_policy_attachment.legacy_dynamodb cloud-resume-api-role-agcu4psv/arn:aws:iam::aws:policy/AmazonDynamoDBFullAccess
mv infra/retiring.tf "$REVIEW/retiring.tf.used"
trap - EXIT
terraform -chdir=infra plan -input=false -out="$REVIEW/security.tfplan"
terraform -chdir=infra show -json "$REVIEW/security.tfplan" | python3 scripts/check-phase3-plan.py
```

Review the full plan in private. Expect **3 imports, 0 additions, 3 in-place updates and 2 grant removals**. The five changes are the entire scope. The rehearsal passed all eight infrastructure tests. The plan checker rejected six simulated deviations, including a change to the live counter and a missing grant retirement. Stop if the guard fails, any object or function would be replaced, or the counter, distribution, IAM publisher, DNS, certificate, WAF, subscription or table would change. The guard applies only to this first complete migration. Never reuse it to approve a partial recovery plan. Apply only a freshly approved, saved plan from the authoritative workspace.

## Cutover verification

- Confirm the bucket policy status is non-public, all four blocks are true, and the only service grant matches the deployed distribution and two allowed paths. Unsigned regional S3 HEAD requests for index.html and a known release asset must return 403.
- Once origin restrictions are effective, invalidate `/*` on the reviewed distribution and wait for completion. This clears old paths and positive cache hits that could conceal a broken origin. Existing copies outside CloudFront cannot be recalled.
- Verify uncached HTTPS responses for /, /index.html, all active release assets and the approved PDF against the backup hashes and content headers. Confirm the obsolete PDF path and an unrelated legacy asset fail through CloudFront. Never publish the previous PDF to test it.
- Confirm the old URL uses AWS_IAM, has no anonymous statement, and the role has no DynamoDB policy. Do not invoke old code as a test. Ensure the current /api/views behavior still targets myfunc with its signed URL. With approval for a real visit, verify one counter increment, navigation and download.
- Run a full fresh Free-stage plan with detailed exit codes. Expect 0. Verify the original override is restored after the approved admin session. The inventory identity may lack access to refresh some resources. Record the result privately.

## Rollback and partial failure

| Symptom | Safe response |
| --- | --- |
| Import or plan stopped before AWS writes | Remove the temporary template from the module. Keep successful imports for retry. To abandon the migration, first verify no apply occurred. Forget only the two newly imported grant addresses with terraform state rm after checking the state backup and IDs. Revert the proposed configuration before planning again. |
| CloudFront 403 or missing asset | Verify source ARN, origin, OAC signing and path. Restore the missing approved content under releases/* or add the exact necessary object to the CloudFront-only grant. Keep public blocking enabled. Re-plan and invalidate affected paths after correction. |
| Site release regression | Republish the previous verified versioned homepage per [site recovery](site-release.md). Invalidate / and /index.html. Keep the bucket private. |
| Unexpected caller depends on the legacy function | Pause the caller. Identify its owner, require IAM signing and restore only necessary function and table actions for that caller under separate approval. Prefer migrating it to the supported route. Do not restore anonymous access or blanket DynamoDB rights. |
| Apply partially succeeded | Stop other writers. Capture the new state and refresh from AWS. Reconcile the exact remaining grants and settings before approving a new plan. Never roll back AWS by replacing state with an older file. |

Restoring the exact prior public configuration would reopen both exposures. Keep the prior policy snapshots for inspection. Any exception to restore public access needs a separate risk decision.

[AWS origin access guidance](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html) · [Lambda URL authorization](https://docs.aws.amazon.com/lambda/latest/dg/urls-auth.html) · [CloudFront invalidation paths](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/invalidation-specifying-objects.html)
