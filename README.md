# AWS Cloud Resume 2.0 · Titus Greene

**main** [![Latest push checks on main](https://github.com/titus113198/aws-cloud-resume/actions/workflows/front-end-cicd.yml/badge.svg?branch=main&event=push)](https://github.com/titus113198/aws-cloud-resume/actions/workflows/front-end-cicd.yml?query=branch%3Amain+event%3Apush)
· **v2** [![Latest push checks on v2](https://github.com/titus113198/aws-cloud-resume/actions/workflows/front-end-cicd.yml/badge.svg?branch=v2&event=push)](https://github.com/titus113198/aws-cloud-resume/actions/workflows/front-end-cicd.yml?query=branch%3Av2+event%3Apush)

[Live portfolio](https://resume.greeneteck.com) · [AWS architecture](docs/architecture.md) · [Terraform migration](docs/terraform-migration.md) · [Security and audit logs](docs/phase-4-security.md)

I built a pixel-art portfolio that shows how it runs. Choose **Trace a visit** to follow the page from Route 53 to CloudFront and S3, then see how a separate request updates the visitor counter. The portfolio stays readable even if the counter is unavailable.

One migration detail almost triggered an unnecessary deployment. Two machines packaged the same Python code into different ZIP files. I compared the original release with Lambda’s deployed package and [resolved the difference](docs/terraform-migration.md) before applying any changes. The first nine imports ended with a Terraform plan showing **0 additions, 0 changes and 0 deletions**.

![Nighttime portfolio homepage with a pixel-art island, server racks and a glowing terminal](docs/screenshots/portfolio-night.jpg)

Switch between day and night, download my résumé or explore the homelab projects. Select **3 nodes** to see how I test a Proxmox cluster, **Logs** to see where Loki fits into troubleshooting, or **Findings** to explore what I monitor with Wazuh.

![Daytime project cards showing Proxmox cluster testing, Grafana metrics and Wazuh endpoint monitoring](docs/screenshots/homelab.jpg)

## How the live site works

- **Page delivery** — Route 53 resolves `resume.greeneteck.com` to CloudFront. CloudFront serves cached files over HTTPS and uses Origin Access Control to fetch missing files from a private S3 bucket.
- **Page views** — The live browser client sends one POST to `/api/views` per page load. CloudFront signs the request. The Lambda handler requires IAM authentication at its function URL and increments the DynamoDB total atomically. The preview counts views in browser storage so testing it leaves the live count alone.
- **Origin security** — [The bucket policy](docs/phase-3-security.md) limits CloudFront reads to the homepage and versioned releases. The legacy Lambda URL also requires IAM authentication.

The [counter security guide](docs/counter-security.md) explains the restricted permissions and checks for enabling the client. CloudFront Free is active with a site-wide WAF rate limit. The [CloudFront Free plan runbook](docs/cloudfront-free-plan.md) covers enrollment, verification and rollback.

## How I monitor the AWS account

CloudTrail records management activity across enabled Regions in a separate private S3 bucket. Logs and signed digests expire after 365 days. EventBridge sends root sign-in attempts and selected sensitive root actions through SNS in Virginia, Ohio and Oregon. The [security diagram](docs/architecture.md#account-security-and-audit-logs) shows where the audit and email paths diverge.

## What the checks cover

The badges show the latest **push checks** for each branch. The [workflow](.github/workflows/front-end-cicd.yml) tests the counter, both release modes and the preview in Chromium and WebKit. It also checks formatting, initializes locked providers, validates each Terraform configuration and runs its tests with mocked providers.

| Terraform configuration | Test coverage |
| --- | --- |
| [Portfolio](infra/) | [Eight tests](infra/tests/counter.tftest.hcl) cover private delivery, counter access, CloudFront Free enrollment and rollback. |
| [Account security](account-security/) | [Five tests](account-security/tests/alerts.tftest.hcl) cover the trail, log retention, contact validation, alert rules and publishing permissions. |
| [State bucket](state-bootstrap/) | [Four tests](state-bootstrap/tests/bucket.tftest.hcl) check bucket safeguards, history, access and administrator identity. |

The portfolio and account security configurations use separate keys in a private, versioned S3 bucket. Terraform locks each state independently. The [remote state guide](docs/remote-state.md) covers access, verified migration results and rollback. Only the bucket bootstrap uses local state. CI uses synthetic inputs and needs no AWS credentials for these tests. [Run the checks locally](docs/portfolio-testing.md#terraform-checks).

## Run the preview locally

From the repository root on macOS or Linux, use Python 3 to serve a temporary copy of the site. The preview includes optimized copies of the portrait and badges. Copying just the web files keeps Terraform state and repository files outside the web server.

```sh
preview_dir="$(mktemp -d)"
mkdir -p "$preview_dir/portfolio-preview"
cp -R portfolio-preview/*.html portfolio-preview/*.css portfolio-preview/*.js \
  portfolio-preview/images portfolio-preview/logos "$preview_dir/portfolio-preview/"
if [ -f portfolio-preview/TG-AWS.pdf ]; then
  cp portfolio-preview/TG-AWS.pdf "$preview_dir/portfolio-preview/"
fi
python3 -m http.server 8348 --bind 127.0.0.1 --directory "$preview_dir"
```

Open [the local preview](http://127.0.0.1:8348/portfolio-preview/) and stop the server with Ctrl+C. No AWS credentials or build step are required. The download button uses the ignored local file `portfolio-preview/TG-AWS.pdf`. A fresh clone does not include the PDF. GitHub Actions checks the link in the test build and adds the verified PDF only during the protected production job.

The [preview test report](docs/portfolio-testing.md#performance-pass) covers mobile layouts, accessibility, loading times and the pixel-art animation.

## Publishing

Pull requests and pushes to `v2` and `main` run checks only. Publishing requires a manual run from `main`, a release mode and confirmation of the domain. The protected `production` job uses short-lived AWS credentials through GitHub OIDC. The [release guide](docs/site-release.md) covers the build, publication and rollback.

Artwork sources are listed in the [badge notes](portfolio-preview/badges/SOURCES.md) and [icon credits](portfolio-preview/logos/CREDITS.md).
