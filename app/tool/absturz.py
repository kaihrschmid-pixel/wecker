"""Kurzfassung eines Apple-Absturzberichts (.ips) fürs CI-Protokoll."""
import json
import sys

j = json.loads(open(sys.argv[1]).read().split("\n", 1)[1])
bilder = j.get("usedImages", [])
print(j.get("procName"), j.get("exception"), j.get("termination"), j.get("asi"))
for f in (j.get("lastExceptionBacktrace") or j["threads"][j.get("faultingThread", 0)]["frames"])[:25]:
    print("  ", bilder[f["imageIndex"]].get("name"), f.get("symbol"))
