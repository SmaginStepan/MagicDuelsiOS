import CoreGraphics
import DuelEngine
import Foundation

/// The frames of one animation: regions of one decoded sheet, drawn scaled straight from it.
final class Anim {
    let sheet: Bitmap
    let count: Int
    private let cols: Int
    private let fw: Int
    private let fh: Int
    /// Width of a frame divided by its height.
    let aspect: Float

    init(_ sheet: Bitmap, _ cols: Int, _ rows: Int) {
        self.sheet = sheet
        self.cols = cols
        count = cols * rows
        fw = sheet.width / cols
        fh = sheet.height / rows
        aspect = Float(fw) / Float(fh)
    }

    /// Draws frame `k` (any number; it wraps around) into `dst`.
    func draw(_ c: Canvas, _ k: Int, _ dst: RectF, _ paint: Paint) {
        let i = floorMod(k, count)
        let x = Float((i % cols) * fw)
        let y = Float((i / cols) * fh)
        c.drawBitmap(sheet, RectF(x, y, x + Float(fw), y + Float(fh)), dst, paint)
    }
}

/// All drawing of game pieces: element symbols, crystal globes, projectiles and avatars (Art.kt).
final class Art {
    static let ANIM_COLS = 6
    static let ANIM_ROWS = 4
    static let MAX_VARIANTS = 4
    /// A resource prefix that names no art: a pack's globe has no freeze clip.
    private static let NO_ART = "noart_"
    static let FREEZE_COLS = 4
    static let FREEZE_ROWS = 4
    static let FREEZE_GLOBE: Float = 0.42
    static let DUMMY_HIT_COLS = 4
    static let DUMMY_HIT_FRAMES = 16
    static let CAST_RING_STYLES = 3
    private static let RING_NAMES = ["ring_glyphs", "ring_chain", "ring_seal"]

    private let images: Images
    private let fill = Paint.fill()
    private let stroke = Paint.stroke()
    /// Guards everything the background decoding also touches.
    private let lock = NSRecursiveLock()
    private let background = DispatchQueue(label: "art", qos: .utility, attributes: .concurrent)

    init(_ images: Images) {
        self.images = images
    }

    /// Counts releases: a decode that began before one throws its picture away instead of storing it.
    private var generation = 0

    /// Frees every decoded picture (the app went to the background, or memory ran short). Pictures
    /// decode again when drawn or when the duel's art is prepared again.
    func release() {
        locked {
            generation += 1
            anims.removeAll()
            auras.removeAll()
            stills.removeAll()
            wallBreaks.removeAll()
            wallBreaksLoading.removeAll()
            avatarCastKey = nil
            avatarCastAnim = nil
            sheets.removeAll()
            sheetsLoading.removeAll()
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func color(_ e: Element) -> ARGB {
        switch e {
        case .fire: return 0xFFFF6A3D
        case .water: return 0xFF3E9BFF
        case .earth: return 0xFF62C048
        case .air: return 0xFFCFE6F5
        case .lightning: return 0xFFFFD23F
        case .shadow: return 0xFFA35CFF
        }
    }

    private func name(_ e: Element) -> String { "\(e)" }

    // ---------------------------------------------------------------- element symbols

    func drawSymbol(_ c: Canvas, _ e: Element, _ cx: Float, _ cy: Float, _ size: Float, _ paint: Paint) {
        let h = size / 2
        c.drawBitmap(image("sym_\(name(e))"), nil, RectF(cx - h, cy - h, cx + h, cy + h), paint)
    }

    // ---------------------------------------------------------------- cast rings

    private let ringPaint = Paint()

    /// The glyph ring around a spell being cast, tinted with `color`; a bright part sweeps clockwise
    /// from the top as `progress` goes 0..1, with a spark at its leading edge (Art.kt, drawCastRing).
    func drawCastRing(_ c: Canvas, _ style: Int, _ cx: Float, _ cy: Float, _ size: Float, _ color: ARGB, _ progress: Float, _ time: Float) {
        let s = floorMod(style, Art.CAST_RING_STYLES)
        let bmp = image(Art.RING_NAMES[s])
        let tint = mix(color, WHITE, 0.3)
        ringPaint.colorFilter = .multiply(tint)
        let p = progress.clamped(0, 1)
        let rot: Float
        let scale: Float
        let dim: Int
        let lit: Int
        switch s {
        case 0: (rot, scale, dim, lit) = (0, 1, 100, Int(215 + 40 * sin(time * 7)))
        case 1: (rot, scale, dim, lit) = (-time * 45, 1, 95, 255)
        default: (rot, scale, dim, lit) = (time * 25, 1.2 - 0.2 * easeOut(p), Int(75 + 90 * p), 255)
        }
        let half = size * scale / 2
        let dst = RectF(cx - half, cy - half, cx + half, cy + half)
        c.save()
        c.rotate(rot, cx, cy)
        ringPaint.alpha = dim
        c.drawBitmap(bmp, nil, dst, ringPaint)
        c.restore()
        if p <= 0 { return }
        // The lit part: the ring again, clipped to a pie slice from the top.
        ringPaint.alpha = lit
        c.drawBitmapPie(bmp, dst, rotation: rot, reach: half * 1.2, sweep: 360 * p, ringPaint)
        // A spark where the light is spreading.
        if p < 1 {
            let a = (-90 + 360 * p) * (Float.pi / 180)
            let r = half * 0.9
            let sx = cx + r * cos(a)
            let sy = cy + r * sin(a)
            fill.color = withAlpha(color, 110)
            c.drawCircle(sx, sy, size * 0.07, fill)
            fill.color = withAlpha(tint, 230)
            c.drawCircle(sx, sy, size * 0.035, fill)
            fill.color = WHITE
            c.drawCircle(sx, sy, size * 0.016, fill)
        }
    }

    // ---------------------------------------------------------------- globes, shots and clips

    private enum Kind { case globe, projectile, freeze, hit }

    /// Draws a crystal globe with the element sealed inside into `dst`; `look` picks the animation
    /// variant, `mine` your element pack's look (Art.kt, drawGlobe).
    func drawGlobe(_ c: Canvas, _ e: Element, _ dst: RectF, _ frame: Int, _ look: Int, _ paint: Paint, _ mine: Bool = true) {
        let prefix = prefixFor(.globe, e, mine)
        if prefix.isEmpty {
            c.drawBitmap(aura(e), nil, dst, paint)
        } else {
            let base = paint.alpha
            let a = dst.width * 0.12
            paint.alpha = Int(Float(base) * (e == .air ? 0.3 : 0.55))
            c.drawBitmap(aura(e), nil, dst.insetBy(a, a), paint)
            paint.alpha = base
        }
        let inset = dst.width * 0.06
        sheet(.globe, e, look, prefix)?.draw(c, frame, dst.insetBy(inset, inset), paint)
    }

    /// The flying projectile for `e`, head on the right.
    func projectile(_ e: Element, _ look: Int, _ mine: Bool = true) -> Anim? {
        sheet(.projectile, e, look, prefixFor(.projectile, e, mine))
    }

    private func sheet(_ kind: Kind, _ e: Element, _ look: Int, _ prefix: String) -> Anim? {
        anim(kind, e, variant(kind, e, look, prefix), prefix)
    }

    /// The landed shot freezing into a globe, or nil.
    func freeze(_ e: Element, _ mine: Bool = true) -> Anim? { anim(.freeze, e, 0, prefixFor(.freeze, e, mine)) }

    /// The burst where magic of `e` hits a duellist, or nil.
    func hit(_ e: Element) -> Anim? { anim(.hit, e, 0, prefixFor(.hit, e, true)) }

    // ---------------------------------------------------------------- previews of other packs

    /// Pack `p`'s globe sheet for `e` (the classic one if it has none), for previews.
    func packGlobe(_ p: ElementPack, _ e: Element) -> Anim? {
        let prefix = !p.prefix.isEmpty && has(.globe, e, 0, p.prefix) ? p.prefix : ""
        return anim(.globe, e, 0, prefix)
    }

    /// Pack `p`'s shot sheet for `e` (the classic one if it has none), for previews.
    func packShot(_ p: ElementPack, _ e: Element) -> Anim? {
        let prefix = !p.prefix.isEmpty && has(.projectile, e, 0, p.prefix) ? p.prefix : ""
        return anim(.projectile, e, 0, prefix)
    }

    /// Pack `p`'s first wall block (the classic one if it has none), for previews.
    func packWall(_ p: ElementPack) -> Bitmap {
        let own = "\(p.prefix)wall_block_1"
        return image(images.exists(own) ? own : "wall_block_1")
    }

    // ---------------------------------------------------------------- Midjourney animations

    private var variantCounts: [String: Int] = [:]
    /// nil value: there is no such sheet.
    private var anims: [String: Anim?] = [:]
    private var prefixes: [String: String] = [:]
    private var auras: [Element: Bitmap] = [:]

    /// The element pack whose globes, shots and walls are drawn. Changing it frees the old one's sheets.
    var pack: ElementPack = ElementPacks.CLASSIC {
        didSet {
            if oldValue.id == pack.id { return }
            locked {
                prefixes.removeAll()
                anims.removeAll()
                variantCounts.removeAll()
                wallIds = nil
            }
        }
    }

    private func sheetName(_ kind: Kind, _ e: Element, _ variant: Int, _ prefix: String) -> String {
        let base: String
        switch kind {
        case .globe: base = "orb_\(name(e))_anim"
        case .projectile: base = "proj_\(name(e))_anim"
        case .hit: base = "hit_\(name(e))"
        case .freeze: base = "freeze_\(name(e))"
        }
        let suffix = variant == 0 || kind == .hit || kind == .freeze ? "" : "\(variant + 1)"
        return prefix + base + suffix
    }

    private func has(_ kind: Kind, _ e: Element, _ variant: Int, _ prefix: String) -> Bool {
        images.exists(sheetName(kind, e, variant, prefix))
    }

    private func prefixFor(_ kind: Kind, _ e: Element, _ mine: Bool) -> String {
        if !mine { return "" }
        return locked {
            let key = "\(kind)/\(e)"
            if let known = prefixes[key] { return known }
            let p = pack.prefix
            let packGlobe = !p.isEmpty && has(.globe, e, 0, p)
            let out: String
            switch kind {
            case .globe: out = packGlobe ? p : ""
            case .projectile: out = !p.isEmpty && has(kind, e, 0, p) ? p : ""
            case .freeze: out = packGlobe ? Art.NO_ART : ""
            case .hit: out = ""
            }
            prefixes[key] = out
            return out
        }
    }

    private func variant(_ kind: Kind, _ e: Element, _ look: Int, _ prefix: String) -> Int {
        let n: Int = locked {
            let key = "\(prefix)\(kind)/\(e)"
            if let known = variantCounts[key] { return known }
            var k = 0
            while k < Art.MAX_VARIANTS && has(kind, e, k, prefix) { k += 1 }
            variantCounts[key] = k
            return k
        }
        return n <= 1 ? 0 : floorMod(look / 7, n)
    }

    private func anim(_ kind: Kind, _ e: Element, _ variant: Int, _ prefix: String) -> Anim? {
        let key = "\(prefix)\(kind)/\(e)/\(variant)"
        if let known = locked({ anims[key] }) { return known }
        // Decoded outside the lock; if two threads decode the same sheet, the first one stored wins.
        let small = kind == .freeze || kind == .hit
        let born = locked { generation }
        let loaded = images.load(sheetName(kind, e, variant, prefix)).map {
            Anim($0, small ? Art.FREEZE_COLS : Art.ANIM_COLS, small ? Art.FREEZE_ROWS : Art.ANIM_ROWS)
        }
        return locked {
            if let first = anims[key] { return first }
            if born == generation { anims.updateValue(loaded, forKey: key) }
            return loaded
        }
    }

    /// Decodes the globe, shot, freeze and hit sheets of the elements in play in the background.
    func preload(_ elements: [Element]) {
        background.async { [self] in
            for e in elements {
                for prefix in Set(["", prefixFor(.globe, e, true)]) {
                    for v in 0..<Art.MAX_VARIANTS { _ = anim(.globe, e, v, prefix) }
                }
                for prefix in Set(["", prefixFor(.projectile, e, true)]) {
                    for v in 0..<Art.MAX_VARIANTS { _ = anim(.projectile, e, v, prefix) }
                }
                _ = anim(.freeze, e, 0, "")
                _ = anim(.hit, e, 0, "")
            }
        }
    }

    // ---------------------------------------------------------------- stills, buttons and walls

    private var stills: [String: Bitmap] = [:]
    private var opaque: [String: RectF] = [:]
    private static let missing = Bitmap(width: 1, height: 1)

    /// A still image, decoded once. A missing one draws nothing.
    func image(_ name: String) -> Bitmap {
        if let known = locked({ stills[name] }) { return known }
        let born = locked { generation }
        let loaded = images.load(name) ?? Art.missing
        return locked {
            if born == generation { stills[name] = loaded }
            return loaded
        }
    }

    /// The part of image `name` that isn't transparent.
    func opaqueBounds(_ name: String) -> RectF {
        if let known = opaque[name] { return known }
        let out = images.opaqueBounds(name)
        opaque[name] = out
        return out
    }

    func button(_ e: Element) -> Bitmap { image("btn_\(name(e))") }
    func wallButton() -> Bitmap { image("wall_button") }
    func refreshButton() -> Bitmap { image("refresh_button") }

    private var wallIds: [String]?

    private func wallNames(_ prefix: String) -> [String] {
        var out: [String] = []
        while images.exists("\(prefix)wall_block_\(out.count + 1)") { out.append("\(prefix)wall_block_\(out.count + 1)") }
        return out
    }

    private lazy var classicWalls = wallNames("")

    /// A conjured wall for one field cell; `look` picks a variant, `mine` your pack's look.
    func wallBlock(_ look: Int, _ mine: Bool = true) -> Bitmap {
        if mine && wallIds == nil {
            let packed = wallNames(pack.prefix)
            wallIds = packed.isEmpty ? classicWalls : packed
        }
        let names = mine ? wallIds! : classicWalls
        return image(names[floorMod(look, names.count)])
    }

    // ---------------------------------------------------------------- wall breaking

    private var wallBreaks: [String: Anim] = [:]
    private var wallBreaksLoading: Set<String> = []

    private func prepareWallBreak(_ prefix: String) {
        let name = "\(prefix)wall_break"
        let start: Bool = locked {
            if !images.exists(name) || wallBreaks[prefix] != nil { return false }
            return wallBreaksLoading.insert(prefix).inserted
        }
        if !start { return }
        let born = locked { generation }
        background.async { [self] in
            guard let sheet = images.load(name) else { return }
            locked { if born == generation { wallBreaks[prefix] = Anim(sheet, Art.FREEZE_COLS, Art.FREEZE_ROWS) } }
        }
    }

    func prepareWallBreak() {
        prepareWallBreak("")
        if !pack.prefix.isEmpty { prepareWallBreak(pack.prefix) }
    }

    /// A wall breaking (16 frames), or nil until decoded.
    func wallBreak(_ mine: Bool = false) -> Anim? {
        let prefix = mine && !pack.prefix.isEmpty && images.exists("\(pack.prefix)wall_break") ? pack.prefix : ""
        if let ready = locked({ wallBreaks[prefix] }) { return ready }
        prepareWallBreak(prefix)
        return nil
    }

    // ---------------------------------------------------------------- avatars and single sheets

    private var avatarCastKey: String?
    private var avatarCastAnim: Anim?

    /// The avatar's idle pose (also the first frame of every cast).
    func avatarIdle(_ a: Avatar) -> Bitmap { image(a.idleRes) }

    /// Starts decoding cast `k` of `a` in the background, replacing the one kept before.
    func prepareAvatarCast(_ a: Avatar, _ k: Int) {
        let key = "\(a.id)/\(floorMod(k, a.castRes.count))"
        let start: Bool = locked {
            if key == avatarCastKey { return false }
            avatarCastKey = key
            avatarCastAnim = nil
            return true
        }
        if !start { return }
        let name = a.castRes[floorMod(k, a.castRes.count)]
        let born = locked { generation }
        background.async { [self] in
            guard let sheet = images.load(name) else { return }
            let anim = Anim(sheet, Avatars.CAST_COLS, Avatars.CAST_ROWS)
            locked { if born == generation && avatarCastKey == key { avatarCastAnim = anim } }
        }
    }

    func avatarCast(_ a: Avatar, _ k: Int) -> Anim? {
        locked { avatarCastKey == "\(a.id)/\(floorMod(k, a.castRes.count))" ? avatarCastAnim : nil }
    }

    private var sheets: [String: Anim] = [:]
    private var sheetsLoading: Set<String> = []

    /// Frees every decoded sheet but `keep`: a new duel needs only its own.
    func retainSheets(_ keep: Set<String>) {
        locked { sheets = sheets.filter { keep.contains($0.key) } }
    }

    /// Starts decoding sheet `name` in the background (see `sheetIfReady`).
    func prepareSheet(_ name: String, _ rows: Int = Avatars.CAST_ROWS) {
        let start: Bool = locked {
            if sheets[name] != nil { return false }
            return sheetsLoading.insert(name).inserted
        }
        if !start { return }
        let born = locked { generation }
        background.async { [self] in
            let sheet = images.load(name)
            locked {
                if born != generation { return } // released meanwhile: the decode is thrown away
                if let sheet {
                    sheets[name] = Anim(sheet, Avatars.CAST_COLS, rows)
                    sheetsLoading.remove(name)
                }
                // A sheet that can't be decoded stays "loading": it isn't tried again.
            }
        }
    }

    /// The sheet once decoded (it starts decoding if needed), else nil.
    func sheetIfReady(_ name: String, _ rows: Int = Avatars.CAST_ROWS) -> Anim? {
        if let ready = locked({ sheets[name] }) { return ready }
        prepareSheet(name, rows)
        return nil
    }

    /// The soft aura behind a globe in the element's colour.
    private func aura(_ e: Element) -> Bitmap {
        if let known = auras[e] { return known }
        let size = 128
        let col = color(e)
        let made = images.make(width: size, height: size) { ctx in
            let colors = [withAlpha(col, 120).cgColor, withAlpha(col, 0).cgColor] as CFArray
            let center = CGPoint(x: size / 2, y: size / 2)
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0.8, 1]) {
                ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(size / 2), options: [])
            }
        } ?? Art.missing
        auras[e] = made
        return made
    }

    // ---------------------------------------------------------------- mage

    private let robePath: Path = {
        let p = Path()
        p.moveTo(-25, 0); p.cubicTo(-22, -18, -17, -40, -11, -60)
        p.lineTo(11, -60); p.cubicTo(17, -40, 22, -18, 27, 0); p.close()
        return p
    }()
    private let robeShade: Path = {
        let p = Path()
        p.moveTo(-25, 0); p.cubicTo(-22, -18, -17, -40, -11, -60)
        p.lineTo(-4, -60); p.cubicTo(-7, -40, -9, -18, -9, 0); p.close()
        return p
    }()
    private let hemPath: Path = {
        let p = Path()
        p.moveTo(-24.5, -3); p.quadTo(1, 2, 26.5, -3)
        return p
    }()
    private let hatPath: Path = {
        let p = Path()
        p.moveTo(-12, -72); p.quadTo(-2, -88, -15, -104); p.quadTo(5, -94, 17, -72); p.close()
        return p
    }()
    private let beardPath: Path = {
        let p = Path()
        p.moveTo(-3, -64); p.lineTo(12, -64); p.quadTo(10, -51, 3, -44); p.quadTo(-2, -53, -3, -64); p.close()
        return p
    }()

    private struct Pose {
        let handX: Float, handY: Float, dirX: Float, dirY: Float
    }

    private func pose(_ cast: Float) -> Pose {
        let k = smooth01(cast)
        let angle = (10 + 32 * k) * Float.pi / 180
        return Pose(handX: 17 + 5 * k, handY: -36 - 17 * k, dirX: sin(angle), dirY: -cos(angle))
    }

    /// Screen position of the orb on top of the mage's staff.
    func mageOrb(_ x: Float, _ footY: Float, _ h: Float, _ facingRight: Bool, _ cast: Float) -> PointF {
        let p = pose(cast)
        let s = h / 100
        let tx = p.handX + p.dirX * 44
        let ty = p.handY + p.dirY * 44
        return PointF(x: x + (facingRight ? tx : -tx) * s, y: footY + ty * s)
    }

    /// A mage standing at (`x`, `footY`), `h` pixels tall, drawn in code (Art.kt, drawMage).
    func drawMage(
        _ c: Canvas, _ x: Float, _ footY: Float, _ h: Float, _ facingRight: Bool, _ robe: ARGB, _ beard: Bool,
        _ castColor: ARGB?, _ cast: Float, _ time: Float, _ flash: Float, _ tilt: Float, _ alpha: Float
    ) {
        let s = h / 100
        let a = Int(alpha * 255)
        c.save()
        c.translate(x, footY)
        c.rotate(facingRight ? -tilt : tilt)
        c.scale(facingRight ? s : -s, s)
        let robeCol = mix(robe, RED, flash * 0.6)

        if let castColor {
            let w = 30 + 30 * cast
            stroke.strokeWidth = 2.4
            stroke.color = withAlpha(castColor, Int((110 + 120 * cast) * alpha))
            c.drawOval(-w, -6, w, 6, stroke)
            fill.color = withAlpha(castColor, a)
            for i in 0..<8 {
                let an = time * 2.2 + Float(i) * Float.pi / 4
                c.drawCircle(cos(an) * w, sin(an) * 6, 2, fill)
            }
        }
        fill.color = withAlpha(BLACK, Int(85 * alpha))
        c.drawOval(-26, -4, 26, 4, fill)

        fill.color = withAlpha(robeCol, a)
        c.drawPath(robePath, fill)
        fill.color = withAlpha(mix(robeCol, BLACK, 0.3), a)
        c.drawPath(robeShade, fill)
        stroke.color = withAlpha(GOLD, a)
        stroke.strokeWidth = 3
        c.drawPath(hemPath, stroke)
        fill.color = withAlpha(GOLD, a)
        c.drawRect(-12, -41, 13, -37, fill)

        fill.color = withAlpha(SKIN, a)
        c.drawCircle(3, -66, 9, fill)
        if beard {
            fill.color = withAlpha(0xFFDAD8E6, a)
            c.drawPath(beardPath, fill)
        }
        fill.color = withAlpha(castColor.map { mix($0, WHITE, 0.4) } ?? 0xFF2A2140, a)
        c.drawCircle(8, -67, 1.8, fill)

        let hatCol = mix(robeCol, BLACK, 0.25)
        fill.color = withAlpha(hatCol, a)
        c.drawPath(hatPath, fill)
        c.drawOval(-16, -76, 22, -68, fill)
        stroke.color = withAlpha(GOLD, a)
        stroke.strokeWidth = 2.4
        c.drawLine(-11, -75.5, 16.5, -75.5, stroke)

        let p = pose(cast)
        let bx = p.handX - p.dirX * 34
        let by = p.handY - p.dirY * 34
        let tx = p.handX + p.dirX * 44
        let ty = p.handY + p.dirY * 44
        stroke.color = withAlpha(0xFF8A5A35, a)
        stroke.strokeWidth = 3.6
        c.drawLine(bx, by, tx, ty, stroke)
        stroke.color = withAlpha(robeCol, a)
        stroke.strokeWidth = 7
        c.drawLine(7, -55, p.handX, p.handY, stroke)
        fill.color = withAlpha(SKIN, a)
        c.drawCircle(p.handX, p.handY, 3.4, fill)

        let orb = castColor ?? 0xFFBFD9FF
        let glow = castColor != nil ? cast : 0.15
        fill.color = withAlpha(orb, Int(45 * alpha))
        c.drawCircle(tx, ty, 8 + 12 * glow, fill)
        fill.color = withAlpha(orb, Int(90 * alpha))
        c.drawCircle(tx, ty, 5.5 + 6 * glow, fill)
        fill.color = withAlpha(mix(orb, WHITE, 0.35), a)
        c.drawCircle(tx, ty, 4.2 + 1.5 * glow, fill)
        if let castColor {
            for i in 0..<6 {
                let f = (time * 1.6 + Float(i) / 6).truncatingRemainder(dividingBy: 1)
                let an = Float(i) * 1.047 + time * 4
                let rad = 26 * (1 - f)
                fill.color = withAlpha(castColor, Int(255 * f * alpha))
                c.drawCircle(tx + cos(an) * rad, ty + sin(an) * rad, 1.8, fill)
            }
        }
        c.restore()
    }

    // ---------------------------------------------------------------- training dummy

    private let spritePaint = Paint()

    /// The training dummy standing at (`x`, `footY`), `h` pixels tall (Art.kt, drawDummySprite).
    func drawDummySprite(
        _ c: Canvas, _ x: Float, _ footY: Float, _ h: Float, _ hitFrame: Int, _ flash: Float, _ tilt: Float,
        _ alpha: Float, _ idleClock: Float = -1
    ) {
        var loopFrame = -1
        var loopBlend: Float = 0
        let bmp: Bitmap
        var src: RectF
        if hitFrame >= 0 && hitFrame < Art.DUMMY_HIT_FRAMES {
            bmp = image("dummy_hit")
            let fw = bmp.width / Art.DUMMY_HIT_COLS
            let fh = bmp.height / ((Art.DUMMY_HIT_FRAMES + Art.DUMMY_HIT_COLS - 1) / Art.DUMMY_HIT_COLS)
            let x0 = (hitFrame % Art.DUMMY_HIT_COLS) * fw
            let y0 = (hitFrame / Art.DUMMY_HIT_COLS) * fh
            src = RectF(Float(x0), Float(y0), Float(x0 + fw), Float(y0 + fh))
        } else if idleClock >= 0 {
            bmp = image("dummy_idle_anim")
            let pos = (idleClock / Avatars.IDLE_LOOP_TIME).truncatingRemainder(dividingBy: 1) * Float(Avatars.IDLE_FRAMES)
            loopFrame = Int(pos)
            loopBlend = pos - Float(loopFrame)
            src = loopRect(bmp, loopFrame)
        } else {
            bmp = image("dummy_idle")
            src = RectF(0, 0, Float(bmp.width), Float(bmp.height))
        }
        let w = h * src.width / src.height
        spritePaint.color = withAlpha(BLACK, Int(255 * alpha.clamped(0, 1)))
        spritePaint.colorFilter = flash > 0 ? .srcAtop(withAlpha(RED, Int(110 * flash))) : .none
        c.save()
        c.translate(x, footY)
        if tilt != 0 { c.rotate(tilt) }
        let dst = RectF(-w / 2, -h, w / 2, 0)
        c.drawBitmap(bmp, src, dst, spritePaint)
        if loopFrame >= 0 && loopBlend > 0.05 {
            // Neighbouring frames blended, so the slow loop runs smoothly.
            src = loopRect(bmp, (loopFrame + 1) % Avatars.IDLE_FRAMES)
            spritePaint.alpha = Int(Float(spritePaint.alpha) * loopBlend)
            c.drawBitmap(bmp, src, dst, spritePaint)
        }
        c.restore()
    }

    private func loopRect(_ b: Bitmap, _ k: Int) -> RectF {
        let fw = b.width / Avatars.CAST_COLS
        let fh = b.height / Avatars.IDLE_ROWS
        let x = (k % Avatars.CAST_COLS) * fw
        let y = (k / Avatars.CAST_COLS) * fh
        return RectF(Float(x), Float(y), Float(x + fw), Float(y + fh))
    }
}
