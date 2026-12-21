// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// Set the two HTTPS URLs once the reviewed pages are publicly available.
enum PublicationLinks {
    static let privacy: URL? = nil
    static let support: URL? = nil
}

struct PrivacyNotice: View {
    private static let policy: PrivacyPolicy? = {
        guard let url = Bundle.main.url(forResource: "privacy", withExtension: "md"),
              let markdown = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return try? PrivacyPolicy(markdown: markdown)
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let policy = Self.policy {
                    ForEach(policy.blocks.indices, id: \.self) { index in
                        content(policy.blocks[index])
                    }
                } else {
                    Text("The privacy policy could not be loaded.")
                }
                if let privacy = PublicationLinks.privacy {
                    Link("Privacy policy", destination: privacy)
                }
                if let support = PublicationLinks.support {
                    Link("Support", destination: support)
                }
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding()
        }
        .textSelection(.enabled)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func content(_ block: PrivacyPolicy.Block) -> some View {
        switch block.style {
        case .heading(let level):
            Text(block.text)
                .font(level == 1 ? .title.bold() : level == 2 ? .title2.bold() : .headline)
                .padding(.top, level == 1 ? 0 : 8)
                .accessibilityAddTraits(.isHeader)
        case .bullet:
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "•").accessibilityHidden(true)
                Text(block.text)
            }
        case .paragraph:
            Text(block.text)
        }
    }
}
