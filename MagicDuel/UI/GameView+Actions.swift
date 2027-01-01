import DuelEngine
import Foundation

/// The menu and popups: what their buttons do, essence and the daily gift, revives and saved choices.
extension GameView {
    // ================================================================ dialogs

    func openDialog(_ d: Dialog) {
        dialog = d
        dialogOpenedAt = clock
    }

    /// Opens the shop on `tab`.
    func openShop(_ tab: ShopTab) {
        shopTab = tab
        openDialog(.shop)
    }

    /// Closes the open popup: the restart question and an avatar choice opened from Options go back to
    /// Options, the element pack choice to where it was opened; closing the daily gift collects it.
    /// The revive popup stays until you revive.
    func closeDialog() {
        if dialog == .daily {
            collectGift()
            return
        }
        if dialog == .day { dailyIntro = false }
        switch dialog {
        case .leaderboard: dialog = dayBoard ? .day : nil
        case .restart: dialog = .options
        case .avatar: dialog = avatarFromOptions ? .options : nil
        case .packs: dialog = packsFrom
        case .unlock: dialog = unlockFrom
        case .revive: dialog = .revive
        case .forfeit:
            dialog = forfeitFrom
            pendingForfeit = nil
        default: dialog = nil
        }
        if dialog != nil { dialogOpenedAt = clock }
    }

    // ================================================================ taps on the menu and popups

    func onMenuTap(_ x: Float, _ y: Float) {
        if let open = dialog {
            // The dialog's buttons sit where the menu's buttons were: ignore a quick double tap,
            // so "Restart game" can't be confirmed by accident.
            if clock - dialogOpenedAt < (open == .challenge ? GameView.CHALLENGE_TAP_GUARD : GameView.DIALOG_TAP_GUARD) { return }
            let hit = dialogButtons.first { $0.value.contains(x, y) }?.key
            if let hit {
                onDialogButton(hit, open)
                haptics.key()
                let toggle = hit == "sound" || hit == "remind" || hit == "challenges" || hit.hasPrefix("lang_") || hit.hasPrefix("shoptab_")
                sounds.play(toggle ? .uiToggle : .uiClick, 0.8)
            } else {
                onDialogMiss(open, outside: !dialogCard.contains(x, y))
            }
            return
        }
        switch menuButtons.first(where: { $0.value.contains(x, y) })?.key {
        // "Single play" while the duel of the day waits: it asks first.
        case "continue":
            if daily != nil { dialog = .leaveDay } else { screen = .battle }
        case "day":
            showDay()
        case "leaderboard":
            openLeaderboard()
        case "pvp":
            askBeforeForfeit(nil) { [unowned self] in
                forfeitBotDuels()
                openPvp()
            }
            return
        case "options": dialog = .options
        case "shop": dialog = .shop
        // The essence counter opens the shop on its essence packs.
        case "essence":
            shopTab = .essence
            dialog = .shop
        // The four globes under the title: "Choose element pack" (closing it goes back to the menu).
        case "packs":
            packsFrom = nil
            dialog = .packs
        default: return
        }
        if dialog != nil { dialogOpenedAt = clock }
        haptics.key()
        // Main menu buttons: a quiet click, so the menu stays calm.
        sounds.play(.uiMenu, GameView.MENU_CLICK_VOLUME)
    }

    private func onDialogButton(_ hit: String, _ open: Dialog) {
        /// What follows `prefix`, if `hit` starts with it.
        func id(_ prefix: String) -> String? { hit.hasPrefix(prefix) ? String(hit.dropFirst(prefix.count)) : nil }

        if hit == "restart" {
            restartGame()
        } else if hit == "cancel" {
            openDialog(.options) // the restart question comes from Options
        } else if hit == "give_up" {
            pvp.surrender()
            dialog = nil
        } else if hit == "keep" {
            dialog = nil
        } else if hit == "lb_retry" {
            if dayBoard { dailies.open(today(), displayName) } else { leaderboard.open(displayName) }
        } else if hit == "day_fight" {
            askBeforeForfeit(.day) { [unowned self] in startDaily() }
        } else if hit == "forfeit_yes" {
            let go = pendingForfeit
            pendingForfeit = nil
            dialog = nil
            go?()
        } else if hit == "forfeit_no" {
            closeDialog()
        } else if hit == "day_resume" {
            resumeDaily()
        } else if hit == "day_leave" {
            // Leaving a try that was on for the ladder counts as losing it.
            if let daily, daily.battle.inProgress {
                daily.battle.forfeit()
                dailyLostDay = daily.day
                save()
            }
            leaveDaily()
            screen = .battle
        } else if hit == "day_board" {
            openDayBoard()
        } else if hit == "remind" {
            toggleRemind()
        } else if hit == "ok" || hit == "close" {
            closeDialog()
        } else if hit == "avatar_open" {
            avatarFromOptions = true
            openDialog(.avatar)
        } else if let name = id("avatar_") {
            let a = Avatars.byId(name)
            if owns(a) {
                chooseAvatar(a)
                closeDialog()
            } else {
                offerUnlock(a, from: .avatar)
            }
        } else if let name = id("skin_") {
            // An avatar in the shop: unlock it, or put on one you own.
            let a = Avatars.byId(name)
            if owns(a) { chooseAvatar(a) } else { offerUnlock(a, from: .shop) }
        } else if let name = id("epack_") {
            // An element pack in the shop: unlock it, or use one you own.
            let p = ElementPacks.byId(name)
            if ownsPack(p) { choosePack(p) } else { offerUnlock(p, from: .shop) }
        } else if hit == "packs_open" {
            packsFrom = open
            openDialog(.packs)
        } else if let name = id("packpick_") {
            // "Choose element pack": put on one you own (back where it was opened), or unlock it.
            let p = ElementPacks.byId(name)
            if ownsPack(p) {
                choosePack(p)
                closeDialog()
            } else {
                offerUnlock(p, from: .packs)
            }
        } else if let name = id("fatalshop_") {
            // One you own becomes the one "Finish him!" plays; a locked one opens its unlock popup.
            if let f = Fatalities.byId(name) {
                if ownsFatality(f) {
                    chosenFatality = f
                    save()
                } else {
                    offerUnlock(f, from: .shop)
                }
            }
        } else if hit == "unlock" {
            unlockOffered()
        } else if hit == "unlock_cancel" {
            closeDialog()
        } else if hit == "unlock_shop" {
            openShop(.essence) // short of essence: where it's sold
        } else if let name = id("shoptab_") {
            if let tab = ShopTab(rawValue: name) { shopTab = tab }
        } else if hit == "sound" {
            soundOn.toggle()
            sounds.enabled = soundOn
            save()
        } else if hit == "challenges" {
            challengesOn.toggle()
            save()
        } else if hit == "challenge_yes" {
            answerChallenge(true)
        } else if hit == "challenge_no" {
            answerChallenge(false)
        } else if hit == "name" {
            editName()
        } else if hit == "privacy_policy" {
            openURL?(GameView.PRIVACY_URL)
        } else if hit == "privacy_choices" {
            showPrivacyOptions?()
        } else if hit == "restart_open" {
            openDialog(.restart)
        } else if let code = id("lang_") {
            setLanguage(code)
        } else if hit == "collect" {
            collectGift()
        } else if hit == "revive" {
            startRevive()
        } else if let amount = id("pack_").flatMap({ Int($0) }) {
            buyPack(amount)
        }
    }

    /// A tap on no button, `outside` the card or on it.
    private func onDialogMiss(_ open: Dialog, outside: Bool) {
        switch open {
        // The daily gift, the revive popup and a challenge wait for their buttons.
        case .daily, .revive, .challenge: break
        case .shop, .unlock, .avatar, .packs, .leaderboard, .day: if outside { closeDialog() }
        case .restart: if outside { openDialog(.options) }
        case .forfeit: if outside { closeDialog() }
        case .surrender: break
        case .options: if outside { dialog = nil }
        // "Coming soon" cards close on any tap.
        case .pvp, .leaveDay: dialog = nil
        }
    }

    // ================================================================ choices

    /// Puts on avatar `a` (one you own) and saves the choice.
    func chooseAvatar(_ a: Avatar) {
        avatar = a
        art.prepareAvatarCast(avatar, castAnim)
        prepareSprites()
        save()
    }

    /// Uses element pack `p` (one you own) from now on: its globes, shots and walls, also in this duel.
    func choosePack(_ p: ElementPack) {
        pack = p
        art.pack = p
        art.preload(battle.elements)
        if battle.opponent.walls { art.prepareWallBreak() } // its own wall break, if it has one
        save()
    }

    /// A tap on something you don't have yet: the unlock popup (closing it goes back to `from`).
    private func offerUnlock(_ a: Avatar, from: Dialog) { offer(a, nil, nil, from) }
    private func offerUnlock(_ p: ElementPack, from: Dialog) { offer(nil, p, nil, from) }
    private func offerUnlock(_ f: Fatality, from: Dialog) { offer(nil, nil, f, from) }

    private func offer(_ a: Avatar?, _ p: ElementPack?, _ f: Fatality?, _ from: Dialog) {
        unlocking = a
        unlockingPack = p
        unlockingFatality = f
        unlockFrom = from
        openDialog(.unlock)
    }

    /// Unlocks what is in the popup for its price, puts it on (a new fatality becomes the one "Finish
    /// him!" plays) and goes back to where the popup came from.
    private func unlockOffered() {
        let a = unlocking
        let p = unlockingPack
        let f = unlockingFatality
        guard let price = a?.price ?? p?.price ?? f?.price, economy.spend(price) else { return }
        if let a {
            ownedAvatars.insert(a.id)
            chooseAvatar(a)
        } else if let p {
            ownedPacks.insert(p.id)
            choosePack(p)
        } else if let f {
            ownedFatalities.insert(f.id)
            chosenFatality = f
            save()
        }
        essencePulse = 1
        sounds.play(.freeze, 0.8)
        closeDialog()
    }

    private func setLanguage(_ code: String) {
        language = code
        str = Strings(language: code)
        save()
    }

    // ================================================================ name

    /// Your name, typed on the phone's keyboard in a small system dialog (`afterWin`: the question after the
    /// first win).
    func editName(afterWin: Bool = false, forLeaderboard: Bool = false, then: (() -> Void)? = nil) {
        guard let askName else { return }
        naming = true
        askName(NamePrompt(
            title: s(forLeaderboard ? "leaderboard_name_title" : afterWin ? "win_name_title" : "your_name"),
            text: playerName,
            hint: s("name_hint"),
            save: s("save"),
            cancel: s("cancel"),
            maxLength: GameView.NAME_MAX,
            done: { [weak self] typed in
                guard let self else { return }
                // Save with an empty box keeps the name you had.
                let name = String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(GameView.NAME_MAX))
                if !name.isEmpty {
                    playerName = name
                    nameIsRandom = false
                }
                save()
                if forLeaderboard { return } // the board opens next, with the new name
                leaderboard.sync(displayName) // the leaderboard shows the new name
                dailies.sync(displayName)
            },
            closed: { [weak self] in
                self?.naming = false
                if forLeaderboard { if let then { then() } else { self?.showLeaderboard() } }
            }
        ))
    }

    /// While your name is still the random one, the leaderboard asks you to choose first; it opens when
    /// that question closes, saved or not.
    func openLeaderboard() {
        if nameIsRandom {
            editName(forLeaderboard: true)
        } else {
            showLeaderboard()
        }
    }

    private func showLeaderboard() {
        dayBoard = false
        dialog = .leaderboard
        leaderboard.open(displayName) // sends the name first
    }

    /// Asks your name after the first win (once, and only if you haven't chosen one; the box holds your
    /// random mage name, and you can change it in Options).
    func askNameIfNew() {
        if !prefs.bool(forKey: Keys.nameAsked) && nameIsRandom {
            prefs.set(true, forKey: Keys.nameAsked)
            editName(afterWin: true)
        }
    }

    // ================================================================ essence: daily gift and shop

    /// Today as days since 1970 on the phone's calendar (Java's LocalDate.now().toEpochDay()).
    static func epochDay() -> Int64 {
        let now = Date()
        let local = now.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: now))
        return Int64((local / 86400).rounded(.down))
    }

    /// Today's gift, if it hasn't been collected: its popup opens as soon as no other popup is open.
    func checkDailyGift() {
        if dailyGift != nil { return }
        let today = GameView.epochDay()
        dailyGift = economy.giftFor(today)
        dailyGiftDay = today
    }

    /// Collects today's gift: the essence is added and the menu's counter counts up to it.
    private func collectGift() {
        if dailyGift != nil {
            economy.claim(dailyGiftDay)
            dailyGift = nil
            save()
            essencePulse = 1
            sounds.play(.freeze, 0.8)
        }
        dialog = nil
    }

    /// Connects the shop's packs to the App Store. Debug builds skip it (packs are free to test with) unless
    /// launched with `-storekit YES`.
    func startStore() {
        #if DEBUG
        guard UserDefaults.standard.bool(forKey: "storekit") else { return }
        #endif
        let store = Store()
        store.grant = { [weak self] token, amount in self?.grantPurchase(token, amount) ?? false }
        store.onNote = { [weak self] note in self?.storeNote(note) }
        self.store = store
        buyEssence = { [weak store] amount in store?.buy(amount) }
        essencePrice = { [weak store] amount in store?.price(amount) }
        store.start()
    }

    /// A pack in the shop: bought through the App Store (Store.swift), or free in Debug builds (to test with).
    private func buyPack(_ amount: Int) {
        if let buy = buyEssence {
            buy(amount)
            return
        }
        #if DEBUG
        economy.add(amount)
        save()
        essencePulse = 1
        sounds.play(.freeze, 0.8)
        #else
        shopSays(s("shop_unavailable"))
        #endif
    }

    /// Grants a bought pack's `amount` essence once per transaction `token`; the token is saved at once together
    /// with the essence, so a purchase seen again (a crash before it was finished) isn't granted twice.
    /// True: granted (now or before), so the transaction may be finished.
    func grantPurchase(_ token: String, _ amount: Int) -> Bool {
        if grantedPurchases.contains(token) { return true }
        grantedPurchases.insert(token)
        economy.add(amount)
        save()
        essencePulse = 1
        sounds.play(.freeze, 0.8)
        shopSays(s("shop_bought", amount))
        return true
    }

    /// Says the store's `note` under the essence packs.
    func storeNote(_ note: Store.Note) {
        switch note {
        case .pending: shopSays(s("shop_pending"))
        case .unavailable: shopSays(s("shop_unavailable"))
        case .failed: shopSays(s("shop_failed"))
        }
    }

    func shopSays(_ message: String) {
        shopNote = message
        shopNoteAt = clock
    }

    /// The essence counter counts toward the real amount; today's gift pops up once nothing else is open.
    func stepEssence(_ dt: Float) {
        let target = Float(economy.essence)
        let speed = max(2.5, abs(target - shownEssence) * 1.6) * dt
        shownEssence = shownEssence < target ? min(target, shownEssence + speed) : max(target, shownEssence - speed)
        essencePulse = max(0, essencePulse - dt / GameView.ESSENCE_PULSE_TIME)
        // Not over the PvP screen, an online duel (it doesn't wait) or the duel of the day: it shows in the menu.
        // A new player's very first gift waits until they know the game (Economy.firstGiftWaits).
        if dailyGift != nil && dialog == nil && screen != .pvp && pvpDuel == nil && (daily == nil || screen == .menu)
            && !economy.firstGiftWaits(wins: level, onMenu: screen == .menu) { openDialog(.daily) }
    }

    // ================================================================ revive and restart

    /// Revive: it plays in the popup, then the duel starts over (see stepRevive). The first `Economy.FREE_REVIVES`
    /// of a day are free, then each costs `Economy.REVIVE_PRICE`; in the lessons of levels 1 and 2 always free.
    func startRevive() {
        if reviveT >= 0 || !battle.playerDown { return }
        if !reviveFree && !payRevive() { return }
        if daily != nil { dailyLostDay = Economy.NEVER } // this revive is the next try
        save()
        reviveT = 0
        sounds.play(.cast, 0.8)
    }

    /// True in the lessons of levels 1 and 2: there a revive neither counts nor costs anything.
    var reviveFree: Bool { daily == nil && level < 2 }

    /// Counts a revive and pays for it if today's free ones are used up. Without the essence for it the shop opens
    /// on its essence packs (the revive popup comes back once it closes) and it returns false.
    func payRevive() -> Bool {
        let day = GameView.epochDay()
        let cost = economy.reviveCost(day)
        if !economy.revive(day) {
            openShop(.essence)
            shopSays(s("not_enough_essence"))
            return false
        }
        if cost > 0 { essencePulse = 1 }
        save()
        return true
    }

    /// True while leaving for another mode would lose a bot duel: the ladder's (past the lessons) or a try at the
    /// day's is on.
    private var botDuelRunning: Bool { (ladder.inProgress && level >= 2) || daily?.battle.inProgress == true }

    /// Does `go` at once, or, if it would lose a bot duel that is on, asks first ("Keep fighting" goes back to `from`).
    private func askBeforeForfeit(_ from: Dialog?, _ go: @escaping () -> Void) {
        if !botDuelRunning {
            go()
            return
        }
        pendingForfeit = go
        forfeitFrom = from
        openDialog(.forfeit)
    }

    /// You start another mode (the duel of the day, or the PvP screen): a bot duel that was on counts as lost. The
    /// ladder's waits with you down; a try at the day's makes its next try a revive. An accepted challenge is no
    /// leaving: the ladder's duel waits as it was.
    func forfeitBotDuels() {
        // Not in the lessons of levels 1 and 2, where losing costs nothing anyway.
        if ladder.inProgress && level >= 2 { ladder.forfeit() }
        guard let t = daily else { return }
        if t.battle.inProgress {
            t.battle.forfeit()
            dailyLostDay = t.day
        }
        save()
    }

    /// After the revive has played: the duel starts over, with a flash of your crystal's light.
    private func restartAfterRevive() {
        reviveT = -1
        dialog = nil
        startBattle()
        let at = chest(.player)
        rings.append(Ring(x: at.x, y: at.y, color: avatar.glow, r0: 0.3 * u, r1: 2.4 * u, duration: 0.6))
        // Over your avatar, but kept on screen (it starts 15% larger).
        let note = s("revived")
        let half = Text.measure(note, 0.42 * u) * 1.15 / 2
        let nx = at.x.clamped(0.2 * u + half, width - 0.2 * u - half)
        texts.append(FloatText(text: note, x: nx, y: at.y - playerH * 0.35, color: mix(avatar.glow, WHITE, 0.3), size: 0.42 * u, duration: 1.3))
        afterglow[Side.player.rawValue] = 1
        lastCastColor[Side.player.rawValue] = avatar.glow
        sounds.play(.freeze, 0.9)
    }

    /// Down at 0 HP: once your collapse has played, the revive popup opens. A revive plays in it, then
    /// the popup closes and the duel starts over.
    func stepRevive(_ dt: Float) {
        if !battle.playerDown { return }
        if dialog == nil && downTimer >= GameView.DEFEAT_ANIM_TIME + GameView.REVIVE_OFFER_DELAY {
            reviveT = -1
            openDialog(.revive)
        }
        if dialog == .revive && reviveT >= 0 {
            reviveT += dt
            if reviveT >= GameView.REVIVE_ANIM_TIME + GameView.REVIVE_HOLD { restartAfterRevive() }
        }
    }

    /// "Restart game": back to level 1, tutorial included.
    private func restartGame() {
        if daily != nil { leaveDaily() }
        level = 0
        tutorialDone = false
        wallTutorialDone = false
        refreshTutorialDone = false
        played = true
        save()
        startBattle()
        dialog = nil
        screen = .battle
    }
}
