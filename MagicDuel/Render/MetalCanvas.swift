import CoreText
import Metal
import MetalKit
import UIKit
import simd

/// The GPU renderer: an immediate-mode canvas that turns each draw into triangles, batched by
/// texture, in one render pass a frame (4× multisampled for smooth edges).
final class MetalCanvas: Canvas {
    /// Matches the struct in Shaders.metal.
    struct Vertex {
        var position: SIMD2<Float>
        var uv: SIMD2<Float>
        var color: SIMD4<Float>
        var extra: SIMD4<Float>
        var mode: UInt32
        var pad: UInt32 = 0
    }

    private enum Mode: UInt32 { case solid = 0, image = 1, srcAtop = 2, multiply = 3, grey = 4, radial = 5, saturation = 6, lighting = 7 }

    private struct Batch {
        var texture: MTLTexture?
        var scissor: MTLScissorRect
        var start: Int
        var count: Int
    }

    private struct Transform {
        var a: Float = 1, b: Float = 0, c: Float = 0, d: Float = 1, tx: Float = 0, ty: Float = 0

        func apply(_ p: SIMD2<Float>) -> SIMD2<Float> { [a * p.x + c * p.y + tx, b * p.x + d * p.y + ty] }

        /// The largest stretch, for choosing how finely to cut curves.
        var scale: Float { max(hypot(a, b), hypot(c, d)) }
    }

    static let sampleCount = 4

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let inFlight = DispatchSemaphore(value: 3)
    private var buffers: [MTLBuffer?] = [nil, nil, nil]
    private var bufferIndex = 0

    private(set) var width: Float = 1
    private(set) var height: Float = 1

    private var vertices: [Vertex] = []
    private var batches: [Batch] = []
    private var transform = Transform()
    private var scissor = MTLScissorRect(x: 0, y: 0, width: 1, height: 1)
    private var stack: [(Transform, MTLScissorRect)] = []

    private struct TextKey: Hashable {
        let s: String
        let size: Int
        let color: ARGB
        let shadow: Int
    }

    private struct TextImage {
        let texture: MTLTexture
        /// Of the rasterised text, at `size`: its advance width, and where the origin sits in the texture.
        let advance: Float
        let originX: Float
        let originY: Float
    }

    private var textCache: [TextKey: TextImage] = [:]

    /// Seconds the GPU spent on the latest finished frame.
    private(set) var gpuTime: Double = 0

    init?(device: MTLDevice, pixelFormat: MTLPixelFormat) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Shaders.source, options: nil) else { return nil }
        self.queue = queue
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "canvasVertex")
        d.fragmentFunction = library.makeFunction(name: "canvasFragment")
        d.rasterSampleCount = Self.sampleCount
        let color = d.colorAttachments[0]!
        color.pixelFormat = pixelFormat
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        self.pipeline = pipeline
        vertices.reserveCapacity(1 << 16)
    }

    // ================================================================ frame

    #if DEBUG
    /// Set by the preview video capture: gets every frame's pixels (BGRA rows).
    var capture: ((UnsafeRawPointer, Int, Int) -> Void)?
    private var readback: MTLBuffer?
    #endif

    func render(in view: MTKView, _ draw: (Canvas) -> Void) {
        width = Float(view.drawableSize.width)
        height = Float(view.drawableSize.height)
        if width < 1 || height < 1 { return }
        inFlight.wait()
        vertices.removeAll(keepingCapacity: true)
        batches.removeAll(keepingCapacity: true)
        stack.removeAll(keepingCapacity: true)
        transform = Transform()
        scissor = MTLScissorRect(x: 0, y: 0, width: Int(width), height: Int(height))

        draw(self)

        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = queue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        bufferIndex = (bufferIndex + 1) % buffers.count
        let bytes = max(1, vertices.count) * MemoryLayout<Vertex>.stride
        if (buffers[bufferIndex]?.length ?? 0) < bytes {
            buffers[bufferIndex] = device.makeBuffer(length: bytes * 3 / 2, options: .storageModeShared)
        }
        guard let buffer = buffers[bufferIndex], let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            inFlight.signal()
            return
        }
        vertices.withUnsafeBytes { raw in
            if let base = raw.baseAddress { buffer.contents().copyMemory(from: base, byteCount: raw.count) }
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        var viewport = SIMD2<Float>(width, height)
        encoder.setVertexBytes(&viewport, length: MemoryLayout<SIMD2<Float>>.size, index: 1)
        for batch in batches where batch.count > 0 && batch.scissor.width > 0 && batch.scissor.height > 0 {
            encoder.setScissorRect(batch.scissor)
            encoder.setFragmentTexture(batch.texture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: batch.start, vertexCount: batch.count)
        }
        encoder.endEncoding()
        #if DEBUG
        if capture != nil, let blit = commands.makeBlitCommandEncoder() {
            let t = drawable.texture
            if readback?.length != t.width * t.height * 4 { readback = device.makeBuffer(length: t.width * t.height * 4, options: .storageModeShared) }
            blit.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: t.width, height: t.height, depth: 1),
                      to: readback!, destinationOffset: 0, destinationBytesPerRow: t.width * 4, destinationBytesPerImage: t.width * t.height * 4)
            blit.endEncoding()
        }
        #endif
        commands.present(drawable)
        let semaphore = inFlight
        commands.addCompletedHandler { [weak self] done in
            let time = done.gpuEndTime - done.gpuStartTime
            DispatchQueue.main.async { self?.gpuTime = time }
            semaphore.signal()
        }
        commands.commit()
        #if DEBUG
        if let capture, let readback {
            commands.waitUntilCompleted()
            capture(readback.contents(), drawable.texture.width, drawable.texture.height)
        }
        #endif
    }

    // ================================================================ transforms

    func save() { stack.append((transform, scissor)) }

    func restore() {
        if let (t, s) = stack.popLast() {
            transform = t
            scissor = s
        }
    }

    func translate(_ dx: Float, _ dy: Float) {
        transform.tx += transform.a * dx + transform.c * dy
        transform.ty += transform.b * dx + transform.d * dy
    }

    func rotate(_ degrees: Float) {
        let r = degrees * .pi / 180
        let co = cos(r)
        let si = sin(r)
        let t = transform
        transform.a = t.a * co + t.c * si
        transform.b = t.b * co + t.d * si
        transform.c = -t.a * si + t.c * co
        transform.d = -t.b * si + t.d * co
    }

    func scale(_ sx: Float, _ sy: Float) {
        transform.a *= sx
        transform.b *= sx
        transform.c *= sy
        transform.d *= sy
    }

    func clipRect(_ r: RectF) {
        let p = transform.apply([r.left, r.top])
        let q = transform.apply([r.right, r.bottom])
        let x0 = max(Float(scissor.x), min(p.x, q.x).rounded(.down))
        let y0 = max(Float(scissor.y), min(p.y, q.y).rounded(.down))
        let x1 = min(Float(scissor.x + scissor.width), max(p.x, q.x).rounded(.up))
        let y1 = min(Float(scissor.y + scissor.height), max(p.y, q.y).rounded(.up))
        scissor = MTLScissorRect(x: Int(max(0, x0)), y: Int(max(0, y0)), width: Int(max(0, x1 - x0)), height: Int(max(0, y1 - y0)))
    }

    // ================================================================ triangles

    private func use(_ texture: MTLTexture?) {
        if let last = batches.last,
           last.scissor.x == scissor.x, last.scissor.y == scissor.y,
           last.scissor.width == scissor.width, last.scissor.height == scissor.height {
            // Solid shapes don't sample, so they can share any batch.
            if texture == nil || last.texture === texture { return }
            if last.texture == nil {
                batches[batches.count - 1].texture = texture
                return
            }
        }
        batches.append(Batch(texture: texture, scissor: scissor, start: vertices.count, count: 0))
    }

    private func emit(_ v: Vertex) {
        vertices.append(v)
        batches[batches.count - 1].count += 1
    }

    private static func premultiplied(_ c: ARGB) -> SIMD4<Float> {
        let a = Float(c >> 24) / 255
        return [Float((c >> 16) & 0xFF) / 255 * a, Float((c >> 8) & 0xFF) / 255 * a, Float(c & 0xFF) / 255 * a, a]
    }

    /// The vertex a point (in local coordinates) of a shape painted with `p` gets.
    private struct Brush {
        let color: SIMD4<Float>
        let extra: SIMD4<Float>
        let shader: RadialShader?
        let mode: Mode
    }

    private func brush(_ p: Paint) -> Brush {
        guard let s = p.shader else {
            return Brush(color: Self.premultiplied(p.color), extra: .zero, shader: nil, mode: .solid)
        }
        // As on Android, the paint's alpha modulates its shader.
        let k = Float(p.alpha) / 255
        return Brush(color: Self.premultiplied(s.inner) * k, extra: Self.premultiplied(s.outer) * k, shader: s, mode: .radial)
    }

    private func solidVertex(_ point: SIMD2<Float>, _ b: Brush) -> Vertex {
        var uv = SIMD2<Float>.zero
        if let s = b.shader { uv = (point - SIMD2(s.cx, s.cy)) / max(s.radius, 0.001) }
        return Vertex(position: transform.apply(point), uv: uv, color: b.color, extra: b.extra, mode: b.mode.rawValue)
    }

    private func triangle(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ brush: Brush) {
        emit(solidVertex(a, brush))
        emit(solidVertex(b, brush))
        emit(solidVertex(c, brush))
    }

    private func fillConvex(_ points: [SIMD2<Float>], _ p: Paint) {
        if points.count < 3 { return }
        use(nil)
        let b = brush(p)
        for i in 1..<(points.count - 1) { triangle(points[0], points[i], points[i + 1], b) }
    }

    /// A simple polygon, convex or not: ear clipping.
    private func fillPolygon(_ points: [SIMD2<Float>], _ p: Paint) {
        var pts: [SIMD2<Float>] = []
        pts.reserveCapacity(points.count)
        for q in points where pts.last.map({ simd_distance_squared($0, q) > 1e-6 }) ?? true { pts.append(q) }
        if let first = pts.first, pts.count > 1, simd_distance_squared(first, pts[pts.count - 1]) <= 1e-6 { pts.removeLast() }
        if pts.count < 3 { return }
        use(nil)
        let b = brush(p)
        var area: Float = 0
        for i in pts.indices {
            let u = pts[i]
            let v = pts[(i + 1) % pts.count]
            area += u.x * v.y - v.x * u.y
        }
        let sign: Float = area >= 0 ? 1 : -1
        func cross(_ o: SIMD2<Float>, _ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float {
            (u.x - o.x) * (v.y - o.y) - (u.y - o.y) * (v.x - o.x)
        }
        var left = Array(pts.indices)
        var i = 0
        var tries = 0
        while left.count > 3 && tries < left.count {
            let n = left.count
            let i0 = left[(i + n - 1) % n]
            let i1 = left[i % n]
            let i2 = left[(i + 1) % n]
            let a = pts[i0]
            let m = pts[i1]
            let c = pts[i2]
            var ear = cross(a, m, c) * sign > 0
            if ear {
                for k in left where k != i0 && k != i1 && k != i2 {
                    let q = pts[k]
                    if cross(a, m, q) * sign > 0 && cross(m, c, q) * sign > 0 && cross(c, a, q) * sign > 0 {
                        ear = false
                        break
                    }
                }
            }
            if ear {
                triangle(a, m, c, b)
                left.remove(at: i % n)
                tries = 0
            } else {
                i += 1
                tries += 1
            }
        }
        // The last triangle (or, for an outline that crosses itself, a fan over what's left).
        for k in 1..<max(1, left.count - 1) { triangle(pts[left[0]], pts[left[k]], pts[left[k + 1]], b) }
    }

    /// A line of `width` along `points`, with mitred joints so translucent strokes don't double up.
    private func strokeLine(_ points: [SIMD2<Float>], closed: Bool, _ p: Paint) {
        var pts: [SIMD2<Float>] = []
        pts.reserveCapacity(points.count)
        for q in points where pts.last.map({ simd_distance_squared($0, q) > 1e-4 }) ?? true { pts.append(q) }
        if closed, let first = pts.first, pts.count > 2, simd_distance_squared(first, pts[pts.count - 1]) <= 1e-4 { pts.removeLast() }
        let half = p.strokeWidth / 2
        if pts.count < 2 {
            if p.roundCap, let c = pts.first { fillConvex(circle(c.x, c.y, half, half), p) }
            return
        }
        use(nil)
        let b = brush(p)
        let n = pts.count
        func normal(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> SIMD2<Float> {
            let d = simd_normalize(v - u)
            return [-d.y, d.x]
        }
        var offsets = [SIMD2<Float>](repeating: .zero, count: n)
        for i in 0..<n {
            let prev = (closed || i > 0) ? normal(pts[(i + n - 1) % n], pts[i]) : normal(pts[0], pts[1])
            let next = (closed || i < n - 1) ? normal(pts[i], pts[(i + 1) % n]) : prev
            var m = prev + next
            let len = simd_length(m)
            if len < 0.001 {
                offsets[i] = prev * half
                continue
            }
            m /= len
            offsets[i] = m * (half / max(simd_dot(m, next), 0.5))
        }
        for i in 0..<(closed ? n : n - 1) {
            let j = (i + 1) % n
            let a = pts[i] + offsets[i]
            let c = pts[j] + offsets[j]
            let d = pts[j] - offsets[j]
            let e = pts[i] - offsets[i]
            triangle(a, c, d, b)
            triangle(a, d, e, b)
        }
        if !closed && p.roundCap {
            cap(pts[0], simd_normalize(pts[0] - pts[1]), half, b)
            cap(pts[n - 1], simd_normalize(pts[n - 1] - pts[n - 2]), half, b)
        }
    }

    /// A half disc at the end of a line, facing `out`.
    private func cap(_ c: SIMD2<Float>, _ out: SIMD2<Float>, _ radius: Float, _ b: Brush) {
        let start = atan2(out.y, out.x) - .pi / 2
        let n = max(3, segments(radius) / 2)
        var prev = c + SIMD2(cos(start), sin(start)) * radius
        for i in 1...n {
            let a = start + .pi * Float(i) / Float(n)
            let next = c + SIMD2(cos(a), sin(a)) * radius
            triangle(c, prev, next, b)
            prev = next
        }
    }

    private func segments(_ radius: Float) -> Int {
        Int(sqrt(max(0, radius * transform.scale)) * 4).clamped(8, 96)
    }

    private func circle(_ cx: Float, _ cy: Float, _ rx: Float, _ ry: Float) -> [SIMD2<Float>] {
        let n = segments(max(rx, ry))
        var out = [SIMD2<Float>]()
        out.reserveCapacity(n)
        let step = 2 * Float.pi / Float(n)
        for i in 0..<n {
            let a = step * Float(i)
            out.append([cx + rx * cos(a), cy + ry * sin(a)])
        }
        return out
    }

    private func roundRect(_ r: RectF, _ rr: Float) -> [SIMD2<Float>] {
        let k = max(0, min(rr, min(r.width, r.height) / 2))
        if k < 0.5 { return [[r.left, r.top], [r.right, r.top], [r.right, r.bottom], [r.left, r.bottom]] }
        let n = max(3, segments(k) / 4)
        var out = [SIMD2<Float>]()
        out.reserveCapacity((n + 1) * 4)
        let corners: [(Float, Float, Float)] = [
            (r.right - k, r.top + k, -90), (r.right - k, r.bottom - k, 0),
            (r.left + k, r.bottom - k, 90), (r.left + k, r.top + k, 180),
        ]
        for (cx, cy, start) in corners {
            for i in 0...n {
                let a = (start + 90 * Float(i) / Float(n)) * .pi / 180
                out.append([cx + k * cos(a), cy + k * sin(a)])
            }
        }
        return out
    }

    private func shape(_ points: [SIMD2<Float>], _ p: Paint) {
        if p.stroke { strokeLine(points, closed: true, p) } else { fillConvex(points, p) }
    }

    // ================================================================ shapes

    func drawRect(_ r: RectF, _ p: Paint) { shape(roundRect(r, 0), p) }

    func drawRoundRect(_ r: RectF, _ rr: Float, _ p: Paint) {
        if r.width <= 0 || r.height <= 0 { return }
        shape(roundRect(r, rr), p)
    }

    func drawCircle(_ cx: Float, _ cy: Float, _ radius: Float, _ p: Paint) {
        if radius <= 0 { return }
        shape(circle(cx, cy, radius, radius), p)
    }

    func drawOval(_ r: RectF, _ p: Paint) { shape(circle(r.centerX, r.centerY, r.width / 2, r.height / 2), p) }

    func drawLine(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ p: Paint) {
        guard let dash = p.dash, dash.on + dash.off > 0.5 else {
            strokeLine([[x0, y0], [x1, y1]], closed: false, p)
            return
        }
        let a = SIMD2<Float>(x0, y0)
        let len = simd_distance(a, [x1, y1])
        if len < 0.5 { return }
        let d = (SIMD2<Float>(x1, y1) - a) / len
        var t: Float = 0
        while t < len {
            strokeLine([a + d * t, a + d * min(len, t + dash.on)], closed: false, p)
            t += dash.on + dash.off
        }
    }

    func drawPath(_ path: Path, _ p: Paint) {
        for contour in path.contours {
            if p.stroke {
                strokeLine(contour.points, closed: contour.closed, p)
            } else {
                fillPolygon(contour.points, p)
            }
        }
    }

    func drawGlow(_ cx: Float, _ cy: Float, _ radius: Float, _ inner: ARGB, _ middle: ARGB, _ stop: Float, _ outer: ARGB) {
        use(nil)
        let n = max(24, min(96, Int(radius * transform.scale / 4)))
        let center = SIMD2<Float>(cx, cy)
        let a = Self.premultiplied(inner)
        let b = Self.premultiplied(middle)
        let c = Self.premultiplied(outer)
        func v(_ angle: Float, _ r: Float, _ color: SIMD4<Float>) -> Vertex {
            Vertex(position: transform.apply(center + SIMD2(cos(angle), sin(angle)) * r), uv: .zero, color: color,
                   extra: .zero, mode: Mode.solid.rawValue)
        }
        // A fan to the middle ring, then a band out to the edge: the colours blend along the radius.
        for i in 0..<n {
            let t0 = Float(i) / Float(n) * 2 * .pi
            let t1 = Float(i + 1) / Float(n) * 2 * .pi
            let m0 = v(t0, radius * stop, b)
            let m1 = v(t1, radius * stop, b)
            let o0 = v(t0, radius, c)
            let o1 = v(t1, radius, c)
            emit(v(t0, 0, a)); emit(m0); emit(m1)
            emit(m0); emit(o0); emit(o1)
            emit(m0); emit(o1); emit(m1)
        }
    }

    // ================================================================ images and text

    private func imageStyle(_ p: Paint) -> (Mode, SIMD4<Float>, SIMD4<Float>) {
        let color = SIMD4<Float>(1, 1, 1, Float(p.alpha) / 255)
        func rgb(_ c: ARGB, _ amount: Float) -> SIMD4<Float> {
            [Float((c >> 16) & 0xFF) / 255, Float((c >> 8) & 0xFF) / 255, Float(c & 0xFF) / 255, amount]
        }
        switch p.colorFilter {
        case .none: return (.image, color, .zero)
        case .srcAtop(let c): return (.srcAtop, color, rgb(c, Float(c >> 24) / 255))
        case .multiply(let c): return (.multiply, color, rgb(c, 1))
        case .grey: return (.grey, color, .zero)
        case .saturation(let s): return (.saturation, color, [s, 0, 0, 0])
        case .lighting(let mul, let add):
            var tint = rgb(mul, 0)
            tint.w = color.w
            return (.lighting, tint, rgb(add, 0))
        }
    }

    private func quad(_ texture: MTLTexture, _ src: RectF, _ dst: RectF, _ mode: Mode, _ color: SIMD4<Float>, _ extra: SIMD4<Float>) {
        use(texture)
        let tw = Float(texture.width)
        let th = Float(texture.height)
        func v(_ x: Float, _ y: Float, _ u: Float, _ w: Float) -> Vertex {
            Vertex(position: transform.apply([x, y]), uv: [u / tw, w / th], color: color, extra: extra, mode: mode.rawValue)
        }
        let a = v(dst.left, dst.top, src.left, src.top)
        let b = v(dst.right, dst.top, src.right, src.top)
        let c = v(dst.right, dst.bottom, src.right, src.bottom)
        let d = v(dst.left, dst.bottom, src.left, src.bottom)
        emit(a); emit(b); emit(c)
        emit(a); emit(c); emit(d)
    }

    func drawBitmap(_ bitmap: Bitmap, _ src: RectF?, _ dst: RectF, _ p: Paint) {
        guard let texture = bitmap.texture as? MTLTexture, p.alpha > 0 else { return }
        let (mode, color, extra) = imageStyle(p)
        quad(texture, src ?? RectF(0, 0, Float(bitmap.width), Float(bitmap.height)), dst, mode, color, extra)
    }

    func drawBitmapPie(_ bitmap: Bitmap, _ dst: RectF, rotation: Float, reach: Float, sweep: Float, _ p: Paint) {
        guard let texture = bitmap.texture as? MTLTexture, p.alpha > 0, sweep > 0 else { return }
        use(texture)
        let (mode, color, extra) = imageStyle(p)
        let c = SIMD2<Float>(dst.centerX, dst.centerY)
        let r = -rotation * .pi / 180
        let co = cos(r)
        let si = sin(r)
        func v(_ point: SIMD2<Float>) -> Vertex {
            // Where this point of the slice falls in the turned picture.
            let d = point - c
            let q = SIMD2<Float>(d.x * co - d.y * si, d.x * si + d.y * co)
            let uv = SIMD2<Float>(q.x / dst.width + 0.5, q.y / dst.height + 0.5)
            return Vertex(position: transform.apply(point), uv: uv, color: color, extra: extra, mode: mode.rawValue)
        }
        let n = max(1, Int(sweep / 8))
        func rim(_ i: Int) -> SIMD2<Float> {
            let a = (-90 + sweep * Float(i) / Float(n)) * .pi / 180
            return c + SIMD2(cos(a), sin(a)) * reach
        }
        for i in 0..<n {
            emit(v(c))
            emit(v(rim(i)))
            emit(v(rim(i + 1)))
        }
    }

    func drawVerticalGradient(_ r: RectF, _ top: ARGB, _ bottom: ARGB) {
        use(nil)
        let t = Self.premultiplied(top)
        let b = Self.premultiplied(bottom)
        func v(_ x: Float, _ y: Float, _ c: SIMD4<Float>) -> Vertex {
            Vertex(position: transform.apply([x, y]), uv: .zero, color: c, extra: .zero, mode: Mode.solid.rawValue)
        }
        emit(v(r.left, r.top, t)); emit(v(r.right, r.top, t)); emit(v(r.right, r.bottom, b))
        emit(v(r.left, r.top, t)); emit(v(r.right, r.bottom, b)); emit(v(r.left, r.bottom, b))
    }

    func drawText(_ s: String, _ x: Float, _ y: Float, _ p: Paint) {
        if s.isEmpty || p.alpha == 0 || p.textSize < 1 { return }
        let size = Text.rasterSize(p.textSize)
        let shadow = p.shadowRadius > 0 ? Int((p.shadowRadius / p.textSize * Float(size)).rounded()) : 0
        let key = TextKey(s: s, size: size, color: p.color | 0xFF000000, shadow: shadow)
        let image: TextImage
        if let cached = textCache[key] {
            image = cached
        } else {
            let dy = p.shadowRadius > 0 ? p.shadowDy / p.textSize * Float(size) : 0
            guard let made = rasterise(key, shadowDy: dy) else { return }
            if textCache.count > 400 { textCache.removeAll() }
            textCache[key] = made
            image = made
        }
        let k = p.textSize / Float(size)
        var left = x
        if p.textAlign == .center { left -= image.advance * k / 2 }
        if p.textAlign == .right { left -= image.advance * k }
        let w = Float(image.texture.width)
        let h = Float(image.texture.height)
        let dst = RectF(left - image.originX * k, y - image.originY * k, left + (w - image.originX) * k, y + (h - image.originY) * k)
        quad(image.texture, RectF(0, 0, w, h), dst, .image, [1, 1, 1, Float(p.alpha) / 255], .zero)
    }

    private func rasterise(_ key: TextKey, shadowDy: Float) -> TextImage? {
        let line = Text.line(key.s, CGFloat(key.size), key.color.cgColor)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let advance = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let pad = CGFloat(key.shadow) * 2 + abs(CGFloat(shadowDy)) + CGFloat(key.size) * 0.15 + 2
        let w = Int((advance + 2 * pad).rounded(.up))
        let h = Int((ascent + descent + 2 * pad).rounded(.up))
        let originY = (pad + ascent).rounded()
        let texture = Textures.make(device, width: w, height: h) { ctx in
            ctx.textMatrix = .identity
            if key.shadow > 0 {
                ctx.setShadow(offset: CGSize(width: 0, height: -CGFloat(shadowDy)), blur: CGFloat(key.shadow), color: BLACK.cgColor)
            }
            // The context's origin is at the bottom left.
            ctx.textPosition = CGPoint(x: pad, y: CGFloat(h) - originY)
            CTLineDraw(line, ctx)
        }
        guard let texture else { return nil }
        return TextImage(texture: texture, advance: Float(advance), originX: Float(pad), originY: Float(originY))
    }
}

/// Uploads pictures drawn with Core Graphics (premultiplied sRGB) to textures. Safe on any thread.
enum Textures {
    static func make(_ device: MTLDevice, width: Int, height: Int, _ draw: (CGContext) -> Void) -> MTLTexture? {
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              ),
              let data = ctx.data else { return nil }
        draw(ctx)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        d.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: d) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: ctx.bytesPerRow)
        return texture
    }
}
