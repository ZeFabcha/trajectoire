// SPDX-License-Identifier: MPL-2.0

import Foundation

extension String {
    var amount: Double? {
        let clean = trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(clean), (0...10_000_000).contains(value) else { return nil }
        return value
    }
}

extension DistanceUnits {
    func input(_ km: Double) -> String {
        distance(km).formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
    }

    func rateInput(_ perKM: Double) -> String {
        rate(perKM).formatted(.number.grouping(.never).precision(.fractionLength(0...(self == .miles ? 4 : 8))))
    }

    // Keeping an untouched field must not round the original contract or odometer.
    func storedDistance(_ text: String, original: Double?) -> Double? {
        if let original, text == input(original) { return original }
        guard let value = text.amount.map(kilometres), value <= 10_000_000 else { return nil }
        return value
    }

    func storedRate(_ text: String, original: Double) -> Double? {
        if text == rateInput(original) { return original }
        return text.amount.map(perKM)
    }
}
