# Cloud Resume access review

The console preflight replaced the proposed inspection role. Leave that template unused. Keep the GitHub publishing setup separate from Terraform deployment permissions. The counter uses shared Lambda concurrency until the regional quota is reviewed again.

## Publishing access in place

CloudFormation stack `resume-github-publisher` in `us-east-1` created the GitHub OIDC provider and `ResumePortfolioPublisher` using [this template](../iam/github-site-release.yaml). The stack has two resources. CloudFormation also created an S3 template bucket subject to standard S3 pricing. The original provider mode was `create`. For stack updates retain that parameter so that the stack continues to manage its provider. Do not create a second stack or duplicate the provider.

The GitHub `production` environment is restricted to the `main` branch and requires the repository owner's review. Administrator bypass is disabled. The owner can review a self-initiated run. Both environment variables were verified against AWS. No new access keys were created. Only the manual publish job requests an OIDC token. Check its run history for deployment results.

The baseline `resume-dev` inventory policies lack access for a complete refresh of the new resources and do not authorize a Terraform apply. The publishing role cannot run it either. A separate authorization for infrastructure changes is still required. Keep the CloudFront subscription, WAF and counter rollout separate from this publishing stack.

## Phase 4 closeout

A time-limited policy allowed `resume-dev` to run the migration. CloudFormation deleted the policy and its dedicated stack after the clean plan. IAM showed only the two original inventory and DNS policies plus the existing local sign-in policy. Reads of the project ACL, subscription stack and viewer function were denied again. Subscription listing and lookup still succeeded during the immediate post-removal checks. The attachment list showed no remaining rollout grant. Verify access explicitly before any future plan.

## Optional alternative for a future inspection

Use the [inspection template](../iam/release-inspection.yaml) in the account that owns the existing distribution, region `us-east-1`. The requested stack name is `resume-release-inspection`. The change set should show exactly one new IAM role, `ResumeReleaseInspection`, with one inline policy. Stop if the name is taken or if the change set adds or modifies anything else.

- The trust policy names only this account’s `resume-dev` IAM user. Assuming the role requires MFA. Sessions last at most one hour. Set the mandatory UTC `ExpiresAt` parameter to **two hours from approval**. It must be an absolute timestamp such as `YYYY-MM-DDTHH:MM:SSZ`. The template enforces the entered timestamp. It does not calculate the two-hour window.
- Both new assumptions and actions through existing sessions are blocked at the cutoff. The role and stack stay in the account until removed. Delete the inspection stack after review. No new access keys or permanent policy attachments to `resume-dev` are needed.
- If the existing browser login does not carry an MFA context acceptable to STS, stop and resolve that sign-in step with the owner. Do not weaken the trust policy. Keep all credentials and MFA codes out of chat.
- Keep root credentials out of Terraform, GitHub Actions and the release artifacts. The console bootstrap for GitHub is separate from ongoing administrator access.

| Check | Access requested |
| --- | --- |
| Concurrency, resource conflicts and plan eligibility | Account and regional reads for Lambda limits, Lambda function inventory, WAF ACLs, CloudFront origin controls, pricing subscriptions, Shield protections and account plan state |
| Resource-specific reads | Concurrency for `myfunc`, edge guard metadata, the subscription stack and its events, and the counter at key `1` with `id` and `views` only |
| IAM inspection | Consumers of the existing execution policy, GitHub provider metadata, the proposed publisher role name, and permission simulation for `resume-dev` only |

The inventory calls can return metadata for unrelated resources, including function configuration. Keep results local and report only matches and totals. The role grants no resource writes, no billing approvals and no permission to assume another role. The existing inventory identity remains separate. IAM simulation can identify missing access but does not prove a deployment will succeed.

## Access for future releases

Review the plan and permissions before authorizing infrastructure changes. Neither the GitHub publisher nor the AWS rollout is part of the inspection stack.

- **Site publishing** uses the [separate publisher template](../iam/github-site-release.yaml). The publisher is a persistent role with temporary sessions for this repository’s approved production workflow on `main`. It can write only the root HTML and versioned assets and read or invalidate one distribution. It cannot delete S3 objects or deploy Terraform. Recheck the GitHub role variable if the publisher role changes.
- **Infrastructure** needs a separate, time-limited non-root session. Scope changes to the existing distribution, the dedicated edge function, origin control and ACL, `myfunc`, its URL and invocation permissions, its dedicated role and policy, and the named Free subscription stack. Confirm the execution role and policy are dedicated before changing them. Review any account-wide create permissions separately. Omit paid plan approval and unrelated DNS, database and bucket writes. The production plan and access scope require a fresh review after preflight.
- **Cutover** uses the redesigned [maintenance release](site-release.md) with no counter calls. Confirm it is visible before closing the old URL. Confirm the current counter value privately, allow for propagation, and follow the [migration and rollback runbook](cloudfront-free-plan.md). Do not restore public Lambda access during rollback.

## References

[AWS root account practices](https://docs.aws.amazon.com/IAM/latest/UserGuide/root-user-best-practices.html) · [STS role trust and sessions](https://docs.aws.amazon.com/STS/latest/APIReference/API_AssumeRole.html) · [DynamoDB access conditions](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/specifying-conditions.html) · [GitHub OIDC on AWS](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws) · [Flat-rate plan permissions](https://docs.aws.amazon.com/PricingPlanManager/latest/UserGuide/security-pricing-plan.html)
