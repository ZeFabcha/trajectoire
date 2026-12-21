# Working on Trajectoire

## Run locally

Open [Trajectoire.xcodeproj](Trajectoire.xcodeproj), select the **Trajectoire** scheme and run it on an iPhone or iPad simulator. The project uses SwiftUI, Swift Charts and zlib. It was tested with Xcode 27.3 and the iOS and watchOS SDKs. No external packages are required.

For a physical device, set one Apple development team for all three targets in an untracked `Local.xcconfig` beside [Project.xcconfig](Project.xcconfig).

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
```

Choose bundle IDs your team can sign. Keep the extension and Watch prefixes and the companion app identifier consistent. If you change the widget’s App Group, update [Shared.entitlements](Shared.entitlements) and [Shared/Snapshot.swift](Shared/Snapshot.swift) together. Back up each vehicle before switching bundle IDs.

## Test a change

Run from the repository root on macOS with Swift and Python 3.

```sh
Tests/run.sh
Tests/run.sh docs/demo.zip
```

The first command checks both languages and generates synthetic data in a temporary directory. It exercises archive handling, overlapping imports, migrations, garage isolation, cost estimates, backup integrity and simulated multi-device sync. The second adds an import and restore round trip. Generate the full set of manual examples locally with `python3 Tests/fixtures.py`.

Use [the fictional sample](docs/demo.zip) for UI checks. November and December 2026 cover 560 and 360 km respectively. A 140 km motorway trip and a 120 kW fast charge on 5 November feed the speed comparison and fast-charging window cards. Reimporting the ZIP should leave the history unchanged. See [StatementTests.swift](Tests/StatementTests.swift) for rates and expected totals.

## Maintain compatibility

- Keep English and French translations in the app, widget and Watch catalogues. Run `python3 Tests/localizations.py <path-to-DerivedData/Build>` after a build to check extracted keys.
- Preserve raw enum values used in saved charts, layouts and backups. Use `LocalizedLabel.displayName` for translated labels.
- Keep [the website and user guides](docs/index.md) in both languages in sync. The Markdown files under `docs/` also serve as GitHub Pages content.
- The iOS app bundles [the English policy](docs/privacy.md) and [its French translation](docs/fr/privacy.md) for offline reading. Update both alongside [the repository policy](PRIVACY_POLICY.md). The localisation check above compares the bundled files with their sources.
- Use fictional data in tests and screenshots. Never include credentials, VINs, signing material, personal exports, backups or invoices in a commit or issue.

When reporting a bug, include the app and OS versions, the steps to reproduce it and what you expected. If possible, reproduce it with the sample file.

## Licensing contributions

Submit only work you have the right to share under the [project licences](README.md#license). Software contributions use [MPL-2.0](LICENSE). Documentation text uses [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Please discuss changes to [reserved artwork](BRANDING.md) before submitting them.

Keep existing licence notices. In new source files that support comments, add `SPDX-License-Identifier: MPL-2.0` in a comment near the top, after any shebang.

If you distribute a build, make the source of the MPL-covered files available to recipients, including your changes, and tell them where to find it. A link to the corresponding source revision is a convenient way to do this. See [MPL sections 3.1–3.4](https://www.mozilla.org/en-US/MPL/2.0/) and the [branding guidance for forks](BRANDING.md#distributing-a-fork).
