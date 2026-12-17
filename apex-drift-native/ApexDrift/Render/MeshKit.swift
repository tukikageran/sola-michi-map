import Foundation
import RealityKit
import simd
import Metal
#if os(iOS)
import UIKit
typealias PColor = UIColor
#else
import AppKit
typealias PColor = NSColor
#endif

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> PColor {
    PColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
           blue: CGFloat(hex & 255) / 255, alpha: a)
}

/// Set to true if every procedural surface shows up inside-out on device.
let flipWinding = false

@inline(__always) func xform(_ m: simd_float4x4, _ p: SIMD3<Float>) -> SIMD3<Float> {
    let r = m * SIMD4<Float>(p, 1)
    return SIMD3<Float>(r.x, r.y, r.z)
}

@inline(__always) func xformDir(_ m: simd_float4x4, _ n: SIMD3<Float>) -> SIMD3<Float> {
    let r = m * SIMD4<Float>(n, 0)
    let v = SIMD3<Float>(r.x, r.y, r.z)
    let l = simd_length(v)
    return l > 1e-6 ? v / l : SIMD3<Float>(0, 1, 0)
}

func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
    var m = matrix_identity_float4x4
    m.columns.3 = SIMD4<Float>(t, 1)
    return m
}

func rotation(_ angle: Float, _ axis: SIMD3<Float>) -> simd_float4x4 {
    simd_float4x4(simd_quatf(angle: angle, axis: simd_normalize(axis)))
}

func scaling(_ s: SIMD3<Float>) -> simd_float4x4 {
    simd_float4x4(diagonal: SIMD4<Float>(s, 1))
}

/// Accumulates triangles (with per-face material slots) so thousands of props become a handful of draw calls.
struct MeshBatch {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []
    var faceMaterials: [UInt32] = []

    var isEmpty: Bool { indices.isEmpty }

    @discardableResult
    mutating func vertex(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ uv: SIMD2<Float> = .zero) -> UInt32 {
        positions.append(p); normals.append(n); uvs.append(uv)
        return UInt32(positions.count - 1)
    }

    mutating func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ mat: UInt32) {
        if flipWinding { indices += [a, c, b] } else { indices += [a, b, c] }
        faceMaterials.append(mat)
    }

    /// a, b, c, d counter-clockwise as seen from the front.
    mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, mat: UInt32,
                       uv: (SIMD2<Float>, SIMD2<Float>, SIMD2<Float>, SIMD2<Float>) = (.zero, SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1))) {
        var n = simd_cross(b - a, c - a)
        let l = simd_length(n)
        n = l > 1e-9 ? n / l : SIMD3<Float>(0, 1, 0)
        let i0 = vertex(a, n, uv.0), i1 = vertex(b, n, uv.1), i2 = vertex(c, n, uv.2), i3 = vertex(d, n, uv.3)
        tri(i0, i1, i2, mat)
        tri(i0, i2, i3, mat)
    }

    mutating func box(_ m: simd_float4x4, size: SIMD3<Float>, mat: UInt32, uvScale: Float = 0) {
        let h = size / 2
        let ex = SIMD3<Float>(1, 0, 0), ey = SIMD3<Float>(0, 1, 0), ez = SIMD3<Float>(0, 0, 1)
        let faces: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            (ex, ey, ez), (-ex, ez, ey), (ey, ez, ex), (-ey, ex, ez), (ez, ex, ey), (-ez, ey, ex),
        ]
        for (n, u, v) in faces {
            let c = n * h
            let hu = u * h, hv = v * h
            let su = uvScale > 0 ? simd_length(hu) * 2 / uvScale : 1
            let sv = uvScale > 0 ? simd_length(hv) * 2 / uvScale : 1
            let a = xform(m, c - hu - hv), b = xform(m, c + hu - hv), cc = xform(m, c + hu + hv), d = xform(m, c - hu + hv)
            quad(a, b, cc, d, mat: mat, uv: (SIMD2(0, sv), SIMD2(su, sv), SIMD2(su, 0), SIMD2(0, 0)))
        }
    }

    /// Smooth-shaded cylinder/cone along local +y, centered at the origin.
    mutating func cylinder(_ m: simd_float4x4, radius: Float, radiusTop: Float? = nil, height: Float, segments: Int = 12,
                           mat: UInt32, caps: Bool = true, capMat: UInt32? = nil) {
        let rt = radiusTop ?? radius
        let hh = height / 2
        let slope = (radius - rt) / height
        var bottom: [UInt32] = [], top: [UInt32] = []
        for i in 0...segments {
            let a = Float(i) / Float(segments) * 2 * .pi
            let cs = cos(a), sn = sin(a)
            let n = xformDir(m, simd_normalize(SIMD3<Float>(cs, slope, sn)))
            bottom.append(vertex(xform(m, SIMD3(radius * cs, -hh, radius * sn)), n, SIMD2(Float(i) / Float(segments), 1)))
            top.append(vertex(xform(m, SIMD3(rt * cs, hh, rt * sn)), n, SIMD2(Float(i) / Float(segments), 0)))
        }
        for i in 0..<segments {
            tri(bottom[i], top[i], top[i + 1], mat)
            tri(bottom[i], top[i + 1], bottom[i + 1], mat)
        }
        guard caps else { return }
        let cm = capMat ?? mat
        let up = xformDir(m, SIMD3(0, 1, 0)), dn = -up
        if rt > 0.0001 {
            let c = vertex(xform(m, SIMD3(0, hh, 0)), up, SIMD2(0.5, 0.5))
            let ring = (0...segments).map { i -> UInt32 in
                let a = Float(i) / Float(segments) * 2 * .pi
                return vertex(xform(m, SIMD3(rt * cos(a), hh, rt * sin(a))), up, SIMD2(0.5 + cos(a) / 2, 0.5 + sin(a) / 2))
            }
            for i in 0..<segments { tri(c, ring[i + 1], ring[i], cm) }
        }
        let c = vertex(xform(m, SIMD3(0, -hh, 0)), dn, SIMD2(0.5, 0.5))
        let ring = (0...segments).map { i -> UInt32 in
            let a = Float(i) / Float(segments) * 2 * .pi
            return vertex(xform(m, SIMD3(radius * cos(a), -hh, radius * sin(a))), dn, SIMD2(0.5 + cos(a) / 2, 0.5 + sin(a) / 2))
        }
        for i in 0..<segments { tri(c, ring[i], ring[i + 1], cm) }
    }

    mutating func sphere(_ m: simd_float4x4, radius: Float, segments: Int = 10, rings: Int = 7, mat: UInt32) {
        var grid: [[UInt32]] = []
        for j in 0...rings {
            let phi = Float(j) / Float(rings) * .pi - .pi / 2
            var row: [UInt32] = []
            for i in 0...segments {
                let th = Float(i) / Float(segments) * 2 * .pi
                let n = SIMD3<Float>(cos(phi) * cos(th), sin(phi), cos(phi) * sin(th))
                row.append(vertex(xform(m, n * radius), xformDir(m, n), SIMD2(Float(i) / Float(segments), Float(j) / Float(rings))))
            }
            grid.append(row)
        }
        for j in 0..<rings {
            for i in 0..<segments {
                tri(grid[j][i], grid[j + 1][i], grid[j + 1][i + 1], mat)
                tri(grid[j][i], grid[j + 1][i + 1], grid[j][i + 1], mat)
            }
        }
    }

    /// Recomputes smooth normals from faces (used for the lofted car body).
    mutating func smoothNormals() {
        var acc = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var t = 0
        while t < indices.count {
            let a = Int(indices[t]), b = Int(indices[t + 1]), c = Int(indices[t + 2])
            var n = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            if flipWinding { n = -n }
            acc[a] += n; acc[b] += n; acc[c] += n
            t += 3
        }
        normals = acc.map { simd_length($0) > 1e-9 ? simd_normalize($0) : SIMD3(0, 1, 0) }
    }

    func resource(name: String = "mesh") throws -> MeshResource {
        var d = MeshDescriptor(name: name)
        d.positions = MeshBuffers.Positions(positions)
        d.normals = MeshBuffers.Normals(normals)
        d.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        d.primitives = .triangles(indices)
        if Set(faceMaterials).count > 1 || (faceMaterials.first ?? 0) != 0 {
            d.materials = .perFace(faceMaterials)
        } else {
            d.materials = .allFaces(0)
        }
        return try MeshResource.generate(from: [d])
    }
}

// MARK: - Materials

enum Mat {
    static let repeatSampler: MaterialParameters.Texture.Sampler = {
        let d = MTLSamplerDescriptor()
        d.sAddressMode = .repeat
        d.tAddressMode = .repeat
        d.minFilter = .linear
        d.magFilter = .linear
        d.mipFilter = .linear
        d.maxAnisotropy = 8
        return MaterialParameters.Texture.Sampler(d)
    }()

    static func texture(_ img: CGImage, color: Bool = true) -> TextureResource? {
        var opts = TextureResource.CreateOptions(semantic: color ? .color : .raw)
        opts.mipmapsMode = .allocateAndGenerateAll
        return try? TextureResource.generate(from: img, options: opts)
    }

    static func pbr(_ color: PColor, rough: Float, metal: Float = 0, tex: TextureResource? = nil,
                    clearcoat: Float = 0, emissive: PColor? = nil, emissiveIntensity: Float = 1) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        if let tex {
            var t = MaterialParameters.Texture(tex)
            t.sampler = repeatSampler
            m.baseColor = .init(tint: color, texture: t)
        } else {
            m.baseColor = .init(tint: color)
        }
        m.roughness = .init(floatLiteral: rough)
        m.metallic = .init(floatLiteral: metal)
        if clearcoat > 0 {
            m.clearcoat = .init(floatLiteral: clearcoat)
            m.clearcoatRoughness = .init(floatLiteral: 0.04)
        }
        if let emissive {
            if let tex {
                var t = MaterialParameters.Texture(tex)
                t.sampler = repeatSampler
                m.emissiveColor = .init(color: emissive, texture: t)
            } else {
                m.emissiveColor = .init(color: emissive)
            }
            m.emissiveIntensity = emissiveIntensity
        }
        return m
    }

    static func paint(_ c: PColor) -> PhysicallyBasedMaterial {
        pbr(c, rough: 0.28, metal: 0.55, clearcoat: 1)
    }
}
