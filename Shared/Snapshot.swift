// SPDX-License-Identifier: MPL-2.0

import Foundation

struct Snapshot: Codable, Equatable {
    let date: Date
    let km: Double
    let remaining: Double?
    var consumption: Double? = nil
    var dailyKM: [Double?]? = nil

    // Older summaries contain metric values without a unit preference.
    var displayUnits: DistanceUnits?
    var units: DistanceUnits { displayUnits ?? .kilometres }

    static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.app.fabcha.Trajectoire")?.appending(path: "summary.json")
    }
}
