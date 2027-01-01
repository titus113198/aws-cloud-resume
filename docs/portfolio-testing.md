# Portfolio 2.0 testing

[Project overview](../README.md) · [Workflow](../.github/workflows/front-end-cicd.yml) · [Release and recovery](site-release.md)

## Automated checks

The GitHub Actions `check` job runs on pull requests, pushes to `main` and `v2`, and manual releases. The README badges report push results by branch. The test job has read-only repository access. It uses local files, intercepted browser requests and mocked AWS services.

| Scope | What a passing check establishes |
| --- | --- |
| [Browser counter](../tests/counter.cjs) and [Lambda](../tests/test_counter.py) | The client handles responses and failures, and the Python handler updates the mocked DynamoDB table. |
| [Release builds](../tests/release.cjs) | Maintenance makes no counter request. Live makes one POST on the production hostname and shows an unavailable count on failure. Localhost leaves the live counter alone. |
| [Preview](../tests/portfolio.cjs) | Chromium and WebKit exercise 15 viewport sizes each, accessibility scans, keyboard navigation, motion preferences, storage and interactive controls. |
| [Terraform](#terraform-checks) | The portfolio, account security and state bootstrap roots pass formatting, initialization, validation and mocked tests without real account inputs or production state. |

### Résumé and link behavior

The live site includes **Download résumé**. Seven external links open in a new tab with `noopener noreferrer`. Page anchors and the résumé download stay in the current tab.

| Build | What to expect |
| --- | --- |
| [Source preview](../website/) | The button points to the ignored local `TG-AWS.pdf`. A fresh clone can test the markup without the file. |
| Default local release build | Both modes omit the download button and PDF. |
| CI with `--resume-link` | Both modes include the versioned link. Tests verify the filename, download attribute and absence of a PDF request on initial load. The artifact excludes the PDF. |
| Local rehearsal with `--with-resume` | Tests also compare the staged PDF to the local original. Use a fresh private output directory. |
| Protected publication | The publisher verifies the PDF checksum, uploads it as an attachment and compares the served bytes with the staged file. |

The offline tests do not visit external destinations or call the production API. Follow the [release guide](site-release.md#build-without-aws) to exercise the builds.

## Terraform checks

Use Terraform 1.17.3 to match CI. Run the following from the repository root. It tests the committed version in a temporary directory so ignored state, overrides and variable files stay out of the test inputs. Initialization needs access to the locked providers. The mocked tests need no AWS credentials.

```sh
(
  set -eu
  qa="$(mktemp -d)"
  git archive HEAD infra account-security state-bootstrap > "$qa/roots.tar"
  tar -xf "$qa/roots.tar" -C "$qa"
  unset AWS_PROFILE AWS_DEFAULT_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
  unset TF_DATA_DIR TF_WORKSPACE TF_VAR_contact TF_VAR_account_id TF_VAR_administrator_arn
  export AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null
  export AWS_EC2_METADATA_DISABLED=true
  for root in infra account-security state-bootstrap; do
    terraform -chdir="$qa/$root" fmt -check -recursive
    terraform -chdir="$qa/$root" init -backend=false -lockfile=readonly -input=false
    terraform -chdir="$qa/$root" validate
    terraform -chdir="$qa/$root" test
  done
)
```

Expect **8 passes** in [the portfolio suite](../infra/tests/counter.tftest.hcl), **5 passes** in [the security suite](../account-security/tests/alerts.tftest.hcl) and **4 passes** in [the state bucket suite](../state-bootstrap/tests/bucket.tftest.hcl). The security suite checks the audit trail and bucket, both retention prefixes, invalid contact rejection, regional sign-in alerts and sensitive root actions. The bootstrap tests check identity, access, encryption, versioning and lifecycle rules. Actual log integrity and email delivery require [separate AWS verification](phase-4-security.md#verification-after-changes).

## Preview browser results

The original [preview](../website/) review used isolated browser profiles with local assets. Firefox and the device emulations below were supplemental checks. The recurring workflow uses Chromium and WebKit.

| Browser | Layouts | axe-core 4.10.3 | Interaction coverage |
| --- | --- | --- | --- |
| Chromium 151 | 15 passed | 8 scans, zero reported violations | Keyboard, touch, navigation, dialog, project buttons, trace controls, motion, storage |
| WebKit 26.5 | 15 passed | 8 scans, zero reported violations | Same checks as Chromium |
| Firefox 162.0.2 | 15 passed | 6 scans, zero reported violations | Menu focus, Escape handler, project selections and animation pause/resume |

Playwright’s Firefox build timed out during startup on this Mac. A separate local test page exercised the installed Firefox in headless mode. It used scripted events for the controls. The full keyboard and touch suite ran in Chromium and WebKit.

The layout checks covered 320×568, 360×800, 375×667, 390×844, 430×932, 568×320, 768×1024, 800×900, 801×900, 844×390, 900×768, 901×768, 1024×768, 1280×720 and 1440×900 CSS pixels. No horizontal page overflow, clipped lab cards or clipped certification rows were detected. The page images decoded successfully.

The accessibility scans used axe’s available WCAG A and AA checks through 2.2 and best-practice rules. Each browser covered the light theme, dark theme and open case study at 320 and 1440 pixels. Chromium and WebKit also covered the expanded mobile menu and the animation control. The tests checked focus after closing the menu and dialog, reduced motion, saved preferences and the fallback when storage is blocked.

### Mobile touch checks

The Pixel 7, iPhone 13 and iPad (7th generation) emulation profiles all passed navigation to the AWS diagram, selection of DynamoDB, opening and closing the case study, selecting Wazuh findings and returning to the top.

These screenshots show the current local release build, with production counting disabled on localhost.

| Pixel 7 · Chromium | iPhone 13 · WebKit |
| --- | --- |
| ![Light portfolio with the résumé download and pixel-art island](screenshots/phone-light.jpg) | ![Dark portfolio with the résumé download and pixel-art island](screenshots/phone-dark.jpg) |

## Changes made during testing

- Kept the floating back-to-top control on desktop and hid it at 900 pixels and below to prevent it covering text. The sticky brand and footer link still return to the top.
- Added a keyboard skip link, moved focus to the first menu link on keyboard activation and improved focus contrast. Enlarged the case study controls.
- Grouped career details within About and moved the floating link into the footer landmark.
- Added pause and resume for the island. With reduced motion enabled, the island stays still and the extra control is hidden.

## Repeat the automated checks

Run from the repository root with Node.js and npm. This example places test dependencies in a temporary folder. The [test script](../tests/portfolio.cjs) intercepts page requests and reads local web files directly.

```sh
qa="$(mktemp -d)"
npm install --prefix "$qa" playwright@1.62.1 axe-core@4.10.3
export PLAYWRIGHT_BROWSERS_PATH="$qa/browsers"
"$qa/node_modules/.bin/playwright" install chromium-headless-shell webkit firefox
NODE_PATH="$qa/node_modules" node tests/portfolio.cjs chromium webkit
NODE_PATH="$qa/node_modules" node tests/portfolio.cjs firefox
```

The separate installed-Firefox fallback and device-profile spot checks were specific to this pass. The script runs the 15 viewport checks and the interaction suite in the named Playwright engines.

## Release layout and zoom

The release build passed automated accessibility and viewport reflow checks at 320, 390, 720 and 1440 CSS pixels in Chromium and WebKit. A separate Chromium stress test setting CSS zoom on the root element to 200% produced horizontal overflow at 320, 390 and 720 pixels. That test scales the layout inside the existing viewport and does not reproduce native browser zoom. Verify native zoom separately.

## Remaining manual checks

Check Safari on a physical iPhone and Chrome on an Android phone, including portrait and landscape. With VoiceOver or TalkBack, listen to the navigation, AWS live explanations and certification dates. Verify the page at 200% browser zoom and with enlarged system text. Automated scans alone cannot establish WCAG conformance.

On the live site, verify the PDF opens after download and the external links leave the portfolio tab available. Record the device, browser and any focus or layout issues.

## Performance pass

These historical measurements cover the image optimization pass before the glasses were added to the portrait. The local preview was measured in Chromium 151 with Pixel 7 emulation, dark mode, an empty browser cache, 80 ms simulated latency and 4 Mbps download bandwidth. Times are medians of five local runs per version. CloudFront, AWS and production network conditions were outside this test.

| Measurement | Before | After |
| --- | ---: | ---: |
| Initial resources | 545,173 bytes | 95,627 bytes |
| All page resources, including lazy images | 1,444,490 bytes | 253,645 bytes |
| Portrait | 464,688 bytes | 13,670 bytes |
| All certification badges | 899,317 bytes | 158,018 bytes |
| Browser load event | 1,350 ms | 311 ms |
| First contentful paint | 300 ms | 308 ms |
| Largest contentful paint | 300 ms | 308 ms |
| Cumulative layout shift | 0 | 0 |

Sizes count unique file contents before HTTP compression and exclude the optional PDF. The initial measurement includes requests made through 550 ms after the load event. The full measurement forces every image to decode. The biggest gain was in finishing page loading. The first visible content appeared at about the same time in both versions.

The [island renderer](../website/island.js) caches two 240 × 200 canvas layers. It rebuilds them when the theme changes. The waterfall, rack lights, terminal cursor, cloud signal, stars and fireflies keep their original 170 ms cadence. In a Chromium comparison, all 60 sampled frames for each theme matched the previous canvas pixel for pixel. Average calls to draw or clear the visible canvas dropped from 6,466 to 49 per daytime frame and from 6,810 to 167 at night. These counts exclude the initial layer build and do not measure battery consumption.

The [preview tests](../tests/portfolio.cjs) now check that animation stops offscreen and resumes on return. They also flag a full page of 300,000 bytes or more. The final preview passed Chromium and WebKit interaction checks, the three mobile emulation profiles, the separate Firefox checks and all 22 accessibility scans.

### Regenerate the images after an artwork change

The optimized WebP files are included in the preview. The [image script](../scripts/optimize-images.cjs) reads the original portrait and issuer graphics and writes only to the preview’s images directory. To regenerate them from the repository root with Node.js and npm, run the following commands.

```sh
image_tools="$(mktemp -d)"
npm install --prefix "$image_tools" sharp@0.35.6
NODE_PATH="$image_tools/node_modules" node scripts/optimize-images.cjs
```
