// SPDX-License-Identifier: MPL-2.0

import Foundation

struct PrivacyPolicy {
    struct Block {
        enum Style: Equatable {
            case heading(Int), bullet, paragraph
        }

        let style: Style
        let text: AttributedString
    }

    let blocks: [Block]

    init(markdown: String) throws {
        let document = try AttributedString(markdown: markdown)
        blocks = document.runs[\.presentationIntent].compactMap { intent, range in
            var text = AttributedString(document[range])
            // Omit the website navigation below the title, keeping all policy links.
            if text.runs.contains(where: { $0.link?.relativeString == "index.md" }) {
                return nil
            }

            let kinds = intent?.components.map(\.kind) ?? []
            let style: Block.Style
            if case .header(let level) = kinds.first {
                style = .heading(level)
            } else if kinds.contains(.unorderedList) {
                style = .bullet
            } else {
                style = .paragraph
            }
            text.presentationIntent = nil
            return Block(style: style, text: text)
        }
    }
}
