import Foundation

/// The map silhouette for an aircraft, picked from its ICAO type code (adsb.fi) or,
/// when that's unknown, from the ADS-B emitter category the aircraft broadcasts.
enum AircraftShape: CaseIterable {
    case jumbo          // four engines: 747, A380, A340
    case wideBody       // 777, 787, A330, A350
    case narrowBody     // 737, A320 family, 757
    case regionalJet    // E-Jets, CRJ
    case bizJet         // Gulfstream, Citation, Learjet
    case turboprop      // ATR, Dash 8, King Air
    case light          // Cessna, Piper, Cirrus
    case helicopter

    init(typeCode: String?, category: String?) {
        if let type = typeCode?.uppercased(),
           let match = Self.typePrefixes.first(where: { _, prefixes in prefixes.contains { type.hasPrefix($0) } }) {
            self = match.0
            return
        }
        switch category?.uppercased() {
        case "A1", "B1", "B4": self = .light
        case "A2": self = .bizJet
        case "A5": self = .wideBody
        case "A7": self = .helicopter
        default: self = .narrowBody
        }
    }

    /// Checked in order and the first prefix wins, so A310 (wide-body) comes before the A31x narrow-bodies.
    private static let typePrefixes: [(AircraftShape, [String])] = [
        (.helicopter, ["H60", "H47", "H64", "H160", "EC", "AS3", "AS5", "AS6", "B06", "B40", "B41", "B42", "B50",
                       "R22", "R44", "R66", "S76", "S92", "A109", "A119", "A139", "A169", "A189", "AW",
                       "EH10", "NH90", "MI8", "BK17", "UH1", "GAZL", "PUMA", "LYNX"]),
        (.jumbo, ["B74", "A38", "A34", "IL96", "IL76", "A124", "A400", "C5M", "K35R"]),
        (.wideBody, ["A306", "A30B", "A310", "A33", "A35", "B76", "B77", "B78", "MD11", "DC10", "IL86"]),
        (.turboprop, ["AT4", "AT7", "DH8", "DHC", "SF3", "JS3", "JS4", "D328", "B190", "F50", "AN2", "L410",
                      "C130", "C30J", "C27J", "C295", "CN35", "BE20", "BE30", "BE9", "B350", "PC12", "SW4"]),
        (.regionalJet, ["E17", "E19", "E29", "E75", "CRJ", "SU95", "RJ", "B46", "F70", "F100"]),
        (.bizJet, ["GLF", "GLEX", "GL5", "GL6", "GL7", "CL3", "CL6", "C25", "C50", "C51", "C52", "C55", "C56",
                   "C65", "C68", "C70", "C75", "FA", "F2TH", "F900", "LJ", "E35L", "E50P", "E55P", "E545", "E550",
                   "PRM1", "H25", "HA4T", "HDJT", "G150", "G280", "ASTR", "GALX", "BE40", "PC24"]),
        (.narrowBody, ["A31", "A32", "A2", "B37", "B38", "B39", "B3X", "B73", "B75", "B71", "B72", "BCS",
                       "MD8", "MD9", "C919", "T204"]),
        (.light, ["C15", "C16", "C17", "C18", "C20", "C21", "PA", "P28", "P32", "P46", "SR2", "DA4", "DA2",
                  "DA6", "BE3", "BE5", "BE6", "M20", "TB", "DR4", "RV", "GLID"]),
    ]
}
