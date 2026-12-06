# Arcane Duel for iOS

Native Swift version of the Android game [MagicDuelsAndroid](https://github.com/SmaginStepan/MagicDuelsAndroid),
which is included as the submodule `android/`.

```
git clone --recurse-submodules https://github.com/SmaginStepan/MagicDuelsiOS.git
cd MagicDuelsiOS/DuelEngine
swift test
```

To run the game in the simulator (needs [XcodeGen](https://github.com/yonaskolb/XcodeGen)):

```
xcodegen
open MagicDuel.xcodeproj
```

In a Debug build a tap on the enemy's name wins the duel, the shop's essence packs are free, and the launch
argument `-autoplay YES` makes the game play itself (add `-autoplayFinish YES` to play the fatalities too).

The plan and porting rules are in [IOS_PORT.md](IOS_PORT.md).
