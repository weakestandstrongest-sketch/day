import glob, json, os
for f in sorted(glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/**/OrbitUI*.ips"), recursive=True))[:4]:
    head, body = open(f).read().split("\n", 1)
    r = json.loads(body)
    print("TEST CRASH", os.path.basename(f), r.get("exception"), r.get("termination", {}).get("indicator"), str(r.get("asi"))[:900])
    images = r["usedImages"]
    t = r["threads"][r.get("faultingThread", 0)]
    for x in t["frames"][:45]:
        print("TEST   ", images[x["imageIndex"]].get("name"), x.get("symbol", hex(x["imageOffset"])), x.get("sourceFile", ""), x.get("sourceLine", ""))
