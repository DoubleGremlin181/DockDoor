#!/usr/bin/env python3
"""Prints the exception and the crashed thread of each recent DockDoor crash report."""
import glob
import json
import os
import time

reports = sorted(glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/DockDoor*.ips")), key=os.path.getmtime)
recent = [path for path in reports if time.time() - os.path.getmtime(path) < 3600]
if not recent:
    print("no crash reports")
for path in recent[-3:]:
    print("==", os.path.basename(path))
    with open(path) as handle:
        handle.readline()
        report = json.load(handle)
    print("exception:", json.dumps(report.get("exception")), "| termination:", json.dumps(report.get("termination")))
    for key in ("asi", "vmRegionInfo"):
        if report.get(key):
            print(key + ":", json.dumps(report[key])[:600])
    images = report.get("usedImages", [])
    for thread in report.get("threads", []):
        if not thread.get("triggered"):
            continue
        print("crashed thread:", thread.get("name") or thread.get("queue") or thread.get("id"))
        for frame in thread.get("frames", [])[:40]:
            image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) < len(images) else "?"
            location = frame.get("sourceFile", "")
            if location:
                location = "  (%s:%s)" % (location, frame.get("sourceLine", "?"))
            print("  %-28s %s + %s%s" % (image, frame.get("symbol", hex(frame.get("imageOffset", 0))), frame.get("symbolLocation", 0), location))
