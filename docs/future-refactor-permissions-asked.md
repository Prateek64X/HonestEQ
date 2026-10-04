# HonestEQ: repeated microphone prompts and future refactor

Date: 2026-10-04. All event times below use Asia/Kolkata (UTC+05:30).

Scope: permission diagnosis, the immediate fix, and remaining refactor work.

Original source baseline: `43638c8694c08374042cc57d5787e285a76d4411`, plus the restored, uncommitted WIP. The original investigation was read-only. The user then requested the fix below. All sections from **Finding** onward preserve the pre-fix diagnosis and line references; they are not a description of the updated permission code.

## Immediate fix implemented — 2026-10-04

The audio owner is now a dedicated, signed helper bundle:

```text
~/Library/Application Support/HonestEQ/Audio/HonestEQAudio.app
  Contents/Info.plist                         (com.honesteq.audio)
  Contents/MacOS/honesteq-daemon
```

The LaunchAgent runs this installed copy, not the replaceable repository build
executable. Both arm64 and x86_64 signatures are verified during build and install.
The helper owns consent under launchd and includes its microphone purpose string.
No TCC reset, driver reinstall, or permission database edit was performed.

### Changed files and functions

| File / function | Immediate change |
|---|---|
| `daemon/Info.plist` | Adds the helper bundle identity, display name, executable, and `NSMicrophoneUsageDescription`. |
| `daemon/MicrophonePermission.h` and `.m`: `honesteq_microphone_authorize()` | Checks authorization before audio setup. Requests once only for `notDetermined`, serializes concurrent callers, waits for the decision without a timeout, and checks the resulting status. Denied/restricted/unresolved access does not start audio. |
| `daemon/MicrophonePermission.m`: `honesteq_microphone_authorized()` | Silent status query for recovery paths. It never requests consent. |
| `daemon/main.c`: `main()` | Runs the gate before device/audio setup and the watchdog. Exits successfully on denied access so the LaunchAgent does not failure-restart. Adds a read-only `--permission-status` option. |
| `daemon/main.c`: `setup_auhal()` | Explicitly disables input on the physical-output audio unit. Only the HonestEQ virtual-input unit enables capture. |
| `daemon/main.c`: `start_pipeline_units()` | Reports initialization/start failures separately. Stops partially started units. Stops cleanly when permission is unavailable. |
| `daemon/main.c`: `CHECK`, `rebuild_pipeline()`, watchdog block | Checks for revoked access without prompting. Avoids failure-restart loops for missing permission. The watchdog ignores intentional rebuild periods. |
| `daemon/main.c`: `schedule_debounced_rebuild()` | Uses a generation counter. Only the latest request may rebuild after a 300 ms quiet interval. This does not yet deduplicate identical configurations or serialize all route-state changes. |
| `daemon/Makefile` | Builds the Objective-C permission bridge, embeds metadata, assembles the helper, and explicitly signs and verifies both architectures. Adds mocked permission tests. |
| `daemon/scripts/com.honesteq.daemon.plist` | Associates the job with `com.honesteq.audio`. The installer sets the executable and home paths. Existing failure-only KeepAlive behavior is retained. |
| `daemon/scripts/install-launchd.sh` | Verifies and stages the helper, backs up previous installation files, stops the old job, installs/registers the helper, and starts its normal LaunchAgent. Removes the temporary permission warm-up process. Preserves existing routing and profiles. Attempts rollback if replacement or startup fails. |
| `daemon/tests/test_permission.m` | Exercises the real gate with a mocked authorization API; no real TCC request. |
| `README.md`, `daemon/README.md`, `docs/install.md` | Documents the installed helper workflow and corrects the browser-tab explanation. |

### Verified results

| Check | Result |
|---|---|
| Universal build | Passed for arm64 and x86_64. Intel execution was not tested. |
| Signature verification | `codesign --verify --strict --all-architectures` passes for the built and installed helper. |
| Permission unit tests | Passed: existing grant, denial, restriction, first grant, revocation, 16 concurrent callers, and a callback whose grant fails to persist. |
| Audio-processing regression tests | All nine DSP tests passed. |
| Installer validation | Shell syntax and both plists pass. Live installation and registration succeeded. Error rollback paths have not been fault-injection tested. |
| First installed launch | PID `9939`: exactly one `AUTHREQ_PROMPTING` event at `20:36:43.011`, request `9939.2`, service `kTCCServiceMicrophone`, subject `com.honesteq.audio`. User allowed access. Input/output started at 48 kHz. |
| Relaunch without changing the installed helper | PID `10041`: logs `Microphone state=3 (authorized)` immediately. No new prompt or code-requirement mismatch in the inspected TCC window. Input/output callbacks advance normally. |
| EQ/volume preservation | No DSP, driver, or profile-curve changes made by this fix. Restored WIP retained. Saved volume was verified at `0.4375`, mute false. The speaker route used flat passthrough; the later headphone switch correctly loaded the existing Sony/Sennheiser profile with `-2.50 dB` preamp. |
| Live switch to headphones | Before the `20:41:50` checkpoint, PID `10041` observed `MacBook Air Speakers` → `External Headphones`, scheduled generation 1, and completed one 48 kHz rebuild. No new TCC prompt or requirement mismatch appeared. HonestEQ was then selected as system output; audio callbacks continued. |
| Repeated physical Sony unplug/replug and audible playback | User confirmation still pending. The logs verify a headphone route transition, not a complete repeated unplug/replug sequence or subjective playback. |

The installed helper was built through a temporary candidate output name to avoid
overwriting the running legacy executable before migration. A subsequent standard
`make` build also passes. The validated installed executable SHA-256 is
`055e3953d7de12cb4cbb20e5a6519406075ba289b6d5f47a2e483854f5d78e95`.
The later build has a different binary hash; it was not substituted silently.

### Remaining limits and recovery

- No valid signing certificate is available on this Mac. The helper uses a fully
  verified ad-hoc signature. This installed build reuses consent, but changed
  builds are not guaranteed to retain it. Supported updates need a consistent
  certificate-backed signing identity. A stable bundle ID alone is not enough.
- Permission denial, restriction, revocation, and failed persistence are covered
  by mocked gate tests. Real System Settings revoke/deny behavior was not tested
  destructively against the working user grant.
- Output switches still recreate both audio units. Separate input/output
  lifecycles, one route-control queue, UID-based reconciliation, rate-listener
  rebinding, and bounded non-permission recovery remain future work.
- Bluetooth reconnect, repeated wired reconnects, sleep/wake, sample-rate changes,
  and Core Audio restart remain manual acceptance tests. The generation debounce
  has compile coverage but no dedicated timing test yet.
- Existing debug WAV capture behavior is unchanged. Making it opt-in remains
  part of the privacy follow-up, not the prompt-loop repair.

Pre-edit daemon source/build backup:
`/tmp/honesteq-permissions.gcsQYR/daemon/` (temporary; may be removed by macOS).
Previous installed LaunchAgent backup:
`~/Library/Application Support/HonestEQ/InstallBackups/permissions.HBXHhL/agent.plist`.
That old agent points into the repository build directory, so restoring the plist
alone is not a complete rollback after a subsequent rebuild. Restore a matching
legacy executable from the source/build backup as well if a rollback is needed.

For normal recovery after enabling the new helper's permission in System Settings:

```bash
launchctl kickstart -k "gui/$(id -u)/com.honesteq.daemon"
tail -50 /tmp/honesteq-daemon.log
```

Do not reset all microphone permissions or reintroduce the old warm-up process.

## Finding

### Follow-up: unplug fallback and driver label — 2026-10-04

After the permission repair, the user confirmed that plug/replug no longer showed
the four/seven repeated prompts. A separate read-only check reproduced a paused
headphone route while the driver still displayed `HonestEQ (External Headphones)`.
The user requested automatic fallback to MacBook Air Speakers.

The next daemon update adds `OutputFallback.c/.h`. It finds an alive, built-in
output with a speaker stream, independently of macOS's default device. It accepts
both Core Audio and IOKit speaker terminal codes: this Mac reports IOKit `0x0301`.
Microphones, headphone jacks, virtual devices, and USB outputs are excluded.

`reconcile_output_devices()` now falls back to speakers and remembers the
disconnected destination for reconnection during the same daemon session.
`adopt_output_device()` coordinates the route, persisted state, rate, and profile.
Routing callbacks, rate callbacks, SIGHUP handling, and debounced state saves run
on the main queue alongside rebuilds. The rate listener is rebound to the active
output. Startup also falls back if the saved device is unavailable and no explicit
CLI override was supplied.

Driver-name publication moved out of `apply_profile_for_device()` and into the
successful audio-start path. A disconnected or transitioning route clears the
label, so profile deduplication cannot leave a stale device name behind. The
installed HAL driver is unchanged; its existing one-second name polling remains.
The app's placeholder Devices sidebar and macOS default-output policy are unchanged.

Build, signature checks, mocked speaker-selection tests, permission tests, and all
nine DSP tests pass. The read-only hardware probe returns
`speaker-fallback=MacBook Air Speakers (id=82)`. The update was installed through
the normal helper installer; previous helper/agent backup:
`~/Library/Application Support/HonestEQ/InstallBackups/permissions.CF3edp/`.
Pre-edit daemon source/build backup: `/tmp/honesteq-routing.Yosdhj/daemon/`.
The installed executable matches the tested build (SHA-256
`ee0adf404dc52806f113f5e1e103862f3c96c298fea5c8b11cbfaf7461dbe01e`).
PID `11435` started on MacBook Air Speakers, with flat EQ, advancing audio
callbacks, and `HonestEQ (MacBook Air Speakers)` exposed by the unchanged driver.
Saved volume remains `0.4375`, unmuted. macOS's default output was the physical
speakers at this checkpoint; selecting HonestEQ is still required to send music
through its processing path.

As expected for a changed ad-hoc build, TCC rejected the previous build's hashes
and showed one prompt (`11435.2`, `21:06:20.372`). The user allowed access and
startup completed without repeated prompts in the inspected window.
Physical unplug/replug and audible fallback remain user-confirmation checks;
unit tests and a correct startup label do not establish those live transitions.

The sections below retain the original, pre-permission-fix diagnosis.

**The strongest confirmed cause is a code-identity mismatch in the saved microphone permission for `honesteq-daemon`.**

The user confirms that the repeated dialogs name `honesteq-daemon`. Today's macOS logs show four microphone prompts for the same daemon process. Each request returns an allowed result. The next request still fails the code-requirement check and prompts again.

The daemon also recreates its virtual input stream during output changes. This gives macOS more opportunities to check permission during headphone reconnection. However, four prompts do not mean four rebuilds. The captured startup sequence has one daemon process and no rebuild entries in its application log.

The seven-dialog reconnection count remains user-reported. The exact seven-request sequence was not captured in this investigation. The likely explanation is the same identity failure combined with additional audio lifecycle operations during reconnection.

The intended behavior is one initial microphone consent for the responsible app identity and user. With valid consent, output switches and reconnections must produce zero additional microphone dialogs. This is generally an app permission, not a separate grant for every headphone. Apple describes permission as per app and says subsequent capture uses reuse the decision. [Apple: media capture authorization](https://developer.apple.com/documentation/bundleresources/requesting-authorization-for-media-capture-on-macos)

## Why an equalizer needs microphone permission

The audio path is:

```text
Music application
  -> HonestEQ virtual output
  -> driver ring buffer
  -> HonestEQ virtual input
  -> honesteq-daemon input AUHAL
  -> EQ processing
  -> output AUHAL
  -> headphones or speakers
```

AUHAL is Apple's audio unit for device input and output. HonestEQ reads music through a virtual input endpoint. Core Audio subjects that input access to microphone authorization. This does not mean the daemon intentionally records the Sony headset microphone.

`setup_auhal(gHonestEQ_ID, 1)` enables the input bus and binds it to the stable UID `HonestEQDevice_UID`. The physical headphones are the playback destination. Apple's AUHAL documentation describes the same input setup sequence. [Apple TN2091](https://developer.apple.com/library/archive/technotes/tn2091/_index.html)

The source contains no explicit `requestAccess` or `authorizationStatus` call. The operating system presents the dialogs during Core Audio access. Initialization, start, and render operations are the relevant boundaries to instrument. The current evidence does not assign each dialog to one specific C call.

## Confirmed runtime evidence

### Four dialogs in one startup

The unified log contains this sequence on 2026-10-04. All four entries use service `kTCCServiceMicrophone` and accessing process `honesteq-daemon`, PID `806`.

| Request ID | Prompt time | Result time | Result fields |
|---|---|---|---|
| `539.27` | 16:24:02.049 | 16:24:04.705 | `authValue=2, authReason=2, error=(null)` |
| `539.40` | 16:24:04.750 | 16:24:05.216 | `authValue=2, authReason=2, error=(null)` |
| `539.41` | 16:24:05.225 | 16:24:06.364 | `authValue=2, authReason=2, error=(null)` |
| `539.45` | 16:24:06.555 | 16:24:07.136 | `authValue=2, authReason=2, error=(null)` |

Each request has `preflight=no` and an `AUTHREQ_PROMPTING` event. These are actual prompt events, not merely silent permission queries. Here, `authValue=2` indicates an allowed result. The request-ID prefix identifies the requester path through Core Audio, not four daemon PIDs.

Immediately before every prompt, TCC reports:

```text
Failed to match existing code requirement for subject
$REPO/daemon/build/honesteq-daemon
and service kTCCServiceMicrophone
```

The diagnostic prints this hash-based requirement:

```text
cdhash H"4c7dee9d51e88a57df131d7c9870047568b93534"
or cdhash H"0359e3789115ee900dd35c1bd5a9ddfa39478b52"
```

The current arm64 daemon instead reports:

```text
Identifier=honesteq-daemon
Signature=adhoc
Info.plist=not bound
TeamIdentifier=not set
designated => cdhash H"6d5f09a7a78419020760ce71c8bb8fe6fea481b3"
```

Neither logged hash matches the current arm64 hash. The x86_64 slice reports `code object is not signed at all`. This Mac runs the arm64 slice. The Intel result is a separate packaging defect, not proof of the cause on this Mac.

Apple explains that TCC uses code requirements to recognize an authorized application. Ad-hoc requirements depend on the particular build and can break consent reuse after a rebuild. [Apple TN3127: code signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)

The logs prove repeated requirement rejection. They do not explain why subsequent allowed results fail to replace or satisfy that requirement. Possible contributors include stale identity records, ad-hoc signing, and executable replacement. The exact persistence failure still needs validation with a consistently signed build.

### Other observations and limits

| Observation | Meaning |
|---|---|
| macOS reports `27.0.1`, build `26A434` | This is the inspected environment. It does not establish behavior on older macOS versions. |
| `launchctl` reports `runs = 1`, PID `806`, no previous exit | A restart loop does not explain the captured four-prompt startup. |
| `/tmp/honesteq-daemon.log` contains one startup and no scheduled/completed rebuild entries at inspection | The four prompts do not require four calls to `rebuild_pipeline()`. |
| Core Audio logs the virtual input starting at 16:24:07.169 | The four prompt results precede the recorded input-start event. |
| Another sequence around 16:06 also shows requirement failures for `honesteq-daemon` | The identity failure occurs beyond the single captured startup. This is not a verified seven-prompt reconnection trace. |
| Installed and local HAL driver binaries have matching SHA-256 hashes | The installed driver matches the local built artifact. This does not prove binary/source equivalence. |
| The daemon executable path is the repository's `daemon/build/honesteq-daemon` | Rebuilding directly replaces the executable used by launchd. |
| The daemon source and executable modification times are 2026-08-28 | No rebuild was performed during this investigation. |
| A targeted, read-only query of the TCC database failed to open it | Current database rows were not inspected. The diagnosis uses accessible unified logs instead. |
| The recent 30-minute log window contained no HonestEQ permission events | Older logs were necessary to find the startup sequence. Absence in a short window does not disprove the issue. |

## File and function inventory

This inventory covers the current permission-related code paths. It excludes unrelated EQ math, slider rendering, and profile parsing functions.

### Direct audio-access boundaries in `daemon/main.c`

| Function and line | What it does | Permission relevance |
|---|---|---|
| `setup_auhal()` — 578; input configuration at 589–600 | Creates an AUHAL, enables input bus 1 for `dir == 1`, disables its output, and binds a device. | Establishes the input access that requires microphone authorization. Creation alone is not proof that a dialog appears. |
| `configure_input_callback()` — 640 | Registers `input_callback()` with the input unit. | Prepares capture. It contains no explicit permission request. |
| `main()` — 1554; audio setup at 1766–1798 | Creates one input AUHAL and one output AUHAL, initializes them, and starts them. | The initial path into microphone-protected audio access. It runs directly, outside the rebuild scheduler. |
| `rebuild_pipeline()` — 658; creation/init/start at 685–693 | Stops, uninitializes, and disposes both units, then recreates both. | Every rebuild recreates the same protected virtual input, even when only the physical output changes. |
| `input_callback()` — 519; `AudioUnitRender()` at 537 | Pulls virtual input audio and applies the EQ. | Continues protected input access. The source does not deliberately show a dialog on each callback. |
| `configure_output_callback()` — 648; `output_render()` — 565 | Supplies processed samples for playback. | Playback functions, not an explicit microphone request path. |

`setup_auhal(..., 0)` relies on the AUHAL default input-disabled state. Apple documents input as disabled by default and output as enabled by default. Therefore, two AUHAL objects do not mean two microphone inputs. Explicitly disabling input on the output unit is useful future hardening. [Apple: EnableIO](https://developer.apple.com/documentation/audiotoolbox/kaudiooutputunitproperty_enableio)

### All paths that can recreate or restart input

Unless another file is named, these functions are in `daemon/main.c`.

| Function or block and line | Trigger | Path to another input-access attempt |
|---|---|---|
| `schedule_debounced_rebuild()` — 724 | A caller requests a rebuild. | Waits 300 ms, clears the scheduled flag, then calls `rebuild_pipeline()`. |
| `rate_change_listener()` — 301 → `sync_honesteq_rate_to_output()` — 266 | The subscribed output's sample rate changes. | Updates the virtual device rate and schedules `"rate change"`. |
| `device_list_changed()` — 855, fallback branch at 871–894 | The old output disappears and a physical default output is available. | Changes the target and schedules `"routing target fallback"`. |
| `device_list_changed()` — 914–925 | A missing output returns, or its object ID changes. | Schedules `"device reconnect"` or `"device id changed"`. |
| `default_output_changed()` — 968 | macOS selects a different physical output. | Changes the target and schedules `"default-output change"`. Selecting HonestEQ itself returns without rebuilding. |
| `check_and_apply_device_change()` — 1377 | SIGHUP arrives and `daemon-state.plist` names a different output. | Schedules `"SIGHUP device change"` once the output is present. |
| `power_callback()` — 761, wake branch at 775–793 | The Mac wakes. | Waits 500 ms, resolves the output again, then schedules `"wake"`. Sleep stops both units. |
| `main()` watchdog block — 1847–1894 | No input frames arrive for five two-second ticks while the output is considered present. | Calls `_exit(2)`. Launchd starts a new process, which repeats initial input setup. |
| `CHECK` macro — 90 | A wrapped Core Audio operation fails. | Calls `exit(1)`. With the current launchd policy, failure can cause another startup attempt. |
| `main()` discovery — 1618–1677 | The virtual device is absent, or the physical output stays unavailable. | Exits nonzero after the applicable checks/wait. A later launchd retry repeats discovery and audio setup. |

The rate listener is registered in `main()` at 1809. `setup_device_availability_listener()` at 930 registers device-list changes. `setup_default_output_listener()` at 1015 registers default-output changes. `setup_power_notifications()` at 800 registers sleep/wake events. These registration functions do not request microphone permission themselves.

There are six calls to `schedule_debounced_rebuild()` in the implementation. Reconnect and changed-ID reasons share one call site. Startup separately creates the units directly. Neither the call-site count nor the number of event types predicts the number of dialogs.

### Install, launch, and signing files

| File and location | Behavior | Permission relevance |
|---|---|---|
| `daemon/scripts/install-launchd.sh:54–58` | Unloads the agent and kills existing daemon processes. | Stops the current capture owner. It does not establish or verify consent. |
| `daemon/scripts/install-launchd.sh:88` | Opens the Microphone privacy pane. | Opens the UI only. This command does not grant permission. |
| `daemon/scripts/install-launchd.sh:91` | Runs the daemon from the invoking shell with `"External Headphones"`. | Deliberately triggers real input access as a permission warm-up. |
| `daemon/scripts/install-launchd.sh:95–109` | Waits up to 25 seconds, kills the warm-up process, and prints an assumed-success message. | Does not read authorization status. It can kill a process during an unresolved dialog. |
| `daemon/scripts/install-launchd.sh:140–141` | Copies the LaunchAgent plist and loads it. | Starts the daemon again in a different launch context. Consent attribution must work in this context too. |
| `daemon/scripts/com.honesteq.daemon.plist:16–38` | Runs the loose executable at login and relaunches it after unsuccessful exits, with a three-second throttle. | Can amplify failures. No permission check gates launch or retry. This is a user LaunchAgent, despite the daemon name. |
| `daemon/Makefile:4–9,30–31` | Links a universal command-line executable. | No explicit signing step, bound Info.plist, or app/helper association is present in this build path. |
| `app/build.sh:24–33` | Packages and ad-hoc signs the SwiftUI app. | It does not package or sign `honesteq-daemon`. Signing the UI does not fix the separate daemon identity. |
| `app/Info.plist:9–10` | Defines `com.honestEQ.app`. | No microphone purpose string exists. The current UI does not capture audio. A future UI-owned authorization flow needs suitable metadata. |
| `driver/scripts/install.sh:22–40` | Signs and installs the HAL driver, then restarts Core Audio. | `sudo` requests administrator authentication for system changes. This is separate from microphone consent. The restart can indirectly force new audio access. |
| `driver/scripts/uninstall.sh:44–63` | Removes the HAL driver/system state and restarts Core Audio. | Uses administrator privileges. It does not repair the daemon's TCC identity. |
| `daemon/scripts/uninstall-launchd.sh:47` onward | Unloads the agent, kills the daemon, and removes selected local state. | No microphone request or TCC reset exists in the script. Reinstallation can later start capture again. |

The installer hard-codes `External Headphones`. If that output is absent, startup can spend up to 30 seconds waiting for it. The installer kills its warm-up process after at most 25 seconds. In that case, the warm-up can end before any input access occurs.

Terminal and launchd can produce different responsible-code attribution. That remains an installer risk to test. The captured four-prompt startup consistently attributes access to the daemon, so changing attribution is not required to explain that sequence.

### Driver exposure and indirect paths

| File / function and line | Behavior | Permission relevance |
|---|---|---|
| `driver/HonestEQDriver.c` → `device_GetPropertyData()` — 336, streams at 389–418 | Advertises both virtual output and virtual input streams. | Makes the loopback available as an audio input. Listing the device is not itself a microphone request. |
| Same function — 378–379 | Returns true for default-device eligibility without distinguishing input/output scope. | Other software can consider the virtual input as a default input candidate. No evidence links that to these daemon-named prompts. |
| `stream_GetPropertyData()` — 578 | Reports input direction for `kObjectID_Stream_Input`. | Declares the endpoint that the daemon reads. |
| `HonestEQ_StartIO()` — 1261; `HonestEQ_StopIO()` — 1276 | Maintains stream activity and ring timing. | Driver callbacks, with no permission-request UI or authorization API. |
| `HonestEQ_DoIOOperation()` — 1340; `ReadInput` at 1378 | Copies loopback samples from the driver ring to the input consumer. | Supplies captured music. It does not open the physical headphone microphone. |
| `device_SetPropertyData()` — 491; `HonestEQ_PerformDeviceConfigurationChange()` — 1138 | Requests and applies sample-rate changes. | Can stop/restart device I/O indirectly. No explicit permission request exists here. |
| `routing_check_once()` — 1050; `routing_start_polling()` — 1072 | Polls the target name each second and notifies Core Audio only when it changes. | Renames the existing device. Its UID remains stable. A name notification is not proven to cause another daemon capture session. |
| `daemon/main.c` → `write_routing_plist()` — 1048; `apply_profile_for_device()` — 1306 | Publishes the route and selects the device EQ profile. | Does not request permission. Profile state is separate from TCC state. |
| `daemon/main.c` → `reload_active_profile()` — 1104 | Replaces the EQ processing chain. | Does not recreate AUHALs by itself. |
| `app/Sources/HonestEQ/Services/DaemonBridge.swift` → `bind(to:)` — 114, `writeAndSignalOnBackground()` — 147, `sendSIGHUPToDaemon()` — 196 | Writes EQ parameters and sends SIGHUP to matching daemon processes. | A profile-only change does not rebuild the input. A separately changed output name can activate the daemon's device-switch path. |
| `app/Sources/HonestEQ/Views/DevicesSidebar.swift:21–27` | Uses a placeholder device list. | This UI is not a working device permission controller. It does not currently write the route. |
| `daemon/main.c` → `write_dump_wav()` — 486, called by `input_callback()` — 555 | Saves roughly 15 seconds of already processed virtual input to `/tmp/honesteq_daemon_in.wav`. | This debug recording uses captured samples. It is not an additional microphone authorization request. |

No Accessibility, Automation, camera, or direct TCC API request appears in the inspected executable source. DSP filters and saved EQ profile files do not cause microphone consent dialogs.

## Why the counts can be four and seven

### Four: confirmed repeated consent failure during one startup

The captured process performs its initial audio setup. Core Audio makes multiple microphone access requests for that same process. TCC rejects the saved code requirement on each request, prompts, and returns an allowed result. The next request repeats the failure.

This sequence directly explains a four-prompt experience without a crash or headphone event. Source-level instrumentation is still required to map requests `539.27`, `539.40`, `539.41`, and `539.45` to individual API calls.

### Seven on reconnection: likely amplification of the same failure

A headphone change can affect availability, default output, and sample rate. Each relevant daemon handler can lead to another input lifecycle operation. With the confirmed identity failure, these operations can produce more dialogs.

The rebuild scheduler has specific limits:

1. Its timer starts with the first event. Later events do not restart the 300 ms timer.
2. The pending flag clears before `rebuild_pipeline()` starts.
3. Events during a slow rebuild can schedule another rebuild. The main queue serializes rebuild execution, but it does not reject redundant future rebuilds.
4. There is no comparison between a stable desired configuration and the last applied configuration at the rebuild boundary.
5. Output-only changes recreate the protected input as well as the output.

Therefore, the scheduler is a fixed coalescing window. It does not guarantee one rebuild per physical reconnection. Increasing the delay alone does not repair the permission identity failure.

The code also mutates route globals from Core Audio listeners and the background SIGHUP handler. Rebuilds run on the main queue. A single serialized control path is absent. This is a race risk, not a proven cause of seven dialogs.

The nominal-rate listener stays attached to the original `output_dev`. No remove/rebind operation follows target changes. Wake recovery refreshes the physical output but does not explicitly refresh the virtual input ID or its rate. These are recovery defects to address during the refactor, not established causes of the captured four prompts.

## Ranked causes

| Priority | Finding | Confidence and scope |
|---|---|---|
| 1 | Existing microphone code requirement fails for `honesteq-daemon`, even after allowed results. | Confirmed in the four-prompt startup log. |
| 2 | The live daemon uses a build-specific ad-hoc identity and launches from a replaceable build path. | Confirmed packaging risk. Consistent with the mismatched hashes. The precise persistence failure remains unresolved. |
| 3 | Output changes recreate virtual input. The scheduler permits multiple rebuilds over an extended event sequence. | Confirmed source behavior. A likely amplifier during the reported reconnection. |
| 4 | Permission warm-up and normal launch use separate processes/contexts and assume success. | Confirmed installer design flaw. Not proven responsible for the captured startup sequence. |
| 5 | Watchdog or initialization failures cause launchd retries. | Possible failure amplifier. Not present in the captured four-prompt startup. |
| Rejected as an explanation here | Four/seven devices, browser tabs, or mandatory grants for every headphone. | The dialog and TCC subject identify the same daemon. No evidence supports those explanations. |

## Future refactor plan

### 1. Establish one stable permission owner

Choose a packaged audio owner: the app itself or a properly associated helper. Give that owner a stable installation path, identifier, and signing identity. Use a certificate-backed designated requirement that survives supported updates. Ad-hoc signing alone does not provide that guarantee.

Sign every executable architecture explicitly. Inspect the final daemon or helper signature, not only the app or driver signature. Keep build artifacts separate from the running installed executable.

If a helper remains, validate its responsible-code attribution under both onboarding and launchd. Permission granted to the UI does not automatically authorize an unrelated loose command-line executable.

After the identity is stable, validate migration from the existing broken grant. Any permission reset must target the established app identity as a deliberate recovery step. Resetting permissions is not a substitute for fixing signing and attribution. Apple's reset documentation uses bundle identifiers for targeted resets. [Apple: resetting protected-resource access](https://developer.apple.com/documentation/xcode/resetting-access-to-protected-resources-in-macos)

### 2. Add an explicit permission state

Use one owner for authorization checks and requests before input initialization. Represent `notDetermined`, `requesting`, `authorized`, `denied`, and `restricted` distinctly. Allow only one outstanding request.

For `notDetermined`, request permission once and wait for its result. For `authorized`, start input. For `denied` or `restricted`, keep routing paused and provide a clear status. Hardware callbacks must not independently request consent.

Provide `NSMicrophoneUsageDescription` in the responsible bundle. Add audio-input entitlements if the chosen sandbox or hardened-runtime configuration requires them. Metadata must match the process that actually accesses audio.

The current missing UI purpose string does not prove the current repeated-prompt cause. It becomes necessary when the UI owns the proposed authorization flow.

### 3. Keep the virtual input alive across compatible output changes

Split `rebuild_pipeline()` into input and output lifecycle operations. Preserve the authorized virtual input when its UID, format, and connection remain valid. Replace or rebind only the physical output for compatible output switches.

For incompatible rates or a Core Audio restart, rebuild the affected units through one serialized controller. Refresh both device IDs from stable UIDs and validate their formats first. Correct sample-rate conversion and audio recovery remain required.

### 4. Reconcile events through one controller

Move route state and lifecycle mutations onto one serial control queue. Let listeners submit events rather than stop units or mutate route buffers directly.

Use a cancellable timer that waits for a quiet interval after the latest event. Track a generation number and discard obsolete rebuild work. Compare the desired configuration with the applied configuration before touching audio units.

Use device UIDs for routing identity. Keep display names for the UI. Rebind the sample-rate listener when the physical target changes. Keep permission state independent from `DeviceProfiles.plist`.

### 5. Make failure and install behavior explicit

Replace generic `CHECK` exits around permission-sensitive operations with structured error handling. Report which operation failed and its `OSStatus`. Clean up partially created units after initialization or start failure.

Suspend the watchdog while permission is pending or denied, and during intentional recovery. Apply bounded recovery retries to transient audio failures. Do not repeatedly restart to solve a denied permission.

Replace the install script's timed warm-up with a verified onboarding result from the actual permission owner. Remove the fixed `External Headphones` dependency from consent setup. Start the normal audio service after authorization completes.

Make the WAV debug recording opt-in. It currently records each newly reset input interval automatically. This change improves capture transparency, although it does not fix the prompt loop.

## Evidence required for the remaining seven-prompt diagnosis

Future instrumentation must record these fields outside the real-time audio callback:

- Timestamp, PID, executable build identifier, and permission state.
- Event source, route generation, desired/applied input UID, output UID, and sample rate.
- Input/output unit creation counters and rebuild begin/end events.
- Each `AudioUnitInitialize` and `AudioOutputUnitStart` result separately.
- Whether recovery waits for permission, device availability, or an actual audio fault.
- Request IDs, prompt events, and result events from TCC for the same reproduction window.

The distinction matters: one prompt can produce many log lines, and one input session can involve multiple access checks. Only `AUTHREQ_PROMPTING` events associated with the daemon support a prompt count.

### Read-only diagnostic commands

Run these from the repository root. They inspect the existing process and logs without restarting audio.

```bash
cd "$REPO"
pgrep -x honesteq-daemon
launchctl print "gui/$(id -u)/com.honesteq.daemon"
codesign -dvvv --arch arm64 -r- daemon/build/honesteq-daemon
rg -n '\[rebuild\]|pipeline rebuilt|AUHAL rebuild failed|\[device\]|\[default\]|\[watchdog\]|ERROR:' /tmp/honesteq-daemon.log
```

This command retrieves recent daemon-specific TCC evidence. The log retention window limits older investigations.

```bash
/usr/bin/log show --last 6h --info --debug --style compact \
  --predicate 'subsystem == "com.apple.TCC" AND eventMessage CONTAINS[c] "honesteq"'
```

This command retrieves the four confirmed prompt/result pairs. Result lines omit the subject, so the request IDs provide the association.

```bash
/usr/bin/log show \
  --start '2026-10-04 16:24:01' --end '2026-10-04 16:24:08' \
  --info --debug --style compact \
  --predicate 'subsystem == "com.apple.TCC" AND (eventMessage CONTAINS "msgID=539.27," OR eventMessage CONTAINS "msgID=539.40," OR eventMessage CONTAINS "msgID=539.41," OR eventMessage CONTAINS "msgID=539.45," OR (eventMessage CONTAINS "Failed to match existing code requirement" AND eventMessage CONTAINS "honesteq"))'
```

## Acceptance criteria for the refactor

| Scenario | Required result |
|---|---|
| First use, no prior consent | One dialog from the intended permission owner. Audio starts after Allow. |
| Deny or restricted permission | No retry dialog storm and no launchd restart loop. Clear paused status. |
| Relaunch with unchanged valid identity | Zero microphone dialogs. |
| Supported update with stable signing | Existing consent remains usable. |
| Switch between headphones and speakers | Zero new microphone dialogs after authorization. Correct route and profile. |
| Repeated unplug/replug, wired and Bluetooth | Zero new microphone dialogs. No obsolete rebuilds or unexpected microphone capture. |
| Sample-rate change, sleep/wake, Core Audio recovery | Correct audio recovery and zero new consent dialogs with a valid grant. |
| EQ gain, preamp, or profile-only change | No input recreation and no microphone dialog. |
| Permission revoked externally | Audio capture stops or fails clearly. No forced re-prompt loop. |
| arm64 and x86_64 distribution builds | Each slice validates under the intended signing requirement. |

## Corrections to the older research document

The [archived research notes](archive/research-macos-driver-permissions.md) contain useful historical observations, but their later conclusions conflict with the first section.

- Lines 7–16 identify `honesteq-daemon`. Later claims that these dialogs come from seven browser tabs or apps are unsupported here.
- The claim that Ventura requires a new general microphone grant for every physical device is not supported by Apple's app-level authorization documentation.
- Four dialogs do not prove four pipeline rebuilds. The current startup trace demonstrates four prompts in one daemon process without rebuild log entries.
- The install script never verifies a persistent grant. Its success message cannot establish authorization.
- Code identity is more than a path. The captured TCC failure and hash-based requirements directly demonstrate that distinction.
- Startup does not call the debounced rebuild function. It performs AUHAL creation directly.
- The suggested `tccutil reset Microphone <binary-path>` is not the documented bundle-ID reset form. It is not included as a repair command here.
- Device-name notifications do not change `HonestEQDevice_UID`. Their effect on these prompts remains unproven.

This report supersedes those permission conclusions. It preserves the distinction between confirmed startup evidence and the unresolved seven-prompt reconnection sequence.
