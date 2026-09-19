#!/usr/bin/env python3
"""Report user-visible literals that are missing from Resources/en.lproj.

The project keeps classic .strings files (SWIFT_EMIT_LOC_STRINGS is off), so
nothing extracts keys automatically. This scans the SwiftUI and String(localized:)
call sites and lists anything the English catalogue doesn't already carry.

Interpolated strings are reported separately: their key is a format string, so
they need a hand-written entry rather than a copy of the source literal.

Usage:
    python3 scripts/find_missing_strings.py [directory ...]
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
EN_STRINGS = ROOT / "Resources" / "en.lproj" / "Localizable.strings"

# Call sites whose first string argument is user-visible.
PATTERNS = [
    r'Text\(\s*"((?:[^"\\]|\\.)*)"',
    r'String\(localized:\s*"((?:[^"\\]|\\.)*)"',
    r'Button\(\s*"((?:[^"\\]|\\.)*)"',
    r'Label\(\s*"((?:[^"\\]|\\.)*)"',
    r'LabeledContent\(\s*"((?:[^"\\]|\\.)*)"',
    r'SecureField\(\s*"((?:[^"\\]|\\.)*)"',
    r'TextField\(\s*"((?:[^"\\]|\\.)*)"',
    r'navigationTitle\(\s*"((?:[^"\\]|\\.)*)"',
    r'accessibilityLabel\(\s*"((?:[^"\\]|\\.)*)"',
    r'accessibilityHint\(\s*"((?:[^"\\]|\\.)*)"',
    r'accessibilityValue\(\s*"((?:[^"\\]|\\.)*)"',
    r'LocalizedStringKey\(\s*"((?:[^"\\]|\\.)*)"',
    r'announce\(\s*"((?:[^"\\]|\\.)*)"',
]


def existing_keys() -> set[str]:
    keys = set()
    pattern = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=')
    for line in EN_STRINGS.read_text(encoding="utf-8").splitlines():
        match = pattern.match(line)
        if match:
            keys.add(match.group(1))
    return keys


def fill_english(literals: list[str]) -> int:
    """Adds missing keys to en.lproj with the key as its own value.

    English is the development language, so key and value are identical. This
    keeps the base catalogue complete and gives translators one file to work
    from.
    """
    lines = EN_STRINGS.read_text(encoding="utf-8").splitlines(keepends=True)
    added = 0
    for literal in literals:
        entry = f'"{literal}" = "{literal}";\n'
        index = len(lines)
        for i, line in enumerate(lines):
            if line.startswith('"') and line > entry:
                index = i
                break
        lines.insert(index, entry)
        added += 1
    EN_STRINGS.write_text("".join(lines), encoding="utf-8")
    return added


def main() -> int:
    arguments = [a for a in sys.argv[1:] if not a.startswith("--")]
    should_fill = "--fill-english" in sys.argv
    directories = arguments or ["Backup", "Transfer", "Design", "Security", "Vault", "Decoy", "App"]
    known = existing_keys()

    plain: dict[str, set[str]] = {}
    interpolated: dict[str, set[str]] = {}

    for directory in directories:
        for path in sorted((ROOT / directory).rglob("*.swift")):
            source = path.read_text(encoding="utf-8")
            for pattern in PATTERNS:
                for match in re.finditer(pattern, source):
                    literal = match.group(1)
                    if not literal or literal in known:
                        continue
                    # SF Symbol names and identifiers are not user-visible.
                    if " " not in literal and literal.islower() and "." in literal:
                        continue
                    bucket = interpolated if "\\(" in literal else plain
                    bucket.setdefault(literal, set()).add(path.name)

    if plain and should_fill:
        added = fill_english(sorted(plain))
        print(f"Added {added} keys to en.lproj")
        return 0

    if plain:
        print(f"# Missing plain strings ({len(plain)})")
        for literal in sorted(plain):
            print(f'"{literal}"\t{", ".join(sorted(plain[literal]))}')
    if interpolated:
        print(f"\n# Missing interpolated strings ({len(interpolated)}) - need format keys")
        for literal in sorted(interpolated):
            print(f'"{literal}"\t{", ".join(sorted(interpolated[literal]))}')

    if not plain and not interpolated:
        print("English catalogue is complete for the scanned directories.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
