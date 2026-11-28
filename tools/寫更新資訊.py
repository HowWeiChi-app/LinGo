"""Write release/latest.json, the file the installed app reads to see whether a newer build is out
(ios/LinGo/AppUpdate.swift). Called by tools/發版.sh.

usage: 寫更新資訊.py VERSION BUILD [NOTES]
"""
import json
import os
import sys

version, build = sys.argv[1:3]
notes = sys.argv[3] if len(sys.argv) > 3 else ""
latest = {
    "version": version,
    "build": int(build),
    "notes": notes,
    "ipa": f"https://github.com/HowWeiChi-app/LinGo/releases/download/v{version}/LinGo-{version}.ipa",
}
path = os.path.join(os.path.dirname(__file__), "..", "release", "latest.json")
with open(path, "w", encoding="utf-8") as f:
    json.dump(latest, f, ensure_ascii=False, indent=2)
    f.write("\n")
print(f"release/latest.json → {version} ({build})")
