#!/bin/bash
# Prints the UDID of the newest-runtime base iPhone simulator.
set -euo pipefail
xcrun simctl list devices available --json | python3 -c '
import json, sys, re
data = json.load(sys.stdin)["devices"]
def ver(rt):
    m = re.search(r"iOS-(\d+(?:-\d+)*)", rt)
    return tuple(int(x) for x in m.group(1).split("-")) if m else None
best = None
for rt, devs in data.items():
    v = ver(rt)
    if v is None: continue
    for d in devs:
        n = d["name"]
        if not n.startswith("iPhone") or not d.get("isAvailable", True): continue
        # A numbered base model ("iPhone 17") first, then its Pro. Other shapes (foldables,
        # Air, e) lay the app out differently from the phones it is designed for.
        base = re.fullmatch(r"iPhone (\d+)", n)
        pro = re.fullmatch(r"iPhone (\d+) Pro", n)
        m = base or pro
        key = (v, 2 if base else 1 if pro else 0, int(m.group(1)) if m else 0, n)
        if best is None or key > best[0]: best = (key, d["udid"])
if best is None:
    sys.exit("No available iPhone simulator")
print(best[1])
'
