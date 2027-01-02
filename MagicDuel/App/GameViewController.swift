import MetalKit
import StoreKit
import UIKit

/// Hosts the game: the Metal view, the frame loop (Android's Choreographer) and touches.
final class GameViewController: UIViewController, MTKViewDelegate {
    private var metal: MetalCanvas?
    private var game: GameView?
    private var ads: Ads?
    private var lastFrame: CFTimeInterval = 0
    private var layout: (Float, Float, Float, Float)?
    /// When the store's rating card was just asked for.
    private var ratingAskedAt: CFTimeInterval = -.infinity
    #if DEBUG
    private let autoplay = UserDefaults.standard.bool(forKey: "autoplay")
    #endif

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func loadView() {
        guard let device = MTLCreateSystemDefaultDevice() else {
            view = UIView()
            return
        }
        let mtk = TouchView(frame: .zero, device: device)
        mtk.sampleCount = MetalCanvas.sampleCount
        mtk.colorPixelFormat = .bgra8Unorm
        mtk.preferredFramesPerSecond = 60
        mtk.isMultipleTouchEnabled = true
        mtk.delegate = self
        metal = MetalCanvas(device: device, pixelFormat: mtk.colorPixelFormat)
        game = GameView(art: Art(Images(device: device)))
        mtk.onTouch = { [weak self] x, y in
            guard let self, self.layout != nil else { return }
            self.game?.onTouch(x, y)
        }
        view = mtk
        game?.askName = { [weak self] in self?.askName($0) }
        game?.openURL = { URL(string: $0).map { UIApplication.shared.open($0) } }
        game?.share = { [weak self] text in
            guard let self else { return }
            let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = view
            present(sheet, animated: true)
        }
        game?.requestRating = { [weak self] in self?.askForRating() }
        NotificationCenter.default.addObserver(self, selector: #selector(windowShown), name: UIWindow.didBecomeVisibleNotification, object: nil)
        Reminder.shared.onTap = { [weak self] in self?.game?.openDaily() }
        NotificationCenter.default.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(pause), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(freeArt), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(lowMemory), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // The consent form and the tracking question open over whatever is on screen (at first, the tutorial
        // duel, where the dummy waits for you).
        if ads == nil {
            let ads = Ads(presenter: self)
            self.ads = ads
            game?.showInterstitial = { [weak ads] done in
                if let ads { ads.showInterstitial(done) } else { done() }
            }
            game?.privacyOptionsRequired = { [weak ads] in ads?.privacyOptionsRequired ?? false }
            game?.showPrivacyOptions = { [weak ads] in ads?.showPrivacyOptions() }
            ads.start()
        }
    }

    /// The store decides whether its card shows, and StoreKit doesn't say. A new window right after asking is the
    /// card: the game waits until the next touch gets through to it, which the card allows only once it's gone
    /// (its window stays after that, never reported hidden).
    private func askForRating() {
        guard let scene = view.window?.windowScene else { return }
        ratingAskedAt = CACurrentMediaTime()
        AppStore.requestReview(in: scene)
    }

    @objc private func windowShown(_ n: Notification) {
        guard let window = n.object as? UIWindow, window !== view.window, CACurrentMediaTime() - ratingAskedAt < 2 else { return }
        ratingAskedAt = -.infinity
        game?.ratingCardUp = true
    }

    /// Time away doesn't count; the daily gift comes the first time the app is up on a new day.
    @objc private func resume() {
        lastFrame = 0
        Reminder.shared.callOff()
        Reminder.shared.refresh()
        game?.sounds.resume()
        game?.checkDailyGift()
        game?.resume()
    }

    /// Out of sight, the decoded pictures are freed (they decode again on return).
    @objc private func freeArt() {
        game?.releaseArt()
    }

    @objc private func lowMemory() {
        game?.releaseArt()
        game?.restoreArt()
    }

    @objc private func pause() {
        if let game, game.remind {
            var soon = 0.0
            #if DEBUG
            soon = UserDefaults.standard.double(forKey: "remindSoon")
            #endif
            Reminder.shared.plan(game.str, soon: soon)
        }
        game?.sounds.pause()
        game?.pause()
    }

    private func askName(_ prompt: GameView.NamePrompt) {
        let alert = UIAlertController(title: prompt.title, message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = prompt.text
            field.placeholder = prompt.hint
            field.autocapitalizationType = .words
            // "n/14", live, in the box's right end.
            let counter = UILabel()
            counter.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            counter.textColor = .secondaryLabel
            let refresh = { [weak field, weak counter] in
                guard let field, let counter else { return }
                counter.text = "\(min(field.text?.count ?? 0, prompt.maxLength))/\(prompt.maxLength)"
                counter.sizeToFit()
            }
            refresh()
            field.rightView = counter
            field.rightViewMode = .always
            field.addAction(UIAction { [weak field] _ in
                // Not while the keyboard is still composing a character.
                if let field, field.markedTextRange == nil, let text = field.text, text.count > prompt.maxLength {
                    field.text = String(text.prefix(prompt.maxLength))
                }
                refresh()
            }, for: .editingChanged)
        }
        alert.addAction(UIAlertAction(title: prompt.cancel, style: .cancel) { _ in prompt.closed?() })
        let save = UIAlertAction(title: prompt.save, style: .default) { [weak alert] _ in
            prompt.done(alert?.textFields?.first?.text ?? "")
            prompt.closed?()
        }
        alert.addAction(save)
        alert.preferredAction = save
        present(alert, animated: true)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let game, let metal else { return }
        let width = Float(view.drawableSize.width)
        let height = Float(view.drawableSize.height)
        if width < 1 || height < 1 { return }
        let scale = Float(view.contentScaleFactor)
        let now = (width, height, Float(view.safeAreaInsets.top) * scale, Float(view.safeAreaInsets.bottom) * scale)
        if layout.map({ $0 != now }) ?? true {
            layout = now
            game.layoutFor(width, height, safeTop: now.2, safeBottom: now.3)
        }
        let time = CACurrentMediaTime()
        let dt = lastFrame == 0 ? 0 : Float(time - lastFrame).clamped(0, 0.05)
        lastFrame = time
        game.step(dt)
        #if DEBUG
        if autoplay { game.autoplay(dt) }
        #endif
        metal.render(in: view) { game.draw($0) }
    }
}

/// Reports every new finger, in pixels.
private final class TouchView: MTKView {
    var onTouch: ((Float, Float) -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let p = touch.location(in: self)
            onTouch?(Float(p.x * contentScaleFactor), Float(p.y * contentScaleFactor))
        }
    }
}
