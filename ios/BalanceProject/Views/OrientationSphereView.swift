//
//  OrientationSphereView.swift
//  BalanceProject
//
//  A translucent sphere with body-fixed X/Y/Z axes that rotates with the
//  device's attitude. Faint gray rods show the fixed reference frame so tilt
//  is easy to read.
//

import SwiftUI
import RealityKit
import UIKit

struct OrientationSphereView: View {
    /// Attitude quaternion in the CoreMotion reference frame (Z up).
    let orientation: simd_quatf

    static let xColor = UIColor.systemRed
    static let yColor = UIColor.systemGreen
    static let zColor = UIColor.systemBlue

    var body: some View {
        RealityView { content in
            content.add(Self.makeScene())
        } update: { content in
            guard let head = content.entities.first?.findEntity(named: "head") else { return }
            head.orientation = Self.toRealityKit(orientation)
        }
    }

    /// CoreMotion uses a Z-up frame; RealityKit is Y-up with +Z toward the
    /// viewer. Basis change CM(x, y, z) -> RK(x, z, -y), applied to the
    /// quaternion's vector part.
    static func toRealityKit(_ q: simd_quatf) -> simd_quatf {
        simd_quatf(ix: q.imag.x, iy: q.imag.z, iz: -q.imag.y, r: q.real)
    }

    /// Maps a CoreMotion-frame direction into RealityKit coordinates.
    private static func rk(_ v: SIMD3<Float>) -> SIMD3<Float> {
        [v.x, v.z, -v.y]
    }

    private static func makeScene() -> Entity {
        let root = Entity()

        // Camera: behind and above the head, so on-screen left/right matches
        // the wearer's left/right and the forward (Y) axis is visible.
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 40
        camera.look(at: .zero, from: [1.1, 0.9, 2.1], relativeTo: nil)
        root.addChild(camera)

        let light = DirectionalLight()
        light.light.intensity = 3000
        light.look(at: .zero, from: [1, 2, 2], relativeTo: nil)
        root.addChild(light)

        // Fixed reference axes.
        let reference = Entity()
        let gray = UnlitMaterial(color: UIColor.systemGray.withAlphaComponent(0.5))
        for axis: SIMD3<Float> in [[1, 0, 0], [0, 1, 0], [0, 0, 1]] {
            reference.addChild(rod(direction: rk(axis), length: 0.85, thickness: 0.006, material: gray, bothWays: true))
        }
        root.addChild(reference)

        // The head: sphere + body-fixed axes.
        let head = Entity()
        head.name = "head"

        var sphereMaterial = PhysicallyBasedMaterial()
        sphereMaterial.baseColor = .init(tint: UIColor.systemTeal)
        sphereMaterial.roughness = 0.4
        sphereMaterial.blending = .transparent(opacity: 0.35)
        head.addChild(ModelEntity(mesh: .generateSphere(radius: 0.4), materials: [sphereMaterial]))

        let axes: [(SIMD3<Float>, UIColor)] = [
            ([1, 0, 0], xColor),
            ([0, 1, 0], yColor),
            ([0, 0, 1], zColor),
        ]
        for (axis, color) in axes {
            let material = UnlitMaterial(color: color)
            let direction = rk(axis)
            head.addChild(rod(direction: direction, length: 0.65, thickness: 0.02, material: material, bothWays: false))
            let tip = ModelEntity(mesh: .generateSphere(radius: 0.04), materials: [material])
            tip.position = direction * 0.65
            head.addChild(tip)
        }

        root.addChild(head)
        return root
    }

    /// A thin box from the origin along `direction` (or centered, if `bothWays`).
    private static func rod(
        direction: SIMD3<Float>,
        length: Float,
        thickness: Float,
        material: some RealityKit.Material,
        bothWays: Bool
    ) -> ModelEntity {
        let size = SIMD3<Float>(
            direction.x != 0 ? (bothWays ? 2 * length : length) : thickness,
            direction.y != 0 ? (bothWays ? 2 * length : length) : thickness,
            direction.z != 0 ? (bothWays ? 2 * length : length) : thickness
        )
        let entity = ModelEntity(mesh: .generateBox(size: size), materials: [material])
        entity.position = bothWays ? .zero : direction * (length / 2)
        return entity
    }
}

#Preview {
    OrientationSphereView(
        orientation: simd_quatf(angle: 0.4, axis: simd_normalize([1, 0.5, 0]))
    )
    .frame(height: 300)
}
