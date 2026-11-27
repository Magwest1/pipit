# Signing and releases

Pipit follows Possum's release-please pipeline: Conventional Commit PR titles, a version/changelog PR, a draft release and tag, then an arm64 app signed with Developer ID, signed DMG, Apple notarization, stapling, Gatekeeper verification, DMG + ZIP + SHA256 checksums, and publication only after every step succeeds. Failed signing leaves a draft rather than publishing an unsigned release.

## One-time setup

The workflow targets GitHub environment `release`. The environment has been created; configure deployment restrictions for `main` and release tags (`v*`). Use environment protection/reviewers if desired. Manual signed dry runs should run from `main`.

Add these five environment secrets, using the same Developer ID and App Store Connect values as Possum:

| Secret | Value |
| --- | --- |
| MACOS_CERTIFICATE_P12 | Base64 Developer ID Application certificate and private key |
| MACOS_CERTIFICATE_PASSWORD | Password protecting the P12 |
| APPLE_API_KEY_P8 | Base64 App Store Connect API key |
| APPLE_API_KEY_ID | API key ID |
| APPLE_API_ISSUER | App Store Connect issuer UUID |

GitHub does not allow reading existing repository secret values back. No credentials are copied from Possum. Use the existing certificate export and API key:

```sh
scripts/setup-release-secrets.sh /path/to/DeveloperID.p12 /path/to/AuthKey_KEYID.p8
```

This script validates both credentials before uploading, reads the password interactively, and never commits credentials. Temporary keychains and notarization keys in CI are removed even when a release fails.

Release-please requires permission to open PRs. Check Settings → Actions → General → Workflow permissions → Allow GitHub Actions to create and approve pull requests. Release PR creation is enabled with the user’s explicit approval. Default Actions token permissions remain read-only. Workflow YAML already scopes write permissions to the release workflow; ordinary CI has read-only contents access.

## Flow

1. Merge reviewed feature PRs with Conventional Commit titles.
2. Release-please opens a version/changelog PR.
3. Merge that release PR; CI builds and publishes the signed, notarized release.

No automatic merging is configured.

```sh
# Signed dry run, no publication; notarized artifacts retained for seven days:
gh workflow run release.yml --repo Magwest1/pipit --ref main
# Retry an existing release tag:
gh workflow run release.yml --repo Magwest1/pipit --ref main -f tag=v0.1.0
```

The workflow checks that a release tag matches version.txt and belongs to main history. No release was published during initial implementation.

Local signing:

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/build-app.sh
```

The build signs dependencies and the OCR worker before the enclosing app, with hardened runtime and secure timestamps for Developer ID builds. No privileged helper or elevated runtime permissions are needed.
