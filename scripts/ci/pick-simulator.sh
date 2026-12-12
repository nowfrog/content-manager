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
        pref = 0 if re.search(r"Pro|Plus|Max|Air|mini|[0-9]e\b", n) else 1
        key = (v, pref, n)
        if best is None or key > best[0]: best = (key, d["udid"])
if best is None:
    sys.exit("No available iPhone simulator")
print(best[1])
'
