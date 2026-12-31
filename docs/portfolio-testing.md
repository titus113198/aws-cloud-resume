# Portfolio 2.0 preview testing

The Phase 4 pass covered the local [portfolio preview](../portfolio-preview/) on `v2`. Tests used isolated browser profiles with local assets. No test called the live counter or changed AWS resources.

## Results after fixes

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

| Pixel 7 · Chromium | iPhone 13 · WebKit |
| --- | --- |
| ![Light portfolio with island animation control](screenshots/phone-light.jpg) | ![Dark portfolio on a smaller phone viewport](screenshots/phone-dark.jpg) |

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

## Maintenance build

The release build passed automated accessibility and viewport reflow checks at 320, 390, 720 and 1440 CSS pixels in Chromium and WebKit. A separate Chromium stress test setting CSS zoom on the root element to 200% produced horizontal overflow at 320, 390 and 720 pixels. That test scales the layout inside the existing viewport and does not reproduce native browser zoom. Verify native zoom separately.

## Remaining manual checks

Check Safari on a physical iPhone and Chrome on an Android phone, including portrait and landscape. With VoiceOver or TalkBack, listen to the navigation, AWS live explanations and certification dates. Verify the page at 200% browser zoom and with enlarged system text. Automated scans alone cannot establish WCAG conformance.

The download button has since been removed. The [release checks](site-release.md) use intercepted requests. External destinations and the production API remain outside the local tests.

## Performance pass

The local preview was measured in Chromium 151 with Pixel 7 emulation, dark mode, an empty browser cache, 80 ms simulated latency and 4 Mbps download bandwidth. Times are medians of five local runs per version. CloudFront, AWS and production network conditions were outside this test.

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

The [island renderer](../portfolio-preview/island.js) caches two 240 × 200 canvas layers. It rebuilds them when the theme changes. The waterfall, rack lights, terminal cursor, cloud signal, stars and fireflies keep their original 170 ms cadence. In a Chromium comparison, all 60 sampled frames for each theme matched the previous canvas pixel for pixel. Average calls to draw or clear the visible canvas dropped from 6,466 to 49 per daytime frame and from 6,810 to 167 at night. These counts exclude the initial layer build and do not measure battery consumption.

The [preview tests](../tests/portfolio.cjs) now check that animation stops offscreen and resumes on return. They also flag a full page of 300,000 bytes or more. The final preview passed Chromium and WebKit interaction checks, the three mobile emulation profiles, the separate Firefox checks and all 22 accessibility scans.

### Regenerate the images after an artwork change

The optimized WebP files are included in the preview. The [image script](../scripts/optimize-images.cjs) reads the original portrait and issuer graphics and writes only to the preview’s images directory. To regenerate them from the repository root with Node.js and npm, run the following commands.

```sh
image_tools="$(mktemp -d)"
npm install --prefix "$image_tools" sharp@0.35.6
NODE_PATH="$image_tools/node_modules" node scripts/optimize-images.cjs
```
