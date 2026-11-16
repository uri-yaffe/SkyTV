import CoreGraphics

/// Top-down hulls in a unit square, bow up, drawn in the same style as the aircraft silhouettes.
extension VesselShape {
    /// Icon size relative to the aircraft icons.
    var scale: CGFloat {
        switch self {
        case .cargo, .tanker: 1.3
        case .passenger: 1.2
        case .military: 1.05
        case .other: 1
        case .small: 0.8
        case .sailing: 0.7
        }
    }

    var parts: [CGPath] {
        switch self {
        case .cargo:
            // Long hull with a pointed bow and the deckhouse wings near the stern.
            [mirrored([(0, 0.00), (0.04, 0.07), (0.085, 0.20), (0.085, 0.70), (0.12, 0.72), (0.12, 0.90),
                       (0.085, 0.92), (0.085, 0.98)])]
        case .tanker:
            // Fuller, rounder hull; the deckhouse is a bump at the stern.
            [mirrored([(0, 0.02), (0.05, 0.05), (0.09, 0.16), (0.10, 0.30), (0.10, 0.80), (0.115, 0.83),
                       (0.115, 0.96), (0.08, 0.98)])]
        case .passenger:
            // Wide hull, sharp bow, tapered stern.
            [mirrored([(0, 0.00), (0.07, 0.10), (0.125, 0.28), (0.125, 0.78), (0.10, 0.96), (0.05, 1.0)])]
        case .military:
            // Slim and angular.
            [mirrored([(0, 0.00), (0.035, 0.12), (0.065, 0.40), (0.07, 0.80), (0.10, 0.88), (0.10, 0.98)])]
        case .small:
            // Short hull with a flat stern.
            [mirrored([(0, 0.18), (0.07, 0.34), (0.105, 0.55), (0.10, 0.82), (0.085, 0.84)])]
        case .sailing:
            // Narrow teardrop with a mast and boom.
            [mirrored([(0, 0.14), (0.05, 0.30), (0.08, 0.55), (0.065, 0.84), (0.03, 0.88)]),
             capsule(x: 0.5 - 0.17, y: 0.52, width: 0.34, height: 0.02)]
        case .other:
            [mirrored([(0, 0.04), (0.06, 0.14), (0.095, 0.30), (0.095, 0.88), (0.07, 0.94)])]
        }
    }
}
