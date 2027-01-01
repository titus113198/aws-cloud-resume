# How the portfolio runs on AWS

[Project overview](../README.md) · [Terraform migration](terraform-migration.md) · [Account security](#account-security-and-audit-logs) · [Release pipeline](#publishing-and-access)

[The public portfolio](https://resume.greeneteck.com) loads as a static page. The dashed path shows the separate counter request in the live build. The maintenance build omits that request.

See the [counter checks](counter-security.md) and [CloudFront Free plan runbook](cloudfront-free-plan.md) for rollout and rollback steps.

## Follow a visit

```mermaid
flowchart LR
    B["Visitor's browser"] -->|DNS lookup| DNS["Route 53"]
    DNS -->|A alias for CloudFront| B
    B -->|HTTPS GET| CF["CloudFront with AWS WAF"]
    CF -->|Cache miss via OAC| S3["Private S3 bucket"]
    S3 -->|Site files| CF
    CF -->|HTML, CSS and JavaScript| B
    B -.->|POST /api/views| CF
    CF -.->|Viewer check and signed request| L["Lambda · Python 3.12"]
    L -.->|Atomic UpdateItem| D[("DynamoDB")]
    L -.->|Updated total| CF
    CF -.->|Uncached JSON| B
```

### 1. Load the page

1. **Route 53** answers the DNS lookup for `resume.greeneteck.com` using an A alias to the distribution. The browser then connects directly to CloudFront.
2. **CloudFront** accepts HTTPS requests using an existing ACM wildcard certificate. AWS WAF evaluates a site-wide rate rule before delivery. The default behavior allows `GET` and `HEAD`, enables compression and uses `index.html` for the root path.
3. **S3** holds the static files. On a cache miss, CloudFront uses Origin Access Control (OAC) to request the object from the bucket’s regional REST endpoint. The bucket blocks public access and grants the distribution read access to `index.html` and `releases/*`. A cache hit skips the origin request.
4. **Download résumé** requests a versioned PDF through the same distribution. The browser downloads it only on request. The seven external links open in new tabs, while section links stay on the page.

### 2. Count the page view

1. The [live client](../Resume_Project/counter.js) sends an empty POST to the same domain. The [viewer function](../infra/counter-guard.js) checks the method, path, origin and request headers.
2. CloudFront signs the request to the IAM-protected function URL using Origin Access Control. The [Python handler](../infra/lambda/func.py) atomically adds one to `views` on the item with string key `id = "1"`.
3. The returned total is uncached. A failure leaves the static page readable. A successful refresh counts another view.

## Interactive walkthrough

![Interactive AWS diagram with separate paths for loading the portfolio and counting the page view](screenshots/aws-walkthrough.jpg)

In the [local preview](../README.md#run-the-preview-locally), select any service for an explanation or choose **Trace a visit** to step through both paths. The walkthrough explains the signed counter path. The preview’s own counter uses `localStorage` and stays in that browser.

## Account security and audit logs

Website visits and account activity have separate paths. The counter records a total in DynamoDB. CloudTrail records AWS management events, including administrative changes to the infrastructure. The trail excludes S3 object-level data events.

```mermaid
flowchart TD
    A["AWS management events"] --> T["Multi-Region CloudTrail"]
    T -->|Logs and signed digests| S["Private audit bucket in us-east-1"]
    S -->|Two lifecycle rules| X["Expire after 365 days"]
    T -->|Regional events| E["EventBridge default bus"]
    E --> R["Root console sign-in attempts"]
    E --> C["30 selected root operations"]
    R --> N["Regional SNS topic"]
    C --> N
    N -->|Confirmed subscription| M["Security mailbox"]
```

**Audit history.** The [management trail](../account-security/trail.tf) includes global services and all enabled Regions. Its bucket is separate from the website bucket. The delivery policy restricts writes to this trail and account. Independent lifecycle rules cover the event logs and signed integrity digests. A successful integrity check verifies the files referenced by the digest for that interval.

**Email alerts.** Each of `us-east-1`, `us-east-2` and `us-west-2` runs the [same two rules](../account-security/regional/main.tf). Both require the configured account and a root identity. Only those rules can assume the regional role, which can publish only to its local SNS topic. Input transformers include selected fields such as the event ID, time and MFA details. An event outside those Regions can be logged without generating an email.

The [SECURITY alternate contact](../account-security/main.tf) gives AWS a separate way to reach the owner. It uses the same mailbox as the three SNS subscriptions. The [Phase 4 guide](phase-4-security.md) lists the operations, sample messages, retention policy and recovery steps.

## What Terraform owns

The portfolio and account security roots use [independent S3 state keys and native locks](remote-state.md). The dedicated bucket uses versioning and retains superseded versions for 90 days. Its bootstrap root keeps separate local state. A fresh clone contains configuration, dependency locks and synthetic tests. Keep backend settings, inputs, state, saved plans and backups private.

| Root | Scope | Mock tests |
| --- | --- | --- |
| [`infra/`](../infra/) | Portfolio delivery, signed counter, WAF and CloudFront Free enrollment | [8 rollout tests](../infra/tests/counter.tftest.hcl) |
| [`account-security/`](../account-security/) | One alternate contact, five audit resources and eight alert resources in each of three Regions | [5 security tests](../account-security/tests/alerts.tftest.hcl) |
| [`state-bootstrap/`](../state-bootstrap/) | Private state bucket and six safeguards, managed independently from the two remote roots | [4 bucket tests](../state-bootstrap/tests/bucket.tftest.hcl) |

### Portfolio resource inventory

The portfolio [AWS provider](../infra/provider.tf) uses `us-east-1`. This inventory includes the [nine original imports](terraform-migration.md) and the controls added after migration.

| Configuration | Managed resources | Scope |
| --- | --- | --- |
| [DNS](../infra/route53.tf) | `aws_route53_record.website` | Only the résumé A alias in the shared public zone |
| [Delivery](../infra/cloudfront.tf) | `aws_cloudfront_distribution.website` | Origin, cache behavior, domain alias and TLS settings |
| [Storage](../infra/s3.tf) | `aws_s3_bucket.website` | Bucket and tags. Site uploads are separate from Terraform |
| [Origin restrictions](../infra/origin-security.tf) | Bucket policy and four public access blocks | CloudFront reads only `index.html` and `releases/*` through the origin policy |
| [Legacy endpoint](../infra/legacy-url.tf) | `aws_lambda_function_url.legacy` | Requires IAM. Separate from the active visitor counter |
| [Compute](../infra/main.tf) | `aws_lambda_function.myfunc` and `aws_lambda_function_url.url1` | Python handler, deployment package reference and IAM-protected endpoint |
| [Data](../infra/dynamodb.tf) | `aws_dynamodb_table.visitors` | Table schema and provisioned capacity of one read unit and one write unit. The application owns the item |
| [Execution permissions](../infra/main.tf) | `aws_iam_role.iam_for_lambda`, `aws_iam_policy.iam_policy_for_resume_project` and `aws_iam_role_policy_attachment.attach_iam_policy_to_iam_role` | Role, custom policy and its attachment |
| [Counter access](../infra/counter.tf) | Two Lambda permissions, a viewer function and a dedicated origin access control | Signed CloudFront access for the portfolio distribution |
| [WAF](../infra/counter.tf) and [Free enrollment](../infra/free-plan.tf) | Dedicated web ACL and CloudFormation subscription stack | Stage-dependent resources for this distribution |

The domain registration, hosted zone, other DNS records, wildcard certificate and S3 OAC remain outside this Terraform configuration. The [origin security rollout](phase-3-security.md) adopted the bucket policy, public access block and legacy function URL. The existing checkout supplies `site_zone_id`, `site_s3_oac_id` and `site_certificate_arn` from the ignored `infra/site.auto.tfvars.json`. Keep that file with the private state backups. Tests use synthetic values.

## Publishing and access

The [GitHub Actions workflow](../.github/workflows/front-end-cicd.yml) separates checks from production publishing. The same checks run for pull requests, pushes to `main` and `v2`, and manual releases.

```mermaid
flowchart TD
    A["Pull request or branch push"] --> C["Counter, browser and release tests"]
    B["Manual run on main"] --> C
    C --> I["Portfolio Terraform checks"]
    I --> S["Account security Terraform checks"]
    S --> T["State bucket safeguard tests"]
    T -->|Pull request or push| F["Checks complete"]
    T -->|Manual release| G["Check mode, domain and production environment"]
    G --> P["Verify approved PDF and obtain AWS credentials via OIDC"]
    P --> U["Upload and verify versioned assets"]
    U --> H["Replace homepage and refresh CloudFront"]
```

The **check** job uses mocked Terraform providers and synthetic inputs. It never applies infrastructure changes. For a manual run from `main`, it uploads the selected site build only after all three suites pass. The build contains the résumé link. The PDF, checkout and Terraform files stay outside the artifact.

The **publish** job requires a successful check, a manual run on `main`, an allowed mode and the exact domain confirmation. It reconstructs the approved PDF from the production environment and verifies its checksum before requesting short-lived AWS credentials. It uploads and verifies the versioned assets through CloudFront before replacing `index.html`. Finally, it invalidates and checks both homepage paths. See [release and recovery](site-release.md).

After the [zero-change import](terraform-migration.md), the rollout removed anonymous Lambda invocation and the broad DynamoDB policy on the execution role. The custom policy now limits the role to function logs and updates to the single counter key. It also serves as the role’s permissions boundary.
