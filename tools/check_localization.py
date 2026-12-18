#!/usr/bin/env python3
"""Fails if any app string with Hebrew source text has no English target in the exported xliff."""
import glob, re, sys
import xml.etree.ElementTree as ET

heb = re.compile("[\u0590-\u05ff]")
paths = glob.glob("loc/en.xcloc/Localized Contents/en.xliff")
if not paths:
    print("no en.xliff found"); sys.exit(2)
bad, total = [], 0
for f in ET.parse(paths[0]).getroot().iter():
    if not f.tag.endswith("}file") and f.tag != "file": continue
    original = f.get("original", "")
    if "InfoPlist" in original: continue
    for u in f.iter():
        if not (u.tag.endswith("}trans-unit") or u.tag == "trans-unit"): continue
        src = tgt = None
        for c in u:
            t = c.tag.split("}")[-1]
            if t == "source": src = c.text or ""
            elif t == "target": tgt = c.text
        if src is None or not heb.search(src): continue
        total += 1
        if tgt is None or tgt.strip() == "" or tgt == src:
            bad.append((original, u.get("id"), src))
print(f"{total} Hebrew-source units checked, {len(bad)} untranslated")
for o, i, s in bad: print("untranslated:", o.split("/")[-1], "|", i, "|", s[:100])
sys.exit(1 if bad else 0)
