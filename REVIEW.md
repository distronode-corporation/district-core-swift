# Review instructions

Failure in district-core-swift means the shared core leaks a token, runs two refreshes at once (the service treats a reused refresh token as theft), or returns one workspace's data to another, in both the iOS and macOS apps at once. That's always Important.

- A claim about behavior needs a file and a line as evidence.
- If a bug is part of a pattern, say so, so every case gets fixed.
- When the refresh coordinator (`Sources/DistrictAuthCore/TokenRefreshCoordinator.swift`) changes, check that there is still one refresh coordinator per process.
- Read SECURITY.md before judging anything security-shaped; it states what this repo protects.
- Skip lockfiles, generated code (the l10n tables in `Sources/DistrictL10n/Generated/`), and anything CI already checks.
- Style and naming are a Nit. Report five of those at most.
