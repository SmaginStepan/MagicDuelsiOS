import DuelEngine
import Foundation

enum Pal {
    static let SKY_TOP: ARGB = 0xFF0B0A24
    static let SKY_BOTTOM: ARGB = 0xFF2A1442
    static let PANEL: ARGB = 0xE6130E2A
    static let PANEL_EDGE: ARGB = 0xFF3E3170
    static let TILE: ARGB = 0xFF231B42
    static let TILE_EMPTY: ARGB = 0x991A1433
    static let CARD: ARGB = 0xFF1A1236
    static let TEXT: ARGB = 0xFFEDE7FF
    static let TEXT_DIM: ARGB = 0xFF9C92C8
    static let PLAYER_HP: ARGB = 0xFF39D3B0
    static let ENEMY_HP: ARGB = 0xFFFF5A6E
    static let DAMAGE: ARGB = 0xFFFF8A96
    static let HP_BACK: ARGB = 0xFF2A2045
    static let HP_TRAIL: ARGB = 0xFFFFF1C9
}

/// The whole game screen (Android's ui/GameView.kt): draws the menu and the duel and turns taps into
/// casts. Layout is portrait and scales from one unit `u` (the size of a field cell), in pixels.
///
/// This file holds the state, the simulation step and the duel's input; the popups' actions are in
/// GameView+Actions, the drawing in GameView+Duel, GameView+Overlays, GameView+Popups and
/// GameView+Fatality; the PvP screen and online duels in GameView+Pvp. 
final class GameView {
    final class HitGroup {
        let target: Side
        let damage: Int
        /// The damage shows this far beside its usual place.
        let shift: Float
        var landed = false

        init(_ target: Side, _ damage: Int, _ shift: Float = 0) {
            self.target = target
            self.damage = damage
            self.shift = shift
        }
    }

    /// Magic of `element` flying from a burst globe at (x0, y0) to (x1, y1) along a curve bent
    /// through (cx, cy); air and lightning zap there in a straight line.
    final class Spark {
        let x0: Float, y0: Float, cx: Float, cy: Float, x1: Float, y1: Float
        let element: Element
        let delay: Float
        let duration: Float
        let hit: HitGroup?
        let seed: Int32
        var t: Float = 0

        init(_ x0: Float, _ y0: Float, _ cx: Float, _ cy: Float, _ x1: Float, _ y1: Float, _ element: Element,
             _ delay: Float, _ duration: Float, _ hit: HitGroup?, _ seed: Int32) {
            self.x0 = x0
            self.y0 = y0
            self.cx = cx
            self.cy = cy
            self.x1 = x1
            self.y1 = y1
            self.element = element
            self.delay = delay
            self.duration = duration
            self.hit = hit
            self.seed = seed
        }
    }

    /// An effect to start `t` seconds from now.
    final class Later {
        var t: Float
        let run: () -> Void

        init(_ t: Float, _ run: @escaping () -> Void) {
            self.t = t
            self.run = run
        }
    }

    /// A hit burst playing on `side`'s mage.
    struct HitBurst {
        let side: Side
        let element: Element
        let flip: Bool
        let spin: Float
        var t: Float = 0
    }

    struct FloatText {
        let text: String
        let x: Float
        let y: Float
        let color: ARGB
        let size: Float
        var duration: Float = 1.1
        var t: Float = 0
    }

    struct Ring {
        let x: Float
        let y: Float
        let color: ARGB
        let r0: Float
        let r1: Float
        let duration: Float
        var t: Float = 0
    }

    /// A wall that just broke: it bursts apart over `WALL_BREAK_TIME`.
    struct BrokenWall {
        let x: Float
        let y: Float
        let look: Int
        let mine: Bool
        var t: Float = 0
    }

    struct Bolt {
        let x0: Float, y0: Float, x1: Float, y1: Float
        let color: ARGB
        var t: Float = 0
    }

    enum Screen { case menu, battle, pvp }
    enum Dialog { case restart, surrender, leaderboard, pvp, options, avatar, packs, daily, revive, shop, unlock, challenge, day, leaveDay, forfeit }

    /// The shop's tabs.
    enum ShopTab: String, CaseIterable {
        case essence, avatars, packs, fatalities

        var labelRes: String { "shop_\(rawValue)" }
    }

    /// The name question, for the app to show with the phone's keyboard.
    struct NamePrompt {
        let title: String
        let text: String
        let hint: String
        let save: String
        let cancel: String
        let maxLength: Int
        let done: (String) -> Void
        /// After Save or Cancel (once `done` has run, if it did).
        var closed: (() -> Void)? = nil
    }

    // ---- saved progress and settings ----
    let prefs = UserDefaults.standard
    var level: Int
    var tutorialDone: Bool
    var wallTutorialDone: Bool
    var refreshTutorialDone: Bool
    var played: Bool

    // ---- settings (Options) ----
    /// "en", "ru" or "es"; first time: the phone's language if the game has it, else English.
    var language: String
    var str: Strings
    var soundOn: Bool
    /// Other players may challenge you to a duel while you play the ladder (`stepChallenge`).
    var challengesOn: Bool
    /// Your name. A player who hasn't chosen one gets a random mage name, so nobody is "You" on the leaderboard.
    var playerName: String
    /// True while your name is still the random one: the first launch and the leaderboard ask you to choose.
    var nameIsRandom: Bool

    /// The paid avatars you have unlocked (by id); the free one is always yours.
    var ownedAvatars: Set<String>
    /// A paid avatar you haven't unlocked goes back to the free one.
    var avatar: Avatar
    /// The element packs you have unlocked (by id); the classic look is always yours.
    var ownedPacks: Set<String>
    /// The element pack in use: the look of the globes, shots and walls.
    var pack: ElementPack
    /// The fatalities you have unlocked (by id); none is free.
    var ownedFatalities: Set<String>
    /// The fatality "Finish him!" plays: the last one picked or bought (saved).
    var chosenFatality: Fatality?
    /// How many times you've skipped a fatality (saved): the first FREE_SKIPS show no ad.
    var skipsUsed: Int

    /// Essence (it unlocks avatars, element packs and fatalities) and the daily gift's streak.
    let economy: Economy
    /// The online leaderboard: your best level and name (server settings in Config/Secrets.xcconfig).
    let leaderboard = Leaderboard(client: ScoreClient.fromBundle())
    /// Online duels against other players (PVP.md; the server's address is in Config/App.xcconfig): the
    /// PvP screen and the duel. The other player sees your name, avatar and element pack.
    lazy var pvp = PvpSession(client: PvpClient.fromBundle()) { [unowned self] in
        ["name": displayName, "avatar": avatar.id, "pack": pack.id]
    }
    /// The online duel on screen (nil: the ladder's duel is), and the other player's avatar in it.
    var pvpDuel: PvpDuel?
    var pvpAvatar = Avatars.all[0]
    /// The try at the duel of the day, on screen or waiting in the menu; nil when there is none (the ladder's duel
    /// waits meanwhile).
    var daily: DailyTry?
    /// The day whose next try at the duel of the day is a revive (`payRevive`): a try that day was lost, or left
    /// while it was on. `Economy.NEVER` when the next try is free.
    var dailyLostDay: Int64
    /// What "Leave" in the `forfeit` question does, and the popup that "Keep fighting" goes back to.
    var pendingForfeit: (() -> Void)?
    var forfeitFrom: Dialog?
    /// Debug builds only (launch with `-dayShift 3`): so many days later, to see the other days' duels.
    var dayShift: Int64 = 0
    /// The duels of the day, your best results in them and their leaderboards. Debug builds have boards of their
    /// own, so that testing never shows up among the players.
    lazy var dailies = Dailies(playerId: leaderboard.playerId) { board in
        #if DEBUG
        ScoreClient.fromBundle(board: "test-\(board)")
        #else
        ScoreClient.fromBundle(board: board)
        #endif
    }
    /// The duel of the day's card was shown once on its own (`stepDailyIntro`); and it is that first time now.
    var dailyIntroSeen: Bool
    var dailyIntro = false
    /// The leaderboard popup shows the day's board, not the ladder's.
    var dayBoard = false
    /// You want to be reminded of the next duel of the day (it works only while the phone allows it).
    var remindWanted: Bool
    var dayFieldShown: (day: Int64, field: Board)?
    /// The number the counter above the field showed last, 1 fading to 0 after it changed, and the number its
    /// colour is for (it follows the real one quickly, so that the colours run into each other).
    var clearCount: Int?
    var clearCountPop: Float = 0
    var clearCountShade: Float = 0

    /// The ladder's lesson, put aside while an online duel or the duel of the day is on.
    var ladderTutorial: Lesson?
    /// Ticks of the online duel due to run now (see stepOnline).
    var tickBudget: Float = 0
    /// The online duel was found in a ladder level: it begins with "Opponent found!".
    var foundWhilePlaying = false
    /// The online duel came from a challenge in a ladder level: afterwards that level goes on.
    var duelFromLadder = false
    /// The level (as `level`) in which you were last challenged: each level brings one challenge at most.
    var challengedAtLevel = -1
    /// The challenge the message on screen is about (it may change to the next player while it's open).
    var shownChallenge = 0
    /// The app is not in front: no challenges meanwhile.
    var inactive = false
    /// The name question is up: the duel behind it waits.
    var naming = false
    /// Since the online duel's result came, and since its card began to show (0 until then).
    var pvpResultAge: Float = 0
    var pvpResultT: Float = 0
    /// Today's gift, waiting in its popup until you collect it (nil when there is none), and its day.
    var dailyGift: Economy.Gift?
    var dailyGiftDay: Int64 = 0
    /// The essence counter as shown: after a gift or a pack it counts up to the real amount.
    var shownEssence: Float = 0
    /// 1 right after essence was added, easing to 0: the counter's crystal flares up.
    var essencePulse: Float = 0

    /// The "Choose your avatar" popup was opened from Options (closing it goes back there).
    var avatarFromOptions = false
    /// Where "Choose element pack" was opened from: Options, "Choose your avatar" or the menu (nil).
    var packsFrom: Dialog? = .options
    /// What is in the unlock popup, and the popup it was opened from (closing goes back there).
    var unlocking: Avatar?
    var unlockingPack: ElementPack?
    var unlockingFatality: Fatality?
    var unlockFrom: Dialog?
    /// The shop's open tab (it stays open the next time, except where a button opens a given tab).
    var shopTab = ShopTab.essence
    /// What the shop last said under the essence packs, and when.
    var shopNote = ""
    /// The shop's essence packs through the App Store (Store/Store.swift): `buyEssence` opens the purchase sheet
    /// for a pack (nil in Debug builds, where packs are free to test with; launch with `-storekit YES` to use
    /// the store there), and `essencePrice` is a pack's price in the player's currency once the App Store has sent it.
    var store: Store?
    var buyEssence: ((Int) -> Void)?
    var essencePrice: (Int) -> String? = { _ in nil }
    /// Every purchase already granted (saved with the essence), so a transaction seen again grants nothing.
    var grantedPurchases: Set<String> = []
    var shopNoteAt: Float = -10

    /// The fatality playing after a win (nil when none), the `clock` it started at, where the two stood
    /// (they move from there) and where they go.
    var fatality: Fatality?
    var fatalityAt: Float = 0
    var fatalityFrom = RectF()
    var fatalityPlayerFrom = RectF()
    var fatalityEnemy = RectF()
    var fatalityPlayer = RectF()
    /// How far the fatality's sounds have got: 0 none yet, 1 the shot launched, 2 it hit.
    var fatalityCue = 0
    /// The victory card's buttons, once they show (empty until then).
    var endFinish = RectF()
    var endSkip = RectF()
    var endChoose = RectF()
    /// True once Skip was tapped, until the next duel starts: a second tap doesn't skip twice.
    var skipping = false
    /// Set by the app: shows a full-screen interstitial ad and then runs its argument (nil: no ads). "Skip
    /// (watch ad)" goes on to the next duel through it.
    var showInterstitial: ((@escaping () -> Void) -> Void)?
    /// Whether Options shows "Privacy choices" next to "Privacy policy" (players asked for ads consent: the EEA,
    /// the UK and Switzerland, some US states), and what it opens; both set by the app.
    var privacyOptionsRequired: () -> Bool = { false }
    var showPrivacyOptions: (() -> Void)?
    /// Set by the app: asks the store for its rating card (nil: never asked, as while the preview video is recorded).
    var requestRating: (() -> Void)?
    /// When the store was last asked, and how often.
    var rating = RatingPrompt()
    /// Seconds since a screen that ends a win worth a rating came up; nil: nothing to ask.
    var ratingAfter: Float?
    /// True while the store's card is up (set by the app), until the next touch: the game waits.
    var ratingCardUp = false

    /// Set by the app: shows the name question; opens a web page.
    var askName: ((NamePrompt) -> Void)?
    var openURL: ((String) -> Void)?
    /// Set by the app: the share sheet with a line of text.
    var share: ((String) -> Void)?


    /// The ladder's duel (it waits as it was while an online duel is on).
    var ladder: Battle
    /// The duel on screen: the online or the day's one while it's up, else the ladder's.
    var battle: Battle {
        get { pvpDuel?.battle ?? daily?.battle ?? ladder }
        set { ladder = newValue }
    }
    var tutorial: Lesson?
    /// What the lesson's hand is on: a spell of the grid, a wall button (its column) or Refresh all (nothing
    /// while it is hidden); which of them the lesson asked for; and how long the hand has been there.
    var handCell: Cell?
    var handWall: Int?
    var handRefresh = false
    var handFor: Point?
    var handT: Float = 0
    let art: Art
    let sounds = Sounds()
    let haptics = Haptics()

    /// Which of the avatar's three cast animations the current cast plays.
    var castAnim = 0
    // The pose your avatar was in when its last cast ended, fading into the idle pose.
    var lastCastAnim: Anim?
    var lastCastFrame = 0
    var castEndedAt: Float = -1
    // The same for the bot's sprite.
    var enemyLastCastAnim: Anim?
    var enemyLastCastFrame = 0
    var enemyCastEndedAt: Float = -1

    var screen = Screen.menu
    var dialog: Dialog?
    /// Time since you went down (your collapse plays over it).
    var downTimer: Float = 0
    /// How far the revive in its popup has played, or -1 while the popup offers it.
    var reviveT: Float = -1
    var dialogOpenedAt: Float = 0
    var menuButtons: [String: RectF] = [:]
    var dialogButtons: [String: RectF] = [:]
    var dialogCard = RectF()
    var battleMenuButton = RectF()
    /// The enemy's name and HP bar: in debug builds a tap there wins the round at once.
    var enemyHpRect = RectF()
    var cancelCastButton = RectF()
    /// Your mage in the duel: a tap there opens "Choose your avatar".
    var playerAvatarRect = RectF()
    var refreshButton = RectF()
    var refreshShow: Float = 1
    var hintCloseButton = RectF()
    var closedHints: Set<String> = []
    /// 1 right after the bot's queue moved up by one spell, easing to 0.
    var queueShift: Float = 0
    #if DEBUG
    var autoplayWait: Float = 1
    #endif

    var clock: Float = 0
    var endTimer: Float = 0

    // ---- layout, in pixels ----
    var width: Float = 0
    var height: Float = 0
    var u: Float = 1
    var left: Float = 0
    var right: Float = 0
    var fieldLeft: Float = 0
    var fieldTop: Float = 0
    /// Size of a field cell: `FIELD_SCALE` layout units.
    var fu: Float = 1
    var enemyTop: Float = 0
    var gridLeft: Float = 0
    var gridTop: Float = 0
    var tile: Float = 0
    var tileGap: Float = 0
    var playerTop: Float = 0
    var playerX: Float = 0
    var playerFoot: Float = 0
    var playerH: Float = 0
    var enemyX: Float = 0
    var enemyFoot: Float = 0
    var enemyH: Float = 0
    var safeTop: Float = 0
    var safeBottom: Float = 0

    // ---- effects ----
    var sparks: [Spark] = []
    var later: [Later] = []
    let effects = Effects()
    var sparkTail = [Float](repeating: 0, count: Effects.TAIL_POINTS * 2)
    var freezing: [Globe] = []
    var bursts: [HitBurst] = []
    var texts: [FloatText] = []
    var rings: [Ring] = []
    var bolts: [Bolt] = []
    var flash: [Float] = [0, 0]
    var shake: [Float] = [0, 0]
    var shownHp: [Float] = [0, 0]
    var trailHp: [Float] = [0, 0]
    var afterglow: [Float] = [0, 0]
    var lastCastColor: [ARGB] = [0, 0]
    var tilePop = Array(repeating: [Float](repeating: 1, count: Rules.GRID_COLS), count: Rules.GRID_ROWS)
    var tappedRow = -1
    var tappedCol = -1
    /// The glyph ring style of each side's current cast; every new cast takes the next style.
    var ringStyle = [0, 1]
    /// Per field cell, 0..1 as a new wall grows in (negative while it waits its turn).
    var wallRise = Array(repeating: [Float](repeating: 1, count: Rules.COLS), count: Rules.ROWS)
    /// How usable each wall button looks, 0..1.
    var wallButtonShow = [Float](repeating: 1, count: Rules.COLS)
    var brokenWalls: [BrokenWall] = []
    /// Time since the training dummy was last hit, or -1.
    var dummyHitT: Float = -1

    // ---- paints ----
    let fill = Paint.fill()
    let stroke = Paint.stroke()
    let dashed: Paint = {
        let p = Paint.stroke()
        p.roundCap = false
        return p
    }()
    let text = Paint()
    let bitmapPaint = Paint()
    /// Draws your avatar (alpha fades it, a colour filter flashes it).
    let avatarPaint = Paint()
    /// Draws bitmaps in greys only: disabled wall buttons.
    let greyPaint: Paint = {
        let p = Paint()
        p.colorFilter = .grey
        return p
    }()
    let path = Path()
    let stars: [Float]

    init(art: Art) {
        self.art = art
        let prefs = UserDefaults.standard
        func flag(_ key: String, _ fallback: Bool) -> Bool { prefs.object(forKey: key) == nil ? fallback : prefs.bool(forKey: key) }
        let level = max(0, prefs.integer(forKey: Keys.level))
        self.level = level
        tutorialDone = flag(Keys.tutorialDone, level > 0)
        wallTutorialDone = flag(Keys.wallTutorialDone, level > 1)
        refreshTutorialDone = flag(Keys.refreshTutorialDone, false)
        played = flag(Keys.played, level > 0)
        let saved = prefs.string(forKey: Keys.language).flatMap { Strings.LANGUAGES.contains($0) ? $0 : nil }
        let language = saved ?? Strings.deviceLanguage
        self.language = language
        str = Strings(language: language)
        soundOn = flag(Keys.sound, true)
        challengesOn = flag(Keys.challenges, true)
        let savedName = prefs.string(forKey: Keys.playerName) ?? ""
        if savedName.trimmingCharacters(in: .whitespaces).isEmpty {
            playerName = MageNames.random(language)
            nameIsRandom = true
            prefs.set(playerName, forKey: Keys.playerName)
            prefs.set(true, forKey: Keys.nameRandom)
        } else {
            playerName = savedName
            nameIsRandom = prefs.bool(forKey: Keys.nameRandom)
        }
        let ownedAvatars = Set(prefs.stringArray(forKey: Keys.ownedAvatars) ?? [])
        self.ownedAvatars = ownedAvatars
        let chosen = Avatars.byId(prefs.string(forKey: Keys.avatar))
        avatar = !chosen.paid || ownedAvatars.contains(chosen.id) ? chosen : Avatars.all[0]
        let ownedPacks = Set(prefs.stringArray(forKey: Keys.ownedPacks) ?? [])
        self.ownedPacks = ownedPacks
        let chosenPack = ElementPacks.byId(prefs.string(forKey: Keys.pack))
        pack = !chosenPack.paid || ownedPacks.contains(chosenPack.id) ? chosenPack : ElementPacks.CLASSIC
        ownedFatalities = Set(prefs.stringArray(forKey: Keys.ownedFatalities) ?? [])
        chosenFatality = Fatalities.byId(prefs.string(forKey: Keys.fatality))
        skipsUsed = prefs.integer(forKey: Keys.skipsUsed)
        grantedPurchases = Set(prefs.stringArray(forKey: Keys.purchases) ?? [])
        func int(_ key: String, _ fallback: Int) -> Int { prefs.object(forKey: key) == nil ? fallback : prefs.integer(forKey: key) }
        economy = Economy(
            essence: int(Keys.essence, Economy.START_ESSENCE),
            lastClaimDay: (prefs.object(forKey: Keys.lastClaimDay) as? NSNumber)?.int64Value ?? Economy.NEVER,
            streakDay: int(Keys.streakDay, 0),
            lastDuelDay: (prefs.object(forKey: Keys.lastDuelDay) as? NSNumber)?.int64Value ?? Economy.NEVER,
            reviveDay: (prefs.object(forKey: Keys.reviveDay) as? NSNumber)?.int64Value ?? Economy.NEVER,
            revivesUsed: int(Keys.revivesUsed, 0)
        )
        rating = RatingPrompt(asks: int(Keys.ratingAsks, 0),
                              lastDay: (prefs.object(forKey: Keys.ratingDay) as? NSNumber)?.int64Value ?? RatingPrompt.NEVER)
        dailyLostDay = (prefs.object(forKey: Keys.dailyLostDay) as? NSNumber)?.int64Value ?? Economy.NEVER
        dailyIntroSeen = prefs.bool(forKey: Keys.dailyIntro)
        remindWanted = prefs.bool(forKey: Keys.remind)
        #if DEBUG
        dayShift = Int64(prefs.integer(forKey: "dayShift"))
        #endif
        shownEssence = Float(economy.essence)
        let random = KotlinRandom(7)
        stars = (0..<(GameView.STAR_COUNT * 3)).map { _ in random.nextFloat() }
        ladder = Battle(Opponents.forLevel(level))
        sounds.enabled = soundOn
        art.pack = pack
        startBattle()
        lostWhileClosed()
        pvp.onDuelFound = { [unowned self] in startPvpDuel($0) }
        pvp.onNobodyFree = { [unowned self] in
            if screen == .battle && pvpDuel == nil {
                texts.append(FloatText(text: s("challenge_nobody"), x: width / 2, y: challengeNoteY, color: Pal.TEXT_DIM,
                                       size: 0.32 * u, duration: 2.6))
            }
        }
        // After a reconnect the duel is rebuilt as it is now: the effects of the old copy go.
        pvp.onDuelRebuilt = { [unowned self] in resetEffects() }
        checkDailyGift()
        if !played { startFirstDuel() }
        // The leaderboard gets your level (players from before it existed join with theirs).
        leaderboard.reached(level + 1, displayName)
        dailies.sync(displayName) // a result from when the phone was offline
        startStore()
    }

    /// The app was closed in the background in the middle of a bot duel (`pause`): that duel counts as lost. The
    /// ladder's starts with you down (the revive popup comes), and the next try at that day's duel is a revive.
    private func lostWhileClosed() {
        guard let left = prefs.string(forKey: Keys.duelLeft) else { return }
        prefs.removeObject(forKey: Keys.duelLeft)
        if left == Keys.duelLeftLadder {
            ladder.forfeit()
        } else if left.hasPrefix(Keys.duelLeftDaily), let day = Int64(left.dropFirst(Keys.duelLeftDaily.count)) {
            dailyLostDay = day
        }
        save()
    }

    /// The app came up: connect again on the PvP screen or in an online duel (a duel rebuilds from the server's log).
    func resume() {
        inactive = false
        // Still here: the duel that was on goes on, nothing was lost.
        prefs.removeObject(forKey: Keys.duelLeft)
        restoreArt()
        store?.restore()
        if screen == .pvp || pvpDuel != nil { pvp.open() }
    }

    /// Frees every decoded picture while the app is out of sight (a big background footprint is what gets an
    /// app killed first); `restoreArt` decodes the duel's again.
    func releaseArt() {
        art.release()
    }

    /// Starts decoding the duel's pictures again: element sheets, the wall break, the next cast, the sprites.
    func restoreArt() {
        art.preload(battle.elements)
        if battle.opponent.walls { art.prepareWallBreak() }
        art.prepareAvatarCast(avatar, castAnim)
        prepareSprites()
    }

    /// In the background the app is offline: a duel pauses for the other player (20 s at most).
    func pause() {
        inactive = true
        // If the app is closed in the background, a bot duel that was on counts as lost at the next start.
        if ladder.inProgress && level >= 2 {
            prefs.set(Keys.duelLeftLadder, forKey: Keys.duelLeft)
        } else if let daily, daily.battle.inProgress {
            prefs.set(Keys.duelLeftDaily + String(daily.day), forKey: Keys.duelLeft)
        } else {
            prefs.removeObject(forKey: Keys.duelLeft)
        }
        pvp.close()
    }

    func s(_ key: String) -> String { str(key) }

    func s(_ key: String, _ first: CVarArg, _ rest: CVarArg...) -> String {
        String(format: str(key), arguments: [first] + rest)
    }

    /// The opponent's name in the chosen language.
    func opponentName(_ o: Opponent) -> String {
        if let daily, o.name == daily.battle.opponent.name { return dailyName(daily.duel.mage) }
        if o.dummyIndex >= 0 { return str.array("dummy_names")[o.dummyIndex] }
        if o.titleIndex >= 0 { return s("opponent_fmt", str.array("mage_titles")[o.titleIndex], str.array("mage_names")[o.nameIndex]) }
        return o.name
    }

    /// "Nightmare" for the ladder's first repeat, "Nightmare n" for its n-th after that, else nil.
    func nightmareLabel(_ o: Opponent) -> String? {
        if o.nightmare == 1 { return s("nightmare") }
        if o.nightmare > 1 { return s("nightmare_fmt", o.nightmare) }
        return nil
    }

    var displayName: String {
        playerName.trimmingCharacters(in: .whitespaces).isEmpty ? s("default_name") : playerName
    }

    func owns(_ a: Avatar) -> Bool { !a.paid || ownedAvatars.contains(a.id) }
    func ownsPack(_ p: ElementPack) -> Bool { !p.paid || ownedPacks.contains(p.id) }
    func ownsFatality(_ f: Fatality) -> Bool { ownedFatalities.contains(f.id) }

    /// The fatality "Finish him!" plays now: the chosen one if you own it, else the first you own.
    func defaultFatality() -> Fatality? {
        if let chosenFatality, ownsFatality(chosenFatality) { return chosenFatality }
        return Fatalities.all.first { ownsFatality($0) }
    }

    /// The current opponent's avatar: nil for the dummies and for mages without one yet.
    var enemyAvatar: EnemyAvatar? {
        if let daily, pvpDuel == nil { return DailyAvatars.of(daily.duel.mage) }
        return battle.opponent.kind == .dummy ? nil : EnemyAvatars.forMage(Opponents.mageOf(level - Opponents.dummyCount))
    }

    // ================================================================ layout

    func layoutFor(_ w: Float, _ h: Float, safeTop: Float, safeBottom: Float) {
        width = w
        height = h
        self.safeTop = safeTop
        self.safeBottom = safeBottom
        let availH = h - safeTop - safeBottom
        let contentUnits = 5 * GameView.FIELD_SCALE + 2 * GameView.FLIGHT_ZONE
        u = min(w / contentUnits, availH / (17.25 + GameView.WALL_BAND))
        fu = u * GameView.FIELD_SCALE
        effects.u = fu
        let contentW = u * contentUnits
        left = (w - contentW) / 2
        right = left + contentW
        fieldLeft = left + GameView.FLIGHT_ZONE * u
        enemyTop = safeTop + 0.3 * u

        tile = 1.19 * u
        tileGap = 0.15 * u
        let gridH = 5 * tile + 4 * tileGap
        let gridW = 3 * tile + 2 * tileGap
        gridTop = h - safeBottom - 0.4 * u - gridH
        gridLeft = right - 0.3 * u - gridW
        playerTop = gridTop - 0.95 * u

        // The opponent grows into the room a tall screen leaves between its row and the field.
        let spare = playerTop - (enemyTop + 2.45 * u) - GameView.WALL_BAND * u - 5 * fu
        let grow = ((spare - 0.35 * u) * 0.6).clamped(0, GameView.ENEMY_GROW_MAX * u)

        // The wall buttons sit in a band right above the field.
        let enemyBottom = enemyTop + 2.45 * u + grow
        fieldTop = (enemyBottom + GameView.WALL_BAND * u + playerTop) / 2 - 2.5 * fu

        playerH = 3.7 * u
        playerX = left + (gridLeft - 0.7 * u - left) / 2
        playerFoot = gridTop + gridH - 0.15 * u
        enemyH = 2.15 * u + grow
        enemyX = right - 1.2 * u - 0.45 * grow
        enemyFoot = enemyTop + 2.35 * u + grow

        dashed.dash = (0.12 * u, 0.14 * u)
        text.shadowRadius = 0.08 * u
        text.shadowDy = 0.03 * u
        art.preload(battle.elements)
        art.prepareAvatarCast(avatar, castAnim)
        prepareSprites()
    }

    // ================================================================ the duel

    func resetEffects() {
        sparks.removeAll()
        texts.removeAll()
        rings.removeAll()
        bolts.removeAll()
        later.removeAll()
        effects.clear()
        bursts.removeAll()
        endTimer = 0
        downTimer = 0
        reviveT = -1
        tickBudget = 0
        pvpResultAge = 0
        pvpResultT = 0
        fatality = nil
        endSkip.setEmpty()
        endFinish.setEmpty()
        endChoose.setEmpty()
        skipping = false
        handFor = nil
        handCell = nil
        handWall = nil
        handRefresh = false
        tappedRow = -1
        tappedCol = -1
        for side in Side.allCases {
            let i = side.rawValue
            shownHp[i] = Float(battle.caster(side).maxHp)
            trailHp[i] = shownHp[i]
            flash[i] = 0
            shake[i] = 0
            afterglow[i] = 0
        }
        dummyHitT = -1
        for r in tilePop.indices { for c in tilePop[r].indices { tilePop[r][c] = 1 } }
        for r in wallRise.indices { for c in wallRise[r].indices { wallRise[r][c] = 1 } }
        brokenWalls.removeAll()
        closedHints.removeAll()
        for col in wallButtonShow.indices { wallButtonShow[col] = battle.canPlayerCastWall(col) ? 1 : 0 }
        queueShift = 0
        clearCount = battle.globesToClear
        clearCountPop = 0
        clearCountShade = Float(clearCount ?? 0)
    }

    /// Frees the sprite sheets of earlier duels and starts decoding the bot's cast and both idle loops.
    func prepareSprites() {
        // Online, the other player's avatar: its idle loop and one of its casts (its collapse once it's losing).
        let other = pvpDuel != nil ? pvpAvatar : nil
        let botCast = enemyAvatar?.castRes ?? other?.castRes.first
        let idles = Set([enemyAvatar?.idleAnimRes, avatar.idleAnimRes, other?.idleAnimRes].compactMap { $0 })
        art.retainSheets(idles.union([botCast].compactMap { $0 }))
        if let botCast { art.prepareSheet(botCast) }
        for idle in idles { art.prepareSheet(idle, Avatars.IDLE_ROWS) }
    }

    /// A duel skipped with the debug win skips its lesson too.
    func skipLesson() {
        if tutorial is Tutorial {
            tutorialDone = true
        } else if tutorial is WallTutorial {
            wallTutorialDone = true
            refreshTutorialDone = true
        } else {
            return
        }
        save()
    }

    /// A fresh duel at the current level; levels 1 and 2 run their lessons until they have been beaten once.
    func startBattle() {
        // After a revive in the duel of the day: another try at it.
        if daily != nil {
            startDaily()
            return
        }
        let firstDuel = level == 0 && !tutorialDone
        let wallsDuel = level == 1 && !wallTutorialDone
        if firstDuel {
            battle = Tutorial.battle()
        } else if wallsDuel {
            battle = WallTutorial.battle()
        } else {
            battle = Battle(Opponents.forLevel(level))
        }
        art.preload(battle.elements)
        if battle.opponent.walls { art.prepareWallBreak() }
        art.prepareAvatarCast(avatar, castAnim)
        prepareSprites()
        if firstDuel {
            tutorial = Tutorial()
        } else if wallsDuel {
            tutorial = WallTutorial(ladder)
        } else if battle.refreshUnlocked && !refreshTutorialDone {
            tutorial = WallTutorial(ladder, walls: false)
        } else {
            tutorial = nil
        }
        resetEffects()
    }

    /// The very first time the app opens, it goes straight into the tutorial duel, not to the menu.
    private func startFirstDuel() {
        played = true
        save()
        screen = .battle
    }

    func nextBattle() {
        // The duel of the day is won: back to its card, with the result.
        if let t = daily {
            let firstWin = t.reward > 0 // the day's first: it brought the essence
            leaveDaily()
            showDay()
            if firstWin { ratingAfter = 0 }
            return
        }
        let won = battle.winner == .player
        if won {
            level += 1
            leaderboard.reached(level + 1, displayName) // a new level for the leaderboard
        }
        save()
        startBattle()
        if won && RatingPrompt.afterLevel(level) { ratingAfter = 0 }
        // Asked after the first win, before the second duel begins (it waits).
        if won && level == 1 { askNameIfNew() }
    }

    /// Asks for a rating a moment after the new screen is up: before anyone can act in the next duel, or over the
    /// card of the duel of the day. Moving on before then drops it.
    private func stepRating(_ dt: Float) {
        guard let t = ratingAfter else { return }
        let there = (screen == .battle && daily == nil && !battle.started) || dialog == .day
        if !there || inactive || pvpDuel != nil {
            ratingAfter = nil
            return
        }
        ratingAfter = t + dt
        if t + dt < GameView.RATING_DELAY { return }
        ratingAfter = nil
        let today = today()
        guard let requestRating, rating.due(today) else { return }
        rating.asked(today)
        save()
        requestRating()
    }

    func save() {
        prefs.set(level, forKey: Keys.level)
        prefs.set(tutorialDone, forKey: Keys.tutorialDone)
        prefs.set(wallTutorialDone, forKey: Keys.wallTutorialDone)
        prefs.set(refreshTutorialDone, forKey: Keys.refreshTutorialDone)
        prefs.set(played, forKey: Keys.played)
        prefs.set(language, forKey: Keys.language)
        prefs.set(soundOn, forKey: Keys.sound)
        prefs.set(challengesOn, forKey: Keys.challenges)
        prefs.set(playerName, forKey: Keys.playerName)
        prefs.set(nameIsRandom, forKey: Keys.nameRandom)
        prefs.set(avatar.id, forKey: Keys.avatar)
        prefs.set(economy.essence, forKey: Keys.essence)
        prefs.set(NSNumber(value: economy.lastClaimDay), forKey: Keys.lastClaimDay)
        prefs.set(economy.streakDay, forKey: Keys.streakDay)
        prefs.set(NSNumber(value: economy.lastDuelDay), forKey: Keys.lastDuelDay)
        prefs.set(NSNumber(value: economy.reviveDay), forKey: Keys.reviveDay)
        prefs.set(economy.revivesUsed, forKey: Keys.revivesUsed)
        prefs.set(NSNumber(value: dailyLostDay), forKey: Keys.dailyLostDay)
        prefs.set(dailyIntroSeen, forKey: Keys.dailyIntro)
        prefs.set(remindWanted, forKey: Keys.remind)
        prefs.set(rating.asks, forKey: Keys.ratingAsks)
        prefs.set(NSNumber(value: rating.lastDay), forKey: Keys.ratingDay)
        prefs.set(Array(ownedAvatars), forKey: Keys.ownedAvatars)
        prefs.set(Array(ownedPacks), forKey: Keys.ownedPacks)
        prefs.set(Array(ownedFatalities), forKey: Keys.ownedFatalities)
        prefs.set(chosenFatality?.id, forKey: Keys.fatality)
        prefs.set(skipsUsed, forKey: Keys.skipsUsed)
        prefs.set(Array(grantedPurchases), forKey: Keys.purchases)
        prefs.set(pack.id, forKey: Keys.pack)
    }

    // ================================================================ simulation step

    func step(_ dt: Float) {
        if ratingCardUp { return }
        clock += dt
        stepRating(dt)
        stepEssence(dt)
        stepDailyIntro()
        endOldTry()
        if screen == .battle {
            stepRevive(dt)
            stepFatality()
        }
        stepChallenge()
        // The duel waits while the menu, or a popup over the duel ("Choose your avatar"), is open; an
        // online duel goes on whatever is open (the other player doesn't wait).
        let online = pvpDuel
        if screen != .battle || ((dialog != nil || naming) && online == nil) { return }
        if let online { stepOnline(online, dt) } else { battle.update(dt) }
        for event in battle.drainEvents() { onEvent(event) }
        // Your collapse is only needed if you lose: decode it once you're down to half your HP.
        if battle.player.hp * 2 <= battle.player.maxHp { art.prepareSheet(avatar.defeatRes) }
        if online != nil {
            // The same for the other player's collapse.
            if battle.enemy.hp * 2 <= battle.enemy.maxHp { art.prepareSheet(pvpAvatar.defeatRes) }
            // Giving up makes no sense once it's over.
            if dialog == .surrender && (battle.over || pvp.result != nil) { dialog = nil }
            // The result card shows once the duel's last magic has landed here (or at once when the
            // duel was called off or ended while this phone was away; or if this copy is stuck).
            if let r = pvp.result {
                pvpResultAge += dt
                if (battle.over && sparks.isEmpty) || r.outcome == "void" || r.outcome == "gone" || pvpResultAge > GameView.PVP_RESULT_WAIT {
                    pvpResultT += dt
                }
            }
        }
        tutorial?.update(dt)
        updateHand(dt)
        if let t = tutorial as? WallTutorial {
            if t.done && !wallTutorialDone {
                wallTutorialDone = true
                save()
            }
            if t.refreshSeen && !refreshTutorialDone {
                refreshTutorialDone = true
                save()
            }
        }
        queueShift = max(0, queueShift - dt / GameView.QUEUE_SHIFT_TIME)
        stepClearCount(dt)

        // Copy first: a delayed effect may schedule another one.
        for l in later {
            l.t -= dt
            if l.t <= 0 {
                later.removeAll { $0 === l }
                l.run()
            }
        }
        var i = 0
        while i < sparks.count {
            let s = sparks[i]
            s.t += dt
            if s.t >= s.delay + s.duration {
                // The first piece of magic to arrive deals the damage; each one bursts on impact.
                var first = false
                if let group = s.hit, !group.landed {
                    group.landed = true
                    first = true
                    onHit(group.target, group.damage, group.shift)
                    hitBurst(group.target, s.element)
                    sounds.hit(s.element)
                }
                if effects.travelsAsBolt(s.element) { effects.zap(s.element, s.x0, s.y0, s.x1, s.y1) }
                effects.impact(s.element, s.x1, s.y1, first ? 1 : 0.45)
                sparks.remove(at: i)
                continue
            } else if s.t >= s.delay {
                let at = sparkAt(s)
                effects.trail(s.element, at.x, at.y, dt)
            }
            i += 1
        }
        shedFromShots(dt)
        for k in bursts.indices { bursts[k].t += dt }
        bursts.removeAll { $0.t >= GameView.HIT_TIME }
        for r in wallRise.indices {
            for c in wallRise[r].indices where wallRise[r][c] < 1 { wallRise[r][c] = min(1, wallRise[r][c] + dt / GameView.WALL_RISE_TIME) }
        }
        for col in wallButtonShow.indices {
            // Usable: free below and not the bot's wall column; your own wall cast keeps its button lit.
            let usable = battle.player.castWallColumn == col || battle.canPlayerCastWall(col)
            let target: Float = usable ? 1 : 0
            wallButtonShow[col] += (target - wallButtonShow[col]).clamped(-dt / GameView.WALL_BUTTON_FADE, dt / GameView.WALL_BUTTON_FADE)
        }
        for k in brokenWalls.indices { brokenWalls[k].t += dt }
        brokenWalls.removeAll { $0.t >= GameView.WALL_BREAK_TIME }
        // Refresh all shows once unlocked, and hides while it rests after a cancel.
        let refreshTarget: Float = battle.refreshUnlocked && !battle.refreshResting ? 1 : 0
        refreshShow += (refreshTarget - refreshShow).clamped(-dt / GameView.REFRESH_FADE, dt / GameView.REFRESH_FADE)
        effects.update(dt)
        for k in texts.indices { texts[k].t += dt }
        texts.removeAll { $0.t >= $0.duration }
        for k in rings.indices { rings[k].t += dt }
        rings.removeAll { $0.t >= $0.duration }
        for k in bolts.indices { bolts[k].t += dt }
        bolts.removeAll { $0.t >= GameView.BOLT_TIME }
        for i in 0...1 {
            flash[i] = max(0, flash[i] - dt * 3)
            shake[i] = max(0, shake[i] - dt * 3.5)
            afterglow[i] = max(0, afterglow[i] - dt * 3)
        }
        for r in tilePop.indices { for c in tilePop[r].indices { tilePop[r][c] = min(1, tilePop[r][c] + dt * 4) } }
        if dummyHitT >= 0 {
            dummyHitT += dt
            if dummyHitT * GameView.DUMMY_HIT_FPS >= Float(Art.DUMMY_HIT_FRAMES) { dummyHitT = -1 }
        }

        for side in Side.allCases {
            let i = side.rawValue
            let hp = Float(battle.caster(side).hp)
            if !sparks.contains(where: { $0.hit?.target == side }) { shownHp[i] = min(shownHp[i], hp) }
            if trailHp[i] > shownHp[i] {
                trailHp[i] = max(shownHp[i], trailHp[i] - dt * max(25, (trailHp[i] - shownHp[i]) * 2.5))
            } else {
                trailHp[i] = shownHp[i]
            }
        }
        if battle.over && sparks.isEmpty { endTimer += dt }
        // Your collapse starts as the last magic hits you.
        if (battle.playerDown || battle.winner == .enemy) && sparks.isEmpty { downTimer += dt }
    }

    private func pickCast() {
        castAnim = Int.random(in: 0..<avatar.castRes.count) // one of the avatar's three casts
        art.prepareAvatarCast(avatar, castAnim)
    }

    private func nextRing(_ side: Side) {
        ringStyle[side.rawValue] = (ringStyle[side.rawValue] + 1) % Art.CAST_RING_STYLES
    }

    /// "Cancelled" where the cancel button was, so it fades out before reaching your HP bar.
    private func noteCancelled() {
        texts.append(FloatText(text: s("cancelled"), x: cancelCastButton.centerX, y: cancelCastButton.bottom + 0.1 * u,
                               color: Pal.TEXT_DIM, size: 0.32 * u, duration: 0.8))
    }

    /// A quiet note under the other side's queue.
    private func noteEnemyCancelled() {
        texts.append(FloatText(text: s("cancelled"), x: left + 0.72 * u, y: enemyTop + 2.05 * u,
                               color: Pal.TEXT_DIM, size: 0.26 * u, duration: 0.8))
    }

    private func onEvent(_ e: BattleEvent) {
        tutorial?.onEvent(e)
        // The bot's queue slides on whenever its first move is done with.
        switch e {
        case .launched(.enemy, _, _), .wallCastDone(.enemy, _), .wallCastCancelled(.enemy, _): queueShift = 1
        default: break
        }
        if case .gameOver(.player) = e, let daily, pvpDuel == nil { dailyWon(daily) }
        if case .gameOver(.player) = e, tutorial is Tutorial {
            tutorialDone = true
            save()
        }
        switch e {
        case let .castStarted(side, _, _):
            // Tapping a spell: a plain, quiet button click (the bot taps nothing, so it is silent).
            if side == .player {
                sounds.play(.cast, GameView.MENU_CLICK_VOLUME)
                pickCast()
            }
            nextRing(side)
        case let .castCancelled(side, _, _, cells):
            if side == .enemy {
                afterglow[Side.enemy.rawValue] = 0
                noteEnemyCancelled()
            } else {
                sounds.play(.uiBack, 0.8)
                // The dissolved spells pop back in; the staff lowers without a shot.
                for cell in cells { tilePop[cell.row][cell.col] = 0 }
                tappedRow = -1
                tappedCol = -1
                afterglow[Side.player.rawValue] = 0
                if !battle.playerDown { noteCancelled() }
            }
        case let .wallCastStarted(side, _):
            if side == .player {
                sounds.play(.cast, GameView.MENU_CLICK_VOLUME)
                pickCast()
            }
            nextRing(side)
        case let .wallCastCancelled(side, _):
            afterglow[side.rawValue] = 0
            if side == .player {
                if !battle.playerDown {
                    sounds.play(.uiBack, 0.8)
                    noteCancelled()
                }
            } else {
                noteEnemyCancelled()
            }
        case .wallCastDone:
            break
        case let .wallsRaised(side, _, cells):
            // New walls grow in from the bottom of the column up.
            afterglow[side.rawValue] = 1
            lastCastColor[side.rawValue] = GameView.WALL_COLOR
            // A shimmer of magic as the glass panes appear.
            if !cells.isEmpty { sounds.play(.freeze, 0.4) }
            let lowest = cells.map(\.row).max() ?? 0
            for cell in cells { wallRise[cell.row][cell.col] = -Float(lowest - cell.row) * GameView.WALL_RISE_STAGGER / GameView.WALL_RISE_TIME }
        case let .wallsBroken(cells, _):
            shatter(cells)
        case let .fieldCleared(by, damage, globes, elements, walls):
            spawnCleared(by, damage, globes, elements, walls)
        case .fieldFull:
            spawnFieldFull()
        case .fieldRefilled:
            sounds.play(.refresh, 0.6)
        case let .launched(side, element, lane):
            // The bot's drawn (vector) mage shoots a bolt line from its staff to the lane.
            if side == .enemy && enemyAvatar == nil && pvpDuel == nil {
                let from = staffTip(side)
                bolts.append(Bolt(x0: from.x, y0: from.y, x1: startX(side), y1: laneY(lane), color: art.color(element)))
            }
            afterglow[side.rawValue] = 1
            lastCastColor[side.rawValue] = art.color(element)
            sounds.launch(element, 0.55)
        case let .landed(side, element, row, col):
            sounds.play(.freeze, 0.5)
            // Elements with a freeze clip show the shot freezing; the others get a frost ring.
            if art.freeze(element, side == .player) == nil {
                rings.append(Ring(x: cellX(Float(col)), y: cellY(Float(row)), color: mix(art.color(element), WHITE, 0.65),
                                  r0: 0.25 * fu, r1: 0.8 * fu, duration: 0.35))
            }
        case let .backfired(side, lane):
            texts.append(FloatText(text: s("backfire"), x: endX(side), y: laneY(lane) - 0.45 * u, color: Pal.ENEMY_HP, size: 0.38 * u, duration: 0.9))
        case let .backfireHit(side, damage, element):
            onHit(side, damage)
            hitBurst(side, element)
            sounds.hit(element)
            let at = chest(side)
            effects.impact(element, at.x, at.y, 0.8)
        case let .matched(cells, elements, target, damage, chain):
            spawnMatch(cells, elements, target, damage, chain)
            sounds.play(.pop, 0.8)
        case let .spellsRefilled(cells):
            // The grown symbols pop into buttons; the cast spell's own tile is swapped at once.
            for cell in cells { tilePop[cell.row][cell.col] = cell.row == tappedRow && cell.col == tappedCol ? 1 : 0 }
        case .refreshStarted:
            sounds.play(.cast, GameView.MENU_CLICK_VOLUME)
            pickCast()
            nextRing(.player)
        case let .refreshCancelled(cells):
            sounds.play(.uiBack, 0.8)
            for cell in cells { tilePop[cell.row][cell.col] = 0 }
            afterglow[Side.player.rawValue] = 0
            refreshShow = 0 // it rests (hidden) for a moment
            if !battle.playerDown { noteCancelled() }
        case .refreshDone:
            afterglow[Side.player.rawValue] = 1
            lastCastColor[Side.player.rawValue] = GameView.REFRESH_COLOR
            sounds.play(.refresh, 0.9)
        case let .pushedOut(by, lane):
            texts.append(FloatText(text: s("pushed_out"), x: cellX(by == .enemy ? 0 : 4), y: laneY(lane) - 0.55 * u,
                                   color: Pal.DAMAGE, size: 0.36 * u, duration: 0.9))
        case let .pushOutHit(target, damage, element):
            onHit(target, damage)
            hitBurst(target, element)
            sounds.hit(element)
            let at = chest(target)
            effects.impact(element, at.x, at.y, 0.8)
        // A defeat sounds as you go down; giving up afterwards is quiet.
        // (Online there is no going down: it sounds as you lose.)
        case let .gameOver(winner):
            if winner == .player {
                sounds.play(.win)
            } else if pvpDuel != nil {
                sounds.play(.lose)
            }
        case .draw:
            break
        case .playerDown:
            downTimer = 0
            // A lost try at the duel of the day: the next one is a revive.
            if let daily {
                dailyLostDay = daily.day
                save()
            }
            sounds.play(.lose)
            // The revive popup plays the revive (or, without one, the collapse backwards).
            art.prepareSheet(avatar.defeatRes)
            if let revive = avatar.reviveRes { art.prepareSheet(revive) }
        }
    }

    /// Against a bot the field filled up and you lost: a red wave runs over it and says so (you go down next).
    private func spawnFieldFull() {
        let cx = fieldLeft + 2.5 * fu
        let cy = fieldTop + 2.5 * fu
        rings.append(Ring(x: cx, y: cy, color: Pal.DAMAGE, r0: 0.4 * fu, r1: 3.4 * fu, duration: 0.7))
        later.append(Later(0.12) { [unowned self] in rings.append(Ring(x: cx, y: cy, color: Pal.DAMAGE, r0: 0.2 * fu, r1: 2.6 * fu, duration: 0.6)) })
        texts.append(FloatText(text: s("field_full"), x: cx, y: cy, color: Pal.ENEMY_HP, size: 0.5 * u, duration: 2.5))
    }

    /// Matched globes burst in their element's way, then their magic flies at the target.
    private func spawnMatch(_ cells: [Cell], _ elements: [Element], _ targetSide: Side, _ damage: Int, _ chain: Int) {
        let target = chest(targetSide)
        let group = HitGroup(targetSide, damage)
        let spread = 0.3 * u
        for (i, cell) in cells.enumerated() {
            let x = cellX(Float(cell.col))
            let y = cellY(Float(cell.row))
            let el = elements[i]
            // The burst comes as the swelling globe fades.
            later.append(Later(Rules.POP_TIME * 0.45 + Float(i) * 0.02) { [unowned self] in effects.explode(el, x, y) })
            let bolt = effects.travelsAsBolt(el)
            for k in 0..<(el == .earth ? 2 : 1) {
                let tx = target.x + (randomFloat() * 2 - 1) * spread
                let ty = target.y + (randomFloat() * 2 - 1) * spread
                let delay = Rules.POP_TIME * 0.6 + Float(i) * 0.05 + Float(k) * 0.07
                let seed = Int32.random(in: Int32.min...Int32.max)
                if bolt {
                    sparks.append(Spark(x, y, (x + tx) / 2, (y + ty) / 2, tx, ty, el, delay, GameView.ZAP_TIME, group, seed))
                } else {
                    let dx = tx - x
                    let dy = ty - y
                    let len = max(1, hypot(dx, dy))
                    let bend = ((i + k) % 2 == 0 ? 1 : -1) * (1.2 + randomFloat()) * u
                    let mx = (x + tx) / 2 - dy / len * bend
                    let my = (y + ty) / 2 + dx / len * bend
                    sparks.append(Spark(x, y, mx, my, tx, ty, el, delay, 0.55 + randomFloat() * 0.15, group, seed))
                }
            }
        }
        if chain >= 2 {
            texts.append(FloatText(text: s("chain_fmt", chain), x: fieldLeft + 2.5 * fu, y: fieldTop + 2.3 * fu, color: GOLD, size: 0.6 * u, duration: 1.2))
        }
    }

    private func hitBurst(_ side: Side, _ element: Element) {
        if art.hit(element) == nil { return }
        bursts.append(HitBurst(side: side, element: element, flip: Bool.random(), spin: randomFloat() * 50 - 25))
    }

    private func onHit(_ side: Side, _ damage: Int, _ shift: Float = 0) {
        let i = side.rawValue
        shownHp[i] = max(Float(battle.caster(side).hp), shownHp[i] - Float(damage))
        flash[i] = 1
        // The training dummy plays its hit reaction (restarting if it is hit again).
        if side == .enemy && battle.opponent.kind == .dummy { dummyHitT = 0 }
        shake[i] = 1
        let h = side == .player ? playerH : enemyH
        let c = chest(side)
        texts.append(FloatText(text: "-\(damage)", x: c.x + shift, y: c.y - h * 0.45, color: side == .player ? Pal.DAMAGE : GOLD, size: 0.6 * u))
        if side == .player { haptics.longPress() }
    }

    // ================================================================ input

    /// A finger went down at (`x`, `y`), in pixels.
    func onTouch(_ x: Float, _ y: Float) {
        ratingCardUp = false // it lets no touch through while it's up
        // Popups take every tap while they're open.
        if screen == .menu || dialog != nil {
            onMenuTap(x, y)
            return
        }
        if screen == .pvp {
            onPvpTap(x, y)
            return
        }
        let online = pvpDuel != nil
        if battleMenuButton.insetBy(-0.2 * u, -0.2 * u).contains(x, y) {
            // Online the button gives up (it asks first).
            if !online {
                leaveForMenu()
            } else if pvp.result == nil && !battle.over {
                openDialog(.surrender)
                sounds.play(.uiClick, 0.8)
            }
            return
        }
        if online {
            // After an online duel a tap on its result card goes back to the PvP screen.
            if pvp.result != nil && pvpResultT > GameView.PVP_CARD_FADE + GameView.TAP_DELAY { finishPvpDuel() }
            if battle.over || pvp.result != nil { return }
        }
        if battle.playerDown { return } // the revive popup is coming
        if battle.winner != nil {
            if fatality != nil {
                // A fatality plays to its end; then a tap goes on to the next duel.
                if clock - fatalityAt > GameView.FATALITY_DONE { nextBattle() }
            } else if endTimer <= GameView.END_CARD_DELAY + GameView.TAP_DELAY {
                // The card is still coming.
            } else if !endFinish.isEmpty {
                // After beating a mage only the buttons react, not a tap anywhere.
                var hit = true
                if endFinish.contains(x, y) {
                    finishTapped()
                } else if endChoose.contains(x, y) {
                    openShop(.fatalities)
                } else if endSkip.contains(x, y) {
                    skipTapped()
                } else {
                    hit = false
                }
                if hit {
                    haptics.key()
                    sounds.play(.uiClick, 0.8)
                }
            } else {
                nextBattle()
            }
            return
        }
        #if DEBUG
        if enemyHpRect.contains(x, y) {
            if battle.debugWin() {
                haptics.key()
                skipLesson()
            }
            return
        }
        #endif
        if hintCloseButton.contains(x, y) {
            closeHint()
            haptics.key()
            return
        }
        if battle.player.isCasting && cancelCastButton.insetBy(-0.15 * u, -0.15 * u).contains(x, y) {
            // Before Rules.CANCEL_DELAY the button isn't there yet: the tap does nothing.
            if act(.cancel) { haptics.key() }
            return
        }
        // Refresh all (from level 2): every spell is replaced after a short cast.
        if battle.refreshUnlocked && refreshShow > 0.5 && refreshButton.insetBy(-0.12 * u, -0.12 * u).contains(x, y) {
            if act(.refresh) {
                tappedRow = -1
                tappedCol = -1
                haptics.key()
            }
            return
        }
        // A tap on your mage opens "Choose your avatar" (the duel pauses meanwhile; not online, where it doesn't).
        if !online && playerAvatarRect.contains(x, y) {
            avatarFromOptions = false
            openDialog(.avatar)
            haptics.key()
            sounds.play(.uiClick, 0.8)
            return
        }
        for col in Rules.WALL_COLUMNS {
            if !battle.canPlayerCastWall(col) { continue } // its button is disabled
            if !wallButtonRect(col).insetBy(-0.08 * u, -0.12 * u).contains(x, y) { continue }
            if act(.wall(column: col)) { haptics.key() }
            return
        }
        if x < gridLeft || y < gridTop { return }
        let stepSize = tile + tileGap
        let col = Int((x - gridLeft) / stepSize)
        let row = Int((y - gridTop) / stepSize)
        if row < 0 || row >= Rules.GRID_ROWS || col < 0 || col >= Rules.GRID_COLS { return }
        if act(.cast(row: row, col: col)) {
            tappedRow = row
            tappedCol = col
            haptics.key()
        }
    }

    /// From a ladder duel or the duel of the day to the menu; the duel waits.
    private func leaveForMenu() {
        // Once the duel of the day is won or lost there is nothing to wait for.
        if daily != nil && (battle.over || battle.playerDown) {
            leaveDaily()
            return
        }
        screen = .menu
    }

    // ================================================================ geometry

    func cellX(_ col: Float) -> Float { fieldLeft + (col + 0.5) * fu }
    func cellY(_ row: Float) -> Float { fieldTop + (row + 0.5) * fu }
    func laneY(_ lane: Int) -> Float { cellY(Float(lane)) }
    func startX(_ side: Side) -> Float { side == .player ? left + 0.5 * u : right - 0.5 * u }
    /// Where a shot reaches the field: one cell outside the edge, where it starts sliding in.
    func endX(_ side: Side) -> Float { side == .player ? fieldLeft - 0.5 * fu : fieldLeft + 5.5 * fu }
    func chest(_ side: Side) -> PointF {
        side == .player ? PointF(x: playerX, y: playerFoot - playerH * 0.5) : PointF(x: enemyX, y: enemyFoot - enemyH * 0.5)
    }

    func staffTip(_ side: Side) -> PointF {
        if side == .player {
            let f = avatarFrame(playerX)
            return PointF(x: f.left + avatar.tipX * f.width, y: f.top + avatar.tipY * f.height)
        }
        if let a = enemyAvatar {
            let f = enemyFrame(enemyX, a)
            return PointF(x: f.left + a.tipX * f.width, y: f.top + a.tipY * f.height)
        }
        return art.mageOrb(enemyX, enemyFoot, enemyH, false, 1)
    }

    // ================================================================ drawing

    func draw(_ c: Canvas) {
        c.drawVerticalGradient(RectF(0, 0, width, height), Pal.SKY_TOP, Pal.SKY_BOTTOM)
        drawStars(c)
        if screen == .menu {
            drawMenu(c)
            return
        }
        if screen == .pvp {
            drawPvpScreen(c)
            return
        }
        drawEnemyPanel(c)
        drawEnemyAvatar(c)
        drawField(c)
        drawWallButtons(c)
        drawClearCount(c)
        drawWalls(c)
        drawGlobes(c)
        drawRings(c)
        drawProjectiles(c)
        drawPlayerPanel(c)
        drawPlayerAvatar(c)
        drawCancelCast(c)
        drawRefreshButton(c)
        drawSpellGrid(c)
        drawPendingTap(c)
        drawBolts(c)
        drawSparks(c)
        drawHitBursts(c)
        drawTexts(c)
        drawHand(c)
        drawTutorial(c)
        drawChallengeWait(c)
        drawBanner(c)
        if pvpDuel != nil { drawPvpOverlay(c) } else { drawEndOverlay(c) }
        drawFatality(c)
        if let dialog { drawDialog(c, dialog) }
    }

    func label(_ c: Canvas, _ s: String, _ x: Float, _ y: Float, _ size: Float, _ color: ARGB, _ align: TextAlign, _ alpha: Float = 1) {
        text.textSize = size
        text.color = withAlpha(color, Int(255 * alpha.clamped(0, 1)))
        text.textAlign = align
        c.drawText(s, x, y, text)
    }

    /// `label` at `size`, shrunk if needed so it is no wider than `maxWidth` (a long name on a card).
    func fitLabel(_ c: Canvas, _ s: String, _ x: Float, _ y: Float, _ size: Float, _ maxWidth: Float, _ color: ARGB, _ align: TextAlign) {
        label(c, s, x, y, size * min(1, maxWidth / max(1, Text.measure(s, size))), color, align)
    }
}

/// The saved values, under the Android keys.
enum Keys {
    static let level = "level"
    static let tutorialDone = "tutorialDone"
    static let wallTutorialDone = "wallTutorialDone"
    static let refreshTutorialDone = "refreshTutorialDone"
    static let played = "played"
    static let language = "language"
    static let playerName = "playerName"
    static let avatar = "avatar"
    static let sound = "sound"
    static let challenges = "duelChallenges"
    static let nameAsked = "nameAsked"
    static let nameRandom = "nameRandom"
    static let essence = "essence"
    static let lastClaimDay = "lastClaimDay"
    static let streakDay = "streakDay"
    static let lastDuelDay = "lastDuelDay"
    static let reviveDay = "reviveDay"
    static let revivesUsed = "revivesUsed"
    static let dailyLostDay = "dailyLostDay"
    /// Set while the app is in the background with a bot duel on; still set at a cold start, that duel is lost.
    static let duelLeft = "duelLeft"
    static let duelLeftLadder = "ladder"
    static let duelLeftDaily = "daily:"
    static let dailyIntro = "dailyOffered"
    static let remind = "remind"
    static let ratingAsks = "ratingAsks"
    static let ratingDay = "ratingDay"
    static let ownedFatalities = "ownedFatalities"
    static let fatality = "fatality"
    static let skipsUsed = "skipsUsed"
    static let ownedAvatars = "ownedAvatars"
    static let ownedPacks = "ownedPacks"
    static let pack = "elementPack"
    static let purchases = "grantedPurchases"
}

// ================================================================ constants (GameView.kt's)

extension GameView {
    /// The game's App Store page, for "Invite friends" (this form opens the page in the reader's own country).
    static let STORE_LINK = "https://apps.apple.com/app/id6843640992"
    static let REVIVE_OFFER_DELAY: Float = 0.3
    static let FREE_SKIPS = 10
    static let SHOP_PACKS = [10, 30, 100]
    static let ESSENCE_PULSE_TIME: Float = 1.2
    static let LANGUAGES = [("en", "English"), ("ru", "Русский"), ("es", "Español")]
    static let NAME_MAX = 14
    static let PRIVACY_URL = "https://scores.preferansmaster.com/privacy"
    static let MENU_CLICK_VOLUME: Float = 0.3
    static let FATALITY_ZOOM: Float = 0.8
    static let FATALITY_SCARED: Float = 2
    static let FATALITY_CAST: Float = 1.6
    static let FATALITY_FLY: Float = 0.35
    static let FATALITY_IMPACT = FATALITY_ZOOM + FATALITY_SCARED
    static let FATALITY_EFFECT: Float = 2.4
    static let FATALITY_ENDING: Float = 2.8
    static let FATALITY_FADE: Float = 0.8
    static let FATALITY_BLEND: Float = 0.3
    static let FATALITY_DONE = FATALITY_IMPACT + FATALITY_ENDING + FATALITY_FADE
    static let SCARED_CLIP = "scared"
    static let FINISH_BUTTON_H: Float = 1.35
    static let FATALITY_SHOT_SCALE: Float = 2.2
    static let REVIVE_ANIM_TIME: Float = 3
    static let REVIVE_HOLD: Float = 0.45
    static let BANNER_POP: Float = 0.25
    static let BANNER_FADE: Float = 0.5
    static let BANNER_DUMMY_GLOW: ARGB = 0xFFE0B46A
    static let CAST_RING_SIZE: Float = 1.45
    static let WALL_BAND: Float = 1.1
    static let WALL_BUTTON: Float = 0.78
    static let HINT_CLOSE: Float = 0.45
    /// The tutorial's pointing hand: its length in layout units, and how long it takes to appear.
    static let HAND_SIZE: Float = 1.4
    static let HAND_FADE: Float = 0.3
    static let WALL_TILE: Float = 0.94
    static let WALL_RISE_TIME: Float = 0.32
    static let WALL_RISE_STAGGER: Float = 0.07
    static let WALL_BREAK_TIME: Float = 0.7
    static let WALL_BREAK_GROW: Float = 0.6
    static let WALL_BUTTON_DISABLED_ALPHA: Float = 110
    static let WALL_BUTTON_FADE: Float = 0.25
    static let WALL_COLOR: ARGB = 0xFF7F8CFF
    static let REFRESH_COLOR: ARGB = 0xFFFFE08A
    static let REFRESH_FADE: Float = 0.2
    static let REFRESH_BUTTON: Float = 0.81
    static let REFRESH_DROP: Float = 0.1
    static let REFRESH_GAP: Float = 0.3
    static let QUEUE_SHIFT_TIME: Float = 0.35
    static let DIALOG_TAP_GUARD: Float = 0.4
    /// The counter of the globes that must go until the field is cleared: its size (layout units), how solid it is
    /// at rest while many are left, and how long it lights up after a change (seconds).
    static let CLEAR_COUNT_SIZE: Float = 0.52
    static let CLEAR_COUNT_ALPHA: Float = 0.5
    static let CLEAR_COUNT_POP_TIME: Float = 0.7
    /// Its colours, each with the number it stands for, and how fast it runs through them (numbers a second).
    static let CLEAR_COUNT_COLORS: [(Float, ARGB)] = [(10, 0xFFB4B0C4), (7, 0xFF4FC36A), (4, 0xFFF2CF4A), (1, 0xFFC8161D)]
    static let CLEAR_COUNT_SHADE_SPEED: Float = 14
    /// How many pieces of magic fly when the field was cleared with no globe left to fly.
    static let CLEAR_SPARKS = 12
    /// The duel of the day opens at this level (as shown).
    static let DAILY_LEVEL = 4
    static let RATING_DELAY: Float = 0.9
    /// How much of a daily opponent's height the menu's small portrait shows.
    static let HEAD_SHARE: Float = 0.36
    /// Other players can challenge you from this level (as shown) on, and how long a challenge ignores taps
    /// (it opens in the middle of a fight, right under them).
    static let CHALLENGE_LEVEL = 5
    static let CHALLENGE_TAP_GUARD: Float = 0.8
    /// How long "Opponent found!" shows before a duel that came while you were playing begins (s).
    static let FOUND_NOTE_TIME = 2.0
    static let CANCEL_FADE_IN: Float = 0.15
    static let DUMMY_SPRITE_SCALE: Float = 1.15
    static let DUMMY_HIT_FPS: Float = 20
    static let MENU_SCALE: Float = 1.2
    static let MENU_LABEL_GAP: Float = 0.5
    static let STAR_COUNT = 70
    static let BOLT_TIME: Float = 0.22
    static let ZAP_TIME: Float = 0.14
    static let TAP_DELAY: Float = 0.8
    static let END_CARD_DELAY: Float = 0.7
    static let POP_TIME: Float = 0.45
    static let SUN_RAYS = 16
    static let TWINKLES = 14
    static let CONFETTI = 60
    static let CONFETTI_DRAG: Float = 1.6
    static let CONFETTI_COLORS: [ARGB] = [GOLD, WHITE, 0xFF39D3B0, 0xFFFF7EB6, 0xFF8FB8FF]
    static let DEFEAT_ANIM_TIME: Float = 2
    static let ENEMY_DEFEAT_FADE: Float = 0.6
    static let ENEMY_AVATAR_SCALE: Float = 1.05
    static let ESSENCE: ARGB = 0xFF6FE8FF
    static let ESSENCE_LIGHT: ARGB = 0xFFA6F5FF
    static let ESSENCE_DARK: ARGB = 0xFF5B5BE6
    static let NIGHTMARE: ARGB = 0xFFE5485D
    static let MAX_SKULLS = 5
    static let ENEMY_GROW_MAX: Float = 1
    static let BOT_CAST_ANIM_MAX: Float = 4
    static let END_IMAGE_H: Float = 2.1
    static let DEFEAT_TILT: Float = 32
    static let AVATAR_SCALE: Float = 1.2
    static let AVATAR_SETTLE_TIME: Float = 0.4
    static let AVATAR_SHADE_ALPHA: Float = 170
    static let CLIP_IDLE_FADE: Float = 0.06
    static let SHOT_HEIGHT: Float = 1.35
    static let SHOT_HEAD_INSET: Float = 0.75
    static let SHED_RATE: Float = 0.6
    static let CRACKLE_RATE: Float = 9
    static let WIND_RATE: Float = 18
    static let COMET_FPS: Float = 16
    static let HIT_TIME: Float = 0.75
    static let SHOT_FADE_IN: Float = 0.05
    static let ANIM_FPS: Float = 10
    static let FIELD_SCALE: Float = Rules.FIELD_CELL_UNITS
    static let FLIGHT_ZONE: Float = 0.5 + FIELD_SCALE * (Rules.FLIGHT_CELLS + 0.5)
}
