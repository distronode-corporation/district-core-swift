# Review instructions

Failure in district-core-swift means the shared core leaks a token, runs two refreshes at once (the service treats a reused refresh token as theft), or returns one workspace's data to another, in the iOS or the macOS app. That's always Important. These are examples, not the whole list.

- A claim about behavior needs a file and a line as evidence.
- If a bug is part of a pattern, say so, so every case gets fixed.
- When the refresh coordinator (`Sources/DistrictAuthCore/TokenRefreshCoordinator*.swift`) changes, check that there is still one refresh coordinator per process.
- Read SECURITY.md and SECURITY-MODEL.md before judging anything security-shaped; they state what this repo protects.
- Skip lockfiles (but flag a new package, a changed source or integrity, or an install script in one), generated code (the l10n tables in `Sources/DistrictL10n/Generated/`), and findings that only repeat what a CI check already reports.
- Style and naming are a Nit. Report five of those at most.
