#!/usr/bin/env python3
"""Rewrite XcodeGen output into the exact form Xcode saves, so building in Xcode
doesn't leave BestShot.xcodeproj modified in git.

Run by scripts/generate_project.sh after `xcodegen generate`. Idempotent.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PBXPROJ = ROOT / "BestShot.xcodeproj" / "project.pbxproj"
SCHEMES = (ROOT / "BestShot.xcodeproj" / "xcshareddata" / "xcschemes").glob("*.xcscheme")


def normalize_pbxproj(text: str) -> str:
    # App product reference: Xcode uses explicitFileType and no lastKnownFileType.
    text = re.sub(
        r"isa = PBXFileReference; includeInIndex = 0; lastKnownFileType = wrapper\.application; ",
        "isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; ",
        text,
    )
    # Folder reference whose name equals its path: Xcode drops the redundant name.
    text = re.sub(r"name = ([^;]+); path = \1; sourceTree = SOURCE_ROOT;", r"path = \1; sourceTree = SOURCE_ROOT;", text)
    # Empty team target attribute: Xcode removes it.
    text = re.sub(r'\n\t*DevelopmentTeam = "";', "", text)
    return text


def normalize_scheme(text: str) -> str:
    text = text.replace('version = "1.7">', 'version = "1.3">', 1)
    # Default-valued attributes Xcode doesn't write. The closing ">" moves to the previous line.
    text = re.sub(r'\n\s*runPostActionsOnFailure = "NO">', ">", text)
    text = re.sub(r'\n\s*onlyGenerateCoverageForSpecifiedTargets = "NO">', ">", text)
    text = re.sub(r"\n\s*<CommandLineArguments>\s*</CommandLineArguments>", "", text)
    return text


def rewrite(path: Path, fn) -> None:
    old = path.read_text()
    new = fn(old)
    if new != old:
        path.write_text(new)
        print(f"normalized {path.relative_to(ROOT)}")


def main() -> int:
    if not PBXPROJ.exists():
        print(f"missing {PBXPROJ}; run xcodegen first", file=sys.stderr)
        return 1
    rewrite(PBXPROJ, normalize_pbxproj)
    for scheme in SCHEMES:
        rewrite(scheme, normalize_scheme)
    return 0


if __name__ == "__main__":
    sys.exit(main())
