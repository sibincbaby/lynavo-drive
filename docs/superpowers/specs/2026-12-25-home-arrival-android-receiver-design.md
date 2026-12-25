# Home Arrival Sync To An Android Receiver Design

Date: 2026-12-25

Status: approved

## Background

The owner wants two iPhones to copy new photos and videos to
an old Android phone at home, without opening an app, when they join the home
Wi-Fi. The Android phone acts as a small home server.

Today the receiver runs only inside the desktop app, and iOS sync runs only while
the app is open. This is a personal fork. It is not intended for upstream,
because the OSS baseline deliberately disables background sync.

## Goals

- Joining the home Wi-Fi starts a sync on a locked iPhone with no taps.
- A sync cut off by iOS resumes from the last acknowledged byte next time.
- The Android phone receives from both iPhones, and restarts by itself after a
  reboot.
- Received originals are ordinary files in shared storage and survive
  uninstalling the receiver app.
- It costs nothing: signing uses a free Apple ID.

## Non-Goals

- Deleting photos from the iPhones, or two-way sync.
- Sync away from home.
- A gallery, dashboard, or history UI on the Android receiver.
- Guaranteed completion of long videos in one visit.
- App Store or Play Store distribution.

## Approaches Considered

| Approach                              | Trade-off                                                           |
| ------------------------------------- | ------------------------------------------------------------------- |
| **A. Wi-Fi Shortcut (chosen)**        | Starts on arrival and reuses the sync engine; iOS limits run time   |
| B. PhotoKit background upload (26.1+) | Better for large backlogs; iOS picks the time; needs new HTTP route |
| C. PhotoSync plus a file server app   | No iPhone code; paid, and untested with an Android target           |

The owner chose A. B can be added later against the same receiver.

## Design

### 1. iPhone: "Sync Now" Shortcuts action

- Add an `AppIntent` (iOS 16+, guarded by `@available`) with
  `openAppWhenRun = false`. The deployment target stays at 15.1.
- The intent calls a new `SyncEngineManager.runBackgroundSync()` and waits for
  it, holding a `beginBackgroundTask` assertion.
- The owner creates one Shortcuts automation per iPhone: when joining the home
  Wi-Fi, run immediately, "Sync Now".

### 2. iPhone: bounded background run

The existing pipeline is reused. Background sync is allowed only while a run
started by the intent is active:

- `runStartLynavoDriveFlow` accepts a background start only during such a run.
- `BackgroundHandoffPolicy.shouldContinueForegroundPipeline` gains an input for
  the active run. Its three call sites keep their current behavior otherwise.
- When the queue is empty, a background run ends instead of entering the idle
  wait loop.
- When time expires, the run flag clears. The existing interruption path then
  saves the acknowledged offset and requeues the file.
- The intent reports success, nothing to sync, or not finished. If the receiver
  is unreachable, it ends quietly.

Automatic scanning, the read-only queue, and one file at a time are unchanged.

### 3. Android: receiver app

A small separate Kotlin app in `apps/receiver-android`, without React Native. The
existing mobile app stays a sender.

- **Server:** the unmodified upload path of the Go sidecar, cross-compiled with
  the NDK and packaged as a native library so Android allows it to execute.
- **Lifetime:** a foreground service with a persistent notification runs the
  sidecar as a child process and restarts it if it exits. It holds wake and
  Wi-Fi locks, starts on boot, and asks for a battery optimization exemption.
- **Discovery:** the app advertises `_lynavodrive._tcp` through `NsdManager` with
  the same TXT fields as the sidecar. The sidecar's own broadcast is expected to
  fail on Android 11+, where apps cannot list network interfaces. It already logs
  this and carries on.
- **Identity:** `GET /health` gains `serverId`, so the app can advertise the same
  id the sidecar uses for pairing. The id is already public in mDNS.
- **Device type:** advertise `linux`, an existing contract value.
- **Storage:** receive into `Pictures/LynavoDrive/received` using all-files
  access. The database and logs stay in private app storage. The shared
  "personal" directory points to an empty private folder, so the sidecar does not
  expose the phone's other files.
- **Screen:** status, free space, the pairing code, and start/stop. Nothing else.

### 4. Building and installing for free

- Xcode on the owner's Mac builds, signs, and installs the iOS app with a free
  Apple ID. Signing expires after 7 days. Team and bundle ID changes stay local.
- Fallback: a manual GitHub Actions workflow in the fork builds an unsigned `.ipa`
  without secrets, and SideStore signs and refreshes it on the phone.
- The Android app is built locally and installed with `adb`.

### 5. Rules and docs in the fork

Update `AGENTS.md`, `docs/product/constraints.md`, and the verification matrix to
record two exceptions: user-configured background runs, and Android as a
receiver. Everything else in those rules still applies.

## Failure Behavior

| Situation                         | Result                                                    |
| --------------------------------- | --------------------------------------------------------- |
| iOS ends the run mid-file         | Offset saved; resumes on the next trigger or app open     |
| Receiver off or unreachable       | Run ends; the queue is kept                               |
| Receiver low on space             | Existing low-disk pause applies; shown on the Android app |
| iPhone restarted but not unlocked | The pairing key is unreadable; must not clear the pairing |
| Original is only in iCloud        | Downloaded first, which uses up run time                  |
| 7-day signing expired             | The app stops opening; sync resumes after it is re-signed |

The fourth row needs a fix: the pipeline currently treats a missing pairing token
as a stale pairing and clears it.

## Build Order And Stop Points

1. **Install the unchanged app** on one iPhone. Stop if free signing fails.
2. **Prove the trigger** with a bare action that only logs. Test 10 arrivals with
   the phone locked, and measure how long iOS lets it run. Stop and revisit B or C
   if it fires fewer than 8 times or allows under 20 seconds.
3. **Build the Android receiver** and sync to it with the iPhone app open.
4. **Connect the two** with the bounded background run.
5. **Copy the existing library** once with the app open and the phone charging,
   then use it normally on both iPhones for a week.

## Verification

- Swift policy tests for allowed, denied, and expired background runs.
- `go test ./...` with a case for `serverId` in `/health`.
- One Kotlin unit test for the advertised TXT fields.
- On devices: a video interrupted mid-transfer resumes and matches the original
  by SHA-256; both iPhones land in separate folders; the receiver returns after a
  reboot and still receives after a night with its screen off.

## Already Checked

- The sidecar cross-compiles for Android arm64 with SQLite. It has not run on a
  phone.
- The sidecar starts without the desktop app on Linux and serves its health and
  pairing-code endpoints.
- The app declares no entitlements that need a paid Apple account.
- The iPhone finds the receiver by discovery, waiting up to 10 seconds, then falls
  back to the last known address. A fixed IP for the Android phone in the router
  is recommended.

## Open Questions For The Owner

1. Android phone model and Android version. The checked build is 64-bit only, and
   storage permissions differ on Android 10 and older.
2. The iOS version on each iPhone.
