import Foundation
import CoreGraphics
import CoreText
import simd

/// Small deterministic RNG so every build of a stage looks the same.
struct RNG {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Float {
        s ^= s << 13; s ^= s >> 7; s ^= s << 17
        return Float(s % 1_000_000) / 1_000_000
    }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * next() }
}

/// Procedural textures drawn with Core Graphics (no bundled art needed).
enum Tex {
    typealias Px = UnsafeMutablePointer<UInt8>

    static func canvas(_ w: Int, _ h: Int, _ draw: @escaping (CGContext) -> Void) -> CGImage {
        image(w, h, pixels: nil, draw: draw)
    }

    static func image(_ w: Int, _ h: Int, pixels: ((Px, Int, Int) -> Void)?, draw: ((CGContext) -> Void)? = nil) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if let pixels, let data = ctx.data {
            pixels(data.bindMemory(to: UInt8.self, capacity: w * h * 4), w, h)
        }
        draw?(ctx)
        return ctx.makeImage()!
    }

    static func fillNoise(_ p: Px, _ w: Int, _ h: Int, base: (Float, Float, Float), amount: Float, seed: UInt64, speck: Float = 0) {
        var r = RNG(seed)
        for i in 0..<(w * h) {
            var n = (r.next() - 0.5) * amount
            if speck > 0 && r.next() < speck { n += amount * 1.5 }
            p[i * 4] = UInt8(clampf((base.0 + n) * 255, 0, 255))
            p[i * 4 + 1] = UInt8(clampf((base.1 + n) * 255, 0, 255))
            p[i * 4 + 2] = UInt8(clampf((base.2 + n) * 255, 0, 255))
            p[i * 4 + 3] = 255
        }
    }

    static func cg(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }

    /// Road surface: u across the 14 m road, v = 20 m of length. Edge lines and two dashed lane lines.
    static func asphalt(_ theme: Theme) -> CGImage {
        let base: (Float, Float, Float) = theme == .harbor ? (0.13, 0.135, 0.15) : (theme == .canyon ? (0.27, 0.25, 0.24) : (0.3, 0.31, 0.33))
        let line: UInt32 = theme == .canyon ? 0xF2C230 : 0xF2F2F2
        return image(512, 512, pixels: { p, w, h in fillNoise(p, w, h, base: base, amount: 0.09, seed: 7, speck: 0.02) }) { c in
            // tyre-worn racing line (darker)
            c.setFillColor(cg(0x000000, 0.10))
            c.fill(CGRect(x: 150, y: 0, width: 70, height: 512))
            c.fill(CGRect(x: 300, y: 0, width: 70, height: 512))
            c.setFillColor(cg(line, 0.92))
            c.fill(CGRect(x: 10, y: 0, width: 9, height: 512))
            c.fill(CGRect(x: 493, y: 0, width: 9, height: 512))
            let lane: UInt32 = theme == .harbor ? 0x9AF6FF : 0xF2F2F2
            c.setFillColor(cg(lane, 0.85))
            for x in [168, 336] { c.fill(CGRect(x: x, y: 0, width: 7, height: 230)) }
        }
    }

    static func curb(_ theme: Theme) -> CGImage {
        let a: UInt32 = theme == .canyon ? 0x1D1D1D : (theme == .harbor ? 0xFF2EA6 : 0xD8302A)
        let b: UInt32 = theme == .canyon ? 0xF2C230 : (theme == .harbor ? 0x1E1E2A : 0xF4F4F4)
        return canvas(64, 256) { c in
            c.setFillColor(cg(a)); c.fill(CGRect(x: 0, y: 0, width: 64, height: 128))
            c.setFillColor(cg(b)); c.fill(CGRect(x: 0, y: 128, width: 64, height: 128))
            c.setFillColor(cg(0x000000, 0.15)); c.fill(CGRect(x: 0, y: 0, width: 10, height: 256))
        }
    }

    static func concrete(_ theme: Theme) -> CGImage {
        let base: (Float, Float, Float) = theme == .harbor ? (0.16, 0.16, 0.2) : (0.72, 0.71, 0.68)
        return image(256, 256, pixels: { p, w, h in fillNoise(p, w, h, base: base, amount: 0.08, seed: 11) }) { c in
            c.setFillColor(cg(0x000000, 0.25))
            c.fill(CGRect(x: 0, y: 0, width: 256, height: 3))   // panel joints across the length (v)
            c.setFillColor(cg(0x000000, 0.1))
            c.fill(CGRect(x: 0, y: 0, width: 40, height: 256))  // tyre marks / dirt near u = 0 (wall base)
        }
    }

    static func runoff(_ theme: Theme) -> CGImage {
        let base: (Float, Float, Float) = theme == .coast ? (0.82, 0.76, 0.58) : (theme == .canyon ? (0.62, 0.4, 0.26) : (0.12, 0.12, 0.16))
        return image(256, 256, pixels: { p, w, h in fillNoise(p, w, h, base: base, amount: 0.12, seed: 13, speck: 0.04) })
    }

    static func ground(_ theme: Theme) -> CGImage {
        image(256, 256, pixels: { p, w, h in
            var r = RNG(21)
            for i in 0..<(w * h) {
                let x = i % w, y = i / w
                let blot = sin(Float(x) * 0.07) * sin(Float(y) * 0.05) * 0.05
                let n = (r.next() - 0.5) * 0.12 + blot
                let c: (Float, Float, Float)
                switch theme {
                case .coast: c = (0.22 + n, 0.46 + n * 1.4, 0.2 + n)
                case .canyon: c = (0.66 + n, 0.38 + n, 0.22 + n * 0.6)
                case .harbor: c = (0.1 + n * 0.5, 0.1 + n * 0.5, 0.13 + n * 0.5)
                }
                p[i * 4] = UInt8(clampf(c.0 * 255, 0, 255)); p[i * 4 + 1] = UInt8(clampf(c.1 * 255, 0, 255))
                p[i * 4 + 2] = UInt8(clampf(c.2 * 255, 0, 255)); p[i * 4 + 3] = 255
            }
        })
    }

    static func rock() -> CGImage {
        image(256, 256, pixels: { p, w, h in
            var r = RNG(31)
            for i in 0..<(w * h) {
                let y = i / w
                let band = sin(Float(y) * 0.12) * 0.06 + sin(Float(y) * 0.31) * 0.03
                let n = (r.next() - 0.5) * 0.1 + band
                p[i * 4] = UInt8(clampf((0.66 + n) * 255, 0, 255)); p[i * 4 + 1] = UInt8(clampf((0.36 + n) * 255, 0, 255))
                p[i * 4 + 2] = UInt8(clampf((0.24 + n) * 255, 0, 255)); p[i * 4 + 3] = 255
            }
        })
    }

    static func bark() -> CGImage {
        image(64, 256, pixels: { p, w, h in
            var r = RNG(41)
            for i in 0..<(w * h) {
                let y = i / w
                let ring = (y % 22) < 3 ? -0.12 : 0
                let n = (r.next() - 0.5) * 0.1 + Float(ring)
                p[i * 4] = UInt8(clampf((0.45 + n) * 255, 0, 255)); p[i * 4 + 1] = UInt8(clampf((0.34 + n) * 255, 0, 255))
                p[i * 4 + 2] = UInt8(clampf((0.22 + n) * 255, 0, 255)); p[i * 4 + 3] = 255
            }
        })
    }

    /// Facade with lit windows; the same image doubles as the emissive map at night.
    static func windows(night: Bool, seed: UInt64) -> CGImage {
        var r = RNG(seed)
        return canvas(256, 256) { c in
            c.setFillColor(cg(night ? 0x141A3A : 0x8A99AD)); c.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
            for row in 0..<8 {
                for col in 0..<8 {
                    let lit = r.next()
                    let color: UInt32 = night ? (lit < 0.5 ? 0xFFD76A : (lit < 0.62 ? 0x7FE9FF : 0x0A0D1E)) : (lit < 0.5 ? 0x2B3A4E : 0x40566F)
                    c.setFillColor(cg(color))
                    c.fill(CGRect(x: col * 32 + 6, y: row * 32 + 8, width: 20, height: 18))
                }
            }
        }
    }

    static func checker() -> CGImage {
        canvas(256, 64) { c in
            for i in 0..<16 { for j in 0..<4 {
                c.setFillColor(cg((i + j) % 2 == 0 ? 0xF4F4F4 : 0x111111))
                c.fill(CGRect(x: i * 16, y: j * 16, width: 16, height: 16))
            } }
        }
    }

    static func chevron(right: Bool) -> CGImage {
        canvas(256, 128) { c in
            c.setFillColor(cg(0x111111)); c.fill(CGRect(x: 0, y: 0, width: 256, height: 128))
            c.setFillColor(cg(0xFFD21F))
            for k in 0..<3 {
                let x0 = CGFloat(30 + k * 70)
                c.beginPath()
                if right {
                    c.move(to: CGPoint(x: x0, y: 14)); c.addLine(to: CGPoint(x: x0 + 40, y: 64)); c.addLine(to: CGPoint(x: x0, y: 114))
                    c.addLine(to: CGPoint(x: x0 + 22, y: 114)); c.addLine(to: CGPoint(x: x0 + 62, y: 64)); c.addLine(to: CGPoint(x: x0 + 22, y: 14))
                } else {
                    c.move(to: CGPoint(x: x0 + 62, y: 14)); c.addLine(to: CGPoint(x: x0 + 22, y: 64)); c.addLine(to: CGPoint(x: x0 + 62, y: 114))
                    c.addLine(to: CGPoint(x: x0 + 40, y: 114)); c.addLine(to: CGPoint(x: x0, y: 64)); c.addLine(to: CGPoint(x: x0 + 40, y: 14))
                }
                c.closePath(); c.fillPath()
            }
        }
    }

    static func banner(_ text: String, bg: UInt32, fg: UInt32) -> CGImage {
        canvas(1024, 128) { c in
            c.setFillColor(cg(bg)); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 128))
            let font = CTFontCreateWithName("AvenirNext-HeavyItalic" as CFString, 86, nil)
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): cg(fg),
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
            let wdt = CTLineGetTypographicBounds(line, nil, nil, nil)
            c.textPosition = CGPoint(x: (1024 - wdt) / 2, y: 34)
            CTLineDraw(line, c)
        }
    }

    /// Equirectangular sky used both as the visible backdrop and as image-based lighting.
    static func sky(_ theme: Theme) -> CGImage {
        let w = 2048, h = 1024
        var r = RNG(UInt64(theme.rawValue) + 3)
        return canvas(w, h) { c in
            let cs = CGColorSpaceCreateDeviceRGB()
            let stops: [UInt32]
            switch theme {
            case .coast: stops = [0x0E4E9C, 0x2F86D6, 0x9FD4F5, 0xE6F3FA, 0x6E7F8A]
            case .canyon: stops = [0x1C0F3C, 0x6B2C63, 0xF07A3E, 0xFFC27A, 0x3A2420]
            case .harbor: stops = [0x02030D, 0x0A0B2A, 0x2A1452, 0x5A2A6A, 0x05060F]
            }
            // CG origin is bottom-left: location 0 = bottom of the image (below horizon).
            let grad = CGGradient(colorsSpace: cs, colors: [cg(stops[4]), cg(stops[3]), cg(stops[2]), cg(stops[1]), cg(stops[0])] as CFArray,
                                  locations: [0, 0.5, 0.53, 0.68, 1])!
            c.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: h), options: [])
            if theme == .harbor {
                for _ in 0..<900 {
                    c.setFillColor(cg(0xFFFFFF, CGFloat(r.range(0.2, 0.9))))
                    c.fill(CGRect(x: CGFloat(r.next()) * CGFloat(w), y: CGFloat(r.range(0.55, 1)) * CGFloat(h), width: 2, height: 2))
                }
            } else {
                for _ in 0..<40 {
                    let cx = CGFloat(r.next()) * CGFloat(w), cy = CGFloat(r.range(0.56, 0.8)) * CGFloat(h)
                    let cw = CGFloat(r.range(60, 220))
                    c.setFillColor(cg(theme == .canyon ? 0xFFB28A : 0xFFFFFF, theme == .canyon ? 0.28 : 0.5))
                    for k in 0..<5 {
                        c.fillEllipse(in: CGRect(x: cx + CGFloat(k) * cw * 0.25, y: cy + sin(CGFloat(k)) * cw * 0.06, width: cw * 0.6, height: cw * 0.2))
                    }
                }
            }
            // sun / moon
            let sx = CGFloat(w) * 0.3, sy = CGFloat(h) * (theme == .canyon ? 0.56 : (theme == .harbor ? 0.78 : 0.82))
            let sr: CGFloat = theme == .canyon ? 46 : 26
            let glow = CGGradient(colorsSpace: cs, colors: [cg(theme == .harbor ? 0xDDE6FF : 0xFFF6D0, 0.9), cg(0xFFF6D0, 0)] as CFArray, locations: [0, 1])!
            c.drawRadialGradient(glow, startCenter: CGPoint(x: sx, y: sy), startRadius: sr * 0.6, endCenter: CGPoint(x: sx, y: sy), endRadius: sr * 6, options: [])
            c.setFillColor(cg(theme == .harbor ? 0xE8F0FF : 0xFFFBEA))
            c.fillEllipse(in: CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 2))
        }
    }

    /// Unit direction toward the sun drawn in `sky`, using the same mapping as the sky sphere
    /// (u = azimuth, x = cos, z = sin; v = elevation from bottom).
    static func sunDirection(_ theme: Theme) -> SIMD3<Float> {
        let v: Float = theme == .canyon ? 0.56 : (theme == .harbor ? 0.78 : 0.82)
        let az: Float = 0.3 * 2 * .pi
        let e = v * .pi - .pi / 2
        return simd_normalize(SIMD3<Float>(cos(az) * cos(e), sin(e), sin(az) * cos(e)))
    }
}
