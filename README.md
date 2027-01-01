# AWS Cloud Resume 2.0

**Titus Greene · Systems Reliability Engineer II**

[Live portfolio](https://resume.greeneteck.com) · [Trace a visit](https://resume.greeneteck.com/#architecture) · [Architecture guide](docs/architecture.md) · [Terraform migration](docs/terraform-migration.md)

I built a pixel-art portfolio that explains its own AWS architecture. Open **Trace a visit** to follow two requests through the system. One loads the page from a private S3 origin. The other updates a counter in DynamoDB. If the counter fails, visitors can still read the site and download my résumé.

I started with the Cloud Resume Challenge and brought the running site under Terraform. I kept the shared DNS zone separate, imported only the résumé record, and resolved a Lambda packaging mismatch. After the first nine imports, Terraform planned **zero additions, changes or deletions**.

[![Titus Greene’s portfolio with the nighttime pixel-art homelab and résumé download](docs/screenshots/portfolio-night.jpg)](https://resume.greeneteck.com)

## How this portfolio runs on AWS

[![Interactive walkthrough showing how the page loads and how the counter records a visit](docs/screenshots/aws-walkthrough.jpg)](https://resume.greeneteck.com/#architecture)

[Open the walkthrough](https://resume.greeneteck.com/#architecture) and select **Trace a visit**, or choose an individual service to see its role. The diagram below shows where CloudFront signs the counter request.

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

- **Page delivery** — Route 53 resolves the portfolio domain to CloudFront. On a cache miss, CloudFront uses Origin Access Control to read the homepage and versioned assets from [private S3 storage](docs/phase-3-security.md).
- **Counter** — [JavaScript](website/counter.js) sends one POST per page load to `/api/views`. CloudFront signs the request to the IAM-protected function URL. [Python](infra/lambda/func.py) increments the total atomically in DynamoDB. Refreshing counts another page view. [Counter security](docs/counter-security.md) covers the WAF rate limit and request checks.
- **Releases** — [GitHub Actions](.github/workflows/front-end-cicd.yml) checks each push to `main` and `v2` and each pull request. Only a manual release from `main` can publish. The protected job uses short-lived credentials through GitHub OIDC. See [publication and rollback](docs/site-release.md).
- **Operations** — [CloudTrail](docs/phase-4-security.md) records management events across enabled Regions. EventBridge and SNS report selected root activity. The portfolio and account security configurations use [separate locked S3 state keys](docs/remote-state.md).

## Mobile and homelab

<p align="center">
  <img src="docs/screenshots/phone-light.jpg" width="40%" alt="Daytime portfolio in mobile Chromium with the pixel-art island">
  <img src="docs/screenshots/phone-dark.jpg" width="40%" alt="Nighttime portfolio in mobile WebKit with the same navigation and résumé download">
</p>

I captured the desktop and mobile screenshots from the release build running locally. The dash beside **Page views** means the local session left the production counter untouched.

[Explore the homelab](https://resume.greeneteck.com/#homelab) and select **3 nodes**, **Logs** or **Findings** to see how I test a Proxmox cluster, troubleshoot services with Loki and monitor endpoints with Wazuh.

[![Proxmox, observability and Wazuh project controls](docs/screenshots/homelab.jpg)](https://resume.greeneteck.com/#homelab)

## What I learned during migration

Terraform proposed updating Lambda even though the Python logic was unchanged. The archives differed in line endings and file permissions. After pinning both and reconciling the imported metadata, the ZIP matched the deployed package and the function stayed in place. [Read the migration notes](docs/terraform-migration.md#why-lambda-still-showed-a-change).

## What the checks cover

**main** [![Latest push checks on main](https://github.com/titus113198/aws-cloud-resume/actions/workflows/front-end-cicd.yml/badge.svg?branch=main&event=push)](https://github.com/titus113198/aws-cloud-resume/actions/workflows/front-end-cicd.yml?query=branch%3Amain+event%3Apush)
· **v2** [![Latest push checks on v2](https://github.com/titus113198/aws-cloud-resume/actions/workflows/front-end-cicd.yml/badge.svg?branch=v2&event=push)](https://github.com/titus113198/aws-cloud-resume/actions/workflows/front-end-cicd.yml?query=branch%3Av2+event%3Apush)

The badges show the latest **push checks** for each branch. The [workflow](.github/workflows/front-end-cicd.yml) tests the counter, both release modes and the preview in Chromium and WebKit. It also checks formatting, initializes locked providers, validates each Terraform configuration and runs its tests with mocked providers.

| Terraform configuration | Test coverage |
| --- | --- |
| [Portfolio](infra/) | [Eight tests](infra/tests/counter.tftest.hcl) cover private delivery, counter access, CloudFront Free enrollment and rollback. |
| [Account security](account-security/) | [Five tests](account-security/tests/alerts.tftest.hcl) cover the trail, log retention, contact validation, alert rules and publishing permissions. |
| [State bucket](state-bootstrap/) | [Four tests](state-bootstrap/tests/bucket.tftest.hcl) check bucket safeguards, history, access and administrator identity. |

The tests run with synthetic inputs and no AWS credentials. [Run the checks locally](docs/portfolio-testing.md#terraform-checks).

## Run the preview locally

With Python 3 on macOS or Linux, run the following from the repository root. It serves a temporary copy of the site on localhost, keeping private inputs and repository metadata outside the server. The preview counts views in browser storage.

```sh
preview_dir="$(mktemp -d)"
cp -R website/*.html website/*.css website/*.js website/images website/logos "$preview_dir/"
if [ -f website/TG-AWS.pdf ]; then
  cp website/TG-AWS.pdf "$preview_dir/"
fi
python3 -m http.server 8348 --bind 127.0.0.1 --directory "$preview_dir"
```

Open [the local preview](http://127.0.0.1:8348/) and stop it with Ctrl+C. No AWS credentials or build step are required. The download button expects an ignored local file at `website/TG-AWS.pdf`. For the current PDF, use the [live portfolio](https://resume.greeneteck.com). The protected production job verifies and adds the PDF during publication.

The [preview test report](docs/portfolio-testing.md#performance-pass) covers mobile layouts, accessibility, loading times and the pixel-art animation.

Artwork sources are listed in the [badge notes](website/badges/SOURCES.md) and [icon credits](website/logos/CREDITS.md).
