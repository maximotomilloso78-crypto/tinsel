import AppKit
import Metal
import QuartzCore
import simd

/// How hard it snows.
enum Snowfall: Int, CaseIterable {
    case none, light, steady, blizzard
    var flakes: Int { [0, 130, 280, 760][rawValue] }
    var wind: Float { [6, 6, 12, 95][rawValue] }
    var speed: Float { [1, 0.85, 1, 1.9][rawValue] }
    var title: String { ["Off", "Light", "Steady", "Blizzard"][rawValue] }
}

/// The top edge of an open window, where flakes can land.
struct Ledge {
    var id: Int
    var minX, maxX, y: Float
}

/// Draws the scene. Everything that moves is drawn on the graphics chip, in one pass.
final class SceneRenderer {
    struct Sprite {
        var position: SIMD2<Float>
        var size: SIMD2<Float>
        var color: SIMD4<Float>
        /// Rotation, shape (0 soft dot, 1 star, 2 line, 3 smoke), how much it adds light, unused.
        var look: SIMD4<Float>
    }

    private struct Sky {
        var size, shift: SIMD2<Float>
        var top, mid, low, glow: SIMD4<Float>
        var orb, orbColor: SIMD4<Float>
        var time, aurora, day, pad: Float
    }

    private struct Quad {
        var origin, size, screen, shift: SIMD2<Float>
        var tint: SIMD4<Float>
        var rotation: SIMD4<Float>
    }

    private struct Flake {
        var x, y, depth, size, fall, phase, sway: Float
    }

    private struct Spark { var x, y, vx, vy, age, life: Float }

    let size: CGSize
    let scale: CGFloat
    var snowfall: Snowfall = .steady { didSet { if snowfall != oldValue { matchFlakes() } } }
    var ledges: [Ledge] = []
    /// Called when a flake lands on a window: which one, and where across the screen.
    var onLanding: ((Int, Float) -> Void)?
    /// Where the pointer is, from -1 to 1 on each axis.
    var pointer = SIMD2<Float>(0, 0)

    private(set) var palette: Palette
    private var countdown: Countdown
    private var art: SceneArt?
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let skyPipeline, quadPipeline, spritePipeline: MTLRenderPipelineState
    private var far, mid, near, caption, sleigh: (texture: MTLTexture, frame: CGRect)?
    private var buffers: [MTLBuffer] = []
    private var turn = 0
    private let inFlight = DispatchSemaphore(value: 3)
    private static let capacity = 1900

    private var time: Float = 0
    private(set) var shift = SIMD2<Float>(0, 0)
    private var flakes: [Flake] = []
    private var stars: [Sprite] = []
    private var figure: (points: [SIMD2<Float>], lines: [(Int, Int)]) = ([], [])
    private var sparks: [Spark] = []
    private var flight: Float?
    private var flightHeight: Float = 0
    private var random = Seeded(3)

    init?(size: CGSize, scale: CGFloat, palette: Palette, countdown: Countdown) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shaders, options: nil) else { return nil }
        func pipeline(_ vertex: String, _ fragment: String, blend: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            let a = d.colorAttachments[0]!
            a.pixelFormat = .bgra8Unorm
            if blend {
                a.isBlendingEnabled = true
                a.sourceRGBBlendFactor = .one; a.sourceAlphaBlendFactor = .one
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let sky = pipeline("skyVertex", "skyFragment", blend: false),
              let quad = pipeline("quadVertex", "quadFragment", blend: true),
              let sprite = pipeline("spriteVertex", "spriteFragment", blend: true) else { return nil }
        self.device = device; self.queue = queue
        skyPipeline = sky; quadPipeline = quad; spritePipeline = sprite
        self.size = size; self.scale = scale; self.palette = palette; self.countdown = countdown
        buffers = (0..<3).compactMap { _ in device.makeBuffer(length: MemoryLayout<Sprite>.stride * Self.capacity, options: .storageModeShared) }
        guard buffers.count == 3 else { return nil }
        let picture = SceneArt.sleigh(scale: 2)
        sleigh = upload(picture).map { ($0, CGRect(origin: .zero, size: SceneArt.sleighSize)) }
        use(SceneArt.paint(size: size, scale: scale, palette: palette), palette: palette)
        show(countdown)
        scatterStars()
        matchFlakes()
    }

    // MARK: What to draw

    /// Repaints the scenery for a new time of day. The painting happens away from the main thread.
    func recolor(_ next: Palette) {
        guard next != palette else { return }
        let size = size, scale = scale
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let art = SceneArt.paint(size: size, scale: scale, palette: next)
            DispatchQueue.main.async { self?.use(art, palette: next) }
        }
    }

    private func use(_ art: SceneArt, palette: Palette) {
        far = upload(art.far.image).map { ($0, art.far.frame) }
        mid = upload(art.mid.image).map { ($0, art.mid.frame) }
        near = upload(art.near.image).map { ($0, art.near.frame) }
        var lights = art
        // The pictures now live on the graphics chip; keep only the places the light comes from.
        let empty = SceneArt.canvas(CGRect(x: 0, y: 0, width: 1, height: 1), scale: 1) { _ in }
        lights.far = empty; lights.mid = empty; lights.near = empty
        self.art = lights
        self.palette = palette
    }

    func show(_ next: Countdown) {
        countdown = next
        let layer = SceneArt.caption(next.caption, scale: scale)
        caption = upload(layer.image).map { ($0, layer.frame) }
        // Set the digits side by side, centered.
        let tall = Float(size.height) * 0.150, gap = tall * 0.30
        let glyphs = next.digits.isEmpty ? ["*"] : Array(next.digits)
        let wide = next.digits.isEmpty ? tall : tall * 0.6
        let total = Float(glyphs.count) * wide + Float(glyphs.count - 1) * gap
        var x = Float(size.width) / 2 - total / 2
        let y = Float(size.height) * 0.715
        figure = ([], [])
        for glyph in glyphs {
            guard let map = SceneArt.digits[glyph] else { continue }
            let start = figure.points.count
            figure.points += map.points.map { SIMD2(x + Float($0.x) * tall, y + Float($0.y) * tall) }
            figure.lines += map.lines.map { ($0.0 + start, $0.1 + start) }
            x += wide + gap
        }
    }

    var isFlying: Bool { flight != nil }

    /// Sends the sleigh across the sky.
    func fly(height: Float = .random(in: 0.50...0.62)) {
        guard flight == nil else { return }
        flight = 0
        flightHeight = height
    }

    private func upload(_ image: CGImage) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: image.width, height: image.height, mipmapped: false)
        d.usage = .shaderRead
        d.storageMode = storage
        guard let texture = device.makeTexture(descriptor: d), let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: image.bytesPerRow)
        return texture
    }

    private func scatterStars() {
        var r = Seeded(17)
        stars = (0..<190).map { i in
            let big = i % 17 == 0
            let s = Float(big ? r.value(5...8) : r.value(1.3...2.8))
            let y = Float(pow(r.value(0...1), 0.75))
            return Sprite(position: SIMD2(Float(r.value(0...1)) * Float(size.width), Float(size.height) * (0.44 + 0.56 * y)),
                          size: SIMD2(s, s), color: SIMD4(1, 1, 1, Float(r.value(0.25...0.95))),
                          look: SIMD4(0, big ? 1 : 0, 1, Float(r.value(0...6.28))))
        }
    }

    private func matchFlakes() {
        let area = Float(size.width * size.height) / (1470 * 956)
        let wanted = Int(Float(snowfall.flakes) * min(2, max(0.6, area)))
        if flakes.count > wanted { flakes.removeLast(flakes.count - wanted) }
        while flakes.count < wanted { flakes.append(flake(anywhere: true)) }
        flakes.sort { $0.depth < $1.depth }
    }

    private func flake(anywhere: Bool) -> Flake {
        let depth = Float.random(in: 0...1)
        let huge = depth > 0.96
        return Flake(x: Float.random(in: -60...Float(size.width) + 60),
                     y: anywhere ? Float.random(in: 0...Float(size.height)) : Float(size.height) + Float.random(in: 4...50),
                     depth: depth, size: huge ? Float.random(in: 11...18) : 1.6 + depth * depth * 4.6,
                     fall: 22 + depth * 52 + Float.random(in: -5...5), phase: Float.random(in: 0...6.28), sway: Float.random(in: 4...14))
    }

    // MARK: Moving

    func step(_ dt: Float) {
        time += dt
        shift += (pointer * SIMD2(-13, -5) - shift) * min(1, dt * 2.6)
        let gust = sin(time * 0.21) * 0.6 + sin(time * 0.083 + 1) * 0.5
        let wind = snowfall.wind * (snowfall == .blizzard ? 0.8 + 0.35 * gust : gust)
        for i in flakes.indices {
            let before = flakes[i].y
            flakes[i].y -= flakes[i].fall * snowfall.speed * dt
            flakes[i].x += (wind * (0.3 + flakes[i].depth) + cos(time * 0.9 + flakes[i].phase) * flakes[i].sway) * dt
            let f = flakes[i]
            var landed = f.y < -12
            if f.depth > 0.40 {
                for ledge in ledges where before >= ledge.y && f.y < ledge.y && f.x > ledge.minX && f.x < ledge.maxX {
                    onLanding?(ledge.id, f.x)
                    landed = true
                    break
                }
            }
            if landed {
                let next = flake(anywhere: false)
                flakes[i].x = next.x; flakes[i].y = next.y; flakes[i].phase = next.phase
            }
            if f.x < -80 { flakes[i].x = Float(size.width) + 60 } else if f.x > Float(size.width) + 80 { flakes[i].x = -60 }
        }
        if var t = flight {
            t += dt / 15
            flight = t > 1 ? nil : t
            let p = sleighPlace(min(1, t))
            for _ in 0..<2 {
                sparks.append(Spark(x: p.x - 105 + .random(in: -12...12), y: p.y - 12 + .random(in: -7...7),
                                    vx: .random(in: -14...8), vy: .random(in: -22 ... -4), age: 0, life: .random(in: 0.9...2.6)))
            }
        }
        for i in sparks.indices {
            sparks[i].age += dt; sparks[i].x += sparks[i].vx * dt; sparks[i].y += sparks[i].vy * dt
        }
        sparks.removeAll { $0.age > $0.life }
    }

    private func sleighPlace(_ t: Float) -> (x: Float, y: Float, tilt: Float) {
        let W = Float(size.width), H = Float(size.height)
        let x = -190 + (W + 380) * t
        let y = H * (flightHeight + 0.13 * sin(t * 2.7)) + 5 * sin(time * 2.1)
        return (x, y, atan2(H * 0.13 * 2.7 * cos(t * 2.7), W + 380))
    }

    // MARK: Drawing

    /// `region` is the part of the screen the texture shows. `snow` is off for parts that hold still.
    func draw(to texture: MTLTexture, region: CGRect? = nil, snow: Bool = true, present: ((MTLCommandBuffer) -> Void)? = nil, wait: Bool = false) {
        inFlight.wait()
        guard let commands = queue.makeCommandBuffer() else { inFlight.signal(); return }
        let gate = inFlight
        commands.addCompletedHandler { _ in gate.signal() }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { commands.commit(); return }

        let part = region ?? CGRect(origin: .zero, size: size)
        encoder.setViewport(MTLViewport(originX: -Double(part.minX * scale), originY: -Double((size.height - part.maxY) * scale),
                                        width: Double(size.width * scale), height: Double(size.height * scale), znear: 0, zfar: 1))
        turn = (turn + 1) % 3
        let groups = spriteGroups(snow: snow, edges: region.map { Float($0.minY)...Float($0.maxY) })
        let all = groups.joined().prefix(Self.capacity)
        let memory = buffers[turn].contents().bindMemory(to: Sprite.self, capacity: Self.capacity)
        for (i, sprite) in all.enumerated() { memory[i] = sprite }

        let screen = SIMD2(Float(size.width), Float(size.height))
        let day = max(0, 1 - palette.stars * 2)
        var sky = Sky(size: screen, shift: shift, top: SIMD4(palette.top, 1), mid: SIMD4(palette.mid, 1), low: SIMD4(palette.low, 1),
                      glow: SIMD4(palette.glow, 1), orb: SIMD4(screen.x * 0.815, screen.y * 0.795, 25, 0), orbColor: SIMD4(palette.orb, 1),
                      time: time, aurora: palette.aurora, day: day, pad: 0)
        encoder.setRenderPipelineState(skyPipeline)
        encoder.setFragmentBytes(&sky, length: MemoryLayout<Sky>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        var start = 0
        func sprites(_ group: Int, depth: Float) {
            let count = min(groups[group].count, Self.capacity - start)
            guard count > 0 else { return }
            var u = SIMD4<Float>(screen.x, screen.y, shift.x * depth, shift.y * depth)
            encoder.setRenderPipelineState(spritePipeline)
            encoder.setVertexBuffer(buffers[turn], offset: start * MemoryLayout<Sprite>.stride, index: 0)
            encoder.setVertexBytes(&u, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
            start += count
        }
        func quad(_ item: (texture: MTLTexture, frame: CGRect)?, depth: Float, tint: SIMD4<Float> = SIMD4(1, 1, 1, 1), at place: SIMD2<Float>? = nil, tilt: Float = 0) {
            guard let item else { return }
            let origin = place ?? SIMD2(Float(item.frame.minX), Float(item.frame.minY))
            var q = Quad(origin: origin, size: SIMD2(Float(item.frame.width), Float(item.frame.height)), screen: screen,
                         shift: shift * depth, tint: tint, rotation: SIMD4(tilt, 0, 0, 0))
            encoder.setRenderPipelineState(quadPipeline)
            encoder.setVertexBytes(&q, length: MemoryLayout<Quad>.stride, index: 0)
            encoder.setFragmentBytes(&q, length: MemoryLayout<Quad>.stride, index: 0)
            encoder.setFragmentTexture(item.texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        sprites(0, depth: 0.10)
        if let caption {
            let alpha: Float = 0.80
            quad(caption, depth: 0.10, tint: SIMD4(alpha, alpha, alpha, alpha),
                 at: SIMD2(screen.x / 2 - Float(caption.frame.width) / 2, screen.y * 0.715 - 46))
        }
        quad(far, depth: 0.25)
        sprites(1, depth: 0.3)
        if let flight, let sleigh {
            let p = sleighPlace(flight), k: Float = 0.86
            let frame = CGRect(x: 0, y: 0, width: sleigh.frame.width * CGFloat(k), height: sleigh.frame.height * CGFloat(k))
            quad((sleigh.texture, frame), depth: 0.3, at: SIMD2(p.x - Float(frame.width) / 2, p.y - Float(frame.height) / 2), tilt: p.tilt)
        }
        quad(mid, depth: 0.55)
        sprites(2, depth: 0.6)
        quad(near, depth: 1)
        sprites(3, depth: 1)
        sprites(4, depth: 1.25)
        encoder.endEncoding()
        if wait, texture.storageMode == .managed, let copy = commands.makeBlitCommandEncoder() {
            copy.synchronize(resource: texture)
            copy.endEncoding()
        }
        present?(commands)
        commands.commit()
        if wait { commands.waitUntilCompleted() }
    }

    /// Everything small and bright, grouped by how far away it is.
    private func spriteGroups(snow: Bool, edges: ClosedRange<Float>?) -> [[Sprite]] {
        var sky: [Sprite] = [], behind: [Sprite] = [], middle: [Sprite] = [], lights: [Sprite] = [], front: [Sprite] = []
        let w = Float(size.width), h = Float(size.height)

        if palette.stars > 0.02 {
            for star in stars {
                var s = star
                // The stars around the number stay dark so it can be read.
                let d = SIMD2((star.position.x - w / 2) / (w * 0.14), (star.position.y - h * 0.775) / (h * 0.15))
                let clear = min(1, max(0.12, simd_length(d) - 0.35))
                s.color.w *= palette.stars * clear * (0.72 + 0.28 * sin(time * 1.3 + star.look.w * 7))
                sky.append(s)
            }
        }
        let shine = max(0.75, palette.stars)
        for (a, b) in figure.lines {
            let p = figure.points[a], q = figure.points[b], d = q - p
            let length = simd_length(d)
            sky.append(Sprite(position: (p + q) / 2, size: SIMD2(max(2, length - 17), 1.3), color: SIMD4(0.86, 0.93, 1, 0.46 * shine),
                              look: SIMD4(atan2(d.y, d.x), 2, 0.4, 0)))
        }
        for (i, p) in figure.points.enumerated() {
            let pulse = 0.80 + 0.20 * sin(time * 1.1 + Float(i) * 1.9)
            sky.append(Sprite(position: p, size: SIMD2(40, 40), color: SIMD4(0.55, 0.78, 1, 0.38 * pulse * shine), look: SIMD4(0, 3, 0.9, 0)))
            sky.append(Sprite(position: p, size: SIMD2(28, 28) * (0.86 + 0.14 * pulse), color: SIMD4(1, 1, 1, pulse), look: SIMD4(0, 1, 0.8, 0)))
        }

        for f in snow ? flakes : [] {
            let huge = f.size > 9
            var alpha: Float = huge ? 0.13 : 0.34 + 0.56 * f.depth
            if let edges {  // flakes come in and settle softly where the moving part ends
                alpha *= max(0, min(1, (f.y - edges.lowerBound) / 26)) * max(0, min(1, (edges.upperBound - f.y) / 12))
                if alpha <= 0 { continue }
            }
            let s = Sprite(position: SIMD2(f.x, f.y), size: SIMD2(f.size, f.size) * (huge ? 1.6 : 1.55), color: SIMD4(1, 1, 1, alpha), look: SIMD4(0, huge ? 3 : 0, 0, 0))
            if f.depth < 0.25 { behind.append(s) } else if f.depth < 0.55 { middle.append(s) } else { front.append(s) }
        }
        for s in sparks {
            let t = s.age / s.life
            let size = 7 * (1 - t) + 2
            behind.append(Sprite(position: SIMD2(s.x, s.y), size: SIMD2(size, size), color: SIMD4(1, 0.84, 0.5, (1 - t) * (0.6 + 0.4 * sin(s.age * 17 + s.x))), look: SIMD4(0, 1, 1, 0)))
        }
        if let flight {
            let p = sleighPlace(flight), k: Float = 0.86
            let from = SIMD2((Float(SceneArt.nose.x) - Float(SceneArt.sleighSize.width) / 2) * k, (Float(SceneArt.nose.y) - Float(SceneArt.sleighSize.height) / 2) * k)
            let nose = SIMD2(p.x + from.x * cos(p.tilt) - from.y * sin(p.tilt), p.y + from.x * sin(p.tilt) + from.y * cos(p.tilt))
            behind.append(Sprite(position: nose, size: SIMD2(30, 30), color: SIMD4(1, 0.16, 0.12, 0.75 + 0.2 * sin(time * 5)), look: SIMD4(0, 3, 1, 0)))
            behind.append(Sprite(position: nose, size: SIMD2(6, 6), color: SIMD4(1, 0.35, 0.3, 1), look: SIMD4(0, 0, 0.5, 0)))
        }

        if let art {
            let unit = Float(min(size.width / 1470, size.height / 900)), lamps = palette.lamps
            // Smoke.
            for i in 0..<11 {
                let t = (time / 9 + Float(i) / 11).truncatingRemainder(dividingBy: 1)
                let x = Float(art.chimney.x) + (sin(t * 5 + time * 0.25) * 9 + 34 * t * t) * unit * (snowfall == .blizzard ? 3 : 1)
                let y = Float(art.chimney.y) + 118 * t * unit
                let s = (11 + 40 * t) * unit
                lights.append(Sprite(position: SIMD2(x, y), size: SIMD2(s, s), color: SIMD4(palette.snowLit.mixed(palette.low, 0.3), 0.62 * min(1, t * 6) * (1 - t)), look: SIMD4(0, 3, 0, 0)))
            }
            for (i, p) in art.windows.enumerated() {
                let flicker = 0.88 + 0.08 * sin(time * 3.1 + Float(i) * 2) + 0.04 * sin(time * 7.7 + Float(i))
                let s = (i == 2 ? 62 : 96) * unit
                lights.append(Sprite(position: SIMD2(Float(p.x), Float(p.y)), size: SIMD2(s, s), color: SIMD4(1, 0.66, 0.28, 0.42 * lamps * flicker), look: SIMD4(0, 3, 1, 0)))
            }
            let colors: [SIMD3<Float>] = [hex(0xFF4B45), hex(0xFFC857), hex(0x4FD6FF), hex(0x7DF08A), hex(0xFF7AC0)]
            func bulb(_ p: CGPoint, _ index: Int, _ s: Float) {
                let beat = 0.62 + 0.38 * sin(time * 1.7 + Float(index) * 2.399)
                let c = colors[index % colors.count], at = SIMD2(Float(p.x), Float(p.y))
                lights.append(Sprite(position: at, size: SIMD2(s * 6, s * 6), color: SIMD4(c, 0.60 * beat * max(0.5, lamps)), look: SIMD4(0, 3, 1, 0)))
                lights.append(Sprite(position: at, size: SIMD2(s, s), color: SIMD4(c.mixed(SIMD3(1, 1, 1), 0.45), 0.55 + 0.45 * beat), look: SIMD4(0, 0, 0.3, 0)))
            }
            for (p, i) in art.treeLights { bulb(p, i, 5.2 * unit) }
            for (p, i) in art.eaves { bulb(p, i, 3.2 * unit) }
            let star = SIMD2(Float(art.treeStar.x), Float(art.treeStar.y)), pulse = 0.9 + 0.1 * sin(time * 1.4)
            lights.append(Sprite(position: star, size: SIMD2(104, 104) * unit * pulse, color: SIMD4(1, 0.80, 0.42, 0.50), look: SIMD4(0, 3, 1, 0)))
            lights.append(Sprite(position: star, size: SIMD2(52, 52) * unit * pulse, color: SIMD4(1, 0.95, 0.76, 1), look: SIMD4(0, 1, 0.9, 0)))
        }
        return [sky, behind, middle, lights, front]
    }

    /// A still picture, for the preview images.
    func picture(region: CGRect? = nil, snow: Bool = true) -> CGImage? {
        let part = region ?? CGRect(origin: .zero, size: size)
        let w = Int(part.width * scale), h = Int(part.height * scale)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = storage
        guard let texture = device.makeTexture(descriptor: d) else { return nil }
        draw(to: texture, region: region, snow: snow, wait: true)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    var metalDevice: MTLDevice { device }

    /// Intel Macs can't share pictures between the processor and the graphics chip.
    private var storage: MTLStorageMode { device.supportsFamily(.apple1) ? .shared : .managed }

    private static let shaders = """
    #include <metal_stdlib>
    using namespace metal;

    struct Sky { float2 size, shift; float4 top, mid, low, glow, orb, orbColor; float time, aurora, day, pad; };
    struct SkyOut { float4 position [[position]]; float2 uv; };

    vertex SkyOut skyVertex(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        SkyOut o; o.position = float4(p * 2 - 1, 0, 1); o.uv = p; return o;
    }

    float wave(float x, float t) {
        return sin(x * 2.3 + t * 0.10) * 0.55 + sin(x * 5.1 - t * 0.07 + 1.7) * 0.28 + sin(x * 11.3 + t * 0.13 + 4.0) * 0.12;
    }

    fragment half4 skyFragment(SkyOut in [[stage_in]], constant Sky &s [[buffer(0)]]) {
        float2 uv = in.uv;
        float t = saturate((uv.y - 0.30) / 0.70);
        float3 c = mix(s.low.rgb, s.mid.rgb, smoothstep(0.0, 0.48, t));
        c = mix(c, s.top.rgb, smoothstep(0.36, 1.0, t));
        float g = (uv.y - 0.37) / 0.13;
        c += (s.glow.rgb - c) * 0.42 * exp(-g * g);

        // Northern lights: three hanging curtains, each with fine moving folds.
        if (s.aurora > 0.01 && uv.y > 0.42) {
            float3 light = float3(0);
            float x = uv.x * 3.2 + s.shift.x * 0.0006;
            for (int i = 0; i < 3; i++) {
                float k = float(i);
                float n = wave(x + k * 2.6, s.time * (1.0 + k * 0.2));
                float base = 0.555 + 0.075 * k + 0.055 * n;
                float d = uv.y - base;
                float body = smoothstep(-0.016, 0.014, d) * exp(-max(d, 0.0) * (7.0 + 2.0 * k));
                float folds = 0.60 + 0.25 * sin(x * 23.0 + n * 7.0 + s.time * 0.35 + k) + 0.15 * sin(x * 61.0 - n * 11.0 - s.time * 0.5);
                float patch = smoothstep(-0.35, 0.75, sin(x * 1.25 + k * 2.2 + s.time * 0.045));
                float3 tint = mix(float3(0.16, 0.95, 0.62), float3(0.42, 0.34, 0.98), smoothstep(0.02, 0.26, d + 0.05 * k));
                light += tint * body * folds * patch * (0.50 - 0.11 * k);
            }
            c += light * s.aurora * (1.0 - c * 0.5);
        }

        // The moon, or a pale winter sun.
        float2 p = uv * s.size - s.orb.xy - s.shift * 0.06;
        float r = length(p);
        float disc = smoothstep(s.orb.z + 0.8, s.orb.z - 0.8, r);
        c += s.orbColor.rgb * (0.30 * exp(-r / 34.0) + 0.13 * exp(-r / 150.0)) * (1.0 - c * 0.6);
        float marks = 0.0;
        marks += smoothstep(8.0, 5.0, length(p - float2(-7, 6))) * 0.10;
        marks += smoothstep(6.0, 3.5, length(p - float2(8, -3))) * 0.08;
        marks += smoothstep(9.0, 5.0, length(p - float2(-2, -11))) * 0.07;
        float rim = 1.0 - 0.10 * smoothstep(s.orb.z * 0.4, s.orb.z, r);
        c = mix(c, s.orbColor.rgb * rim * (1.0 - marks * (1.0 - s.day)), disc);

        // A little noise hides the steps in the soft gradients.
        float noise = fract(sin(dot(in.position.xy, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
        return half4(half3(c + noise / 160.0), 1);
    }

    struct Quad { float2 origin, size, screen, shift; float4 tint, rotation; };
    struct QuadOut { float4 position [[position]]; float2 uv; };

    vertex QuadOut quadVertex(uint id [[vertex_id]], constant Quad &q [[buffer(0)]]) {
        float2 corner = float2(id & 1, id >> 1);
        float2 half_ = q.size * 0.5;
        float2 local = corner * q.size - half_;
        float a = q.rotation.x;
        local = float2(local.x * cos(a) - local.y * sin(a), local.x * sin(a) + local.y * cos(a));
        float2 p = q.origin + half_ + local + q.shift;
        QuadOut o; o.position = float4(p / q.screen * 2 - 1, 0, 1); o.uv = float2(corner.x, 1 - corner.y); return o;
    }

    fragment half4 quadFragment(QuadOut in [[stage_in]], constant Quad &q [[buffer(0)]], texture2d<half> t [[texture(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        return t.sample(s, in.uv) * half4(q.tint);
    }

    struct Sprite { float2 position, size; float4 color, look; };
    struct SpriteOut { float4 position [[position]]; float2 p; float4 color; float shape [[flat]]; float add [[flat]]; };

    vertex SpriteOut spriteVertex(uint id [[vertex_id]], uint n [[instance_id]], const device Sprite *all [[buffer(0)]], constant float4 &u [[buffer(1)]]) {
        Sprite s = all[n];
        float2 corner = float2(id & 1, id >> 1) * 2 - 1;
        float2 local = corner * s.size * 0.5;
        float a = s.look.x;
        local = float2(local.x * cos(a) - local.y * sin(a), local.x * sin(a) + local.y * cos(a));
        float2 at = (s.position + u.zw + local) / u.xy * 2 - 1;
        SpriteOut o; o.position = float4(at, 0, 1); o.p = corner; o.color = s.color; o.shape = s.look.y; o.add = s.look.z; return o;
    }

    fragment half4 spriteFragment(SpriteOut in [[stage_in]]) {
        float r = length(in.p), a;
        if (in.shape < 0.5) {
            a = smoothstep(1.0, 0.45, r);
        } else if (in.shape < 1.5) {
            // A star: a bright core with four thin rays.
            float core = exp(-r * r * 34.0);
            float2 q = abs(in.p);
            float rays = exp(-q.x * 26.0) * exp(-q.y * 4.2) + exp(-q.y * 26.0) * exp(-q.x * 4.2);
            a = saturate(core * 1.25 + rays * 0.85) * smoothstep(1.0, 0.7, r);
        } else if (in.shape < 2.5) {
            a = smoothstep(1.0, 0.9, abs(in.p.x)) * smoothstep(1.0, 0.2, abs(in.p.y));
        } else {
            a = saturate(1.0 - r); a = a * a * (1.6 - 0.6 * a);
        }
        a *= in.color.a;
        return half4(half3(in.color.rgb * a), half(a * (1.0 - in.add)));
    }
    """
}
