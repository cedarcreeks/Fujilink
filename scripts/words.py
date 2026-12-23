#!/usr/bin/env python3
"""Every text the app asks for exists, and every text is shown somewhere: a missing one would be seen as its key."""
import pathlib
import re
import sys

src = pathlib.Path(__file__).resolve().parent.parent / "Sources"
have = set(re.findall(r'"([A-Za-z0-9.]+)":', (src / "FujilinkUI/Strings.swift").read_text()))
code = {f.name: f.read_text() for f in src.glob("Fujilink*/*.swift")}
# what goes to t(…) or f(…), also when it is chosen between two: t(x ? "a" : "b")
asked = {k for t in code.values() for call in re.findall(r'\b(?:Tx\.t|[tf])\(([^()]*)', t) for k in re.findall(r'"([a-z][A-Za-z0-9.]+)"', call)}
# a key can also be chosen first and asked for later: any other mention of it counts as use
code["Strings.swift"] = code["Strings.swift"].split("static let en:")[0]
used = asked | {k for k in have if any(f'"{k}"' in t for t in code.values())}
if len(used) < 30:
    sys.exit(f"only {len(used)} texts found: the search is broken")
if asked - have:
    sys.exit(f"texts that do not exist: {sorted(asked - have)}")
unused = {k for k in have - used if not k.startswith("s.")}
if unused:
    sys.exit(f"texts nobody shows: {sorted(unused)}")
print(f"words: {len(used)}")
