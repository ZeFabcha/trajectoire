// SPDX-License-Identifier: MPL-2.0

import Foundation

/// Raw strings are also identifiers in saved charts. Translate only at display time.
protocol LocalizedLabel: RawRepresentable where RawValue == String {}

extension LocalizedLabel {
    var displayName: String {
        Bundle.main.localizedString(forKey: rawValue, value: rawValue, table: nil)
    }
}
