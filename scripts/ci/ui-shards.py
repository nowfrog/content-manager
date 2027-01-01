#!/usr/bin/env python3
"""Splits the UI test classes into shards and prints a GitHub Actions matrix (JSON)."""
import argparse
import json
import re
import sys
from pathlib import Path

CLASS = re.compile(r"\bfinal class (\w+): XCTestCase\b")
TARGET = "ContentManagerUITests"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--count", type=int, required=True, help="maximum number of shards")
    parser.add_argument("--dir", type=Path, default=Path("Tests/UI"), help="folder of the UI tests")
    args = parser.parse_args()
    if args.count < 1:
        parser.error("--count must be at least 1")
    names = sorted(
        name for file in args.dir.glob("*.swift") for name in CLASS.findall(file.read_text(encoding="utf-8")))
    if not names:
        sys.exit(f"no UI test classes in {args.dir}")
    include = [
        {"index": index, "only": " ".join(f"-only-testing:{TARGET}/{name}" for name in names[index::args.count])}
        for index in range(min(args.count, len(names)))
    ]
    print(json.dumps({"include": include}, separators=(",", ":")))


if __name__ == "__main__":
    main()
