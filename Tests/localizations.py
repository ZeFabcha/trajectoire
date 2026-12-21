# SPDX-License-Identifier: MPL-2.0

"""Check both languages, dynamic enum keys, plurals and format arguments."""
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1] / "Trajectoire"
project = (root.parent / "Trajectoire.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
region = re.search(r'^\s*developmentRegion\s*=\s*"?([\w-]+)"?;', project, re.M)
assert region and region[1] == "en", "Unexpected Xcode development region"

def read_catalog(path):
    catalog = json.loads(path.read_text(encoding="utf-8"))
    assert catalog["sourceLanguage"] == region[1], (path, catalog["sourceLanguage"], region[1])
    return catalog["strings"]

strings = read_catalog(root / "Localizable.xcstrings")
widget = read_catalog(root.parent / "Widget/Localizable.xcstrings")
watch = read_catalog(root.parent / "Watch/Localizable.xcstrings")

def variants(value):
    return value.get("variations", {}).get("plural", {"default": value})

def args(text):
    return re.findall(r"%(?:lld|@)", text.replace("%%", ""))

for key, entry in strings.items():
    local = entry["localizations"]
    forms = variants(local["fr"])
    assert set(forms) in ({"default"}, {"one", "other"}), key
    for language in ("fr", "en"):
        translated = variants(local[language])
        assert translated.keys() == forms.keys(), key
        for form, part in translated.items():
            unit = part["stringUnit"]
            assert unit["state"] == "translated" and unit["value"], (key, language)
            assert args(unit["value"]) == args(key), (key, language, form)

for source in root.rglob("*.swift"):
    code = source.read_text(encoding="utf-8")
    for body in re.findall(r"enum \w+: String,[^\{]*LocalizedLabel[^\{]*\{(.*?)\n\}", code, re.S):
        for line in body.splitlines():
            if line.strip().startswith("case "):
                for label in re.findall(r'= "([^"]+)"', line):
                    assert label in strings, (source, label)
                    assert strings[label].get("extractionState") == "manual", (source, label)

# Check extracted keys and bundled policies when given an Xcode Build directory.
if len(sys.argv) > 1:
    build = Path(sys.argv[1])
    found = set()
    for path in build.rglob("*.stringsdata"):
        table = watch if "TrajectoireWatch.build" in path.parts else widget if "MonthlyWidget.build" in path.parts else strings
        keys = {row["key"] for row in json.loads(path.read_text()).get("tables", {}).get("Localizable", [])}
        assert keys.issubset(table), sorted(keys - table.keys())
        found.update(keys)
    assert found
    apps = list(build.glob("Products/*/Trajectoire.app"))
    assert apps, f"No Trajectoire.app found under {build}/Products"
    for app in apps:
        for language, source in (("en", "docs/privacy.md"), ("fr", "docs/fr/privacy.md")):
            policy = app / f"{language}.lproj/privacy.md"
            assert policy.read_bytes() == (root.parent / source).read_bytes(), policy
for table in [read_catalog(root / "InfoPlist.xcstrings"), read_catalog(root / "AppShortcuts.xcstrings"), widget, watch]:
    for entry in table.values():
        for lang in ("en", "fr"):
            assert entry["localizations"][lang]["stringUnit"]["value"]

print(f"OK · {len(strings)} entries, English and French, plurals and arguments")
