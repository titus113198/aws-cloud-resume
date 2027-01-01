# Phase 4 · Root alerts and 365-day audit history

**Deployed on January 1, 2027 UTC.** Terraform created 30 resources with no updates or deletions. The [account configuration](../account-security/main.tf) kept its own state and the portfolio state checksum stayed unchanged. [Phase 6.1](remote-state.md) subsequently moved both states to separate locked S3 keys.

## Deployment verification

- AWS returned the approved SECURITY contact and the expected single email endpoint in each Region. Personal details stay outside Git.
- The multi-Region trail is logging management events with global events and integrity validation enabled. The audit bucket passed the public access, delivery policy and 365-day prefix checks.
- All six EventBridge rules are enabled. The targets, templates and publishing roles matched their regional topics. AWS matched the expected result for all 60 synthetic cases against the deployed patterns.
- Each of the three subscriptions was confirmed. For the test window beginning at 00:26 UTC, CloudWatch reported one SNS message published, one notification delivered and zero failures per Region. These were direct SNS tests. Inbox placement and a real root event passing through EventBridge are separate checks.
- An encrypted CloudTrail log arrived in S3 with expiration metadata. Expiration was verified through configuration and metadata only.
- AWS CLI validation passed for the initial [signed digests](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/cloudtrail-log-file-validation-intro.html) in all 17 enabled Regions. Their interval ended when logging began, so they referenced zero log files. **Audit log verification remains open.** Run [`aws cloudtrail validate-logs`](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/cloudtrail-log-file-validation-cli.html) in each Region for the first active interval. Check the number of referenced files against the delivered logs before recording the result.
- A refresh-only operation recorded the three confirmations in the private local state. The final Terraform plan returned exit code 0 with no changes.

## What Phase 4 protects

1. **One year of audit records.** A multi-Region management trail writes to its own private bucket. S3 automatically expires both event logs and their integrity files after 365 days.
2. **More useful sign-in emails.** Each recognized root console attempt reports the outcome, MFA use, source IP, Region, time and CloudTrail event ID when available.
3. **Alerts for sensitive root activity.** A second rule per Region catches selected root actions, including denied attempts. Normal administrator sessions, routine reads and unrelated writes stay out of the inbox.

The SECURITY alternate contact gives AWS a way to reach you separately from the account's primary email. The same monitored mailbox receives both alert types. One SNS subscription per Region means three email confirmations during setup. Root credentials and the billing and operations contacts were left unchanged.

## What the emails look like

These are illustrative message bodies using synthetic data. For a sign-in, the result and MFA fields come from CloudTrail's `responseElements.ConsoleLogin` and `additionalEventData.MFAUsed`.

```text
AWS root console sign-in | Failure
MFA used: No
Source IP: 192.0.2.10
Region: us-east-1
Time (UTC): 2026-12-31T18:15:00Z
CloudTrail event ID: 00000000-1111-2222-3333-444444444444
Blank fields mean unreported. If unexpected, review this event in CloudTrail immediately.
```

For an API action, the MFA field describes the session. An error code indicates a reported problem. A missing error code alone does not prove that a change took effect.

```text
AWS root action | CreateAccessKey on iam.amazonaws.com
Session authenticated with MFA: true
Source IP: 192.0.2.10
Region: us-east-1
Time (UTC): 2026-12-31T18:15:00Z
CloudTrail event ID: 00000000-1111-2222-3333-444444444444
API error code (if reported): AccessDenied
Blank fields mean unreported. Check CloudTrail to confirm the outcome and affected resource.
```

[EventBridge omits missing values](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-transform-target-input.html). A blank MFA field means unknown. Only selected fields go to the mailbox. Raw event bodies, request parameters, credentials and access key IDs stay out of the template. Restrict mailbox access because messages include IP addresses and security information.

**If an alert is unfamiliar**, sign in through the usual administrator portal, open CloudTrail event history in the indicated Region, and filter by event ID. Check the identity, time, source, MFA, request, error and affected resource. Investigate unexpected activity before dismissing a failed attempt.

## Which actions trigger alerts

Both [regional rules](../account-security/regional/main.tf) require the intended AWS account and a CloudTrail identity of type `Root`. The first rule matches `ConsoleLogin` from AWS Sign-In. The second pairs the event source with an exact list of 30 operations.

| Service | Operations covered when performed or attempted by root |
| --- | --- |
| IAM · 14 | Change password, create/update/delete login profiles and access keys, create/delete virtual MFA devices, enable/deactivate/resync MFA, update/delete account password policy |
| Account Management · 8 | Put/delete alternate contacts, change primary contact or account name, start/accept primary email updates, enable/disable a Region |
| Organizations · 4 | Create, delete or leave an organization, or request account closure through Organizations |
| CloudTrail · 4 | Stop logging, delete or update a trail, or change its event selectors |

An alert identifies the **actor** as root. A root user can act on someone else's credentials. Review the event for the actual target. The filters exclude IAM users, assumed roles, unidentified sign-in attempts and actions outside the list. An activity such as changing an IAM role through an administrator session can be logged without producing an email.

[AWS records root console logins in three possible Regions](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/cloudtrail-event-reference-aws-console-sign-in-events.html). The configuration uses Virginia, Ohio and Oregon for both rules. The trail covers all enabled Regions, but email alerts only cover events delivered to those three regional buses. Regional actions elsewhere can appear only in the audit record. Event delivery is best effort. Disabling logging or damaging the alert path can prevent delivery, including an alert about that action.

## Retention and cost

The [trail and lifecycle configuration](../account-security/trail.tf) applies two expiration rules to the dedicated unversioned audit bucket. Both use the intended account's prefix.

| Prefix | Eligible for expiration |
| --- | --- |
| `AWSLogs/<account-id>/CloudTrail/` | 365 days after object creation |
| `AWSLogs/<account-id>/CloudTrail-Digest/` | 365 days after object creation |

The digest files support later integrity verification. [S3 expiration](https://docs.aws.amazon.com/AmazonS3/latest/userguide/lifecycle-expire-general-considerations.html) is asynchronous. Deletion is permanent once completed. This is an expiration policy, not a guarantee against early deletion. Terraform's bucket deletion guard does not protect individual objects. Preserve records needed for investigations before expiry. Review noncurrent version handling if versioning is ever enabled. No portfolio files, other buckets or CloudTrail event history are covered by these rules.

**Working estimate — $0.10–$0.25 per month** at the activity level reviewed, before credits or taxes. This is a budget estimate, not a cap. A 30-day month across 17 enabled Regions gives about 12,240 [hourly integrity files](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/cloudtrail-log-file-validation-intro.html), approximately $0.061 in S3 PUT charges at $0.005 per 1,000. Add activity log writes and about $0.023 per GB-month for S3 Standard in Virginia. For example, 100 MB of new records each month would approach 1.2 GB retained after a year, about $0.028 per month in storage. Retention limits the age of stored data, while volume still varies.

The [first management-event copy](https://aws.amazon.com/cloudtrail/pricing/) has no trail delivery fee. Reuse this trail for future monitoring. An active logging trail is a [prerequisite for CloudTrail events in EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-service-event-cloudtrail.html). The second rule in each Region reuses the same topic, email subscription and publishing role. Review [S3](https://aws.amazon.com/s3/pricing/), [EventBridge](https://aws.amazon.com/eventbridge/pricing/) and [SNS](https://aws.amazon.com/sns/pricing/) usage after the first month. The configuration excludes object-level data events, Insights, CloudTrail Lake, GuardDuty, Config and customer-managed encryption keys.

## Deployed Terraform inventory

| Count | Scope | Resources |
| --- | --- | --- |
| 1 | Account | SECURITY alternate contact |
| 5 | Virginia | Multi-Region management trail with global events and integrity validation, private S3 bucket, public access block, delivery policy and lifecycle configuration |
| 24 | Eight per Region | Two EventBridge rules, two targets, one role, one inline policy, one SNS topic and one email subscription |

The seven additions since the original proposal are one lifecycle configuration and three rule/target pairs. Each publishing role trusts only the two named rules in its own account and Region. Its inline policy allows only `sns:Publish` on that Region's topic.

## Review and testing

The [offline suite](../account-security/tests/alerts.tftest.hcl) uses synthetic inputs and mocked providers. Run from the repository root using Terraform 1.17.3 and the locked AWS provider 5.48.0.

```bash
terraform -chdir=account-security init -input=false -lockfile=readonly
terraform -chdir=account-security fmt -check -recursive
terraform -chdir=account-security validate
terraform -chdir=account-security test
```

| Check | Result before deployment |
| --- | --- |
| Terraform | Validation and all five mocked tests passed, including both expiration prefixes and rule trust |
| EventBridge TestEventPattern | 60 of 60 passed using the rendered rules and 20 synthetic events per Region. Cases included both sign-in outcomes, denied actions, each service, mismatched accounts, wrong service, non-root identities and routine activity. |
| Local template previews | 18 of 18 passed across both templates and three Regions with success, failure and missing fields. No live SNS delivery or real expiration was tested. |

## Before future changes

- Approve the trail, permanent expiration after 365 days, three alert Regions and monitored mailbox. Confirm the contact name, title, international telephone number and email privately.
- Check the existing trail, SECURITY contact, roles, topics and rules against the independent state. Stop on missing state or unexpected resources and review recovery before creating duplicate logging or overwriting a contact.
- Verify the intended administrator and account using temporary credentials. Keep the profile explicit. Supply account_id and contact through an owner-only variable file outside Git. Sensitive variables can appear in plaintext in plans and state. Protect the independent account-security state and backups.
- Review a fresh plan with real approved inputs before any apply. Never apply a rehearsal or reuse the portfolio state.

## Verification after changes

1. Verify the alternate contact, all four public access blocks, both exact lifecycle prefixes and expiration ages, trail logging and delivery status. Check new log and digest objects and validate an intact interval.
2. Confirm all three [SNS subscriptions](https://docs.aws.amazon.com/sns/latest/dg/sns-email-notifications.html). Verify each regional role's trust and topic scope. Review EventBridge failed invocations and SNS delivery failures.
3. With separate authorization, check mailbox delivery. A test SNS email alone does not exercise the rules. At the next necessary root sign-in, correlate the alert and CloudTrail event ID. Avoid creating credentials or signing in as root solely to test alerts.
4. Require a clean follow-up plan and confirm the portfolio state remains independent.

## Recovery

For noisy alerts, disable only the affected rule, investigate the filter and review a corrected plan. For a wrong recipient, pause both rules that share that subscription, correct it and reconfirm the address. Repeat in each affected Region. Preserve the trail and audit bucket while recovering alerts. Restore the prior security contact only after verifying ownership.

For a retention error, disable the affected lifecycle rules promptly and review the object inventory before re-enabling them. Previously deleted objects cannot be recovered from this unversioned bucket. A rollback of Terraform state cannot recover AWS data. Keep historical logs and digests private. Any trail shutdown needs separate approval. Never use a workspace-wide destroy as a rollback.
