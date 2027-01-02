# Changelog

All notable changes to this package are recorded here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the package follows
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [9.3.1] - 2027-01-02

27 new server error messages and one workflow label, and clearer words for four that were there, in
English and French. No public API changes.

### Added

- 27 server error messages, in English and French: 19 for hosted mail (drafts, files, recipients
  and sending), four for a carrier registration (already submitted, not confirmed yet, filed but not
  updated here, and one the connected carrier account has no records of), two for a text or WhatsApp
  message whose sending is not confirmed yet, and one each for a phone that cannot be called with a
  code and a Linear connection that was changed meanwhile.
- A label for a workflow email that was not sent because the do-not-contact list could not be
  checked.

### Changed

- Three server error messages say what to do next: when no usable provider or phone number is there,
  when no account or number can send the message, and when the code for a phone is wrong (the code can
  come by call too, so the message no longer names a text).
- A workflow step that was not sent because of the do-not-contact list says so in a full sentence
  (it said "DNC").

## [9.3.0] - 2026-12-26

This version holds two fixes and one dependency update. There is no new feature and no public API
change.

### Fixed

- A list that asks for more rows twice at the same moment no longer skips a page.
  `OffsetPager.loadNext(limit:)` waits for the window already being fetched and then fetches the
  next one (#139).
- A telemetry socket that breaks is closed and released before the connection tries again, so a
  network drop or a wake from sleep no longer leaves a socket behind (#138).

### Changed

- swift-crypto is 5.4.0 (was 5.2.0) (#153). The package pins it exactly, so an app that pins
  swift-crypto itself has to move to the same version.

## [9.2.2] - 2026-12-22

A token request made while a sign-out is running waits for the sign-out to finish, and a sign-out
interrupted by the app ending is finished at the next launch. No public API changes.

### Fixed

- A token request made while a sign-out is running now waits for the sign-out and then answers
  `reauthRequired(.noSession)`. `TokenRefreshCoordinator.forget(revokingWith:)` and
  `forgetDeletedAccount()` hold the single-flight gate until their wipe is done, as
  `adopt(_:deviceId:)` does for a login.
- A sign-out interrupted by the app ending is finished at the next launch: a stored session the
  revoke outbox names is wiped and answered `reauthRequired(.noSession)` instead of refreshed,
  and a sign-out records its token before it retries an earlier entry. An outbox that cannot be
  read answers `retryLater(.storeUnavailable)`, as an unreadable session does.
- The revoke outbox keeps the entry of a session until that session is off the device: another
  token's revoke no longer replaces it, and an accepted revoke wipes the session it names before
  it drops the entry. `SignOutCoordinator.drainPendingRevoke()` does the same at launch, and a
  login made meanwhile keeps its session.
- A token that a revoke finds in the outbox and replaces there, and which the service has not
  accepted, is recorded again when the outbox is empty.
- A login made while a sign-out is still reading the stored session waits for that read, so the
  sign-out revokes the session it is ending and not the new one.
- A token request older than a login is no longer answered `reauthRequired(.noSession)` because the
  session it started for is gone. It gets the login's access token, or
  `retryLater(.sessionReplaced)`.

## [9.2.1] - 2026-12-20

Six new server error messages, five for hosted mail and one for a sending domain already
set up for hosted mail, in English and French, and a path id that is exactly `.` or `..` is
refused before any request is sent. No public API changes.

### Changed

- `contracts/i18n/api-errors.json` synced with the website: six new codes, five for hosted
  mail (`mail_not_available`, `mail_not_configured`, `mail_no_mailbox`,
  `mail_mailbox_not_ready` and `mail_attachment_too_large`) and
  `sending_domain_is_hosted_mail`, the refusal to connect a domain set up for hosted mail as
  a custom sending domain (English and French), with their generated catalog entries,
  accessors and table rows.

### Fixed

- `ApiPath.build(_:)` now refuses a segment that is exactly `.` or `..`, as it already refused
  an empty one, so such a request is not sent. Dots inside a longer segment, and
  percent-encoded dots, are unchanged. The transport failure text now reads "The request path
  could not be built (an id was empty or a dot segment)."

## [9.2.0] - 2026-12-14

A local-only sign-out for a deleted account, so its cleanup no longer revokes a rescued session
or replaces a pending revoke. Nothing public is removed or changed.

### Added

- `TokenRefreshCoordinator.forgetDeletedAccount()`: the local half of a sign-out for an account
  the service has deleted. It clears the session, the pending refresh and the rescue slot with
  no revoke and no outbox entry, even for a rescued successor, and leaves an earlier sign-out's
  pending revoke in place. A refresh still on the wire when it runs drops its successor the same
  way. Every other sign-out keeps using `forget(revokingWith:)`.

### Fixed

- Since 9.1.0, an app that cleared a deleted account with `forget()` could send a revoke for a
  rescued successor and, when that revoke was deferred, replace an earlier sign-out's pending
  revoke in the one-slot outbox. Such an app should call `forgetDeletedAccount()` instead.

## [9.1.0] - 2026-12-14

A sign-out that revokes the right credential after a refused store write, a new voice option
in the contract fixtures and swift-crypto 5.2.0. `TokenRefreshCoordinator.forget` gains an
optional `revokingWith:` parameter; its default keeps every `forget()` call compiling as
before. Nothing public is removed.

### Added

- `TokenRefreshCoordinator.forget(revokingWith:)` takes an optional `RevokeClient`. With one,
  `forget` itself revokes the live credential through the revoke outbox before the wipe,
  choosing it after the session is fenced off from refreshes. `forget()` with no argument
  behaves as before, except for the fix below.

### Fixed

- A sign-out after a rotation whose store write was refused revokes the live successor, which
  until then lived only in memory, instead of the spent predecessor still on disk.
  `SignOutCoordinator.signOut()` now calls `forget(revokingWith:)`, and `forget()` on its own
  hands such a successor to the revoke outbox before the wipe. A login that lands while that
  revoke is on the wire keeps its session: the wipe is then skipped (#97).
- A login over a session that holds such a successor revokes it.
  `TokenRefreshCoordinator.adopt(_:deviceId:)` hands it to the revoke outbox, recorded before
  the login's own write, instead of dropping it.

### Changed

- `contracts/mobile/district-persona-options.json`, `-fr.json` and
  `district-voice-studio.json` in line with the service, byte for byte: one more ElevenLabs
  voice option, Claudia (Canadian French), in the existing voice lists. Additions only: no
  field added, removed, renamed or retyped, verified by key-path comparison against 9.0.1
  (#126).
- swift-crypto is pinned `exact: "5.2.0"`, up from 5.1.2. An app that pins this package
  resolves swift-crypto 5.2.0 with it (#120).

## [9.0.1] - 2026-11-29

One new server error message in English and French, and a stricter base64url decoder. No
public API signature changes.

### Added

- CI's `repeatable` job builds the package in release twice from clean and fails unless every
  object file and module is byte for byte the same (`ci/repeatable-build.sh`). No change to
  the package itself.

### Changed

- `contracts/i18n/api-errors.json` synced with the website: one new code,
  `assurance_config_stale` (English and French), with its generated catalog entry, accessor
  and table row (#114).

### Fixed

- `Base64URL.decode` refuses any input with a character outside the base64url alphabet
  (`A-Z a-z 0-9 - _`). It used to accept `+`, `/` and `=` padding, because it handed the
  string to `Data(base64Encoded:)`, which takes the standard alphabet (#104).

## [9.0.0] - 2026-11-23

The sign-in fixes that keep a session refresh from eating a newer login, and the contract
fixtures back in step with the service. ⚠️ Major for two reasons: every `TokenStore`
conformer outside this package must implement `clearRevokePending(ifHolding:)` and
`clear(ifHolding:)` or it no longer compiles, and `RetryReason` gains a case, which breaks
an exhaustive `switch` over it.

### Changed

- `contracts/`: four fixtures refreshed from the website wire:
  `i18n/api-errors.json` (the contact-email confirmation errors, the phone-PIN
  conflict error, the two bridge-refusal residency codes, the Twilio-registration
  and toll-free-verification errors, and three fr-CA rewordings),
  `mobile/district-persona-options.json` and `-fr.json` (the engines' `inRegion`
  and `responseLengths` fields, the elevenlabs-pipeline and assemblyai-pipeline
  engines), and `mobile/district-voice-studio.json` (the Live channel's
  in-region residency flip with measured latencies). Additions and value
  updates only: no field removed, renamed or retyped, verified by key-path
  comparison against 8.6.0. The drift job flagged these; this is the fixture
  side of the release that also carries the sign-in fixes.

### Added

- `TokenStore.clearRevokePending(ifHolding:)`: clear the revoke outbox only while it holds
  the given token. A protocol requirement with no default, so no conformer can inherit the
  two-step read-then-clear the method exists to make impossible; `InMemoryTokenStore` does
  it in one step and `FreshInstallTokenStore` passes it to the store it wraps. ⚠️
  SOURCE-BREAKING for every conformer outside this package, the production keychain store
  included: both clears below must be implemented or the conformer no longer compiles, and
  each one-step compare-and-clear is atomic only if the conformer serialises all of its
  operations, an actor's isolation or a lock around every member. The keychain store is
  today a struct of synchronous calls that serialises nothing, so it must grow one.
- `TokenStore.clear(ifHolding:)`: clear the session only while it is the one holding the
  given token, a requirement with no default for the same reason, with the same two
  one-step implementations and the same source break.
- `RetryReason.sessionReplaced`: the retryable answer for an acquisition whose session was
  replaced while it was suspended, so a login can no longer read as a terminal sign-out to
  the stale caller. ⚠️ `RetryReason` gains a case, which breaks an exhaustive `switch` over
  it; a consumer that switches exhaustively must handle or default it.
- ARCHITECTURE.md (the modules, the seams the apps implement, a request end to end, and
  where state lives) and SECURITY-MODEL.md (threat model, trust boundaries, secure design
  principles and the weaknesses countered, each with its test). The README gains a quick
  start and uninstall steps, and CONTRIBUTING.md states the test rule for new
  functionality and that documentation moves with the code.
- Signed release tags. `.github/workflows/release.yml`, run by hand from `main`, checks the
  version against CHANGELOG.md and the README and the French sign-off, then creates the
  annotated `X.Y.Z` tag signed with gitsign (keyless Sigstore, under the workflow's OIDC
  identity) and pushes it. The README's "Verify a release" has the command to check a
  tag. Tags up to 8.6.0 stay unsigned.

- `contracts/i18n/api-errors.json` in line with the service, byte for byte: three contact
  email codes, `email_changed`, `no_email` and `email_unconfirmed`, generated into
  `l10n/api_errors.toml` and the `ApiErrorTable` with the website's English and French.
- Two more codes from the same contract file, for the numbers the service answers in one
  region only: `number_bridge_eu_workspaces_only` and `number_bridge_ca_workspaces_only`,
  generated into `l10n/api_errors.toml` and the `ApiErrorTable` with the website's English
  and French.
- Two codes for numbers held on Distronode's carrier account, from the same contract file:
  `registration_on_own_account` and `tfv_filed_by_distronode`, generated into
  `l10n/api_errors.toml` and the `ApiErrorTable` with the website's English and French.

### Changed

- The website's reworded French for `marketplace_cancel_refused`,
  `microsoft_landing_identity_mismatch` and `microsoft_landing_us_regional_account`,
  generated into `l10n/api_errors.toml` and the `ApiErrorTable` from the same sync.
- `member_phone_business_number` in English and French, as the website now words it: the
  number "cannot be your verified mobile" (was "cannot receive alerts").

### Fixed

- The release workflow signs the tag in gitsign's offline Rekor mode, so the signature
  carries its transparency log entry and the workflow's own `gitsign verify-tag` checks it
  without searching the log. In the default online mode that search can miss an entry made
  seconds earlier, and the release fails before the tag is pushed. Verification is as
  strict as before.

### Fixed

- A revoke acceptance clears only the outbox entry it acknowledges, so an older answer can
  no longer drop a newer token still waiting to be revoked.
- A login completing while a refresh of the outgoing session is on the wire no longer lets
  that refresh's answer through: `TokenRefreshCoordinator.adopt(_:deviceId:)` bumps the
  generation, as `forget()` does, so a rejection's clear cannot wipe the session the login
  just wrote and a success cannot overwrite it with the old session's successor. An
  acquisition the login replaces before its request is sent presents nothing either: the
  generation is rechecked once the store reads are done and again after the pending marker
  is written, so the login's token can never be presented twice and a replaced acquisition
  can neither wipe the login's session nor take its marker slot. The stale caller is
  answered `retryLater(.sessionReplaced)` rather than a terminal `.noSession` whenever the
  replacement left a session on disk, so a caller following the terminal contract cannot
  clear the login's state while the login is live; a plain sign-out still answers terminal,
  and a store that cannot say which happened answers retryable. `adopt(_:deviceId:)` also
  holds the single-flight gate until its write resolves, so a caller arriving mid-login
  latches onto the adoption rather than acquiring the outgoing session, which the
  unserialised production store would otherwise have handed it.
- A sign-out while a rotated session is being stored ends that adoption: nothing is cached
  or returned, a write that landed after the wipe is removed, and the successor goes to the
  revoke outbox.
- Undoing that adoption no longer reads the store and then clears it: a login written
  between the two kept its session in memory only.

## [8.6.0] - 2026-11-15

Timeline attachments and PDF uploads, the workspace's email identity, the AI campaign
launcher and the always-on campaign's settings, and the Studio's Integrations area.
Additive only, so a minor version. ⚠️ `EndpointID` gains four cases and `StudioArea` one,
which would break an exhaustive `switch` over either.

### Added

- Timeline attachments: `TimelineEvent.attachments` (optional) carries one
  `TimelineAttachment` (`url`, `mimeType`, `fileName`, the last two nil when the service
  cannot say) per entry of `mediaUrls`, in the same order. `mediaUrls` is unchanged.
  `ThreadEvent.attachments` carries them on both the typed and the shape-guarded path (empty
  from a service older than the key; an entry without a string `url` is skipped), and
  `TimelineAttachment.isPDF` (against the new `MediaMimeType.pdf`) tells a document
  from an image. `district-timeline.json` and
  `district-timeline-meta.json` are re-vendored with the service's new PDF row.
- PDF uploads: `MediaUploadLimits.allowedMimeTypes` gains `application/pdf` (five types),
  and the new `MediaUploadLimits.refusal(mimeType:bytes:)`, which `uploadMedia` now calls,
  refuses a file sent as a PDF whose bytes do not start `%PDF-`, as the route does. The type
  refusal names PDF (`inbox.attachment_type`, EN and fr-CA), and `inbox.attachment_not_pdf`
  is new. The 5 MB cap is unchanged.
- The workspace's email identity on `WorkspaceRepository`: `emailIdentity(workspaceId:)`
  (`GET /api/district/workspace/email-identity`, every role) answers
  `EmailIdentityResponse` (`senderName`, `replyTo`, `memberEmail`; `""` is unset), and
  `saveEmailIdentity(workspaceId:senderName:replyTo:)` (`PATCH`, `agency` and `client`)
  answers `EmailIdentitySaveResponse` (no `memberEmail`). nil leaves a value alone and `""`
  clears it; neither field, a sender name over 100 or a Reply-to over 320 UTF-16 units is
  refused without a request. Refusals keep their code and status. ⚠️ `EndpointID` gains
  `emailIdentity` and `saveEmailIdentity`.
- `StudioArea.integrations`: `/dashboard/district/studio/integrations` now resolves to the
  Studio's Integrations area instead of the browser. ⚠️ `StudioArea` gains a case; an app
  that switches over it and has no integrations screen must open the web page itself.
- The AI campaign launcher, `CampaignsRepository.launchAICampaign(workspaceId:contactIds:prompt:accountId:)`
  (`POST /api/district/calls/outbound`): the voice agent calls each contact with the prompt
  as its goal. It sends the web's body exactly (`workspaceId`, `contactIds`, `prompt` as
  written, `accountId` dropped when nil, `channel: "voice"`) and never a `from` or caller
  ID. It answers `AICampaignLaunchResponse`: `success` (the batch was processed, not that a
  call went out), per-contact `results` (`AICampaignContactResult`: `status` queued, skipped
  or failed, an unknown one kept by name, `callId`, `provider`, `accountId`, `error`,
  `code`, and `localizedMessage`) and the computed `queuedCount`. No contacts, more than 100
  or a blank prompt are refused without a request (`campaign.*`, EN and fr-CA); DNC, calling
  hours, country, billing and the five-a-minute rate limit stay the service's, answered per
  contact or as a refusal of the batch with its code. `AICampaignSkipText` gives the
  sentence for a row's code, the two carrier codes the service's error catalog lacks
  (`sinch_contact_required`, `sinch_disclosure_unsupported`) included. ⛔ The route was
  unreachable on purpose until now: `EndpointID` gains `aiCampaignLaunch`, its only
  address, in its own `TypedEndpoints.campaigns` family, and `EndpointSurfaceTests`'
  negative test is replaced by `EndpointCampaignGuardTests`, which pins that one ID
  addresses the route and that no repository but `CampaignsRepository` names it.
  `district-calls-outbound.json` is re-vendored from the service (one row per status, and
  one skip per recipient rule: `auto_dial_country_not_permitted`, `auto_dial_outside_hours`,
  `auto_dial_contact_opted_out`) and leaves `ContractManifest.unimplemented`.
- The always-on campaign's batch size and goal,
  `CampaignsRepository.saveCampaignSettings(workspaceId:sdrBatchSize:sdrCampaignGoal:)`
  (`PATCH /api/district/workspace/campaign-settings`, `agency` and `client`): nil leaves a
  value alone and is not sent, `""` clears the goal, and a batch size outside 1 to 50 is
  refused without a request (`campaign.batch_size_range`, EN and fr-CA). It answers a bare
  `{success}`, pinned by the service's new `district-campaign-settings.json`. ⛔ The on
  switch never goes there: pausing stays `WorkflowsRepository.setCampaignEnabled` on
  `campaign-status`. `EndpointID` gains `saveCampaignSettings`.
- `contracts/i18n/api-errors.json` from the service, byte for byte: nineteen
  Microsoft Marketplace codes (`checkout_marketplace_billed`, `marketplace_*`,
  `microsoft_attach_*`, `microsoft_landing_*`), generated into `l10n/api_errors.toml` and
  the `ApiErrorTable` with the website's English and French.
- `contracts/i18n/api-errors.json` in line with the service, byte for byte: one more
  Microsoft Marketplace code, `marketplace_cancel_refused`, generated into
  `l10n/api_errors.toml` and the `ApiErrorTable` with the website's English and French.

### Changed

- swift-crypto is pinned `exact: "5.1.1"`, up from 5.0.3. An app that pins this
  package resolves swift-crypto 5.1.1 with it.
- Call handling is gated against the service's new `district-call-handling.json` and
  `district-call-handling-patch.json` (one `CallHandlingResponse` for both verbs), with no
  change to the type. With the email identity's two, the fixture count is 238 (the Android
  client's count moves with it). With the campaign launcher and the campaign settings
  gated, and the six web settings fixtures (agent media, calendar disconnect, email
  domain) vendored and listed in `ContractManifest.unimplemented`, the fixture count is
  245, endpoint rows 156, typed 154.

## [8.5.0] - 2026-11-08

### Added

- Two-step verification settings (`TwoStepSettingsRepository`), each behind a fresh
  `2fa-change` proof from `NativeReauthRepository`: `enroll()` (`POST /api/auth/mfa/enroll`,
  no body) answers `MfaEnrollResponse` (the secret, its `otpauth://` URI and a QR code of it)
  and checks the proof without spending it; `confirm(totp:)` (`POST /api/auth/mfa/confirm`)
  spends it and answers `MfaConfirmResponse` with the recovery codes; `disable()`
  (`POST /api/auth/mfa/disable`, no body and no password, the proof stands in) spends it and
  answers `MfaDisableResponse`. Without a proof each answers 403 `reauth_required`, and the
  service's code is kept. A 200 that contradicts the step (`enrolled` false after confirming,
  true after disabling) is a decoding failure. ⛔ `MfaEnrollResponse` and `MfaConfirmResponse`
  redact the secret, the URI, the QR code and the recovery codes from `description`,
  `debugDescription` and the mirror. `district-mfa-enroll.json`, `district-mfa-confirm.json`
  and `district-mfa-disable.json` leave `ContractManifest.unimplemented`. Endpoint rows 145,
  typed 143. ⚠️ `EndpointID` gains three cases (`mfaEnroll`, `mfaConfirm`, `mfaDisable`);
  neither district-ios nor district-macos switches over it.
- The two-step status read, `TwoStepSettingsRepository.status()` (`GET /api/auth/mfa`, no
  proof needed), answers `MfaStatusResponse`: `enrolled`, `enrolledAt` (an ISO-8601 string,
  nil while the factor is off, read with `WireInstant.parse`), `backupCodesRemaining` and
  `canDisable` (what the website allows; an app's proof stands in for the password). Counts
  and booleans only, so nothing needs redacting. Refusals keep their code and status (401
  `unauthorized` and `session_expired`, 404 `account_not_found`), and a 200 whose `enrolled`
  disagrees with `enrolledAt` is a decoding failure. The service's new
  `district-mfa-status.json` is vendored unchanged and gated, so the fixture count is 234 (the
  Android client's count moves with it). With the setup wizard's six below, endpoint rows
  152, typed 150. ⚠️ `EndpointID` gains
  `mfaStatus`.

- The setup wizard's writes and step reads (`SetupWizardRepository`), owner only like the
  state itself: `load` and `save(steps:businessFacts:)` (`GET`/`PATCH /api/district/setup`;
  the PATCH sends step states only inside `setupProgress`, each facts section whole, and
  answers the state after the write as `DistrictSetupResponse`); `lookUp(websiteUrl:locale:)`
  (`POST setup/lookup`, a never-written `SetupLookupResponse` draft; a page it cannot read is
  422 `website_unreadable`, body `SetupLookupRefusal`); `placeTestCall(phone:)`
  (`POST setup/test-call`, the consent is recorded by the service, a 200 without `success` is
  a decoding failure); `forwardingCheck` and `startForwardingCheck(businessLine:mode:)`
  (`GET`/`POST setup/forwarding-check`, `ForwardingCheckResponse`, the POST answers 202); and
  `connections` (`GET /api/district/connections`, `ConnectionsResponse`, whose `calendar` a
  viewer does not get). `SetupStep`, `SetupStepState` and `SetupSteps.state(of:)` type the
  step vocabulary. The eight `district-setup-patch`, `-lookup`, `-lookup-unreadable`,
  `-test-call`, `district-forwarding-check`, `-start`, `district-connections` and `-viewer`
  fixtures leave `ContractManifest.unimplemented`. Endpoint rows 151, typed 149. ⚠️
  `EndpointID` gains six cases (`districtSetupPatch`, `setupLookup`, `setupTestCall`,
  `forwardingCheck`, `forwardingCheckStart`, `workspaceConnections`); neither district-ios
  nor district-macos switches over it. Buying a number, the plan and a provider's OAuth are
  not here: they charge a card or need a browser.

## [8.4.2] - 2026-11-07

### Added

- Native re-authentication and account deletion (`NativeReauthRepository`). A fresh proof for
  one `NativeReauthAction` (`delete-account` or `2fa-change`): `reauthenticate(action:code:
  codeVerifier:redirectUri:)` exchanges the re-authentication sheet's code
  (`POST /api/auth/native/reauth/sso`), and `reauthenticate(action:password:code:)` takes the
  password and, once asked (`MFA_REQUIRED`), the authenticator code
  (`POST /api/auth/native/reauth/password`). Both answer how long the proof stands, and a
  proof for another action is refused. `deleteAccount(confirmation:)`
  (`DELETE /api/auth/delete-account` with the typed email) spends a `delete-account` proof and
  answers whether vendor-held support data is still being erased. `district-native-reauth.json`
  and `district-account-delete.json` leave `ContractManifest.unimplemented`; the three
  two-factor fixtures stay there for the two-factor settings. Endpoint rows 142, typed 140.
  ⚠️ `EndpointID` gains three cases; neither district-ios nor district-macos switches over it.
  ⚠️ `deleteAccount` is the second DELETE that carries a body and the first with no query: the
  route reads the confirmation off `req.json()` and belongs to no workspace.

## [8.4.1] - 2026-11-07

### Added

- HQ by voice: `HQRepository.endVoice` (`POST hq/voice-end`, a running session stopped, only
  the minutes used counted) and `discardVoice` (`POST hq/voice-discard`, a session that never
  started: a declined notice or a failed join), both by the credential's `sessionId`, with
  `HQVoiceEndResponse` and `HQVoiceDiscardResponse`. Both are idempotent on the service and
  answer a flag. The two fixtures come from the service ahead of its release, gated.
  233 fixtures (with the 14 below); endpoint rows 139, typed 137.
  ⚠️ `EndpointID` gains two cases (`hqVoiceEnd`, `hqVoiceDiscard`); neither district-ios nor
  district-macos switches over it.

### Changed

- Contracts: the server's 14 new mobile fixtures (the rest of the setup wizard, the
  integrations read, the campaign dialer, native re-authentication, two-factor and account
  deletion), each in `ContractManifest.unimplemented`, and the error and wire catalogs
  regenerated: three error codes, four number registration categories.

## [8.4.0] - 2026-11-07

District HQ by voice, as the Windows and Linux apps have it (core-rust `hq_voice.rs`): the
four voice routes and the agent's packets. Additive only, so a minor version. ⚠️ `EndpointID`
gains five cases, which would break an exhaustive `switch` over it; neither district-ios nor
district-macos switches over `EndpointID`.

### Added

- `HQRepository.voiceToken(workspaceId:locale:history:)` (`POST hq/voice-token`,
  `HQVoiceTokenResponse`). A credential that is not an encrypted HQ room (`isJoinable`: the
  room name starts `hq_` and `e2ee.key` is non-blank) is refused as a decoding failure. The
  token, the session id and the key are left out of `description`. The history is bounded
  as the service bounds it (`HQVoiceTurn.bounded`: the last 6 non-blank turns, 500
  characters each) and left out when empty.
- `HQRepository.reportVoiceScreen(workspaceId:roomName:screen:)` (`POST hq/voice-context`,
  `HQVoiceScreen`, `HQVoiceSelection`, which drops an id the service would refuse).
- `HQRepository.voiceSettings(workspaceId:)` and `saveVoiceSettings(workspaceId:settings:)`
  (`GET` and `PUT hq/voice-settings`, `HQVoiceSettings`).
- `HQRepository.confirm(workspaceId:voiceProposal:)`, which sends the proposal's id with its
  tool and arguments, and `cancel(workspaceId:proposalId:)` (`POST hq/proposals/cancel`).
  `DistrictEndpoints.hqConfirm` takes an optional `proposalId`, absent by default.
- `HQVoicePacket.read(_:)`: the agent's `hq.proposal` packets (`HQVoiceProposal`,
  `HQVoiceResolution`), with the web client's validation; anything else is nil. `HQAgentState`,
  `HQMicMode` (`push`, else open) and the `HQVoice` constants (topics, attributes, the
  30-minute session).
- `ApiErrorCode.hqVoiceAllowanceReached` and `hqVoiceBusy`.
- The six fixtures `district-hq-voice-token.json`, `-token-allowance.json`, `-context.json`,
  `-settings.json`, `-settings-put.json` and `district-hq-proposal-cancel.json`, gated
  (217 fixtures). Endpoint rows 137, typed 135.

### Fixed

- Six wire labels with no label of their own wrote an initialism in sentence case: "Mms",
  "Sms", "Ok", "Dnc", "Http {status}" and "Missing webhook url" now read "MMS", "SMS", "OK",
  "DNC", "HTTP {status}" and "Missing webhook URL". English only; the French is unchanged.

## [8.3.0] - 2026-11-06

The Messenger and Instagram reply window, read the way the web Inbox reads it, so the apps'
composers can say when a reply is a human agent's and when the window is closed. Nothing is
removed or renamed and no existing signature changes, so this is a minor version.
⚠️ `EndpointID` gains `metaWindow`, which would break an exhaustive `switch` over it;
neither district-ios nor district-macos switches over `EndpointID` or names a case.

### Added

- `InboxRepository.metaWindow(workspaceId:channel:to:)` (`GET messages/send?workspaceId&channel&to`,
  `MetaWindowResponse`, `MetaWindow`, `MetaWindowState`). `state` is `open`, `humanAgent`
  or `closed`; any other value decodes to `unknown(_:)`, kept by name, and blocks nothing.
  `until` is when the state ends (nil when closed). A preview, never the gate: the send
  still answers 409 `messenger_window_closed`.
- `ApiErrorCode.messengerWindowClosed` (its sentence was already in `ApiErrorTable`).
- The three fixtures `district-meta-window.json`, `-human-agent.json` and `-closed.json`,
  gated (211 fixtures, 237 allowed null paths).

## [8.2.0]

App parity with the web Inbox: Messenger and Instagram threads, the server's reply options,
thread assignment, and the WhatsApp 24-hour window and templates; and live supervision
(listen in, take over, the whisper receipt).
Nothing is removed or renamed and no existing signature changes, so this is a minor version
(8.2.0).
⚠️ `EndpointID` gains five cases, which would break an exhaustive `switch` over it; neither
district-ios (1f7babb) nor district-macos (06f29b4) switches over `EndpointID` or names a
case, the question 8.1.0 and 7.0.1 judged the same way. ⚠️ `TelemetryEventType` gains
`whisperApplied`, the same question: no district-ios (bc1ef5a) or district-macos (1dc6e01)
source switches over it. ⚠️ `PushTokenMemory` gains three
requirements, each with a default implementation, so existing conformers compile unchanged.
⚠️ ONE DEFAULT CHANGES BEHAVIOUR: `InboxRepository(client:)` now sends `metaChannels=1` on
`conversations`, `timeline`, `messages/{id}` and `messages/unread-count`, so the Inbox lists
Messenger and Instagram threads and `ConversationSummary.replyTargets` follows the server's
`replyOptions`. `InboxRepository(client:options: .legacy)` keeps the old requests.

### Added

- `InboxReadOptions` (`metaChannels`, default on; `assignments`, default off; `.legacy`) and
  `InboxRepository.init(client:options:)`. The four reads above carry the flags, and the
  descriptor overloads `DistrictEndpoints.conversations(workspaceId:options:)`,
  `timeline(workspaceId:contactId:address:before:beforeId:metaChannels:)`,
  `unreadCount(workspaceId:metaChannels:)` and `messageThread(workspaceId:id:metaChannels:)`
  build them; the old descriptors are unchanged.
- `ConversationSummary.replyOptions` (`[ReplyOption]?`, `{channel, to}`),
  `ConversationSummary.assigneeEmail` and `ConversationSummary.assignedToMe`. `replyTargets`
  (and so `replyTarget`) reads `replyOptions` first when present, in the server's order, and
  skips a channel this build does not know; `[]` is no reply box. `ReplyOption.target`, and
  `MessageChannel.messenger`, `.instagram` and `.replyable`. `ThreadEventKind.messenger` and
  `.instagram`.
- `InboxRepository.assign(workspaceId:threadKey:assigneeEmail:)` (`POST
  conversations/assign`; `nil` unassigns and is sent as an explicit `null`), decoding
  `ConversationAssignResponse` and `ThreadAssignment`, and
  `DistrictEndpoints.assignConversation(workspaceId:threadKey:assigneeEmail:)`.
- `InboxRepository.whatsAppWindow(workspaceId:to:senderId:)` (`GET
  workspace/whatsapp/window`, `WhatsAppWindowResponse`, `WhatsAppWindow`),
  `whatsAppTemplates(workspaceId:senderId:)` (`GET workspace/whatsapp/templates`,
  `WhatsAppTemplatesResponse`, `WhatsAppTemplate` with `isSendable` and `filled(with:)`),
  `sendWhatsAppTemplate(workspaceId:to:senderId:template:variables:)` and
  `sendWhatsApp(workspaceId:to:body:senderId:)` (both `messages/send`), with their
  descriptors. None is retried.
- `DeviceCapability` (`.metaChannels`),
  `PushTokenRepository.init(client:memory:platform:capabilities:)` and
  `DistrictEndpoints.registerPushToken(token:kind:platform:capabilities:)`: the alert
  register declares `capabilities`, and its skip now needs the token AND the declared
  capabilities to match, so an upgrade with an unchanged APNs token still declares them once.
  `PushTokenMemory.lastRegisteredCapabilities()`, `rememberRegisteredCapabilities(_:)` and
  `forgetRegisteredCapabilities()` store them (defaults store nothing, which costs one request
  per declaring register). The old initialiser declares nothing.
- `ApiErrorCode.smsReplyNotCustomerChannel` (409 on `messages/send`),
  `.assigneeIsViewer` and `.assigneeNotMember` (400 on `conversations/assign`); all three
  were already in the `ApiErrorTable` from #50.
- `EndpointID` cases `assignConversation`, `whatsAppWindow` and `whatsAppTemplates`, typed
  from their first commit (`TypedEndpoints.inbox`).
- Live supervision. `CallsRepository.monitor(callId:platform:)` (`POST calls/token` with a
  `Call.id`, a listen-only seat, `CallMonitorResponse`) and
  `takeOver(workspaceId:callId:)` (`POST calls/{id}/takeover`, the microphone-only coach seat,
  `CallTakeoverResponse`), with `DistrictEndpoints.monitorCall(callId:platform:)` and
  `takeOverCall(callId:workspaceId:)` and the `EndpointID` cases `monitorCall` and
  `takeOverCall` (`TypedEndpoints.liveCall`, never retried). A blank token or URL is a decode
  failure. `SupervisedCallID` refuses any id carrying `_` (as core-rust's `LiveCallId` does):
  every room family has one, `meet_`/`video_` the route reads as a room, and a uuid never does. `TelemetryEventType.whisperApplied` and `TelemetryEnvelope.whisperReceipt`
  (`WhisperReceipt`, `WhisperReceipt.Reason`), with `firstWords` kept out of `description`.
  `SuperviseSession` in `DistrictCall` (`SuperviseState`, `SupervisePhase`, `SuperviseEvent`,
  `SuperviseCommand`, `SuperviseLeg`, `SuperviseProblem`): the takeover is asked for while
  still listening, a refusal leaves the person listening, a grant leaves the listen room
  before joining the coach room, hand back is leaving, and CallKit is told of every ending it
  did not perform. Every `SuperviseCommand.join(_:generation:url:token:)` carries a new
  generation, and `SuperviseEvent.engine(_:generation:_:)` must carry the one its engine was
  built with: an event from an engine the session has already left (Stop, then Listen again)
  is ignored. The endpoint total is 131 and the typed count 129.
- Live supervision's five contract fixtures, from the website
  (`district-call-monitor-token.json`, `district-call-takeover.json`,
  `district-call-whisper.json`, `telemetry-event-whisper-applied.json` and
  `telemetry-event-whisper-not-applied.json`), gated in `ImplementedFixtures+Supervise.swift`
  against the models above; `ContractManifest.expectedFixtureCount` goes 203 to 208, and the
  desktop event-set assertion counts the mobile receipts, so `whisper_applied` is no longer
  excluded. `SuperviseContractTests` reads their values.
- `CallSummary.receptionistOnCall` (feed, detail and overview rows, from the website) and
  `hasReceptionist`, which reads an absent value as `true`. `false` marks a team
  member's own softphone call: `SuperviseState.receptionistOnCall` (and
  `SuperviseSession(call:role:)`, which reads it from the row) keeps Listen and hides Whisper
  and Take over. The routes' 409 `call_has_no_receptionist` stays the fallback.
- `ApiErrorCode.callEnded` (409 from `calls/token` for a call neither in progress nor
  ringing), `.callHasNoReceptionist` (409 from the whisper and the takeover on a team
  member's own softphone call) and `.callNotInProgress`. An ended call on the whisper or the
  takeover stays `call_not_in_progress`. The two new codes are in the `ApiErrorTable` with the
  website's English and French (`contracts/i18n/api-errors.json`).
- The ten app parity fixtures from #50 leave `ContractManifest.unimplemented` and are gated
  in `ImplementedFixtures+Parity.swift`, with 26 allowed null paths
  (`AllowedExplicitNulls+Parity.swift`, total 236).

### Changed

- The French of `api_error.engine_unavailable` is the website's (« offert à cet espace de
  travail »), which `contracts/i18n/api-errors.json` already carried.
- Five French sentences shared with the website follow its fixes:
  `live_changed`, `caller_id_carrier_failed`, `caller_id_not_confirmed`,
  `caller_id_mobile_unverified` and the `quiet_hours` workflow reason.
  `contracts/i18n/api-errors.json` and `wire-vocabulary.json` are copied from the website.
- `i18n/fr-CA/signoff.json` records the maintainers' sign-off (2026-11-05) of every catalog change since
  8.1.0, the four catalogs as they were then, so the release guard passes on the tag.
  8.1.0 was tagged without renewing it, and its guard run failed.

### Fixed

- Seven French sentences the website had fixed in French alone now reach the core:
  `knowledge_url_too_large`, `knowledge_url_unsupported_type`, `member_phone_cannot_text`,
  `transfer_incomplete`, and the wire labels `disposition` `info`, `workflowActionReason`
  `fallback-failed` and `recipient-number-held`. `scripts/gen-l10n.py` kept an entry's
  French while its English was unchanged, so it never read the contract's French; it now
  takes it whenever `contracts/i18n/` carries some, unless the entry has an `fr_variant`
  (`no_sending_number` keeps the Apple word « réglages »). `ContractFrenchTests` holds
  every error code and wire value to the contract's French, read from the JSON.
- The hand-written catalogs (`core`, `countries`), which no generator reads from the
  website, were audited against it, and fifteen French strings take the website's text:
  the scheduling settings' clock examples (« 12 heures (2 h 30 p.m.) », « 24 heures
  (14 h 30) »), four notification and delivery labels, the team roles (« Agence »,
  « Client »), « Non disponible », date ranges with « au », « Aujourd'hui {clock} » and
  « Demain {clock} », « Refusé avec {code} », « Secteur d'activité » and « Vénézuéla »
  (CLDR fr-CA, which the website's dialler shows). frcheck's remaining findings on these
  catalogs are waived, each with its reason, or carry an `fr_variant`.

## [8.1.0]

The Live Activity for District AI for iPhone 3.2.0: the app hands the server each Live
Activity push token for a call, so the activity on the Lock Screen, the Dynamic Island and the
Apple Watch Smart Stack keeps updating while the app sleeps, and its push-to-start token, so a
ring can start one. Nothing is removed or renamed.
⚠️ `EndpointID` gains two cases, which would break an exhaustive `switch` over it; neither
district-ios nor district-macos switches over `EndpointID` or names any of its cases (their
sources at `main`, district-ios 2142846 and district-macos b8323d6, mention the type only in
two comments each), so this is a minor version, as 7.0.1 judged the same question.

### Added

- `DistrictEndpoints.registerLiveActivity(workspaceId:callId:token:)`
  (`POST /api/district/calls/{id}/live-activity` with `{workspaceId, token}`) and
  `CallsRepository.registerLiveActivity(workspaceId:callId:token:)`, decoding
  `SuccessResponse`. Never retried: ActivityKit hands over each rotated token, and each is
  sent once.
- `DistrictEndpoints.registerLiveActivityStartToken(workspaceId:token:)`
  (`POST /api/district/live-activity/start-token` with `{workspaceId, token}`) and
  `CallsRepository.registerLiveActivityStartToken(workspaceId:token:)`, decoding
  `SuccessResponse`: the device's push-to-start token (iOS 18), so a ring can start the call's
  activity with no app running. The token is the user's; the workspace only routes it. Never
  retried.
- `EndpointID` cases `registerLiveActivity` and `registerLiveActivityStartToken`, typed from
  their first commit (`TypedEndpoints.liveCall`). The endpoint total is 126 and the typed
  count 124.
- `contracts/mobile/district-call-live-activity.json` and
  `district-live-activity-start-token.json`, from the service's contract, gated in
  `ContractFixtureTests` (`ContractManifest.expectedFixtureCount` is 192).
- `contracts/i18n/api-errors.json` from the service (#41), with its two new codes generated
  into `l10n/api_errors.toml` and the `ApiErrorTable`: `engine_unavailable` and
  `workflow_member_push_roles_invalid`, each in English and Canadian French.

## [8.0.0]

The shared core for the Apple Watch round 2 of District AI for iPhone, iPad and Mac: a
person's decline reaches the server, a supervisor can whisper to the agent, and a
notification extension can name a message's sender. Nothing is removed or renamed, and it is a
major version because it is source-breaking (the pull request template's rule): ⚠️ three
public enums gain a case (`IncomingCallEvent.withdrawnLocally`,
`IncomingCallCommand.requestDecline`, `RingCancelReason.declined`), so an exhaustive `switch`
over the inbound command list (both apps' `IncomingCallModel`) or over a
`DesktopRingEnd.cancelled(_:)` reason (District AI for Mac's `ringStopped`) needs the new arm
when the pin moves.

### Added

- `DistrictEndpoints.declineCall(callId:workspaceId:)` (`POST /api/district/calls/{id}/decline`
  with `{workspaceId}`) and `InboundCallRepository.decline(callId:workspaceId:)`, decoding
  `SuccessResponse`. Never retried.
- `DistrictEndpoints.whisper(workspaceId:callId:text:)` (`POST /api/district/calls/whisper`
  with `{workspaceId, callId, whisper}`) and `CallsRepository.whisper(workspaceId:callId:text:)`,
  decoding `SuccessResponse`. Never retried; a refusal keeps the server's `code`.
- `DistrictEndpoints.notifyToken()` (`POST /api/auth/native/notify-token` with `{}`),
  `NotifyTokenResponse` (its token redacted from every description and the mirror) and
  `NotifyTokenRepository.mint()`.
- `DistrictEndpoints.messageSender(workspaceId:id:)` (`GET /api/district/messages/{id}/sender`),
  `MessageSenderResponse` and `InboxRepository.messageSender(workspaceId:messageId:)`, which
  answers the trimmed name, or nil for a thread with no named contact.
- `EndpointID` cases `declineCall`, `whisper`, `notifyToken` and `messageSender`, typed from
  their first commit (`TypedEndpoints.liveCall`, `TypedEndpoints.notifyRead`). The endpoint
  total is 124 and the typed count 122.
- `contracts/mobile/district-call-decline.json`, `district-message-sender.json` and
  `district-notify-token.json`, from the service's contract, gated in `ContractFixtureTests`
  (`ContractManifest.expectedFixtureCount` is 190).
- `RingCancelReason.declined`, the ring cancel the server sends once every member it rang has
  declined. Any other unknown value still reads as `withdrawn`.

### Changed

- ⛔ A person's decline is now reported (the maintainers' decision,
  2026-10-24). `IncomingCallController` appends `.requestDecline(workspace:call:)` to the
  shared ending when `.declinePressed` arrives while ringing, so the server can end the ring
  and the agent takes a message at once. A timeout, a withdrawal and a missing session still
  send nothing: the apps' `withdraw` and `endForNoSession` paths feed the new
  `.withdrawnLocally`, which ends the call exactly as `.declinePressed` did and emits no
  request. `testDecliningAndTimingOutEmitByteIdenticalCommandLists` is replaced by tests that
  pin both halves.
- Comments that said an expired ring "falls back to PSTN" now say the agent takes a message.

## [7.1.0]

The shared core for District AI for iPhone, iPad and Mac after 3.0.3. One public type is
added; nothing is removed or renamed.

### Added

- `SchedulingWallClock`, a working-hours time field's two directions: `fieldText(_:)` shows a
  stored `HH:MM` as « 9 h », « 9 h 30 » or « 17 h » in French (unchanged `09:00` in English),
  and `wireValue(_:)` turns a typed `9 h`, `9 h 30`, `9h30`, `9:30` or `09:30` into the
  zero-padded `HH:MM` the scheduler requires, or nil for garbage or a clock outside
  00:00...23:59. The apps' Edit working hours sheet showed the wire value « 09:00 » on a
  French screen. Tested in `SchedulingWallClockTests`.

## [7.0.3]

The shared core for District AI for iPhone, iPad and Mac 3.0.3. Nothing public is added,
removed or renamed.

### Changed

- `contracts/mobile/district-voice-studio.json`, `contracts/i18n/api-errors.json` and
  `contracts/i18n/wire-vocabulary.json` from the service, byte for byte: the Claude
  Haiku 5.5 brain entry, 44 new error codes (`knowledge_url_*`, `member_phone_*`,
  `transfer_*`, `workflow_*`), the portal's disposition labels, and new workflow triggers, an
  action and reason codes. Five of those reason codes (`no-devices`, `no-message`,
  `push-lookup-failed`, `push-not-delivered`, `signing-unavailable`) now have a label of their
  own in English and French, where they read as the code itself before ("No devices"). Their
  catalog entries and accessors are generated (`scripts/gen-l10n.py`), and the 61 new French
  entries are reviewed, each as the contract words it. The contract's French for the
  dispositions `booked` and `voicemail` is now « Rendez-vous pris » and « Boîte vocale », the
  words this catalog already had.
- `api_error.transfer_managed_only` says « est accessible aux espaces de travail », not
  « est offert »: frcheck's STORE-APPLE rule reads an affirmative « offert » as an offer the
  English lacks. The service's French changed to the same words, and the entry's `fr_variant`
  records why.

## [7.0.2]

### Changed

- `contracts/i18n/api-errors.json` from the service, byte for byte: the new code
  `sending_domain_provider_changed` (English and French), which the service's
  contract drift check was red on. Its catalog entry `api_error.sending_domain_provider_changed`
  and accessor are generated (`scripts/gen-l10n.py`). ⚠️ Its French is NOT the contract's
  verbatim: the contract says « les nouveaux enregistrements DNS », which frcheck's ban on
  « enregistrement » outside a denial refuses (an error, which cannot be waived), so the
  catalog says « les nouvelles entrées DNS », the words the service's French is moving to.
- `contracts/i18n/wire-vocabulary.json` and `format-vectors.json` from the service,
  byte for byte. New labels, generated into `l10n/wire.toml` with the fixture's French: the
  workflow skip reasons `email-misconfigured` (« Courriel mal configuré ») and `ses-missing`
  (« SES non configuré »; the English "SES missing" keeps the initialism in capitals, as
  District AI for Android writes it), the number status `in-use` ("Active", « Actif »), and the portal's
  headings for three research keys, `estimatedValue` "DGI Evaluation" (« Évaluation DGI »),
  `person` "Contact Profile" (« Profil du contact ») and `callerIntel` "Caller intelligence"
  (« Renseignements sur l'appelant »), which read as the key itself before.
- A length in French no longer breaks between the minutes and the seconds:
  `L10nFormat.minutesSeconds` writes « 1 min 5 s », a no-break space (U+00A0)
  between each number and its unit and between the two parts, as the format vectors now say.
  It was « 1 min 5 s ».

## [7.0.1]

Fixes found in the District AI for Mac 3.0.0 ring test (2026-10-15), and the ring cancel every
3.0.1 app reads. Nothing is removed or renamed. ⚠️ Two public enums gain a case
(`TelemetryEventType.callRingCancelled`, `DesktopRingEnd.cancelled`), so an exhaustive `switch`
over either needs the new arm; the only consumer of both is District AI for Mac, updated in
its 3.0.1, and district-ios switches over neither.

### Changed

- ⛔ The scheduling hand-off never mints UNBOUND.
  `SchedulingHandoffFlow` used to fall back to a mint with no `nonce` when leg 1 did not
  call back within the clock, failed visibly, or the state was unusable; while any build
  could do that, the server could not require the nonce. Those paths now
  end as the new `SchedulingHandoffOutcome.noCallback` and send nothing; the app shows a
  notice and the person presses again. `SchedulingHandoffClient.mint(workspaceId:next:nonce:)`
  takes a required `nonce: String`, so no caller can mint without one. The callback clock
  is 30 s (was 10 s), since running out now costs a retry rather than an unbound page.
  ⚠️ Source-breaking for an app: an exhaustive `switch` over `SchedulingHandoffOutcome`
  needs the `.noCallback` arm (district-macos and district-ios both switch over it), and
  a call to `mint` without a nonce no longer compiles (neither app calls it).

### Added

- The ring cancel (`docs/ring_cancel_contract.md` in the service repository): when a ring the
  server started ends (answered on some device, timed out, the caller hung up, or withdrawn),
  the telemetry socket carries `call_ring_cancelled` `{callId, reason}` and the Apple alert
  rows get a background push `{type: "call_ring_cancelled", workspaceId, callId, reason}`.
  - `TelemetryEventType.callRingCancelled` and `TelemetryEnvelope.ringCancelReason`.
  - `RingCancelReason` (`answered`, `timeout`, `call_ended`, `withdrawn`; any other value,
    or none, is `withdrawn`).
  - `RingCancel.parse(_:)` and `parse(userInfo:)` for the push. `PushPayload.parse` still
    drops the type: it is never tapped.
  - `DesktopRingGate` stops a ring still ringing for that call with
    `DesktopRingEnd.cancelled(reason)`. A call this device answered was cleared from the gate
    at the press, so the cancel it also receives changes nothing.
  - The contract fixture `contracts/desktop/telemetry-event-call-ring-cancelled.json`
    (14 desktop fixtures).

- `CallJoinGate` (`DistrictCall`): whether a call's join is still on its way, for the
  microphone command that must not race it. The SDK reports a room connected before it
  publishes the microphone the join asked for, and both reducers answer `.connected` with
  an unmute; an unmute reaching the SDK in that gap found no microphone publication and
  published a second track (two microphone tracks on every answered Mac call, and the
  join's own publish then timed out waiting for its first audio frame). The engine asks
  `admitsMute(_:)` before every mute command: an unmute while the join is out is dropped
  (the join publishes the microphone live), a mute waits for the join and goes through only
  if it succeeded.
- `WireLabel.knownLabel(_:_:)` (`DistrictL10n`): the vocabulary's label of a value in the
  active language, or nil when the vocabulary does not list it. For an English screen that
  shows the portal's word (`Completed`, not `completed`) and keeps an unlisted value as
  sent; a French screen keeps `label(_:_:)`.
- `TokenRefreshCoordinator.finishRefreshInFlight()`: waits for a refresh already on the
  wire, and the write of its successor, without starting one. For an app about to quit: a
  quit between the server's rotation and the store's write left the spent token on disk
  with the marker naming it, and the next launch could only report an interrupted refresh
  (the person signed out by pressing Quit). A successor the store refused earlier is
  written one last time too.

## [7.0.0] - 2026-10-14

The core of District AI 3.0 for iPhone, iPad and Mac: every sentence the core writes in
English and reviewed Canadian French. It is the three 7.0.0 betas below, and these
changes since 7.0.0-beta.3.

What 7.0.0 brings over 6.0.0:

- **Languages.** `DistrictL10n`: every sentence the core writes comes from a catalog, in
  English and reviewed Canadian French, and the app chooses which
  (`L10nRuntime.locale`). The service's error codes (`ApiErrorText`), stored values
  (`WireLabel`, 39 categories) and formats (`L10nFormat`: money, dates, times,
  durations, numbers) read as the service writes them, held to `contracts/i18n/`. English
  is byte-identical to 6.0.0.
- **Requests** send `Accept-Language`, and `ApiError.http` carries the service's error
  code (`http(status:message:code:)`); `localizedMessage` reads it in the reader's
  language.
- **Account settings**: `AccountSettingsRepository` reads the account's stored language
  and writes it (`saveLocale`).
- **Billing**: `price(cents:)` on subscriptions and invoices names the currency in French
  (`249,00 $ CA`); English stays `$249.00`.
- **Webhooks**: an editor offers the four booking events, as the web portal does, and a
  save keeps the events a webhook already has.
- **Contracts** from the service: 187 mobile fixtures.
- Breaking, for the apps: `ApiError.http` has a third value, `WireCategory` new cases,
  and several stored lists are computed; 7.0.0-beta.1 lists what the apps absorb.

### Changed

- The catalogs carry the v3.0 reviewed French.
- README: 7.0.0 is the current release and the examples pin it; the GitLab mirror and
  project page links; the contract gate's 187 fixtures.
- `scripts/check-public-hygiene.py` allows this repository's own GitLab mirror URL, and no
  other GitLab URL.
- CHANGELOG: the date of 1.0.0.
- CI checks that every catalog has its reviewed French (`l10n.py check --require fr-CA`),
  one catalog per call.

## [7.0.0-beta.3] - 2026-10-14

The service's contracts, whose French the catalogs copy verbatim, French
billing amounts that name their currency, and a webhook editor that offers only the
booking events. English is byte-identical to 7.0.0-beta.2.

### Added

- `BillingMoneyFormat.price(cents:currency:locale:)` in DistrictData, and `price(cents:)` on
  `BillingSubscription` and `BillingInvoice`, which pass their own `currency`. French names
  the currency when the service sends one (`249,00 $ CA` for `cad`, `249,00 $ US` for `usd`,
  held to `contracts/i18n/format-vectors.json`) and writes `249,00 $` when it does not.
  English is the apps' price today, `$249.00`, whatever the currency: a currency-aware
  English price is not part of v3.
- `SchedulingWebhookEvent.offered`: the four booking events a webhook editor offers, the
  web portal's `WEBHOOK_EVENTS`. `SchedulingDeveloperFormat.webhookEventsToSave(ticked:stored:)`
  sends the ticked ones in the fork's order and keeps every event the webhook already has
  that the form does not offer.

### Changed

- A webhook editor offers `booking.created`, `booking.cancelled`, `booking.rescheduled` and
  `booking.reminder` only. `recording.completed`, `transcript.ready` and `notes.ready` would
  never fire: nothing is recorded, and the fork's transcripts and notes come only from a
  recording. They stay in `SchedulingWebhookEvent` (`allCases` is still the fork's seven),
  so a webhook already subscribed to one keeps it when saved. An editor that lists
  `allCases` should list `offered`.
- `contracts/` from the service: `i18n/api-errors.json` (ten French sentences),
  `i18n/wire-vocabulary.json` (the French of funnelStage `Total Dials` and of
  deskTicketStatus) and `mobile/district-billing.json` (`currency` on every subscription and
  invoice, which the strict gate now decodes).
- The catalogs' French follows the contract's, verbatim: eleven `api_error` sentences
  (« transporteur », « prospects », « notre équipe de soutien », « demande/projet de
  soutien », « Web », « offerte »), `Total Dials` « Appels composés au total », and the
  Desk ticket statuses masculine for a « billet » (« Ouvert », « Réglé », and « Inconnu »
  for an unknown one). `api_error.no_sending_number` keeps its Apple OS word.

## [7.0.0-beta.2] - 2026-10-14

The catalogs in Canadian French, for testing French in the iOS and Mac apps, and the
scheduling formatters' French dates and times. English is byte-identical to
7.0.0-beta.1, and nothing is French until an app sets `L10nRuntime.locale`.

### Added

- `AccountSettingsResponse` (`GET /api/settings`: the profile with its stored `locale`, nil
  for "never chosen", and the first workspace's plan and region), read by the new
  `AccountSettingsRepository.loadSettings()` through `DistrictEndpoints.accountSettings()`
  and the new `EndpointID.accountSettings`. `saveLocale` now decodes the route's answer as
  `AccountSettingsSaveResponse`; its result is unchanged.
- An optional `currency` on `BillingSubscription` and `BillingInvoice`, ahead of the server
  sending it. Today's bodies omit it and decode as before.
- Twenty-one contract fixtures from the service, all gated by the strict decoder:
  number configure, release, lookup and provider status, SIP trunks, Verify, A2P and
  toll-free verification, contact blocking, account settings, and the persona options in
  French.

### Changed

- `contracts/i18n/wire-vocabulary.json` from the service: `WireCategory` has 39
  cases, up from 31 (number status, A2P campaign type and registration status, toll-free
  verification status, SIP trunk status, scheduling webhook delivery status, host roles and
  question types), with their labels. A `switch` over `WireCategory` without a `default`
  needs the new cases. No existing label changed.

- `contracts/i18n/wire-vocabulary.json` from the service: `WireCategory` has 31 cases,
  up from 11 (Desk tickets, knowledge documents, workflows, numbers, meetings, message
  delivery, contact research, billing and messaging accounts), with their labels, and
  `WireLabel.placeholder` knows `"No answer, no conversation took place."`. A `switch` over
  `WireCategory` without a `default` needs the new cases. No existing label changed, and
  an unknown value of an existing category reads as before.
- The catalogs carry their reviewed Canadian French (fr-CA, #20): 562 entries across
  `l10n/core.toml`, `countries.toml`, `api_errors.toml` and `wire.toml`, so
  `L10nRuntime.isFrenchComplete` is true. The language shown stays the app's choice
  (`L10nRuntime.locale`), and the apps keep French off.

### Fixed

- The scheduling formatters write French dates and times the way the website does
  (`contracts/i18n/format-vectors.json`), where they filled the French sentence with the
  English pieces. English output is unchanged.
  - The first of a month is `1er` (`1er août 2026`, not `1 août 2026`) in
    `SchedulingHoursFormat.formatOverrideDate`, `SchedulingBookingFormat.bookingDateTime`,
    `SchedulingOverviewSummary.bookingWhen` and `SchedulingDeveloperFormat.stamp`.
  - The developer stamp is 24-hour with no meridiem: `12 sept. 2026, 15 h 04`, and
    `9 h` on the hour, not `12 sept. 2026, 03 h 04 PM`.
  - `SchedulingClock.clock` and `SchedulingOverviewSummary.displayTime` read `9 h 05`
    and `9 h` rather than `9:05` and `9:00`, so the bookings table, the register and the
    working hours windows do too.
  - `SchedulingHoursFormat.formatOverrideDates` says the year once in a French range
    inside one year (`24 déc. à 26 déc. 2026`); it looked for the English
    `, 2026` and kept both years.
  - New: `L10nFormat.dayOfMonth(_:locale:)` and `L10nFormat.frenchClock(hour:minute:)`,
    which `L10nFormat.date` and `time` now share with them.
- `CallNarrative` treats the no-answer summary as absent in both spellings: the comma the
  LiveKit webhook writes now (`"No answer, no conversation took place."`) and the em dash
  that rows written before the change still hold. Without it, a new unanswered call showed
  the sentence as its AI summary. `WireLabel.placeholder` labels both spellings, and the
  new `WireLabel.spellings(ofPlaceholders:)` adds a placeholder's earlier spellings from
  the vocabulary's `aliases`. `CallNarrative.placeholders` has 7 members, up from 6.

## [7.0.0-beta.1] - 2026-10-13

The core's text, ready for Canadian French: every sentence the core writes comes from a
catalog. A major release (see Changed): every English string and format the core produces
is byte-identical to 6.0.0, every request carries one new header, and nothing is French
until an app sets `L10nRuntime.locale`, which no 7.x app does.

### For the apps

What the iOS and Mac apps absorb when they move to this version:

- `ApiError.http` is `http(status:message:code:)`. Constructing it without `code` still
  compiles; a pattern binding two values (`case let .http(a, b)`) needs a third, and an
  error with a code no longer equals one without.
- To show errors in the reader's language, read `localizedMessage` instead of `message`,
  and show the screen's own sentence when it is nil. `ApiError.code` and
  `ApiErrorCode.header` are new.
- `import DistrictL10n`: set `L10nRuntime.locale` at launch and whenever the device
  language changes, from `DistrictL10n.locale(fromPreferred:)`. Keep it `.en` until the
  app's 3.0 turns French on.
- `L10nFormat` (money, dates, times, durations, numbers, percentages, lists, the calendar's
  words), `ApiErrorText` (the error code sentences) and `WireLabel` with `WireCategory`
  (labels for statuses, roles, regions and the server's placeholders) are there for the
  apps' own screens.
- `AccountSettingsRepository.saveLocale(_:)` writes the language to the account; unused
  until 3.0.
- Every request sends `Accept-Language` (`en` until French is on).
- `DialEntry.callingCodes`, `SchedulingClock.monthNames`,
  `SchedulingHoursFormat.weekDayNames`, `SchedulingSettingsFormat.settingsTabLabels` and
  `notificationGroups`, and `SchedulingDeveloperFormat.tabLabels` and `mcpKeyPlaceholder`
  are computed rather than stored. Their English is the same and reading them compiles
  unchanged.

### Added

- A new module, `DistrictL10n`, that every other module but `DistrictAuthCore` and
  `DistrictLive` now depends on. It has no resources and uses no Foundation localization
  API, so Linux and Darwin behave alike.
  - `L10nLocale` (`en`, `frCA`), with `languageTag` (`en`, `fr-CA`) and `settingsValue`
    (`en`, `fr`). `L10nRuntime.locale` is the language the core writes in: English until
    the app sets it; `L10nRuntime.withLocale(_:_:)` and the task-local `scoped` override it
    for a scope. `L10nRuntime.isFrenchComplete` is false until every entry has reviewed
    French.
  - `locale(fromPreferred:)` (call it as `DistrictL10n.locale(fromPreferred:)`): the first
    tag whose language the core speaks decides, and any French (`fr-FR`, `fr-BE`, `fr-CH`)
    is Canadian French; a list with neither gives English.
  - `L10nFormat`: money (`money`, `isoAmount`, `moneyOrBare`, with `MoneyDisplay`), dates
    and times in a named IANA zone (`date` with `DateStyle`, `time`, `dateTime`),
    durations (`minutesSeconds`, and the wire's `callDuration`), numbers (`integer`,
    `number`, `count`), percentages (`percent(ratio:)`), lists (`list`: `A, B and C`,
    `A, B et C`) and the calendar's words (`monthAbbreviation`, `monthName`,
    `weekdayName`, `weekdayAbbreviation`, `meridiem`). Hand-written tables, held byte for
    byte to the website's `contracts/i18n/format-vectors.json` in both languages.
  - `ApiErrorText.sentence(for:items:)`: the sentence for each of the 140 API error codes
    in the active language, generated from `contracts/i18n/api-errors.json`, and
    `ApiErrorText.header` (`X-Distronode-Error-Code`).
  - `WireLabel.label(_:_:)`, `regionLongName(_:)` and `placeholder(_:)` with
    `WireCategory`: labels for the enumerated values and the server's placeholder strings
    in `contracts/i18n/wire-vocabulary.json`. An unknown value reads as a localized
    generic label, never the value humanized.
- The catalogs, `l10n/core.toml`, `l10n/countries.toml`, `l10n/api_errors.toml` and
  `l10n/wire.toml` (432 entries, no French yet), and `scripts/gen-l10n.py`, which writes
  the last two and every generated Swift file from them. The vendored catalog tools are in
  `tools/l10n/`; CI fails on a stale generated file, a non-canonical catalog or a broken
  French rule.
- `ApiError.code`: the refusal's error code, from the body's `code` or else the
  `X-Distronode-Error-Code` header (the body wins, as on the website), and
  `ApiError.localizedMessage`: `message` in English, exactly as before; in French the
  code's catalog sentence, the core's own refusal as written (an empty file, a blank
  draft: catalog text already in French), and nil only for a server's sentence with no
  code this build knows, so the screen shows its own. `ApiErrorCode.header`.
  `RawResponse.errorCodeHeader`, and `ApiErrorNormalizer.apiError(statusCode:body:headerCode:)`.
- `AccountSettingsRepository.saveLocale(_:)` and `DistrictEndpoints.saveLocale(_:)`:
  `POST /api/settings` with `{"profile":{"locale":"en"|"fr"}}`. Unused until the apps' 3.0.
- Contracts: `contracts/i18n/` (`api-errors.json`, `wire-vocabulary.json`,
  `format-vectors.json` and their README), copied unchanged from the service.

### Changed

- ⚠️ Source-breaking: `ApiError.http` gains a third associated value,
  `http(status:message:code:)`. Constructing it without `code` still compiles (it defaults
  to nil), but a pattern that binds two values (`case let .http(status, _)`) needs three,
  and two errors that differ only by code are no longer equal. That makes this release a
  major version.
- Every request `ApiClient` and `NativeAuthClient` send carries `Accept-Language`: the
  resolved language's tag, `en` until an app turns French on.
- The core's display text comes from the catalogs, in the active language: the 136 calling
  code places (`DialEntry.callingCodes`, now computed), the scheduling formatters' labels
  and sentences, the help desk's and the inbox's own refusals, the routing rule
  vocabularies' labels and the Voice Studio residency line. Tables that were stored
  (`SchedulingClock.monthNames`, `SchedulingHoursFormat.weekDayNames`,
  `SchedulingSettingsFormat.settingsTabLabels` and `notificationGroups`,
  `SchedulingDeveloperFormat.tabLabels` and `mcpKeyPlaceholder`) are now computed
  properties with the same English. The scheduling formatters' month, weekday and AM/PM
  tables moved into `L10nFormat`.

## [6.0.0] - 2026-10-07

The second factor after native Sign in with Apple. A major release (see Changed). Every
request 5.0.0 could make is byte-identical; what is new is one answer to the Apple exchange
and one route.

### Added

- `POST /api/auth/native/apple` now answers `401 mfa_required` with a single-use ticket when
  the account has an authenticator enrolled (the service's S152, live since 2026-10-06).
  `NativeAuthClient.exchangeAppleIdentityToken(_:)` reads it as the new
  `CodeExchangeResult.mfaRequired(NativeMfaChallenge)` (the ticket, and its expiry parsed by
  `WireInstant`); any other 401 stays `transportFailure`, and the PKCE exchange never
  produces the case.
- `NativeAuthClient.submitMfaCode(_:)` posts `NativeMfaRequest` (`mfaTicket`, `code`,
  `deviceId`, `deviceName` omitted when nil, `platform`) to `POST /api/auth/native/mfa` and
  answers `NativeMfaResult`: `success` with the unchanged five-key grant, `invalidCode`
  (401: wrong code or locked account, the ticket stands), `ticketRejected` (400: expired,
  spent, another install or the account changed; start again from the Apple sheet),
  `rateLimited` (429) or `transportFailure`.
- `NativeMfaChallenge.isExpired(at:)`, false when the expiry could not be read.
- In `DistrictModel`: `NativeMfaRequiredResponse`, the 401's five keys.
- In `DistrictAuthCore`: `NativeMfaCode`, the shape check the apps run before sending a code
  (six ASCII digits for an authenticator code; a recovery code of 8 to 64 characters that is
  not six digits, sent upper-cased), mirroring the service's routing by shape, and
  `authenticatorInput(_:)` for filtering a field as it is typed.
- Contracts: `contracts/mobile/` gains the service's two new fixtures (166 files, was 164),
  `district-native-apple-mfa-required.json` and `district-native-mfa.json`, both gated
  (`NativeMfaRequiredResponse`, and `NativeTokenResponse`, which is the first recorded native
  grant). `ContractFixtureTests` now depends on `DistrictAuthCore`, and
  `DistrictNetworkTests` on `ContractGateSupport` so the client tests read the recorded bytes.

### Changed

- ⚠️ Source-breaking: `CodeExchangeResult` gains a case, so an exhaustive `switch` over it
  needs `.mfaRequired` (both apps' `AppleSignInController.exchange` have one). That makes
  this release a major version.

## [5.0.0] - 2026-10-06

A major release (see Changed). Every request 4.0.0 could make is byte-identical; what is
new is the socket's outbound side.

### Added

- The live call transcript (`transcript` v1 on the telemetry socket). In `DistrictModel`:
  `TelemetryEventType` gains `transcriptSnapshot`, `transcriptSegment`, `transcriptEnded`,
  `transcriptRetracted` and `transcriptError` (and `isTranscript`);
  `TelemetryEnvelope.transcriptEvent` reads their `data` into `TranscriptEvent`
  (`TranscriptSnapshotData`, `TranscriptSegmentData`, `TranscriptEndedData`,
  `TranscriptRetractedData`, `TranscriptErrorData`, with `TranscriptSegment`), refusing a
  `v` other than 1 and data whose `callId` disagrees with the envelope's. The speaker, end
  reason, retract reason and error code are open vocabularies (`.other` keeps an unknown
  name), unknown `data` keys are ignored, and a segment's text is left out of every
  printed form. `TranscriptClientOp` writes the three client ops
  (`transcript.subscribe`, `transcript.unsubscribe`, `socket.mode`), refusing a call id
  outside `[A-Za-z0-9_-]{1,64}`.
- In `DistrictLive`: `TelemetryConnection` (and `TelemetryConnectionRunner`) keep a set of
  transcript subscriptions and send them again on every open, renewals included, after a
  `socket.mode` when built with `broadcast: false`; new events
  `subscribeTranscript`/`unsubscribeTranscript`/`resubscribeTranscript`, a new command
  `send`, and the runner's three matching methods. `TranscriptReducer` is the contract's
  client algorithm for one call as a pure state machine, following the contract's §4.6
  and its §4.12 clarifications: a high-water mark per epoch plus the set of missing seqs
  below it (a late frame fills its gap, anything else at or below the mark is a duplicate;
  the missing set is kept as ranges, so a jump of any size is tracked exactly), revisions,
  `(epoch, index)` order, a re-subscribe after a gap lasts 2 s with one heal in flight per
  call, snapshots whose parts arrive back to back with the same header (a broken one is
  asked for again once its last part is in) and which close every older epoch, retraction
  with tombstones (counted only when it carries `epoch` with `seq`), and the end:
  `call_ended`, `handed_off` or an unknown reason is final and fetches the full transcript
  with backoff; `agent_error` is the new `LiveTranscriptPhase.reconnecting` until a fresh
  assistant's epoch or the call's end; a snapshot's `endedReason` says the same (§4.12 Q9),
  so a fresh subscribe after `agent_error` is reconnecting too. A snapshot with no epoch
  follows an `all: true` purge (Q12): state and missing set are cleared, and the next frame
  of each epoch sets its baseline. `not_live` is final for its subscribe:
  `callShownInProgress(atMilliseconds:)` (a call-status signal that shows the call in
  progress, at most once per 30 s per call, Q10) is the only way to subscribe again, as the
  new `TranscriptCommand.subscribe`; after the 120 s eviction it is the path after the call
  (Q11). Only an error whose `op` is exactly
  `transcript.subscribe` changes anything.
- `TranscriptSnapshotData` carries `endedReason` (null while live, absent from an older
  server and then nil), written back as an explicit null.
- `TranscriptRetractedData` carries `epoch` beside `seq` (both null from the website),
  written back as explicit nulls; its initialiser takes the contract's key order.
- Tests: the service's own fixtures for the five events (six frames, an interim segment
  among them) in `Tests/TranscriptFrames/`, copied byte for byte from its
  `contracts/mobile/` set. They follow the contract revision with §4.12 Q1 to Q17 (the
  retraction's `epoch`, no empty opening snapshot, the snapshot's `endedReason`), and
  `TranscriptFrameTests` puts each through the strict gate and checks §4.12's invariants
  on them.
- Contracts: `contracts/mobile/` gains the service's seven new fixtures (164 files, was
  157): the six `telemetry-event-transcript-*` events and `district-telemetry-token.json`
  (the desktop file, byte for byte). `ContractFixtureTests` gates all seven, the events as
  the envelope and again as their typed `data`, with eight allowed-null paths (201, was
  193), and `TranscriptFrameTests` asserts its frames match the vendored copies byte for
  byte.

### Changed

- ⚠️ Source-breaking: `TelemetryEventType` gains five cases, so an exhaustive `switch`
  over it needs them (district-macos has none; `DesktopRingGate`'s own is updated).
  `TelemetrySocket` gains a requirement, `send(_:)`, which district-macos's
  `URLSessionTelemetrySocket` must implement; `TelemetryConnectionEvent` and
  `TelemetryConnectionCommand` gain cases. That makes this release a major version.
- CI's floor on the number of tests run rises from 1850 to 1980.

## [4.0.0] - 2026-10-05

A major release for one reason: `DistrictSection` gains a case (below). Every request
3.1.0 could make is byte-identical.

### Added

- District Studio links. `AppLinkResolver` maps `/dashboard/district/studio` (the web's
  section for the AI receptionist's settings since 2026-10-04) to the new
  `DistrictSection.studio`, and `/dashboard/district/studio/<area>` to it with the area
  carried: `StudioArea` names the pages the apps draw (`persona`, `voice`,
  `call-handling`, `skills`, `knowledge`), read back through
  `AppLinkDestination.studioArea`. A Studio page outside that list (`integrations`,
  `video`, anything else) resolves to `openInBrowser`. A Studio destination waits for a
  workspace.

### Changed

- Contract fixtures only, no change to the package: `district-enrich-disabled.json` and
  `district-voice-studio.json` mirror the service's new copies. The enrichment refusal now
  names District Studio → Integrations, and the Voice Studio read's `heading` is "Voice",
  the name of the web's District Studio page.
- ⚠️ Source-breaking: `DistrictSection` gains a case, so an exhaustive `switch` over it
  (district-ios's `AppLinkRouting`) needs a `.studio` arm when it adopts this release;
  district-macos has no such switch and needs only the pin. That
  makes the next release a major version.
- Repository only, no change to the package: the README carries the OpenSSF Scorecard
  badge, links district-macos and drops the private-era CI note; `.github/SUPPORT.md` says
  where questions and bugs go; the issue chooser links the README, Discussions and private
  vulnerability reporting; CodeQL runs gain a workflow-level `concurrency` group; and a
  new `dependency-review.yml` checks the dependencies a pull request adds.

## [3.1.0] - 2026-10-04

A minor release: everything is additive, and every request 3.0.0 could make is
byte-identical.

### Added

- The native Voice Studio. `VoiceStudioResponse` and its parts in `DistrictModel` decode
  `GET /api/district/workspace/persona/voice-studio` (recipes, the resolved signal chain,
  the time-to-first-word meter, the per-leg catalogue, voices and every tuning key, with
  labels already in the reader's portal language), and `EngineMix` models
  `aiPersona.engineMix` v1, its absent-when-unset keys included. `VoiceStudioKey` names the
  persona keys the Studio owns.
- `EndpointID.personaVoiceStudio`, `DistrictEndpoints.personaVoiceStudio(workspaceId:)`,
  `DistrictEndpoints.saveVoiceStudio(workspaceId:fields:keys:)` (the existing persona PATCH,
  carrying only the named keys) and `JSONValue.engineMix(_:)`, which writes a mix in the web
  Studio's exact shape.
- `VoiceStudioRepository` in `DistrictData`: the read, and a save that always reads the
  Studio back, naming the two refusals (`invalid_engine_mix`,
  `model_unavailable_in_region`) and telling a write whose re-read failed from one that
  never landed.
- The Studio's rules, ported from the web Studio with Android's client as the sibling:
  `VoiceStudioSession` (the held state and every transition), `VoiceStudioRules` (the
  preset rule, the save body, the changed keys, whether a save landed, the change count),
  `VoiceStudioRecipes`, `VoiceStudioLegEdits`, `VoiceStudioTuning` with
  `VoiceStudioNumberPath` and `VoiceStudioChoicePath`, `VoiceStudioPickers`, and
  `VoiceStudioReadout`, which shows the service's own words for any engine it described and
  assembles an unsaved edit's from the same response's measured medians, never estimating.
- `contracts/mobile/district-voice-studio.json`, the 157th mobile fixture, gated strictly
  with its explicit nulls permitted per field of a kind rather than per row.
- The read's templates for text a client builds itself (`meterAbout`, `meterAtLeast`,
  `meterNone`, `meterPartial`, `numberGrouping`, `basedOnOne`, `basedOnMany`) on
  `VoiceStudioLabels`, and `VoiceStudioText`, which fills them: an unsaved edit's meter
  headline, a bare median and the "Based on" line follow the portal language
  (`VoiceStudioSession.basedOn`). An unsaved edit's "some steps are not measured" note is
  now `meterPartial`.
- `VoiceStudioRefit`: after a persona language save, a chain of the member's own that no
  longer fits is moved to the nearest offered models speaking the language, saved and read
  back (the web's `conformEngineMix`, as district-linux does it).

## [3.0.0] - 2026-10-04

A major release because public API is removed (see Removed). Nothing is added, and
every request that still exists is byte-identical to 2.0.0.

### Removed

Nothing is recorded in any region, and the District AI service retired every surface
that served recordings on 2026-10-03. Each of these is now a 404 or an `unknown_op`
there, so the client code could only fail. Source-breaking, hence a major version.

- `CallsRepository.recordingURL(workspaceId:callId:)`, `DistrictEndpoints.callRecordingUrl`
  and `EndpointID.callRecordingUrl` (`GET /api/district/calls/{id}/recording`).
- `SchedulingAdminMediaRepository.recordingDownloadURL(workspaceId:recordingId:)`,
  `DistrictEndpoints.schedulingAdminDownload` and `EndpointID.schedulingAdminDownload`.
- With both redirect routes gone: `ApiClient.redirectTarget(_:)`, `RedirectTarget` and
  `RedirectEndpoints`. `HTTPTransport` keeps `followRedirects`, which the app's
  `scheduling/sso` leg still sets to false.
- Eleven `SchedulingAdminOp` cases (75 to 64): `recordings.list`, `.delete`, `.deleteAll`,
  `.consent`; `settings.storage.get`, `.patch`; `settings.notetaker.get`, `.patch`;
  `bookings.notes`, `bookings.notes.regenerate`, `bookings.transcript`. Their repository
  methods (`recordings`, `deleteRecording`, `deleteAllRecordings`, `recordingConsents`,
  `storageSettings`, `setRecordingsEnabled`, `notetakerSettings`, `setNotetakerEnabled`,
  `bookingNotes`, `regenerateBookingNotes`, `bookingTranscript`) and models
  (`SchedulingRecording`, `SchedulingRecordingList`, `SchedulingRecordingsDeleted`,
  `SchedulingRecordingConsent`, `SchedulingRecordingConsents`,
  `SchedulingStorageSettings`, `SchedulingNotetakerSettings`, `SchedulingBookingNotes`,
  `SchedulingBookingNotesRegenerated`, `SchedulingBookingTranscript`) went with them.
- `SchedulingRecordingFormat`, `SchedulingMarkdown` and `SchedulingNotesBlock` (the
  booking notes parser), `SchedulingClock.paddedClock(_:)` and
  `SchedulingSettingsFormat.recordingDescription(_:)`, which only those screens used.

### Changed

- `CallSummary.recordingUrl` stays an optional `String` and is now always null on the
  wire (the key is kept so installed apps keep decoding).
- `SchedulingSettingsFormat.settingsTabIds` and `settingsTabLabels`: the second tab is
  `assistant` ("Booking assistant") instead of `recordings` ("Recordings and notes"), as
  on the web.
- `contracts/mobile/` synced with the service (156 fixtures, was 164): the eight
  recording, storage, notetaker, booking notes and transcript fixtures are gone, and
  `recordingUrl` is null on the answered row of `district-calls.json`,
  `district-overview.json` and `district-call-detail.json`.

## [2.0.0] - 2026-10-03

A major release only because `PushTokenKind` gained a case (see Changed): every other
change is additive, and an app that passes nothing new sends exactly the bytes it sent
on 1.0.0.

### Added

- `DistrictLive`, a new library product: the desktop's live updates.
  `TelemetryConnection` is the telemetry socket's protocol as a pure state machine
  (subprotocol `distronode.telemetry.v1`; 4401 mints a new credential, 4403 stops;
  renewal a minute before expiry; reconnect backoff between 1 s and 60 s with
  jitter; a 90 s silence watchdog; a 15 s connect timeout), and
  `TelemetryConnectionRunner` performs its commands over a `TelemetrySocketTransport`
  and a `LiveClock`. `PresenceController` registers the Mac's presence
  (`kind: "desktop"`), renews it every five minutes and withdraws it on sign-out.
  `DesktopRingGate` starts a ring on `call_ringing` for this member and ends it on
  `call_ended`, on a `call_updated` the answer route would refuse, or after 30 s.
- `ClientPlatform` (`ios`, `macos`), taken with a default of `ios` by
  `CodeExchangeRequest`, `AppleNativeSignInRequest`,
  `DistrictEndpoints.registerPushToken`, `DistrictEndpoints.roomToken`,
  `PushTokenRepository` and `RoomsRepository`. Also `PushPlatform.macos` and
  `RoomIdentity.value(for:)`.
- `PushTokenKind.desktop`, the Mac's presence registration.
- `AccessClaims(jwt:)` in `DistrictAuthCore`: reads `sub`, `did` and `exp` from the
  native access token (a read, not a signature check).
- `TelemetryTokenResponse`, `TelemetryEnvelope` and `TelemetryEventType` in
  `DistrictModel`, `DistrictEndpoints.telemetryToken(workspaceId:)` and
  `ApiClient.telemetryToken(workspaceId:)` in `DistrictNetwork`.
- `DesktopContractFixtureTests`, which gates all 13 files in `contracts/desktop/`.

### Changed

- `PushTokenKind` gained a case, so an exhaustive `switch` over it outside this
  package needs a `.desktop` arm.

## [1.0.0] - 2026-10-03

### Added

- The package, extracted with its history from
  [district-ios](https://github.com/distronode-corporation/district-ios) at `0b2354b`,
  where it lived as `Packages/DistrictCore`. No API change: the modules
  (`DistrictModel`, `DistrictAuthCore`, `DistrictNetwork`, `DistrictData`,
  `DistrictCall`), their public types and their behaviour are the same as at that commit.
- `contracts/mobile/`, the mobile contract fixtures (164), moved from district-ios's
  `contracts/`.
- `contracts/desktop/`, the desktop contract fixtures (13), copied from the District AI
  service. No test reads them yet.
- CI of its own: lint, the Foundation-only import rule, tests with a count floor and
  100% line coverage, gitleaks, zizmor and a public-hygiene check, plus a macOS job
  that builds for iOS and macOS.

[Unreleased]: https://github.com/distronode-corporation/district-core-swift/compare/9.3.1...HEAD
[9.3.1]: https://github.com/distronode-corporation/district-core-swift/releases/tag/9.3.1
[9.3.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/9.3.0
[9.2.2]: https://github.com/distronode-corporation/district-core-swift/releases/tag/9.2.2
[9.2.1]: https://github.com/distronode-corporation/district-core-swift/releases/tag/9.2.1
[9.2.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/9.2.0
[9.1.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/9.1.0
[9.0.1]: https://github.com/distronode-corporation/district-core-swift/releases/tag/9.0.1
[9.0.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/9.0.0
[8.6.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/8.6.0
[8.5.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/8.5.0
[8.4.2]: https://github.com/distronode-corporation/district-core-swift/releases/tag/8.4.2
[8.4.1]: https://github.com/distronode-corporation/district-core-swift/releases/tag/8.4.1
[8.4.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/8.4.0
[8.3.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/8.3.0
[8.2.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/8.2.0
[8.1.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/8.1.0
[8.0.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/8.0.0
[7.1.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/7.1.0
[7.0.3]: https://github.com/distronode-corporation/district-core-swift/releases/tag/7.0.3
[7.0.2]: https://github.com/distronode-corporation/district-core-swift/releases/tag/7.0.2
[7.0.1]: https://github.com/distronode-corporation/district-core-swift/releases/tag/7.0.1
[7.0.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/7.0.0
[7.0.0-beta.3]: https://github.com/distronode-corporation/district-core-swift/releases/tag/7.0.0-beta.3
[7.0.0-beta.2]: https://github.com/distronode-corporation/district-core-swift/releases/tag/7.0.0-beta.2
[7.0.0-beta.1]: https://github.com/distronode-corporation/district-core-swift/releases/tag/7.0.0-beta.1
[6.0.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/6.0.0
[5.0.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/5.0.0
[4.0.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/4.0.0
[3.1.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/3.1.0
[3.0.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/3.0.0
[2.0.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/2.0.0
[1.0.0]: https://github.com/distronode-corporation/district-core-swift/releases/tag/1.0.0
