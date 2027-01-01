# CloudFront Free plan migration and rollback

[Project overview](../README.md) · [Counter security](counter-security.md) · [Terraform migration](terraform-migration.md)

**Free enrollment verified on December 31, 2026.** AWS reported one active Free subscription covering the existing distribution and its dedicated ACL. The initial cutover used the maintenance homepage with counting paused. Backend stages and the published homepage are independent.

**Current Terraform stage** is `free`. The signed route is deployed. The refreshed plan returned exit code 0 for all 15 managed resources before temporary deployment access was removed. Use this stage for the next review unless intentionally rolling back. Running the initial `free_static` step again would pause the backend.

### Enrollment findings

- AWS rejected the original ACL with a rate rule scoped to POST. The accepted rule applies to all requests from each IP and targets 1,000 requests over five minutes. Static files share that allowance. A shared network can reach it sooner, and a client can send more counter requests than under the original design.
- CloudTrail identified `cloudwatch:GetMetricData` as necessary for the historical usage check. Enrollment succeeded after a temporary grant restricted to `us-east-1`. The release identity had no paid-plan approval permission.
- For each failed attempt, AWS rolled back the stack. Before removing it through Terraform, the operator verified that its subscription resource was deleted and that the account had no active subscription. Leave a successful subscription stack in place.

## Ownership and cost

Terraform keeps the imported distribution at `aws_cloudfront_distribution.website`. The locked AWS provider (5.48.0) lacks a native pricing-plan resource. The [Free plan configuration](../infra/free-plan.tf) uses a Terraform-managed CloudFormation stack named `resume-cloudfront-free` in `us-east-1`. Its only resource is a FREE subscription referencing the existing distribution and its dedicated global WAFv2 ACL. The shared hosted zone, domain, certificate and S3 files stay outside the subscription. Do not also enroll through the console. [AWS subscription template and required ARNs](https://docs.aws.amazon.com/AWSCloudFormation/latest/TemplateReference/aws-resource-pricingplanmanager-subscription.html)

- AWS showed Free as available and the six displayed months within the 1 million request and 100 GB monthly allowances. Recheck eligibility at release. The first month's allowance can be prorated. Confirm the account has a free slot and the distribution has no competing subscription, Shield Advanced protection or shared ACL.
- Free includes the attached ACL and IP rate limiting. The custom WAF response and custom origin policy are gone. The distribution no longer requests the old North America and Europe price restriction while enrolled. The provider can represent unrestricted delivery as `PriceClass_All`. Inspect the refreshed plan for drift. [CloudFront features and restrictions](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/flat-rate-pricing-plan.html)
- **The ACL can incur pay-as-you-go charges before activation, after cancellation or if enrollment fails.** Lambda, DynamoDB, logs and services outside this subscription remain subject to their respective pricing. Budget for a short transition and avoid leaving it unattended. [WAF pricing](https://aws.amazon.com/waf/pricing/)

## Stages

Set `cloudfront_stage` explicitly on every plan. There is no default. Keep the last successful stage in the release record. These are complete configurations of the same workspace. Never create a new workspace for a stage.

| Stage | Subscription | WAF | Delivery | Counter POST |
| --- | --- | --- | --- | --- |
| `free_static` | Free | Attached | All locations | Paused |
| `free` | Free | Attached | All locations | Signed Lambda origin |
| `payg_transition` | None | Attached, separately billable | All locations | Paused |
| `payg_static` | None | Removed | Original price class 100 | Paused |

Every stage keeps the IAM-only Lambda URL, restricted execution role, atomic handler and existing DynamoDB table. The static stages remove the Lambda origin and route from the distribution. The default S3 behavior accepts only GET and HEAD. These stages restore static delivery without restoring anonymous writes. They are not a byte-for-byte restoration of the old backend.

## Preflight

1. Confirm the [portfolio S3 backend](remote-state.md) and default workspace. Use a separately authorized deployment identity in the expected AWS account. Check current permissions using the [access review](aws-access-review.md#phase-4-closeout). Future plans need authorized read access to the added resources. Verify access to the affected resources, CloudFormation and PricingPlanManager before starting. Do not assume the console session or a root exception is still authorized.
2. In `infra/`, check `aws sts get-caller-identity`, `terraform workspace show`, `terraform state list` and `terraform validate`. Expect `default` with the nine original resources plus the resources for the current stage. Confirm the state distribution ID matches the production alias. Stop if the backend, identity, distribution or table differs. Keep the locked providers.
3. Back up the state and source privately before planning. Save the existing distribution config and ETag, ACL and billing status, current IAM and Lambda resource policies, deployed Lambda ZIP, counter value and a restorable copy of the published site. Store all artifacts outside Git. A real plan rebuilds the local `lambda/func.zip`. Never use a state backup to reverse an AWS change.
4. Check that the role and policy are dedicated, that Lambda stays on shared concurrency, and that the intended ACL and stack names do not conflict with existing resources. Review the [IAM cleanup and counter checks](counter-security.md#before-any-rollout). Verify the simple IP rate limit across the distribution. AWS rejected the original ACL with a POST scope-down statement during enrollment. If AWS rejects the scope or any other feature, stop and inspect the reason. Do not substitute a paid plan.
5. Coordinate a counter maintenance window. The original GET client cannot call the IAM-only URL. Before cutover, confirm the [manual workflow and rollback prerequisites](site-release.md) are in place. Publish the approved `maintenance` build and verify that it makes no counter requests. This publishes the redesigned static site. If the redesign cannot yet go public, defer this step and the infrastructure cutover together.

## Migration

Start with `free_static`, then proceed to `free`. Use a fresh reviewed plan at each step. Use the same process for each rollback step. The following example runs from `infra/` in the verified deployment session.

```sh
umask 077
release_dir="$(mktemp -d)"
stage=free_static
terraform plan -input=false -var="cloudfront_stage=$stage" -out="$release_dir/$stage.tfplan"
terraform show "$release_dir/$stage.tfplan"
```

Stop on any unexpected deletion or replacement, changes to DNS, the certificate, S3 access or DynamoDB capacity, or a subscription other than FREE. Confirm the stack contains only the two intended resource ARNs. Inspect any URL replacement or permission changes before approving them. After explicit authorization for that exact plan, apply only the saved file with `terraform apply "$release_dir/$stage.tfplan"`. Never reuse a saved plan after a failed change or a manual intervention.

1. **Enroll with the counter paused.** Apply the reviewed `free_static` plan. This also stages the counter backend and IAM changes. Wait for the existing distribution to be Deployed and the stack to finish. Verify the stack output subscription ARN, active FREE tier, correct distribution and ACL in AWS. Confirm HTTPS, the homepage and a static asset still load. Confirm unsigned Lambda calls are denied and the old public grants have been reviewed. If activation fails, use the recovery steps below.
2. **Enable the counter.** Set `stage=free`, repeat the plan and review steps, then apply after approval. Expect the Lambda origin and `/api/views` behavior on the same distribution. The subscription and ACL must remain in place. Check `Managed-CachingDisabled`, `Managed-AllViewerExceptHostHeader`, the viewer guard and always-on OAC signing. Wait for propagation.
3. **Verify before enabling the client.** After approval, make one controlled, empty same-origin POST from the canonical maintenance site using the headers in the [production client](../Resume_Project/counter.js). Expect HTTP 200, a numeric total and `Cache-Control: no-store`. This smoke test increments the live total once. Invalid methods or origins should not write. Verify the IP rule and metrics without generating abusive traffic. Monitor WAF blocks, CloudFront errors, Lambda errors and throttles, and DynamoDB throttling. Only then approve the separate `live` site release. Check that each new page load produces one POST and no legacy Lambda GET.
4. **Close out.** Confirm the site and counter work, billing still reads Free and a fresh `terraform plan -input=false -detailed-exitcode -var='cloudfront_stage=free'` returns 0. Investigate differences before another apply. Record the active stage and securely dispose of saved plan files when no longer needed.

## Rollback and partial failures

- **Counter errors only.** Hide the counter or restore the static maintenance release. Plan and apply `free_static` through the same review process. Confirm the counter route is absent, static content works, the URL remains IAM-only and Free plus WAF are still active. Resume with `free` after testing. Do not reset the count.
- **Leave Free.** First reach `free_static`. Next review `payg_transition`. The only expected removal at this step is the subscription stack. Keep the ACL associated. AWS documents immediate Free cancellation, but wait for the stack deletion, absence of an active subscription and pay-as-you-go status in CloudFront. If a cancellation remains pending, stop with the ACL attached. [CloudFront cancellation and ACL requirements](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/flat-rate-pricing-plan.html)
- **Remove transition costs.** Only after confirming pay-as-you-go, plan `payg_static`. Expect the original `PriceClass_100`, ACL detachment and deletion of the dedicated ACL. Wait for CloudFront propagation. If WAF reports a resource still in use, verify detachment, then obtain a fresh plan. Verify billing, HTTPS, the existing alias, the original S3 origin and unchanged table. Confirm the final plan for `payg_static` is clean. Do not leave the transition stage running indefinitely.
- **Partial or failed enrollment.** Stop the release. Compare stack events, actual subscription status and resource ARNs with state. A failed stack does not roll back Terraform's earlier changes. If a subscription exists, keep its ACL, reconcile ownership before retrying, and follow the cancellation sequence if needed. If no subscription exists and billing is pay-as-you-go, reconcile any failed stack and use the reviewed static rollback to remove a stranded ACL. Avoid duplicate subscriptions, forced state edits, a blanket destroy or reopening the public Lambda URL.

## Local verification

The [mock tests](../infra/tests/counter.tftest.hcl) cover enrollment, counter activation, subscription scope, pausing, cancellation, restoration and an invalid stage. Run `terraform test` in an isolated configuration copy with the locked providers and without production state or profile overrides. Run `node --test tests/counter.cjs` from the repository root for browser and viewer-function checks. These checks do not validate live service eligibility, billing, deployment permissions or CloudFormation resource creation.
