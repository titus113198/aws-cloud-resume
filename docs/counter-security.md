# Visitor counter reliability and access

[Architecture](architecture.md) · [Migration baseline](terraform-migration.md) · [Free plan migration and rollback](cloudfront-free-plan.md)

**Release modes.** Only the live build sends a counter request. The direct Lambda URL requires IAM authentication. The redesigned preview counts locally. The [release builder](../scripts/build-site.cjs) selects the production client for `live` and omits both clients for `maintenance`. The migration’s zero-change plan predates this work.

## Live verification on December 31, 2026

CloudFront returned 405 for GET and 403 for a POST from the wrong origin. One valid same-origin POST returned HTTP 200 with a numeric total and `Cache-Control: no-store`. This test added one view. The direct URL returned 403 to an unsigned request. AWS reported an active Free subscription with the expected ACL, and the live configuration matched the rate rule below. No load test was run against production.

## Request path with counting enabled

```mermaid
flowchart LR
    B["Browser"] -->|"POST /api/views"| W["AWS WAF"]
    W --> C["CloudFront viewer check"]
    C -->|"Signed request, caching disabled"| L["IAM-protected Lambda URL"]
    L -->|"UpdateItem ADD"| D[("DynamoDB")]
    D -->|"Updated total"| L
    L --> C
    C -->|"JSON, no-store"| B
```

1. The [browser client](../Resume_Project/counter.js) makes a single empty POST to the website origin. It sends the SHA-256 digest of an empty payload for CloudFront signing. This public digest has no authentication value. The client omits credentials, rejects redirects, times out after five seconds and displays a validated number or “Unavailable”.
2. The [WAF rule](../infra/counter.tf) targets 1,000 requests per viewer IP over a rolling five minutes across the whole site. Image requests and repeat visits count toward the same threshold. Blocks use the [default WAF 403 response](https://docs.aws.amazon.com/waf/latest/developerguide/customizing-the-response-for-blocked-requests.html). This distribution serves static GET and HEAD traffic elsewhere. Revisit the rule’s scope before adding other POST routes. WAF operates approximately, and users behind a shared IP share a limit. Distributed automation can still inflate a public counter. [AWS rate rule settings](https://docs.aws.amazon.com/waf/latest/developerguide/waf-rule-statement-type-rate-based-high-level-settings.html)
3. The [viewer function](../infra/counter-guard.js) checks the path, method, host, origin, query and empty payload headers. It also clears cookies and removes unnecessary viewer headers, including authorization, while preserving the [read-only CloudFront headers](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/edge-function-restrictions-all.html). A non-browser client can forge an Origin header, so the handler also checks the request and the actual body.
4. [CloudFront](../infra/cloudfront.tf) uses the [AWS-managed AllViewerExceptHostHeader policy](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-origin-request-policies.html) with caching disabled. This policy forwards the remaining request fields after the guard runs. Lambda receives its own origin host and the empty payload digest. A dedicated Origin Access Control signs the request. Both Lambda invocation grants identify the CloudFront service and this distribution ARN. The URL requires AWS IAM authorization. Review any additional authorized IAM principals separately. [AWS Lambda origin access](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-lambda.html)
5. The [handler](../infra/lambda/func.py) adds one to the numeric `views` attribute on string key `id = "1"` and returns the updated value. The first update initializes a missing counter. Other attributes survive. Atomic updates prevent overlapping successful writes from losing increments. Repeating a successful request counts twice. The SDK and browser avoid automatic retries after an uncertain result. This counts page views, and does not identify unique visitors. [DynamoDB atomic counters](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/WorkingWithItems.html#WorkingWithItems.AtomicCounters)

## Execution role

The [execution policy](../infra/main.tf) permits only `dynamodb:UpdateItem` on the configured table for partition key `1` and log creation and writes for this function. The policy is also the role’s permissions boundary. The rollout removed the unmanaged `AmazonDynamoDBFullAccess` attachment from this role and the public invocation statement from the URL. The boundary keeps future identity policies within the same limits. [IAM boundary behavior](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_boundaries.html)

## Before any rollout

- Review a fresh plan against the original state, including the Lambda package, function URL, IAM policy and boundary, distribution and additional edge resources. Terraform packages `func.py` with `counter.json`, which contains only the public site origin and table name. Deploy both files together.
- Check the function’s resource policy for pre-existing public invocation statements. Remove obsolete wildcard grants with explicit approval and verify the final policy. Review the distribution's current web ACL and confirm that the execution role and custom policy are dedicated to the counter. Do not overwrite shared protections. [Lambda URL access control](https://docs.aws.amazon.com/lambda/latest/dg/urls-auth.html)
- Confirm [AWS WAF pricing](https://aws.amazon.com/waf/pricing/) and [CloudFront pricing](https://aws.amazon.com/cloudfront/pricing/) for this distribution. The Free plan covers the associated ACL while active. WAF can incur charges during the transition or after cancellation. Lambda stays on the existing shared pool. A burst can compete with other functions in the region. Revisit a per-function cap after confirming the account has enough capacity. The table retains its one provisioned write unit. Monitor DynamoDB throttles, Lambda errors and throttles, and WAF blocks.
- Coordinate the frontend and backend changes. The old GET client stops working when IAM protection takes effect. CloudFront may also need time to propagate before the new permissions and behavior are ready. Allow a temporary unavailable counter or use a separate staged endpoint for a zero-interruption cutover. The static résumé can stay online. Production publishing requires a manual run on main and environment approval.
- After a separately approved release, confirm a valid page load increments the existing value once, the direct URL denies unsigned requests, and invalid requests never reach DynamoDB. Verify the returned total is uncached. Review WAF metrics without generating load against the public site. If validation fails, disable the displayed counter and keep the protected URL closed to anonymous callers.

## Local verification

`node --test tests/counter.cjs` checks the browser and viewer function with simulated requests. `python3.12 tests/test_counter.py` uses boto3 and Moto with the DynamoDB extra. It exercises initialization and preservation of existing data against the emulator. A separate test runs 100 handler calls across 16 workers against a synchronized stand-in for the atomic operation. This does not measure production capacity.

The [Terraform tests](../infra/tests/counter.tftest.hcl) mock AWS and Archive. Validation and tests ran in a temporary copy without state or the local profile override. These tests are separate from live verification.
