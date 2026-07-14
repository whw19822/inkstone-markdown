# Inkstone release guide

Inkstone has one release metadata source: `scripts/release_config.sh`. Update
`INKSTONE_VERSION` and `INKSTONE_BUILD_NUMBER` there, then move the relevant
`CHANGELOG.md` entries out of `Unreleased` before tagging a release.

## Local release rehearsal

This creates an ad-hoc-signed app, a compressed DMG, a SHA-256 checksum, and a JSON
release manifest. It does not contact Apple and is not suitable for public distribution.

```bash
INKSTONE_REQUIRE_CLEAN=0 ./scripts/release.sh
```

Artifacts are written to `dist/`. Validate the packaged app manually by mounting the
DMG, copying Inkstone to Applications, opening several Markdown files, saving a copy,
and exercising HTML/PDF export.

## Developer ID and notarization

Public releases require an active Apple Developer Program membership, a locally
installed `Developer ID Application` certificate, and App Store Connect notarization
credentials. Store the credentials in the login keychain once:

```bash
xcrun notarytool store-credentials inkstone-notary \
  --apple-id "APPLE_ID" \
  --team-id "TEAM_ID" \
  --password "APP_SPECIFIC_PASSWORD"
```

Then create an official release from a clean, committed tree:

```bash
export INKSTONE_SIGNING_IDENTITY="Developer ID Application: YOUR NAME (TEAM_ID)"
export INKSTONE_NOTARY_PROFILE="inkstone-notary"
INKSTONE_REQUIRE_CLEAN=1 ./scripts/release.sh
```

The script applies the hardened runtime, signs the app and DMG, submits the DMG to
Apple, waits for the result, staples the ticket, verifies the disk image, and writes
the checksum and release manifest. It does not print or persist credentials.

## Release checklist

1. Update the version/build in `scripts/release_config.sh` and finalize `CHANGELOG.md`.
2. Run `./scripts/run_regressions.sh` and a compatible-SDK release build:

   ```bash
   INKSTONE_SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
     swift build -c release --disable-sandbox --build-system native
   ```
3. Run the signed/notarized release command above from a clean commit.
4. Install from the DMG on a different Mac and verify Gatekeeper acceptance.
5. Publish the DMG, `.sha256`, release manifest, and matching release notes together.
6. Tag the exact release commit (`vMAJOR.MINOR.PATCH`) only after verification.

## Diagnostics and update readiness

For a support request, create a privacy-safe archive with:

```bash
./scripts/collect_diagnostics.sh /Applications/Inkstone.app
```

The default report includes only OS, version, architecture, and signing status. It
does not collect document names, paths, contents, or crash logs.

`ReleaseReadiness.swift` decodes the generated manifest and evaluates version/build,
minimum macOS compatibility, and SHA-256 presence. No update server or feed is
hard-coded. Before enabling in-app updates, choose a trusted HTTPS host, publish an
immutable artifact URL in the manifest, verify the downloaded checksum, and add a
signed-manifest policy. Until then, the project is update-ready but does not claim to
have automatic updates.
