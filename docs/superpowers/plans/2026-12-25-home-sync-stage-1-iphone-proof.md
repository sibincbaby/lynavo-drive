# Home Sync Stage 1: iPhone Proof Plan

**Goal:** Prove that a free-signed build installs on an iPhone and that joining
the home Wi-Fi can run its code while the phone is locked.

**Architecture:** Xcode on the owner's Mac installs the app with a free Apple ID.
A bare App Intent then measures the background time iOS allows.

**Tech Stack:** Xcode, Swift AppIntents, Shortcuts

**Spec:** `docs/superpowers/specs/2026-12-25-home-arrival-android-receiver-design.md`

Stages 3 to 5 get their own plan after Task 3 passes.

## Global Constraints

- The fork is `sibincbaby/lynavo-drive` and is public. No secrets, device names,
  or personal details in commits.
- Work on branch `home-sync`, the fork's default branch. `main` mirrors upstream.
- No AI attribution lines in commits.
- iOS deployment target stays 15.1; intents are guarded with `@available(iOS 16.0, *)`.

**User decisions (already made):** approach A; free Apple ID; build on a Mac;
personal GitHub account.

## Review Focus

- App without `main.jsbundle`: it opens to an error screen. Checked in Task 1.
- iPhone restarted and not yet unlocked: the probe must not touch the pairing.
- Wi-Fi rejoined twice in a row: each run logs its own id.
- iOS ends the run early: the last tick is already on disk.

### Task 1: Install the unchanged app (owner, on one iPhone)

- [ ] In Xcode, sign with a free Apple ID and, if needed, a unique bundle ID; keep
      both changes uncommitted
- [ ] Build Release so the JavaScript is bundled, install, and open the app

**Verify:** the app opens to its first screen. **Stop** if signing fails.

### Task 2: Add the "Sync Now" probe

**Files:** Create `apps/mobile/ios/SyncEngine/SyncNowIntent.swift`; modify
`apps/mobile/ios/LynavoDrive.xcodeproj/project.pbxproj`

- [ ] `struct SyncNowIntent: AppIntent` with `openAppWhenRun = false`
- [ ] Hold a background task; log run id, protected-data state, Wi-Fi state, and
      one tick per second to `Documents/sync-now-probe.log`, for at most 180 seconds.
      `syncDiagnosticsLog` is in memory only, so it would not survive iOS ending the app
- [ ] It does not call `SyncEngineManager` or start a sync

**Verify:** the Xcode Release build passes; the action appears in Shortcuts.

### Task 3: Ten locked arrivals (owner)

- [ ] Automation: join home Wi-Fi, run immediately, "Sync Now"
- [ ] Ten arrivals with the phone locked; copy
      `sync-now-probe.log` from the Files app

**Verify:** at least 8 of 10 runs logged, each with 20 or more ticks. Otherwise
**stop** and revisit approaches B and C.
