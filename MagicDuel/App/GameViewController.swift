import MetalKit
import UIKit

/// Hosts the game: the Metal view, the frame loop (Android's Choreographer) and touches.
final class GameViewController: UIViewController, MTKViewDelegate {
    private var metal: MetalCanvas?
    private var game: GameView?
    private var lastFrame: CFTimeInterval = 0
    private var layout: (Float, Float, Float, Float)?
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
        NotificationCenter.default.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// Time away doesn't count.
    @objc private func resume() { lastFrame = 0 }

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
