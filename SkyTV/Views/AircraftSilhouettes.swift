import CoreGraphics

/// Top-down outlines in a unit square, nose up. Each part is filled on its own.
extension AircraftShape {
    /// Icon size relative to a narrow-body airliner.
    var scale: CGFloat {
        switch self {
        case .jumbo: 1.35
        case .wideBody: 1.25
        case .narrowBody: 1
        case .regionalJet: 0.88
        case .bizJet: 0.78
        case .turboprop: 0.9
        case .light: 0.7
        case .helicopter: 0.85
        }
    }

    var parts: [CGPath] {
        switch self {
        case .jumbo: sweptJet(body: 0.065, span: 0.49, engines: [0.16, 0.30], engineWidth: 0.05)
        case .wideBody: sweptJet(body: 0.065, span: 0.48, engines: [0.19], engineWidth: 0.065)
        case .narrowBody: sweptJet(body: 0.05, span: 0.46, engines: [0.16], engineWidth: 0.045)
        case .regionalJet: sweptJet(body: 0.045, span: 0.44, engines: [0.15], engineWidth: 0.04)
        case .bizJet:
            // Engines on the rear fuselage instead of under the wings.
            sweptJet(body: 0.045, span: 0.42, engines: [], engineWidth: 0)
                + pair(dx: 0.08, y: 0.62, width: 0.055, height: 0.14)
        case .turboprop:
            [mirrored([(0, 0), (0.03, 0.03), (0.045, 0.10), (0.045, 0.34), (0.48, 0.36), (0.48, 0.44),
                       (0.045, 0.45), (0.035, 0.82), (0.17, 0.86), (0.17, 0.92), (0.02, 0.92), (0, 0.96)])]
                + pair(dx: 0.17, y: 0.26, width: 0.06, height: 0.20)    // nacelles
                + pair(dx: 0.17, y: 0.245, width: 0.20, height: 0.025)  // propellers
        case .light:
            [mirrored([(0, 0.10), (0.04, 0.13), (0.05, 0.26), (0.48, 0.26), (0.48, 0.36), (0.05, 0.36),
                       (0.025, 0.78), (0.16, 0.80), (0.16, 0.88), (0.02, 0.88), (0, 0.90)]),
             capsule(x: 0.38, y: 0.075, width: 0.24, height: 0.025)]    // propeller
        case .helicopter:
            [CGPath(ellipseIn: CGRect(x: 0.38, y: 0.20, width: 0.24, height: 0.36), transform: nil),
             capsule(x: 0.48, y: 0.50, width: 0.04, height: 0.40),     // tail boom
             capsule(x: 0.42, y: 0.87, width: 0.16, height: 0.03)]     // tail rotor
                + [CGFloat.pi / 4, -CGFloat.pi / 4].map { angle in       // main rotor
                    var transform = CGAffineTransform(translationX: 0.5, y: 0.38).rotated(by: angle)
                    return CGPath(roundedRect: CGRect(x: -0.47, y: -0.0175, width: 0.94, height: 0.035),
                                  cornerWidth: 0.0175, cornerHeight: 0.0175, transform: &transform)
                }
        }
    }
}

/// Swept-wing jet; engines hang under the wings at the given distances from the center line.
private func sweptJet(body: CGFloat, span: CGFloat, engines: [CGFloat], engineWidth: CGFloat) -> [CGPath] {
    let wingRoot: CGFloat = 0.36, wingTip: CGFloat = 0.58
    let outline = mirrored([
        (0, 0), (body * 0.6, 0.03), (body, 0.10),
        (body, wingRoot), (span, wingTip), (span, wingTip + 0.06), (body, 0.52),
        (body, 0.80), (0.18, 0.91), (0.18, 0.96), (body * 0.5, 0.94), (0, 0.98),
    ])
    let wingEngines = engines.flatMap { dx in
        let leadingEdge = wingRoot + (dx - body) / (span - body) * (wingTip - wingRoot)
        return pair(dx: dx, y: leadingEdge - 0.07, width: engineWidth, height: 0.13)
    }
    return [outline] + wingEngines
}

/// A closed outline from its right half (x offset from the center line, y down from the top), mirrored to the left.
private func mirrored(_ half: [(CGFloat, CGFloat)]) -> CGPath {
    let path = CGMutablePath()
    path.addLines(between: half.map { CGPoint(x: 0.5 + $0.0, y: $0.1) }
        + half.reversed().map { CGPoint(x: 0.5 - $0.0, y: $0.1) })
    path.closeSubpath()
    return path
}

/// The same capsule on both sides, centered `dx` from the center line.
private func pair(dx: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> [CGPath] {
    [0.5 + dx, 0.5 - dx].map { capsule(x: $0 - width / 2, y: y, width: width, height: height) }
}

private func capsule(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> CGPath {
    let radius = min(width, height) / 2
    return CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
                  cornerWidth: radius, cornerHeight: radius, transform: nil)
}
