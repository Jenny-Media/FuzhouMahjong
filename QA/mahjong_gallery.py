#!/usr/bin/env python3
"""Pair exported XCTest screenshots for local, full-frame visual inspection."""

import argparse
import json
import os
from pathlib import Path
import re
from urllib.parse import quote


def captures(paths, output):
    pairs = {}
    for directory in paths:
        for test in json.loads((directory / "manifest.json").read_text()):
            for image in test["attachments"]:
                file = directory / image["exportedFileName"]
                if file.suffix != ".png":
                    continue
                if not file.is_file() or file.resolve().parent != directory.resolve():
                    raise ValueError(f"Unexpected attachment {file}")
                scene = re.sub(r"_\d+_[\da-fA-F-]+\.png$", "", image["suggestedHumanReadableName"])
                key = image["deviceId"], test["testIdentifier"], scene
                if key in pairs:
                    raise ValueError(f"Duplicate capture {key}")
                pairs[key] = image["deviceName"], quote(os.path.relpath(file, output.parent))
    return pairs


PAGE = """<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Mahjong · Visual comparison</title>
<style>
*{box-sizing:border-box}body{margin:0;padding:20px;background:#102524;color:#f2faf5;font:16px system-ui}
main{max-width:1180px;margin:auto}h1{font-size:22px;margin:0}p{color:#b4cfc8;font-size:14px}
nav,footer,header{display:flex;align-items:center;gap:12px;flex-wrap:wrap}
header{justify-content:space-between}select,button{background:#22443e;color:inherit;border:1px solid #547a70;
font:inherit;border-radius:10px;min-height:44px;padding:6px 14px;max-width:100%}select{flex:1}
button:disabled{opacity:.45}a{color:#bedecd}input{accent-color:#f5cb83;flex:1;min-width:100px}
section{display:flex;gap:14px;align-items:center;justify-content:center;margin:14px auto;position:relative}
figure{margin:0;flex:1;min-width:0;text-align:center}figcaption{margin-bottom:6px;color:#f5cb83}
img{max-width:100%;height:auto;max-height:calc(100vh - 275px);object-fit:contain;vertical-align:middle}
.overlap figure:nth-child(2){position:absolute;inset:0;clip-path:inset(0 0 0 var(--divider))}
.overlap figcaption,[hidden]{display:none}.overlap figure{flex:none;max-width:100%}
.overlap:after{content:"";position:absolute;inset:0 auto 0 var(--divider);width:2px;background:#f5cb83}
@media(max-width:650px){body{padding:12px}select{order:-1;flex:0 0 100%}section{gap:6px}}
</style>
<main><header><h1>Mahjong · Visual comparison</h1>
<label><input type="checkbox" id="overlay"> Overlay</label></header>
<p>Matched simulator, test and scene. Open either image at full resolution to inspect details.
The captures include system clocks and indicators.</p>
<nav><button id="prev">Previous</button><select aria-label="Scene" id="scenes"></select>
<button id="next">Next</button></nav>
<section id="stage"><figure><figcaption id="before"></figcaption><img id="a" alt="Baseline"></figure>
<figure><figcaption id="after"></figcaption><img id="b" alt="Candidate"></figure></section>
<footer><a id="linkA" target="_blank" rel="noopener"></a>
<input type="range" id="divider" aria-label="Move comparison divider" value="50" hidden>
<a id="linkB" target="_blank" rel="noopener"></a></footer><p id="test"></p></main>
<script>
const data = __DATA__, el=id=>document.getElementById(id);
data.rows.forEach((item,index)=>el('scenes').add(new Option(
  (index+1)+' / '+data.rows.length+' · '+item.device+' · '+item.scene,index)));
el('before').textContent=el('linkA').textContent=data.before;
el('after').textContent=el('linkB').textContent=data.after;
function render() {
  const i=el('scenes').selectedIndex, item=data.rows[i];
  el('a').src=el('linkA').href=item.a;
  el('b').src=el('linkB').href=item.b;
  el('prev').disabled=i===0;
  el('next').disabled=i===data.rows.length-1;
  el('test').textContent=item.test;
}
function slide(){el('stage').style.setProperty('--divider',el('divider').value+'%')}
el('scenes').onchange=render;
el('next').onclick=()=>{el('scenes').selectedIndex++;render()};
el('prev').onclick=()=>{el('scenes').selectedIndex--;render()};
el('overlay').onchange=()=>{
  el('stage').classList.toggle('overlap',el('overlay').checked);
  el('divider').hidden=!el('overlay').checked;
};
el('divider').oninput=slide;slide();render();
</script></html>"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", nargs="+", type=Path, required=True)
    parser.add_argument("--candidate", nargs="+", type=Path, required=True)
    parser.add_argument("--revisions", nargs=2, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    a, b = (captures(paths, args.output) for paths in (args.baseline, args.candidate))
    if not a or a.keys() != b.keys():
        parser.error(f"Expected matching nonempty sets. Unpaired scenes {a.keys() ^ b.keys()}")
    rows = [{"device": a[key][0], "test": key[1], "scene": key[2], "a": a[key][1], "b": b[key][1]}
            for key in sorted(a, key=lambda k: (a[k][0], k[2]))]
    data = {"before": "Baseline · " + args.revisions[0], "after": "Candidate · " + args.revisions[1],
            "rows": rows}
    with args.output.open("x", encoding="utf-8") as report:
        report.write(PAGE.replace("__DATA__", json.dumps(data).replace("<", "\\u003c")))
    print(f"Paired {len(rows)} scenes in {args.output}")


if __name__ == "__main__":
    main()
