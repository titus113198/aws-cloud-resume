# How the portfolio runs on AWS

[Project overview](../README.md) · [Terraform migration](terraform-migration.md)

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
3. **S3** holds the static files. On a cache miss, CloudFront uses Origin Access Control (OAC) to request the object from the bucket’s regional REST endpoint. A cache hit skips the origin request.

### 2. Count the page view

1. The [live client](../Resume_Project/counter.js) sends an empty POST to the same domain. The [viewer function](../infra/counter-guard.js) checks the method, path, origin and request headers.
2. CloudFront signs the request to the IAM-protected function URL using Origin Access Control. The [Python handler](../infra/lambda/func.py) atomically adds one to `views` on the item with string key `id = "1"`.
3. The returned total is uncached. A failure leaves the static page readable. A successful refresh counts another view.

## The walkthrough in the redesign

![Interactive AWS diagram with separate paths for loading the portfolio and counting the page view](screenshots/aws-walkthrough.jpg)

In the [local preview](../README.md#run-the-preview-locally), select any service for an explanation or choose **Trace a visit** to step through both paths. The walkthrough explains the signed counter path. The preview’s own counter uses `localStorage` and stays in that browser.

## What Terraform owns

The [AWS provider](../infra/provider.tf) uses `us-east-1`. The original nine imports are listed first. Terraform also manages the counter protections below.

| Configuration | Managed resources | Scope |
| --- | --- | --- |
| [DNS](../infra/route53.tf) | `aws_route53_record.website` | Only the résumé A alias in the shared public zone |
| [Delivery](../infra/cloudfront.tf) | `aws_cloudfront_distribution.website` | Origin, cache behavior, domain alias and TLS settings |
| [Storage](../infra/s3.tf) | `aws_s3_bucket.website` | Bucket and tags. Site uploads are separate from Terraform |
| [Origin restrictions](../infra/origin-security.tf) | Bucket policy and four public access blocks | CloudFront reads only index.html and releases/* through the origin policy |
| [Legacy endpoint](../infra/legacy-url.tf) | `aws_lambda_function_url.legacy` | Requires IAM. Separate from the active visitor counter |
| [Compute](../infra/main.tf) | `aws_lambda_function.myfunc` and `aws_lambda_function_url.url1` | Python handler, deployment package reference and IAM-protected endpoint |
| [Data](../infra/dynamodb.tf) | `aws_dynamodb_table.visitors` | Table schema and provisioned capacity of one read unit and one write unit. The application owns the item |
| [Execution permissions](../infra/main.tf) | `aws_iam_role.iam_for_lambda`, `aws_iam_policy.iam_policy_for_resume_project` and `aws_iam_role_policy_attachment.attach_iam_policy_to_iam_role` | Role, custom policy and its attachment |
| [Counter access](../infra/counter.tf) | Two Lambda permissions, a viewer function and a dedicated origin access control | Signed CloudFront access for the portfolio distribution |
| [WAF](../infra/counter.tf) and [Free enrollment](../infra/free-plan.tf) | Dedicated web ACL and CloudFormation subscription stack | Stage-dependent resources for this distribution |

The domain registration, hosted zone, other DNS records, wildcard certificate and S3 OAC remain outside this Terraform configuration. The [origin security rollout](phase-3-security.md) adopted the bucket policy, public access block and legacy function URL. The existing checkout supplies `site_zone_id`, `site_s3_oac_id` and `site_certificate_arn` from the ignored `infra/site.auto.tfvars.json`. Keep that file with the private state backups. Tests use synthetic values.

## Publishing and access

The [GitHub Actions workflow](../.github/workflows/front-end-cicd.yml) tests the preview and both builds. A manual release from `main` uploads versioned assets first, replaces only the root HTML entry point, and refreshes CloudFront. The checkout, private PDF and Terraform files stay outside the uploaded artifact. See [release and recovery](site-release.md).

After the [zero-change import](terraform-migration.md), the rollout removed anonymous Lambda invocation and the broad DynamoDB policy on the execution role. The custom policy now limits the role to function logs and updates to the single counter key. It also serves as the role’s permissions boundary.
