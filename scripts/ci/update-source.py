#!/usr/bin/env python3
"""Add or replace a version entry in the SideStore (AltStore format) source."""
import argparse
import json
from pathlib import Path

BUNDLE_ID = "com.nowfrog.contentmanager"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--source", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--build", required=True)
    p.add_argument("--date", required=True)
    p.add_argument("--url", required=True)
    p.add_argument("--size", required=True, type=int)
    p.add_argument("--notes", required=True)
    a = p.parse_args()

    path = Path(a.source)
    data = json.loads(path.read_text(encoding="utf-8"))
    app = next(x for x in data["apps"] if x["bundleIdentifier"] == BUNDLE_ID)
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
    app["versions"] = [entry] + versions
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
