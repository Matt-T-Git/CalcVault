#!/usr/bin/env python3
"""Insert a localized string into every Localizable.strings file, in sort order.

The .strings files in Resources/*.lproj are kept sorted by key. Adding a line
by hand across a dozen languages is easy to get wrong, so this does it
mechanically and refuses to create duplicates.

Usage:
    python3 scripts/add_localized_string.py <key> <lang=value> [<lang=value> ...]

Example:
    python3 scripts/add_localized_string.py "Cancel" en=Cancel de=Abbrechen
"""

import pathlib
import sys

RESOURCES = pathlib.Path(__file__).resolve().parent.parent / "Resources"


def escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"')


def insert(path: pathlib.Path, key: str, value: str) -> str:
    lines = path.read_text(encoding="utf-8").splitlines(keepends=True)
    entry = f'"{escape(key)}" = "{escape(value)}";\n'
    prefix = f'"{escape(key)}" = '

    for line in lines:
        if line.startswith(prefix):
            return "exists"

    # Files are sorted by the raw quoted key, so compare on that.
    index = len(lines)
    for i, line in enumerate(lines):
        if line.startswith('"') and line > entry:
            index = i
            break

    lines.insert(index, entry)
    path.write_text("".join(lines), encoding="utf-8")
    return "added"


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2

    key = sys.argv[1]
    translations = {}
    for pair in sys.argv[2:]:
        lang, _, value = pair.partition("=")
        if not value:
            print(f"error: malformed argument {pair!r}, expected lang=value")
            return 2
        translations[lang] = value

    missing = []
    for lang, value in translations.items():
        path = RESOURCES / f"{lang}.lproj" / "Localizable.strings"
        if not path.exists():
            missing.append(lang)
            continue
        print(f"{lang}: {insert(path, key, value)}")

    available = sorted(p.name.removesuffix(".lproj") for p in RESOURCES.glob("*.lproj"))
    untouched = [lang for lang in available if lang not in translations]
    if untouched:
        print(f"warning: no value supplied for {', '.join(untouched)}")
    if missing:
        print(f"warning: no .lproj for {', '.join(missing)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
