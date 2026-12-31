# Portfolio release and recovery

[Project](../README.md) · [Workflow](../.github/workflows/front-end-cicd.yml) · [CloudFront rollout](cloudfront-free-plan.md)

The [production environment and publishing role](aws-access-review.md#publishing-access-in-place) are configured. Pushes run checks only. Keep the previous workflow with its destructive S3 sync out of future releases. Publish only a reviewed revision from `main`.

## Maintenance cutover

The first 2.0 release used temporary, project-specific access to publish directly to S3. The operator verified all 38 assets under `releases/ee11a40c0ca5bd2d1659/` before replacing `index.html` conditionally against its prior ETag. Both homepage paths were invalidated and verified. The build displays “Page views paused” and contains no counter client. Use the same maintenance build for a counter rollback.

## Build without AWS

Run from the repository root with Node.js 22 or newer and the [preview test dependencies](portfolio-testing.md#repeat-the-automated-checks). Use a fresh destination for each build. The builder refuses to mix in stale files.

```sh
output="$(mktemp -d)/dist"
node scripts/build-site.cjs "$output"
node tests/release.cjs "$output"
node --test tests/counter.cjs
node tests/portfolio.cjs chromium webkit
```

With no output argument, the builder and release tests use `dist/`. Only the selected build is uploaded as a workflow artifact. Its root contains `index.html` and a content-versioned `releases/` directory. The builder reads the referenced styles, scripts, WebP images and SVG icons. Default builds omit the résumé download and legacy site. The only shared legacy input is the reviewed [counter client](../Resume_Project/counter.js).

For a private download rehearsal, use a fresh output directory and pass `--with-resume` to both the builder and the release tests. This includes the ignored local `portfolio-preview/TG-AWS.pdf` as `Titus-Greene-Resume.pdf` under the versioned prefix. The tests compare its bytes and verify that initial page loads skip the PDF. GitHub Actions runs these checks with `--resume-link` and the approved SHA-256 digest. This produces the same release prefix with no PDF in the workflow artifact.

## Publishing a résumé

The protected production job reconstructs the PDF from two environment secrets, validates its SHA-256 digest before requesting AWS credentials, then uploads the PDF with an attachment filename. The workflow checks every asset through CloudFront before publishing the homepage. A missing input or digest mismatch stops publication.

To replace the PDF, review the version intended for public download. Gzip it, encode that result as a single line of Base64 and split after 40,000 characters. Store the two consecutive pieces as `RESUME_PDF_GZ_1` and `RESUME_PDF_GZ_2` in the production environment. Keep each part within GitHub’s secret size limit. Update `RESUME_SHA256` in the workflow with the SHA-256 digest of the original PDF. Keep the document and encoded parts out of Git and logs. After publication the download is public and old versioned objects are retained.

| Version | Counter behavior |
| --- | --- |
| Source preview | Browser storage only, labeled as a preview |
| `maintenance` | Shows “Page views paused” and loads no counter script |
| `live` | One empty POST to `/api/views` on `https://resume.greeneteck.com` only. Displays “Unavailable” on failure without retrying |

The offline test serves the built files inside an isolated browser. It checks every asset, successful and failed counter responses, the paused version and localhost isolation. Opening the live build on localhost leaves the total blank. Use the source preview for a local count.

## Before the first authorized release

1. Configure the GitHub [production environment](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments) with a required reviewer and a deployment branch rule allowing only `main`. Protect changes to `main` and the workflow. The manual dispatch and typed domain are enforced by the workflow. Reviewer approval depends on this separate environment setting.
2. Configure a dedicated [AWS OIDC role for GitHub Actions](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws). Match audience `sts.amazonaws.com` and the exact subject for this repository’s `production` environment. Check the repository’s actual subject format, including immutable IDs where enabled. Keep Terraform and inventory identities separate.
3. Restrict the release role to `s3:PutObject` on `tg-resume-challenge/index.html` and `tg-resume-challenge/releases/*` and `cloudfront:GetDistribution`, `cloudfront:CreateInvalidation` and `cloudfront:GetInvalidation` on the portfolio distribution. No delete access is needed. Set environment variables `AWS_DEPLOY_ROLE_ARN` and `CLOUDFRONT_DISTRIBUTION_ID` under GitHub Actions **Variables**. Retire the former access keys separately after checking for other users.
4. Retain a verified private backup of the existing homepage, assets and metadata. Confirm that the old site does not use the new release prefix. Record the approved commit and the previous working release. Do not rely on the workflow’s seven-day artifact retention as a backup.
5. Complete the AWS checks in the [migration runbook](cloudfront-free-plan.md#preflight). Confirm that the approved site revision is still the intended revision when granting environment approval.

### Publisher setup

The existing stack is `resume-github-publisher` in `us-east-1`. Check that stack first. The following instructions describe initial setup for an account without this stack.

The [publisher stack](../iam/github-site-release.yaml) is separate from the Terraform state. Inspect the GitHub provider and check that the dedicated role name is available first. Use `ProviderMode=existing` for a verified provider with the STS audience. Use `create` only if the provider is absent. If inspection is denied, stop before creating either resource. Supply the portfolio distribution ID and review a CloudFormation change set with named IAM capability. The template retains any newly created account-wide provider on stack removal.

The role checks the [GitHub claims supported by AWS](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_iam-condition-keys.html), including repository and owner IDs, workflow name, main branch and production environment. It accepts the two exact GitHub subject formats for this repository. Keep the workflow name and trust policy aligned. After verifying the stack, use its `PublisherRoleArn` output for `AWS_DEPLOY_ROLE_ARN`. This role cannot run the infrastructure migration.

## Release sequence

In GitHub Actions select **Portfolio checks and manual release**, choose `main`, select the mode and type `resume.greeneteck.com`. Run all checks again for a retry. The publish job uses the tested artifact from that run. It obtains temporary AWS credentials only after the environment gate. It never runs a Terraform apply.

- Use `maintenance` for the counter cutover. This publishes the redesign with the counter paused. Verify the homepage and assets before changing the backend.
- Follow the [Free plan migration](cloudfront-free-plan.md#migration). Confirm the active tier, Lambda URL restrictions, signing, WAF and smoke test before authorizing `live`. The workflow checks the deployed distribution, alias, S3 origin and live route configuration. It does not establish subscription status or prove a successful write.
- Assets are uploaded first under a new content-specific prefix. The homepage is uploaded last. The workflow [invalidates](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Invalidation.html) both `/` and `/index.html` and waits. Check both paths, images, navigation and the counter after propagation. Each live page load can add a view.

## Recovery

- If the asset upload fails, the existing homepage remains in place. Review the failure before starting another run.
- If HTML uploaded but invalidation failed, verify the origin version first. Retry invalidation for both entry paths and wait. A failed job can still have published the new homepage.
- For counter errors, publish the reviewed `maintenance` build first. Follow the separate [backend rollback](cloudfront-free-plan.md#rollback-and-partial-failures) only if needed. Keep the Lambda URL private.
- For a frontend regression, restore the last compatible reviewed source on `main` and dispatch the appropriate mode. For emergency recovery, an authorized operator can restore the backed-up compatible HTML and its assets, then invalidate both entry paths. The original GET counter cannot use the IAM-only URL. Keep that client disabled during recovery.
- Versioned and legacy objects are retained. Inventory old assets and any publicly reachable legacy documents separately before authorizing cleanup. Removing the download link does not revoke an existing public URL.
