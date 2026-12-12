#!/usr/bin/env python3
"""Add or replace a version entry in the SideStore (AltStore format) source."""
import argparse
import json
import re
import sys
from pathlib import Path

BUNDLE_ID = "com.nowfrog.contentmanager"


def sort_key(entry):
    def nums(text):
        return tuple(int(n) for n in re.findall(r"\d+", str(text)))
    return (nums(entry["version"]), nums(entry.get("buildVersion", "0")))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--source", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--build", required=True)
    p.add_argument("--date", required=True)
    p.add_argument("--url", required=True)
    p.add_argument("--size", required=True, type=int)
    p.add_argument("--notes", required=True)
    p.add_argument("--tag", help="release tag; must equal v<version>")
    a = p.parse_args()

    if a.tag is not None and a.tag != f"v{a.version}":
        sys.exit(f"error: tag {a.tag} does not match version {a.version} (expected v{a.version})")

    path = Path(a.source)
    data = json.loads(path.read_text(encoding="utf-8"))
    app = next((x for x in data.get("apps", []) if x.get("bundleIdentifier") == BUNDLE_ID), None)
    if app is None:
        sys.exit(f"error: no app with bundleIdentifier {BUNDLE_ID} in {path}")
    entry = {
        "version": a.version,
        "buildVersion": str(a.build),
        "date": a.date,
        "downloadURL": a.url,
        "size": a.size,
        "localizedDescription": a.notes,
        "minOSVersion": "26.0",
    }
    versions = [v for v in app.get("versions", []) if v["version"] != a.version]
    app["versions"] = sorted([entry] + versions, key=sort_key, reverse=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
