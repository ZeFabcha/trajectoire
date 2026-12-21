#!/bin/zsh
# SPDX-License-Identifier: MPL-2.0

set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# The GitHub and Pages policies differ only in relative navigation links.
sed 's|](docs/|](|g' PRIVACY_POLICY.md | diff -u - docs/privacy.md
python3 Tests/localizations.py
python3 Tests/fixtures.py "$work/fixtures"
swiftc -O Shared/*.swift Trajectoire/Core/*.swift Tests/main.swift Tests/HistoryTests.swift Tests/DriveTests.swift Tests/GarageTests.swift Tests/StatementTests.swift -o "$work/tests"
TRAJECTOIRE_FIXTURES="$work/fixtures" "$work/tests" "$@"
