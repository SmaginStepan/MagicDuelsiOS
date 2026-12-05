import MetalKit
import UIKit

/// The renderer comparison, run instead of the game with the launch arguments `-bench metal` or
/// `-bench coregraphics`. It draws `BenchScene` for a warm-up and a measured stretch, then prints a
/// line starting with "BENCH". Measure Release builds.
final class BenchViewController: UIViewController, MTKViewDelegate {
    private static let WARMUP: CFTimeInterval = 4
    private static let MEASURE: CFTimeInterval = 15

    private let useMetal: Bool
    private var metal: MetalCanvas?
    private var scene: BenchScene?
    private var link: CADisplayLink?
    private var started: CFTimeInterval = 0
    private var lastFrame: CFTimeInterval = 0
    private var intervals: [Double] = []
    private var cpu: [Double] = []
    private var gpu: [Double] = []
    private var reported = false

    init(renderer: String) {
        useMetal = renderer != "coregraphics"
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var prefersStatusBarHidden: Bool { true }

    override func loadView() {
        if useMetal, let device = MTLCreateSystemDefaultDevice() {
            let mtk = MTKView(frame: .zero, device: device)
            mtk.sampleCount = MetalCanvas.sampleCount
            mtk.colorPixelFormat = .bgra8Unorm
            mtk.preferredFramesPerSecond = 60
            mtk.delegate = self
            metal = MetalCanvas(device: device, pixelFormat: mtk.colorPixelFormat)
            scene = BenchScene(Images(device: device))
            view = mtk
        } else {
            let cg = CGBenchView()
            cg.owner = self
            scene = BenchScene(Images(device: nil))
            view = cg
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        if !useMetal {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    @objc private func tick() { view.setNeedsDisplay() }

    /// One frame: steps the scene and records how long drawing it took.
    private func frame(_ width: Float, _ height: Float, _ render: (BenchScene) -> Void) {
        guard let scene else { return }
        let now = CACurrentMediaTime()
        if started == 0 { started = now }
        let interval = lastFrame == 0 ? 0 : now - lastFrame
        lastFrame = now
        scene.step(Float(min(interval, 0.05)), width, height)
        render(scene)
        let spent = CACurrentMediaTime() - now
        let age = now - started
        if age > Self.WARMUP && age <= Self.WARMUP + Self.MEASURE {
            intervals.append(interval)
            cpu.append(spent)
            if let metal { gpu.append(metal.gpuTime) }
        } else if age > Self.WARMUP + Self.MEASURE && !reported {
            reported = true
            report(width, height)
        }
    }

    private func report(_ width: Float, _ height: Float) {
        func stats(_ values: [Double]) -> String {
            if values.isEmpty { return "n/a" }
            let sorted = values.sorted()
            let mean = sorted.reduce(0, +) / Double(sorted.count)
            let p95 = sorted[min(sorted.count - 1, sorted.count * 95 / 100)]
            return String(format: "%.2f ms mean, %.2f ms p95", mean * 1000, p95 * 1000)
        }
        let total = intervals.reduce(0, +)
        let fps = total > 0 ? Double(intervals.count) / total : 0
        let line = "BENCH \(useMetal ? "metal" : "coregraphics") \(Int(width))x\(Int(height)): "
            + String(format: "%.1f fps", fps)
            + "; frame interval \(stats(intervals)); CPU per frame \(stats(cpu))"
            + (useMetal ? "; GPU per frame \(stats(gpu))" : "")
        print(line)
        fflush(stdout)
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? line.write(to: documents.appendingPathComponent("bench-\(useMetal ? "metal" : "coregraphics").txt"), atomically: true, encoding: .utf8)
    }

    // MARK: Metal

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let metal else { return }
        frame(Float(view.drawableSize.width), Float(view.drawableSize.height)) { scene in
            metal.render(in: view) { scene.draw($0) }
        }
    }

    // MARK: Core Graphics

    fileprivate func drawCoreGraphics(_ view: UIView) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let scale = view.contentScaleFactor
        let width = Float(view.bounds.width * scale)
        let height = Float(view.bounds.height * scale)
        ctx.scaleBy(x: 1 / scale, y: 1 / scale)
        frame(width, height) { scene in
            scene.draw(CGCanvas(ctx, width: width, height: height))
        }
    }
}

private final class CGBenchView: UIView {
    weak var owner: BenchViewController?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ rect: CGRect) { owner?.drawCoreGraphics(self) }
}
