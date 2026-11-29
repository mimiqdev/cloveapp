# Agent notes (Clove)

This file is for coding agents working in this repository. The process — roles,
issue-to-PR handoff, report format, and who merges — lives in
[docs/AGENT-WORKFLOW.md](docs/AGENT-WORKFLOW.md). The plan and product scope live
in [docs/DEV-PLAN.md](docs/DEV-PLAN.md) and [docs/PRD.en.md](docs/PRD.en.md).

## Layout

```text
Clove/                    Clove app target (SwiftUI, placeholder UI for now)
CloveLab/                 CloveLab debug app target used for device verification
CloveLab/Shared/          Harness for the spikes: folder picker, report export, footer
CloveLab/Probes/<Topic>/  One folder per verification topic
CloveTests/               Hosted app unit tests for the browsing consumer
CloveUITests/             Clove UI tests: CloveSmokeTests (smoke) and CloveFlowTests (flows)
Packages/CloveCore/       Domain model, scanning, XMP, writes (local Swift package)
Packages/CloveFocusMetadata/  Vendored focusmeta subtree: camera AF metadata reading (local Swift package)
Packages/CloveImaging/    Previews, RAW decoding, image features (local Swift package)
Packages/CloveLabKit/     Lab report tooling plus one module per verification topic
Config/Shared.xcconfig    Shared build settings; includes Local.xcconfig if present
Config/Local.xcconfig     Local development team, gitignored, never committed
Config/TestFlight.local.json  Local signing config for the release script, gitignored
design/app-icon/          App Icon SVG and layered source assets
scripts/                  Project generation, simulator test runner, fixture and release tooling
scripts/ci/               Helpers for the GitHub Actions workflow (merge main, runner facts, mise, UI test sharding)
.github/workflows/        verify.yml, the CI gate
project.yml               XcodeGen definition; Clove.xcodeproj is generated, not committed
mise.toml / mise.lock     Pinned tools and project tasks
```

## Tasks

Run project commands with `mise run <task>`; `mise install` installs the pinned
XcodeGen. Every task is listed here.

| Task | What it does | When to run |
| --- | --- | --- |
| `mise run generate` | Runs `scripts/generate-xcodeproj.sh` (`xcodegen generate`) and writes `Clove.xcodeproj`. | After changing `project.yml`, adding sources, or changing packages. |
| `mise run lint` | `swift format lint --strict` over `Clove`, `CloveLab`, `CloveTests`, `CloveUITests`, and `Packages`. | Before every commit. |
| `mise run format` | The same swift-format rules, applied in place. | To fix lint findings. |
| `mise run test-fixtures` | `scripts/test_fixtures.py`: fixture tooling tests, logic only, no network. | After changing anything under `fixtures/` or the fixture scripts. |
| `mise run test-release` | `scripts/test_release_testflight.py`: TestFlight release script tests, logic only, no network, no signing. | After changing the release script or its config. |
| `mise run release` | `scripts/release-testflight.py`: archives, signs, validates, and with `--upload` uploads one app to TestFlight (`docs/release.md`). | To check a TestFlight build; the supervisor uploads after merge. |
| `mise run fixtures-fetch` | `scripts/fetch-fixtures`: downloads and verifies the pinned fixtures into the shared cache (`docs/fixtures.md`). | Once per machine, and after `fixtures/manifest.json` changes. |
| `mise run fixtures-sets` | Runs `fixtures-fetch`, then `scripts/make-fixture-sets` to rebuild the standard test folders in the cache. | Before tests that read the fixture sets. |
| `mise run test-core` | `swift test --package-path Packages/CloveCore`. | While editing `CloveCore`; runs on macOS, no simulator. |
| `mise run test-focusmeta` | `swift test --package-path Packages/CloveFocusMetadata`: the vendored focusmeta suite. Its private-sample tests skip when their directory is unset. | While editing `Packages/CloveFocusMetadata` or pulling a new subtree; CI does not run it (the CloveImaging bridge tests cover the integration). |
| `mise run test-imaging` | `swift test --package-path Packages/CloveImaging`. | While editing `CloveImaging`; runs on macOS, no simulator. |
| `mise run test-lab` | `swift test --package-path Packages/CloveLabKit`: the lab harness and probe test targets. Fixture tests skip when a set is missing. | While editing `Packages/CloveLabKit`; runs on macOS, no simulator. CI does not run it. |
| `mise run build-tests` | `xcodebuild build-for-testing` for the `Clove` scheme: the app plus `CloveTests` and `CloveUITests`, iOS Simulator, no signing. | Part of `check`; also run for you by `smoke` and `ui-flows`. |
| `mise run build-lab` | `xcodebuild build` for the `CloveLab` scheme, iOS Simulator, no signing. | After changing `CloveLab/` or a package the lab links. CI does not run it. |
| `mise run build` | `build-tests`, then `build-lab`. | To build both apps without testing. |
| `mise run smoke` | `build-tests`, then `scripts/smoke.sh smoke`: a throwaway simulator runs `CloveTests` and the one smoke UI test (`CloveSmokeTests`) with `xcodebuild test-without-building`, and is deleted on exit. | When a change touches what `CloveTests` or the smoke test covers; nightly in CI. |
| `mise run ui-flows` | `build-tests`, then `scripts/smoke.sh flows`: the long UI flow tests (`CloveFlowTests`) on their own throwaway simulator. | After changing a flow or a flow test. |
| `mise run check` | `generate`, `lint`, `test-core`, `test-imaging`, `build-tests`, in order, stopping at the first failure. No simulator. | On every change and fix round. |
| `mise run verify` | Everything `check` runs, plus `test-fixtures`, `test-release`, `test-lab`, `build-lab`, then `scripts/smoke.sh all`: the app unit, smoke and flow tests on one simulator. The Clove app is compiled once. | The full local gate, including the lab, which CI does not run. |

### When to run what

- On every change and fix round: `mise run check`. It runs no simulator; the
  app unit tests and the UI tests run nightly in CI.
- A change to a UI flow, or a new or changed app or UI test, runs only those
  tests: `scripts/smoke.sh flows -only-testing:CloveUITests/CloveFlowTests/<test>`
  (or `smoke` with `-only-testing:CloveTests/<suite>`).
- A change under `CloveLab/` or `Packages/CloveLabKit/` adds `mise run test-lab`
  (and `mise run build-lab` for app code). CI never tests or builds the lab, so
  these are its only checks.
- A change under `Packages/CloveFocusMetadata/` (including a subtree pull) adds
  `mise run test-focusmeta`; CI runs only the CloveImaging bridge tests over it.
- A change to the fixture scripts or `fixtures/` adds `mise run test-fixtures`;
  a change to the release script or its config adds `mise run test-release`.
- The full gate runs in CI nightly and by hand, without the lab.
  `mise run verify` runs the whole gate, lab included, on the Mac.

## Continuous integration

- `.github/workflows/verify.yml` runs a quick check on every pull request
  against `main`: the script tests, lint, the CloveCore and CloveImaging tests,
  and a build of Clove for testing, with no simulator. The full suite adds
  `scripts/smoke.sh smoke` and 4 parallel `ui-flows` shards; it runs nightly on
  `main` (19:00 UTC) and by hand (`workflow_dispatch`, with an optional pull
  request number). It checks out the pull request's head, merges the latest
  `main` into it with `scripts/ci/merge-main.sh`, and prints the head, main and
  merge SHAs. It never tests `refs/pull/N/merge`.
- Clove Lab is not in CI. Its tests and build run locally only, with
  `mise run test-lab` and `mise run build-lab`, when lab code changes: the lab
  links no product package and changes rarely.
- Jobs: the Python script tests on `ubuntu-latest`; lint and the package tests
  on one standard `xcode-27` runner; the Clove test build and (full only)
  `scripts/smoke.sh smoke` (`CloveTests` and `CloveSmokeTests`) on another;
  and on full runs only, 4 parallel `xcode-27` `ui-flows` shards that each
  build for testing and run their deterministic round-robin shard of
  `CloveUITests` (excluding `CloveSmokeTests`, selected by
  `scripts/ci/ui-test-shard.py`) via `scripts/smoke.sh flows`. A new
  simulator's first boot takes about 7 minutes there, so sharding across
  parallel runners keeps full runs under the job timeout. All macOS jobs
  select Xcode 27.2
  and start with `scripts/ci/runner-facts.sh`, which fails if Xcode 27.2 or an
  iOS 27 simulator runtime is missing.
- The fixture downloads are cached on the hash of `fixtures/manifest.json`.
  `mise run fixtures-sets` builds every set before the package tests, so the
  fixture tests run instead of skipping.
- CloveCore and CloveImaging tests run in parallel in CI, including on the
  3-core runner. Test-side gate waits suspend. Synchronous write transactions,
  image decoding, feature work and cache I/O use Dispatch executors or queue hops
  instead of cooperative-pool threads
  ([#146](https://github.com/mimiqdev/cloveapp/issues/146)). Tests that call system
  image frameworks directly also use Dispatch executors. Local package tasks use
  parallel execution by default.
- **`verify`** is the last job, which passes when every required job passed
  (`ui-flows` is skipped on pull requests and required on full runs). No merge
  waits for the full suite or any simulator test
  (`docs/AGENT-WORKFLOW.md`, "Merge"). A failed nightly run becomes an issue
  and is fixed next.
- No secrets, no signing, read-only `contents` permission, `pull_request` only.
  On failure or cancellation the logs and `.xcresult` bundles are uploaded for
  7 days; they hold only build and test output.
- To run the full suite on a pull request merged with today's `main`, run the
  workflow by hand with its number: `gh workflow run verify.yml -f pr=<number>`.
  A manual run uses `main`'s workflow file. To test a pull request's own
  change to `verify.yml`, add `--ref <branch>`.
- Only GitHub's own actions are used. Any other action needs a decision record
  in `docs/decisions/` and a full commit SHA pin.

## Conventions

- Name code by what it does, never by a stage of the development plan. Plan IDs
  (S1–S7, M0–M6, G1–G3, C7, I2, T0.1) and words such as "wave", "part 1", or
  "spike" belong in docs, issues, branches, PR titles, and commit messages, not
  file or folder names, modules, types, test names, environment variables,
  compile flags, or accessibility identifiers. Keep the documented report IDs,
  export file names, checklist labels, and lab XMP namespace stable.
- Logic leaving the lab is rewritten into `CloveCore` or `CloveImaging` under a
  domain name with its own tests. `Clove` never depends on `CloveLabKit`.
- Swift 6 language mode with complete strict concurrency checking. Fix
  concurrency warnings rather than weakening the build settings.
- The packages use Swift Testing (`import Testing`, `#expect`). App targets use
  SwiftUI; the UI test target uses XCTest.
- No third-party dependencies without a decision record in `docs/decisions/`.
- Behavior, visual design, flows, and copy follow the live Figma file
  (`Clove — Native concept`, `xJcgQ7FziNyPM7UToZvkmq`) and GitHub issues,
  which take precedence over the PRD's screen descriptions.
- Keep the generated project out of git. Never edit `Clove.xcodeproj` by hand;
  change `project.yml` and regenerate.
- `Clove.xcodeproj` and build products are gitignored, so `git status` must stay
  clean after `mise run verify`.

## Keep it simple

- The files are the only truth: the photos, their XMP sidecars, and Clove's own
  store for standalone JPEG/HIF marks. Clove keeps no status that has to be
  kept in sync with them. In-memory state is for speed (preview caches, held
  renders) or for what the person is doing right now (a mark shown before its
  write finishes), and nothing else.
- When storage fails, fail plainly: stop, say so once, and read the files
  again. Never add carry-over, retries, conflict states or persisted pending
  status.
- Before you add a state, a branch or a recovery path, ask three questions.
  Do we need it? Will this case really happen in real use? If we just fail,
  does the person lose something they would notice? If the answers are no,
  leave it out.
- This applies to issues and reviews too. Question the design before fixing
  edge cases inside it. A bug in machinery nobody needs is fixed by deleting
  the machinery.

## Build output and simulators

- Build output goes inside the checkout: `.build/DerivedData.noindex`, passed
  with `-derivedDataPath`. The `.noindex` suffix keeps Spotlight from indexing
  build products. Do not use the default DerivedData location or `/tmp`.
- Never reuse or boot an existing simulator for automation. `scripts/smoke.sh`
  creates its own `Clove <suite> <tag>` device (`smoke`, `flows` or `all`), tags it with `CLOVE_SIM_TAG` or the
  branch name plus PID, and always deletes it with `trap` — including on failure.
  `CLOVE_SIM_DEVICE_TYPE` and `CLOVE_SIM_RUNTIME` override the defaults
  (iPhone 17 Pro on the newest installed iOS runtime that runs it). If the UI test runner
  fails to attach before any test runs (an XCTest/simulator bootstrap failure),
  the script retries on a fresh simulator; `CLOVE_SMOKE_ATTEMPTS` changes the
  attempt count (default 4). Real assertion failures fail immediately.
- `scripts/smoke.sh` runs `xcodebuild test-without-building` on the build that
  `mise run build-tests` left in `.build/DerivedData.noindex`, so the smoke and
  flow suites share one compile of the app.

## Secrets and signing

- Nothing from `~/.config/apple/` may be printed, copied, or committed — not in
  the repository, a log, an issue, or a pull request.
- The development team lives only in gitignored `Config/Local.xcconfig`, pulled
  in by the optional `#include? "Local.xcconfig"` in `Config/Shared.xcconfig`.
  Create it from `Config/Local.xcconfig.example`. Never write a team ID into a
  tracked file.
- Builds and simulator tests need no signing setup. `mise run build-tests` and
  `mise run build-lab` pass `CODE_SIGNING_ALLOWED=NO`.

## TestFlight

- `mise run release -- --app clove|lab` archives, signs with the distribution
  certificate, exports, and validates an App Store build; add `--upload` to
  publish it to TestFlight. Full instructions, preconditions, and behavior are
  in [docs/release.md](docs/release.md).
- The config (`Config/TestFlight.local.json`, from the committed example) is
  gitignored and readable by this user only. It points at the signing files in
  `~/.config/apple/`; those never enter the checkout, a log, or a pull request.
  The script redacts key IDs, issuer IDs, passwords, and tokens from its output.
- Artifacts and logs stay in `.build/testflight/<app>/`; the temporary keychain
  and the temporary profile copy are removed on every exit path.
- Upload only when the task or the supervisor says so. Clove Lab builds go to
  the internal `Clove Lab Internal` group for device verification.
- Replace the placeholder app icons in `Clove/Assets.xcassets` and
  `CloveLab/Assets.xcassets` when the visual design lands; keep the icon setting
  and the App Store plist keys in `project.yml`.
