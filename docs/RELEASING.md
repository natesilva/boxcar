# Releasing Boxcar

`scripts/release.sh` builds, notarizes, and publishes a release. This document lists what the script needs and how to check the result.

## Prerequisites

- Developer ID signing identity for team `K3E5T8BDA7` in the login Keychain.
- A `notarytool` Keychain profile named `boxcar-notary`. Check with `xcrun notarytool history --keychain-profile boxcar-notary`.
- The Sparkle EdDSA private key in the login Keychain. The public key is `SUPublicEDKey` in `Boxcar/Info.plist`. Keep an offline backup. If the private key is lost, installed apps cannot accept further updates.
- `gh` authenticated for `natesilva/boxcar` (`gh auth status`).
- Push access to the Homebrew tap repository `natesilva/homebrew-tap` over SSH.
- The Sparkle tools. Xcode downloads them with the Sparkle package. Find `generate_appcast` with:

  ```sh
  find ~/Library/Developer/Xcode/DerivedData -path '*/artifacts/sparkle/Sparkle/bin/generate_appcast' -print -quit
  ```

- GitHub Pages enabled for the repository: branch `gh-pages`, folder `/ (root)`. The branch exists after the first release.

## Update feed

- Feed URL: `https://natesilva.github.io/boxcar/appcast.xml` (`SUFeedURL` in `Boxcar/Info.plist`).
- The feed file is `appcast.xml` on the `gh-pages` branch.
- Release archives are GitHub release assets. Each appcast entry points to `https://github.com/natesilva/boxcar/releases/download/v<version>/Boxcar-<version>.zip`.

## Steps

1. Raise `CURRENT_PROJECT_VERSION` (Sparkle compares this number, and it must increase on every release). Set `MARKETING_VERSION` to the new version. Both are build settings of the Boxcar target.
2. Commit and push to `main`. The release tag is created on the remote default branch.
3. Run `scripts/release.sh`. The script publishes the GitHub release before the update feed, so that the feed never points to a missing file.

## Verification

- `curl -s https://natesilva.github.io/boxcar/appcast.xml` returns the feed with an `<item>` for the new version. Pages can take a few minutes to deploy.
- The item has `sparkle:version` equal to `CURRENT_PROJECT_VERSION` and a `sparkle:edSignature` attribute.
- `brew update && brew audit --cask --online natesilva/tap/boxcar` reports no problems, and `brew info --cask natesilva/tap/boxcar` shows the new version.
- Install an older build that includes Sparkle, then choose "Check for Updates…" in Settings. The update dialog shows the new version.
