# AWS Cloud Resume · Titus Greene

[Live résumé](https://resume.greeneteck.com) · [AWS architecture](docs/architecture.md) · [Terraform migration](docs/terraform-migration.md)

I built my résumé on AWS, then brought the running site under Terraform management. The most interesting part was getting Terraform to leave a working Lambda function alone. A difference in how two computers packaged the same Python code was enough to trigger an update.

**Migration result** — Nine AWS resources imported. The final plan showed **0 additions, 0 changes and 0 deletions**. The site stayed in place and Lambda kept its deployed package.

## Portfolio 2.0

![Nighttime portfolio homepage with a pixel-art island, server racks and a glowing terminal](docs/screenshots/portfolio-night.jpg)

The [live site](https://resume.greeneteck.com) serves the [redesigned portfolio](portfolio-preview/) with a separate signed route for page views. Switch between day and night, then choose **Trace a visit** to follow a page request through AWS.

The other projects are drawn from my homelab. Select **3 nodes** to see how I test a Proxmox cluster, **Logs** to see where Loki fits into troubleshooting, or **Findings** to explore what I monitor with Wazuh.

![Daytime project cards showing Proxmox cluster testing, Grafana metrics and Wazuh endpoint monitoring](docs/screenshots/homelab.jpg)

## How the live site works

- **Page delivery** — Route 53 resolves `resume.greeneteck.com` to CloudFront. CloudFront serves cached files over HTTPS and uses Origin Access Control to fetch missing files from a private S3 bucket.
- **Page views** — The live browser client sends one POST to `/api/views` per page load. CloudFront signs the request. The Lambda handler requires IAM authentication at its function URL and increments the DynamoDB total atomically. The preview counts views in browser storage so testing it leaves the live count alone.
- **Infrastructure** — [Terraform](infra/) manages the site resources and the résumé DNS record. The shared hosted zone and wildcard certificate stay outside this project.

The [counter security guide](docs/counter-security.md) explains the restricted permissions and checks for enabling the client. CloudFront Free is active with a site-wide WAF rate limit. The [CloudFront Free plan runbook](docs/cloudfront-free-plan.md) covers enrollment, verification and rollback.

[Follow a request through AWS](docs/architecture.md) or [see how I resolved the Lambda ZIP difference](docs/terraform-migration.md).

The [origin security rollout](docs/phase-3-security.md) is complete.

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

The [release workflow](.github/workflows/front-end-cicd.yml) runs checks on pull requests and pushes to `v2` and `main`. Publishing requires a manual run from `main` and uses the `production` environment. The [release guide](docs/site-release.md) covers offline tests, the two site builds, OIDC setup and rollback.

Artwork sources are listed in the [badge notes](portfolio-preview/badges/SOURCES.md) and [icon credits](portfolio-preview/logos/CREDITS.md).
