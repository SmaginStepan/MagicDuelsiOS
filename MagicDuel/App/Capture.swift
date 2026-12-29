#if DEBUG
import DuelEngine
import MetalKit
import UIKit

/// Debug builds only: with the launch arguments `-capture <folder> -captureIcon <png>` the app plays the
/// scripted scenes of the App Store preview video and writes every frame (886x1920, 30 per second) and the
/// list of sound effects into the folder; tools/make_preview.py puts the video together.
final class CaptureViewController: UIViewController, MTKViewDelegate {
    private static let W = 886, H = 1920, CAPTION_H: Float = 210
    private static let FPS: Float = 30

    private enum Step {
        case run(() -> Void)
        /// Draws without recording or moving on, while pictures decode.
        case warm(Int)
        /// Plays unrecorded and unseen (a long cast) until the condition holds.
        case skip(() -> Bool)
        case record(Float)
        case recordUntil(() -> Bool)
        case card(Float)
    }

    private let out: URL
    private var metal: MetalCanvas!
    private var game: GameView!
    private var steps: [Step] = []
    private var left = 0
    private var frame = 0
    private var recording = false
    private var caption = ""
    private var subline = ""
    private var tapAt: CGPoint?
    private var tapFrame = 0
    private var sounds = ""
    private var finished = false

    init(_ folder: String) {
        out = URL(fileURLWithPath: folder)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var prefersStatusBarHidden: Bool { true }

    override func loadView() {
        let device = MTLCreateSystemDefaultDevice()!
        let mtk = MTKView(frame: CGRect(x: 0, y: 0, width: 443, height: 960), device: device)
        mtk.sampleCount = MetalCanvas.sampleCount
        mtk.colorPixelFormat = .bgra8Unorm
        mtk.preferredFramesPerSecond = 30
        mtk.framebufferOnly = false
        mtk.autoResizeDrawable = false
        mtk.drawableSize = CGSize(width: Self.W, height: Self.H)
        mtk.delegate = self
        metal = MetalCanvas(device: device, pixelFormat: mtk.colorPixelFormat)
        game = GameView(art: Art(Images(device: device)))
        game.language = "en"
        game.str = Strings(language: "en")
        game.playerName = "Fenira"
        game.dailyGift = nil // its popup would stop the duel
        game.screen = .menu // a fresh install opens on the tutorial duel
        game.challengesOn = false // no connection to the duel server while recording
        game.layoutFor(Float(Self.W), Float(Self.H), safeTop: Self.CAPTION_H, safeBottom: 10)
        game.sounds.capture = { [weak self] name, volume, rate in
            guard let self, recording else { return }
            sounds += "\(Float(frame) / Self.FPS) \(name) \(volume) \(rate)\n"
        }
        metal.capture = { [weak self] in self?.save($0, $1, $2) }
        view = mtk
        script()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let dt = 1 / Self.FPS
        let size = CGSize(width: Self.W, height: Self.H)
        if view.drawableSize != size { view.drawableSize = size }
        while let step = steps.first {
            recording = false
            switch step {
            case .run(let action):
                recording = true // a tap's sounds belong to the next frame
                action()
                steps.removeFirst()
                continue
            case .warm(let n):
                if left == 0 { left = n }
                game.step(0)
                metal.render(in: view) { game.draw($0) }
                next()
            case .skip(let done):
                var count = 0
                while !done() && count < 3000 {
                    game.step(dt)
                    count += 1
                }
                if count == 3000 { print("CAPTURE stuck at frame \(frame)") }
                steps.removeFirst()
                continue
            case .record(let seconds):
                if left == 0 { left = Int(seconds * Self.FPS) }
                recordFrame(view, dt)
                next()
            case .recordUntil(let done):
                if done() {
                    steps.removeFirst()
                    continue
                }
                recordFrame(view, dt)
            case .card(let seconds):
                writeCard(Int(seconds * Self.FPS))
                steps.removeFirst()
                continue
            }
            return
        }
        if !finished {
            finished = true
            try? sounds.write(to: out.appendingPathComponent("sounds.txt"), atomically: true, encoding: .utf8)
            print("CAPTURE done: \(frame) frames")
        }
    }

    private func next() {
        left -= 1
        if left == 0 { steps.removeFirst() }
    }

    private func recordFrame(_ view: MTKView, _ dt: Float) {
        recording = true
        game.step(dt)
        metal.render(in: view) { game.draw($0) }
    }

    private func save(_ pixels: UnsafeRawPointer, _ w: Int, _ h: Int) {
        guard recording else { return }
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        let context = CGContext(data: UnsafeMutableRawPointer(mutating: pixels), width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)!
        let shot = UIImage(cgImage: context.makeImage()!)
        write(image { _ in
            shot.draw(at: .zero)
            text(caption, y: subline.isEmpty ? 80 : 56, size: 58, color: .white)
            text(subline, y: 138, size: 34, color: UIColor(white: 0.8, alpha: 1))
            if let tapAt, frame - tapFrame < 12 {
                let t = CGFloat(frame - tapFrame) / 12
                let r = 40 + 50 * t
                let ring = UIBezierPath(ovalIn: CGRect(x: tapAt.x - r, y: tapAt.y - r, width: 2 * r, height: 2 * r))
                ring.lineWidth = 8
                UIColor(white: 1, alpha: 1 - t).setStroke()
                ring.stroke()
            }
        })
    }

    private func image(_ draw: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: Self.W, height: Self.H), format: format).image(actions: draw)
    }

    private func write(_ picture: UIImage) {
        try? picture.jpegData(compressionQuality: 0.95)?.write(to: out.appendingPathComponent(String(format: "f%05d.jpg", frame)))
        frame += 1
    }

    private func text(_ s: String, y: CGFloat, size: CGFloat, color: UIColor) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black
        shadow.shadowBlurRadius = 6
        (s as NSString).draw(in: CGRect(x: 20, y: y, width: CGFloat(Self.W) - 40, height: size * 1.4), withAttributes: [
            .font: UIFont.systemFont(ofSize: size, weight: .heavy), .foregroundColor: color,
            .paragraphStyle: style, .shadow: shadow,
        ])
    }

    private func writeCard(_ frames: Int) {
        let icon = UserDefaults.standard.string(forKey: "captureIcon").flatMap { UIImage(contentsOfFile: $0) }
        let card = image { context in
            UIColor(red: 0.07, green: 0.05, blue: 0.16, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: Self.W, height: Self.H))
            let box = CGRect(x: (Self.W - 440) / 2, y: 560, width: 440, height: 440)
            context.cgContext.saveGState()
            UIBezierPath(roundedRect: box, cornerRadius: 98).addClip()
            icon?.draw(in: box)
            context.cgContext.restoreGState()
            text("Arcane Duel", y: 1070, size: 84, color: .white)
            text("Spell launch sounds by leohpaz, CC BY 4.0", y: 1780, size: 30, color: UIColor(white: 0.75, alpha: 1))
        }
        for _ in 0..<frames { write(card) }
    }

    // ================================================================ the scenes

    /// A duel against a mage with the field as given: each row lists the globes at its right end.
    private func duel(_ rows: [String], level: Int, avatar: Avatar = Avatars.MAGE, pack: ElementPack = ElementPacks.CLASSIC, seed: Int64 = 7) {
        let letters: [Character: Element] = ["F": .fire, "W": .water, "E": .earth, "A": .air]
        let board = Board()
        for (r, row) in rows.enumerated() {
            for letter in row.reversed() {
                guard let element = letters[letter] else { continue }
                board.insert(r, fromLeft: true, Globe(element))
            }
        }
        board.forEachGlobe { r, c, globe in
            globe.drawRow = Float(r)
            globe.drawCol = Float(c)
        }
        game.level = level
        game.avatar = avatar
        game.pack = pack
        game.art.pack = pack
        game.tutorial = nil
        game.dialog = nil
        game.screen = .battle
        game.battle = Battle(Opponents.forLevel(level), seed: seed, startBoard: board, introTime: 0.01)
        game.art.preload(game.battle.elements)
        game.art.prepareWallBreak()
        game.art.prepareAvatarCast(avatar, game.castAnim)
        game.prepareSprites()
        game.resetEffects()
        for _ in 0..<45 { game.step(1 / Self.FPS) }
        tapAt = nil
    }

    /// Taps your spell in `row`, having made it `element`.
    private func cast(_ element: Element, _ row: Int, col: Int = 1) {
        game.battle.spells[row, col] = element
        let step = game.tile + game.tileGap
        tap(game.gridLeft + Float(col) * step + game.tile / 2, game.gridTop + Float(row) * step + game.tile / 2)
    }

    private func tap(_ x: Float, _ y: Float) {
        tapAt = CGPoint(x: CGFloat(x), y: CGFloat(y))
        tapFrame = frame
        game.onTouch(x, y)
    }

    /// Seconds left of your cast.
    private func mine() -> Float {
        let p = game.battle.player
        return p.isCasting ? p.castTime * (1 - p.castProgress) : 0
    }

    private func theirs() -> Float {
        let e = game.battle.enemy
        return e.isCasting ? e.castTime * (1 - e.castProgress) : 0
    }

    private func opensWithFire(_ lane: Int) -> Bool {
        guard case .spell(let shot)? = game.battle.botQueue.first else { return false }
        return shot.element == .fire && shot.lane == lane
    }

    /// A tap on a spell, a cut over the middle of the cast, then the shot and what it does.
    private func shoot(_ element: Element, _ row: Int, lead: Float, tail: Float, after: Float) -> [Step] {
        [.record(lead), .run { self.cast(element, row) }, .record(tail), .skip { self.mine() < 0.5 }, .record(after)]
    }

    private func script() {
        // Fire: three down and three across at once.
        steps += [.run {
            self.caption = "Duel rival mages"
            self.duel(["", "", "FF", "FWE", "FEW"], level: 2)
        }, .warm(75)]
        steps += shoot(.fire, 2, lead: 0.3, tail: 0.5, after: 2.9)
        // Air: three in a row, lightning.
        steps += [.run {
            self.caption = "Match three to strike"
            self.duel(["", "", "", "WE", "AA"], level: 3)
        }, .warm(75)]
        steps += shoot(.air, 4, lead: 0.4, tail: 0.6, after: 2.4)
        // Earth, then the water column closes, then air falls into place.
        steps += [.run {
            self.caption = "Chain reactions"
            self.duel(["A", "FW", "WW", "EE", "AAW"], level: 11)
        }, .warm(75)]
        steps += shoot(.earth, 3, lead: 0.2, tail: 0.3, after: 4.2)
        // Walls against the bot's fire shot: a seed whose first planned move is one.
        steps += [.run {
            self.caption = "Raise magic walls"
            var seed: Int64 = 0
            repeat {
                seed += 1
                self.duel(["", "", "", "E", "WA"], level: 2, seed: seed)
            } while !self.opensWithFire(2) && seed < 10_000
        }, .warm(75),
        .skip { self.game.battle.enemy.isCasting && self.theirs() <= self.game.battle.player.castTimeOf(.wall(column: 2)) + 1.2 },
        // The button of the column, over the field.
        .run { self.tap(self.game.cellX(2), self.game.fieldTop - GameView.WALL_BAND * self.game.u / 2) },
        .record(0.6),
        .skip { self.mine() < 0.4 },
        .record(1.0),
        .skip { self.theirs() < 0.4 },
        .record(1.8)]
        // The shop's looks.
        let looks: [(Avatar, ElementPack)] = [(Avatars.DWARF, ElementPacks.MECH), (Avatars.WITCH, ElementPacks.GROVE)]
        for (avatar, pack) in looks {
            steps += [.run {
                self.caption = "Unlock new looks"
                self.subline = "With daily essence or in-app purchases"
                self.duel(["", "E", "FW", "WE", "FF"], level: 5, avatar: avatar, pack: pack)
            }, .warm(90),
            .run { self.cast(.fire, 4) },
            .skip { self.mine() < 0.7 },
            .record(2.2)]
        }
        // The last blow and the Victory card, cut before its buttons come.
        steps += [.run {
            self.caption = "Climb the ladder"
            self.subline = ""
            self.duel(["", "", "", "FE", "WW"], level: 6)
            self.game.battle.debugSetHp(.enemy, 12)
            self.game.shownHp[Side.enemy.rawValue] = 12
            self.game.trailHp[Side.enemy.rawValue] = 12
        }, .warm(90),
        .run { self.cast(.water, 4) },
        .skip { self.mine() < 0.5 },
        .recordUntil { self.game.endTimer >= GameView.END_CARD_DELAY + GameView.TAP_DELAY },
        .card(2.5)]
    }
}
#endif
