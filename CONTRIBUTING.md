# Contributing to Shards & Silver

## Everyday changes

Use GitButler and a short-lived branch such as `feat/lan-table`, `fix/touch-cancel` or `refactor/physics`. Keep one playable version on one short-lived branch. Push follow-up fixes to the same pull request while players try the build. The only long-lived development branch is `main`. Write commit messages in the form `type(scope): description`.

Leave SDKs, build products, signing teams, certificates, device identifiers and private configuration out of commits.

1. Run `scripts/check.sh` and [play through the affected behavior](docs/development.md#checks-and-replays).
2. Open a pull request to `main`. Describe the player experience, platforms tested and any gaps. For visuals or controls include a windowed test or renderer capture.
3. Squash merge after Apple CI, review and gameplay checks pass. Device behavior needs real device testing.

## Release archives

Create a new `release/vMAJOR.MINOR.PATCH` branch only for an approved release. Use GitButler to branch from the exact remote `main` commit that passed Apple CI. Verify the references before pushing the matching archive branch. Keep the release branch at that commit.

The [release workflow](.github/workflows/release.yml) runs on branch creation. It checks the version, branch and main commit, the latest main CI result for that commit and any existing tag or release. It repeats the tests, builds the Mac app and unsigned iPhone target, packages them and rechecks the references. GitHub CLI then creates the tag and release for the verified commit.

Release assets include checksums, the Mac executable and the iOS source project. The Mac package fetches a verified Vulkan runtime on first launch and uses a local ad hoc signature without Developer ID notarization. The iOS package excludes profiles, signing material and installable IPAs. The demo's internal version is independent of the release number.

Keep published archive branches and tags permanently. Never delete, force-push, extend or reuse them. Send fixes through a new pull request to `main` and cut a new version. Repository administrators can use rulesets to protect the archive references.
