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
project.yml          XcodeGen; the .xcodeproj is generated
Config/              build settings: App.xcconfig (PvP address), Secrets.xcconfig (leaderboard keys, not in git)
DuelEngine/          pure-Swift package: game/ and net/, no UIKit; tests run with `swift test`
MagicDuel/           the app: screens, drawing, sounds, storage, ads, purchases
tools/               scripts that generate the strings and avatar tables and convert the sounds
```

Assets are **referenced in place** in the submodule, not copied: `android/app/src/main/res/drawable-nodpi` and
`android/enemyanims/src/main/assets/anim` (WebP, which iOS decodes natively; load images by name). The `.ogg`
sounds in `android/app/src/main/res/raw` are Ogg, which iOS can't play: `tools/gen_sounds.py` (needs ffmpeg)
converts them to `.caf` in `MagicDuel/Resources/sounds`. Strings are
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
| `Choreographer` | the `MTKView` frame loop |
| `SoundPool` | `AVAudioEngine`/`AVAudioPlayer` |
| `SharedPreferences("magic_duel")` | `UserDefaults`, same keys |
| okhttp WebSocket, `HttpURLConnection` | `URLSessionWebSocketTask`, `URLSession` |
| Play Billing | StoreKit 2, same product ids and amounts |
| AdMob + UMP | Google Mobile Ads + UMP + App Tracking Transparency |
| `AlertDialog` + `EditText` | alert with a text field |
| Haptics, insets, back gesture | `UIImpactFeedbackGenerator`, safe area, on-screen back buttons |
| Play Asset Delivery | bundle everything (about 236 MB); On-Demand Resources later if needed |
| `local.properties` | untracked `Config/Secrets.xcconfig` (score and PvP addresses and keys) |

## Drawing

Decided 2026-12-05: **Metal**. `GameView` draws through a small `Canvas` protocol shaped like
`android.graphics.Canvas` (`Render/Canvas.swift`), so the Android drawing code ports line for line, and
`Render/MetalCanvas.swift` implements it. The same animated duel scene in a Release build on the iPhone 17
Pro Max simulator (1320×2868):

| Renderer | Frames per second | Frame interval, mean / p95 |
|---|---|---|
| Metal, 4× MSAA | 60.0 | 16.7 / 17.3 ms (CPU 2.0 ms, GPU 0.2 ms) |
| Core Graphics | 29.7 | 33.6 / 36.1 ms |

Simulator figures, not a device's. To measure again, launch with `-bench metal` or `-bench coregraphics`
(4 s of warm-up, 15 s measured; prints a `BENCH` line and writes it to the app's Documents).
The shader is compiled at run time from a string (`Render/Shaders.swift`), because Xcode's Metal Toolchain
component isn't installed on the build Mac.

## Reuse from Bridge Master and Preferans iOS

XcodeGen setup (`project.yml`), ads and consent (AdMob, UMP, ATT, SKAdNetwork list, privacy manifest), StoreKit 2
purchase code and the strings generator.

## Phases (each ends with something that runs)

0. **Setup:** Xcode first launch.
1. **Engine (done 2026-12-05):** `DuelEngine` with `game/`, its tests ported to XCTest, golden data matching
   tick for tick.
2. **Duel screen (done 2026-12-05):** drawing prototype, then menu and a full ladder duel on the simulator.
   Includes the lessons, walls, refresh all, cancel, level and end cards, revive and level progress.
3. **Everything else offline (done 2026-12-05):** sounds, haptics, daily gift, shop, options (language, name),
   avatar and pack pickers, fatalities ("Finish him!" on the end card), the rest of the saved progress. Checked
   on the simulator only: sounds not yet checked by ear, haptics not at all. Left for later phases: essence
   packs are free in Debug builds and unavailable in Release until StoreKit; the leaderboard button is dimmed.
4. **Online (done 2026-12-06):** leaderboard
   (`Net/ScoreClient`, `Net/Leaderboard`, its card in `GameView+Popups`) and PvP (`Net/PvpClient`,
   `Net/PvpSession`, `GameView+Pvp`: the PvP screen, the duel with the other player's avatar, the result card,
   give up, the reconnect). Checked on the simulator against the live PvP server with a scripted opponent
   (registered, lobby count, Play, match, casts both ways, hits, Give up, result card, record updated).
   Not checked: a duel to the end by HP or time, the reconnect after a drop or the background, the stalemate,
   the checksums (the server logs a desync, which I can't see), an iOS player against a real Android phone, and
   a score upload that changes a rank. The leaderboard ran against its live server: the signed upload was accepted and the top 10 shows, with the player's own row highlighted. "Invite friends" shares a line
   with the App Store link (since 1.0.1).
5. **Store (done 2026-12-06 except the upload):**
   - Done: essence packs through StoreKit 2 (`Store/Store.swift`, Android's `Billing.kt`: the same product ids
     `essence_10/30/100`, a pack granted once per transaction id, then finished). Debug builds keep the free packs
     unless launched with `-storekit YES`. `Config/Products.storekit` has the Android prices (0.99, 2.49, 6.99; `android/art/store/LISTING.md`) for
     testing in Xcode; they are set again in App Store Connect. Checked on the simulator only that the shop shows
     "···" and "Purchases aren't available right now." when the App Store has no products. **Not checked: a purchase
     itself** (needs Xcode's StoreKit testing or a sandbox account).
   - Done: ads (`Ads/Ads.swift`, Android's `Ads.kt`): the AdMob interstitial after "Skip (watch ad)" once the 10 free
     skips are used, Google's consent form (UMP) with "Privacy choices" in Options, and the App Tracking
     Transparency question after it. Config: `ADS_APP_ID`, `ADS_INTERSTITIAL` in `Config/App.xcconfig` are Google's
     test ids; the real iOS ones go into `Config/Secrets.xcconfig` (not the Android ones). Debug builds always use
     the test unit. Checked on the simulator with test ads: the consent form, the tracking question, "Privacy
     choices", the test ad after Skip, and the next duel after closing it. Not checked: real ads (needs the iOS
     AdMob app and a store page), the ads in Russian and Spanish. The SKAdNetwork list holds only Google's id: add
     Google's full AdMob list (50 ids, `project.yml`) since build 2.
   - Done: privacy manifest (`MagicDuel/PrivacyInfo.xcprivacy`: ad tracking, the player id and name, UserDefaults and
     boot-time reasons), app icon (the Android `sigil.png`, 1024×1024 without transparency, in `Assets.xcassets`),
     the version 1.0 (build 1), six 1320×2868 screenshots in `store/screenshots` (menu, duel, victory, fatality, shop,
     leaderboard; taken in the simulator, JPEG because App Store Connect refuses an alpha channel), the texts in
     `store/LISTING.md`. The Release archive builds and exports for the App Store with team XHBZVNJQ2J (Apple
     Distribution certificate, explicit profile); the package is 236 MB.
   - Build 2 (1.0): the full SKAdNetwork list, the tracking question in Russian and Spanish
     (`MagicDuel/Localization/*.lproj/InfoPlist.strings`, so the App Store also lists the three languages). The real
     iOS AdMob ids are in `Config/Secrets.xcconfig` (build 1 already had them).
   - Released: 1.0 (build 2) went live on 2026-12-08 in 174 countries (China mainland left out: it needs a game
     licence). App Store page: https://apps.apple.com/app/id6843640992. The purchase and the game were tried on an iPad
     through TestFlight.
   - 1.0.1 (build 3): "Invite friends" shares the App Store link, and the version's marketing URL is
     https://preferansmaster.com, which AdMob reads to find `app-ads.txt` (version 1.0 had none, so AdMob couldn't
     verify the app; the field can't change on a live version).
   - 1.0.2 (build 4): the Spanish store texts say "combinar 3" instead of "tres en raya" (tic-tac-toe). Mirrors Android 0.2.2 (`android/` moved to 2a93b9d): the name box shows an "n/14" counter, and the leaderboard asks for a name first while there is none (`leaderboard_name_title`). The in-game language already comes from `strings.json` and the saved choice, so that fix was not needed.
   - 1.0.3 (build 5): mirrors Android 0.2.3 (`android/` at 09a3415). The five new fatality cards come with the submodule's `drawable-nodpi` folder (the shop already crops a card to its opaque part). `Art.release()` frees every decoded picture when the app enters the background or memory runs short (a generation counter drops decodes still running), and `GameView.restoreArt()` decodes the duel's art again on return.
   - 1.0.4 (build 6): mirrors Android 0.2.4 (`android/` at e0bb29d). A player without a name gets a random mage name (`MageNames.swift`, flag `nameRandom`), and the first-launch and leaderboard questions ask while it is random. Long avatar and pack names shrink to fit their cards (`fitLabel`).
   - 1.0.5 (build 7): no code change. The version exists to add an app preview video to the store page. The video is captured from the iOS app: a Debug build with `-capture <folder> -captureIcon <icon png>` (`App/Capture.swift`) writes the frames and the sounds, `tools/make_preview.py` puts them together (886x1920, 30 fps; the Chrome upload takes under 10 MB).
   - 1.0.6 (build 8): mirrors the new level 1 tutorial of Android 0.2.5 (`android/` at fef1abf): a prepared first duel (`Tutorial.battle`), a hand on the best spell (`Aim.swift`, `UI/PointingHand.swift`) and the new hint order. Not ported from that release: practice duels against AI, funnel analytics and the name test. Until practice is ported, `strings.json` keeps the old `pvp_alone` text: `gen_strings.py` would bring in the new one, which offers practice.
   - 1.0.6 (build 9): adds Android 0.2.6 and 0.2.7 (`android/` at c3c8b7d); build 8 was never uploaded, so the version stays. A first launch opens the tutorial duel, the name is asked after the first win and the daily gift waits for the second; level 2 is a guided lesson on walls and "Refresh all" (`WallTutorial`); from level 5 another player can challenge you during a level (hello `"ladder":true`, `avail`/`answer`/`challenge`/`challenge_off`), with a "Duel challenges" switch in Options. The later avatars' fatality clips come from the submodule's `extraanims/` folder and ship inside the app. Not ported: analytics events, the asset pack split and its still pictures, practice duels.
   - 1.0.7 (build 10): adds Android 0.2.8 (`android/` at e2cbea4): the clearing-the-field hit and its counter (not online: PvP stays protocol 2), the new level 2 lesson, faster early bots, the duel of the day (`Net/Dailies.swift`, `UI/GameView+Daily.swift`, the submodule's `assets/daily/duels.txt`) with its own leaderboards (Debug builds use `test-daily-…`), and the reminder as a local notification (`App/Reminder.swift`). Debug launch arguments: `-dayShift N`, `-remindSoon N` (seconds). Not ported: analytics events, the try-out build. `pvp_alone` still keeps its old text.
   - 1.0.8 (build 11): adds Android 0.2.9 (`android/` at 7db8441): a full field loses against bots, three free revives a day and then 1 essence, and leaving a running bot duel counts as a loss (also when the app is closed in the background). Online duels are unchanged.
   - 1.0.9 (build 12): the store rating prompt from Android (`android/` at f6bb62b, RatingPrompt): after reaching levels 3, 5 and 8 and after the day's first win of the duel of the day, at most 3 asks, 7 days apart. StoreKit doesn't report its card, so the game waits from the moment its window appears until the next touch.

## Staying in step

The Android game keeps changing: the bot and fatality tables in `ui/Avatars.kt`, the strings, balance numbers in
`game/`. To take changes: `git -C android pull origin main`, review what changed in `android/app/src/main`, port
it, run the tests, and commit the new submodule pointer together with the port. After changes to the strings
or to `ui/Avatars.kt`, run `python3 tools/gen_strings.py` and `python3 tools/gen_avatars.py`; after changes to
the sounds, `python3 tools/gen_sounds.py`. The engine was ported from
`game/` as at bec55f3.

## Still for the user

Apple Developer team and bundle id, whether iOS has ads, iOS prices for the essence packs.
