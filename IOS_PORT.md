# iOS port plan

Plan for the iOS version of Arcane Duel: a **native Swift rewrite** in the manner of the Bridge Master iOS port.
Written against the Android `main` at bec55f3 (version 0.2.1), 2026-12-05. Replaces the earlier Kotlin Multiplatform brief;
the choice was made by the user ("I want a rewrite. There will be few new things"), as relayed by the Windows
session.

## Ground rules

- This repository (`MagicDuelsiOS`) holds all iOS work. The Android repository is the submodule `android/`
  (github.com/SmaginStepan/MagicDuelsAndroid) and is **read only** from here: iOS work never changes it.
- This repository is public: no secrets, keys or signing files in git. Nothing is pushed without the user's OK.
- Needed on the Mac: Xcode (first launch needs the admin password), XcodeGen. No JDK or Android SDK.

## Layout

```
android/             submodule: the Android game (rules, art, sounds, strings, golden test data)
project.yml          XcodeGen; the .xcodeproj is generated (to be added)
DuelEngine/          pure-Swift package: game/ and net/, no UIKit; tests run with `swift test`
MagicDuel/           the app: screens, drawing, sounds, storage, ads, purchases (to be added)
tools/               string and sound conversion scripts (to be added)
```

Assets are **referenced in place** in the submodule, not copied: `android/app/src/main/res/drawable-nodpi` and
`android/enemyanims/src/main/assets/anim` (WebP, which iOS decodes natively; load images by name). The `.ogg`
sounds in `android/app/src/main/res/raw` must be converted to `.caf`/`.m4a` (iOS can't play Ogg). Strings are
generated from `values`, `values-es`, `values-ru` with the same keys.

## Porting rules

Verbatim port: same names, structure, constants and order of operations. Port suspected bugs as they are and
report them.

### PvP determinism (hard requirement)

A networked duel (`android/PVP.md`) is a simulation in 60 fixed ticks a second, run by the Kotlin server and both phones
from the same seeds and tap log; a state checksum is compared every second. `Battle`, `Board`, `Rules`,
`SpellGrid`, `Pvp` and `Element` must match Kotlin **bit for bit**.

- `Random(seed: Long)` is `XorWowRandom(seed.toInt(), (seed shr 32).toInt())`. Port it exactly, with
  `nextInt(until)`, `nextInt(from, until)`, `nextFloat()`.
- Port the stdlib helpers built on it as well: `list.shuffled(random)` (starting field) and
  `collection.random(random)`. Swift's own `shuffled`/`randomElement` consume the generator differently.
- `Float` stays 32-bit `Float`, same order of operations (no fused multiply-add). The simulation uses only
  abs/min/max; `pow` appears only in `Opponents.kt` (ladder bots).
- Kotlin `Int` wraps: use `&+ &- &*` (e.g. `Battle.stateHash`, which also hashes `Float` raw bits). Kotlin
  `Float.toInt()` truncates and clamps, and gives 0 for NaN; Swift's `Int32(x)` traps.
- Never let `Set`/`Dictionary` iteration order reach the simulation: Swift's differs from Kotlin's and between runs.
- Sorts and `minBy`/`maxBy` keep Kotlin's tie-breaking (stable, first wins).
- Seat 1 mirroring: wall columns `c → 4 − c`; both sides processed in seat order within a tick.
- `Pvp.PROTOCOL` (now 2) must equal the server's. A rule change on Android has to be ported before iOS can play.
- Same WebSocket JSON protocol (`net/PvpClient.kt`) and leaderboard HTTP API (`net/ScoreClient.kt`).

### Golden test data

Made from the real Kotlin code (`android/server/src/test/.../GoldenData.kt`) into `android/testdata/pvp/`; each
file's `about` field defines its format. `GoldenTests` replays all of it. After a rule change the Android side
regenerates it (`gradlew -p server goldenData`).

## iOS services

| Android | iOS |
|---|---|
| `Choreographer` | `CADisplayLink` |
| `SoundPool` | `AVAudioEngine`/`AVAudioPlayer` |
| `SharedPreferences("magic_duel")` | `UserDefaults`, same keys |
| okhttp WebSocket, `HttpURLConnection` | `URLSessionWebSocketTask`, `URLSession` |
| Play Billing | StoreKit 2, same product ids and amounts |
| AdMob + UMP | Google Mobile Ads + UMP + App Tracking Transparency |
| `AlertDialog` + `EditText` | alert with a text field |
| Haptics, insets, back gesture | `UIImpactFeedbackGenerator`, safe area, on-screen back buttons |
| Play Asset Delivery | bundle everything (about 236 MB); On-Demand Resources later if needed |
| `local.properties` | untracked `Config/Secrets.xcconfig` (score and PvP addresses and keys) |

**Drawing** is the largest part (`GameView` and the `ui/` drawing files, about 7,000 lines of immediate-mode
canvas code). Before porting it, try one animated duel scene to choose between a Core Graphics view (closest to
the Android code) and a GPU-backed renderer, measured on frame rate.

## Reuse from Bridge Master and Preferans iOS

XcodeGen setup (`project.yml`), ads and consent (AdMob, UMP, ATT, SKAdNetwork list, privacy manifest), StoreKit 2
purchase code and the strings generator.

## Phases (each ends with something that runs)

0. **Setup:** Xcode first launch.
1. **Engine (done 2026-12-05):** `DuelEngine` with `game/`, its tests ported to XCTest, golden data matching
   tick for tick.
2. **Duel screen:** drawing prototype, then menu and a full ladder duel on the simulator.
3. **Everything else offline:** all screens, sounds, progress, three languages, name input, haptics, safe area.
4. **Online:** leaderboard and PvP against the same servers; an iOS player duels an Android player.
5. **Store:** purchases, ads with consent and ATT, privacy manifest, icon, TestFlight, listing (`android/art/store/`).

## Staying in step

The Android game keeps changing: the bot and fatality tables in `ui/Avatars.kt`, the strings, balance numbers in
`game/`. To take changes: `git -C android pull origin main`, review what changed in `android/app/src/main`, port
it, run the tests, and commit the new submodule pointer together with the port. The engine was ported from
`game/` as at bec55f3.

## Still for the user

Apple Developer team and bundle id, whether iOS has ads, iOS prices for the essence packs.
