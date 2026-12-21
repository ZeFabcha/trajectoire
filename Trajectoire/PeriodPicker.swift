// SPDX-License-Identifier: MPL-2.0

import SwiftUI

private struct PeriodMenu: View {
    @Binding var scope: DateScope

    var body: some View {
        Picker("Period", selection: $scope) {
            ForEach(DateScope.allCases, id: \.self) { scope in Text(scope.displayName).tag(scope) }
        }.pickerStyle(.menu)
    }
}

private struct PeriodDates: View {
    @Binding var selection: DateSelection

    var body: some View {
        DatePicker("Start", selection: $selection.first, in: ...selection.last, displayedComponents: .date)
        DatePicker("End", selection: $selection.last, in: selection.first..., displayedComponents: .date)
    }
}

struct PeriodPicker: View {
    @Binding var selection: DateSelection
    var report: Report? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PeriodMenu(scope: $selection.scope).labelsHidden().padding(.leading, -10)
            if selection.scope == .custom {
                PeriodDates(selection: $selection)
            }
        }
        if let report {
            Text(report.start.date.full + " – " + report.end.date.full)
                .font(.subheadline).foregroundStyle(.secondary)
        } else if selection.scope != .custom, let range = selection.range() {
            Text(range.lowerBound.full + " – " + range.upperBound.full)
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct PeriodFilter: View {
    @Binding var selection: DateSelection

    var body: some View {
        Section {
            PeriodMenu(scope: $selection.scope)
            if selection.scope == .custom {
                PeriodDates(selection: $selection)
            }
        }
    }
}

struct PeriodSummary: View {
    let selection: DateSelection
    let report: Report

    var body: some View {
        let range = selection.range()
        let prefix = range == nil ? String(localized: "All history") + " · " : ""
        let start = range?.lowerBound ?? report.start.date
        let end = range?.upperBound ?? report.end.date
        Text(prefix + start.full + " – " + end.full)
            .font(.subheadline).foregroundStyle(.secondary)
    }
}
