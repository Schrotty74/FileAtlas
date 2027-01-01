#!/usr/bin/env python3
"""Builds both PDF manuals from de.html / en.html. Needs Google Chrome, no Python packages.

python3 scripts/manual/build-manuals.py [--out DIR]   (default: output/pdf)
Fails if the content of a page does not fit. Prints the unused height and text size of every page.
"""
import argparse, json, pathlib, re, subprocess, tempfile
HERE = pathlib.Path(__file__).resolve().parent
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
MANUALS = {"de": ("FileAtlas-Handbuch.pdf", "FileAtlas Handbuch"), "en": ("FileAtlas-Manual-EN.pdf", "FileAtlas Manual")}
# Picks the largest text size (13-16.6 px) at which a page still fits, so pages are evenly filled.
FIT = """<script>addEventListener('load',()=>{window.free=[...document.querySelectorAll('section')].map((s,i)=>{
const b=s.querySelector('.body');if(!b)return [i+1,0,0];
const left=()=>b.clientHeight-[...b.children].reduce((a,e)=>a+e.getBoundingClientRect().height,0)-15*(b.children.length-1);
let f=16.6;do{b.style.fontSize=f+'px'}while(left()<0&&(f-=.1)>13);return [i+1,Math.round(left()),f.toFixed(1)]})})</script>"""
REPORT = """<script>addEventListener('load',()=>{document.body.innerHTML='<pre id="m">'+JSON.stringify(window.free)+'</pre>'})</script>"""

def chrome(profile, *args):
    return subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--no-first-run", "--disable-extensions",
        f"--user-data-dir={profile}", "--allow-file-access-from-files", *args], capture_output=True, text=True, timeout=120)

def document(lang, title, extra=""):
    body = (HERE / f"{lang}.html").read_text()
    pages = re.findall(r"<section.*?</section>", body, re.S)
    toc = "".join(f'<a href="#{m[1]}">{re.search(r"<h1>(.*?)</h1>", p, re.S)[1]}<span>{i}</span></a>'
                  for i, p in enumerate(pages, 1) if (m := re.search(r'^<section[^>]* id="(\w+)"', p)))
    html = "\n".join(pages).replace("{{toc}}", toc).replace("<section ", f'<section data-f="{title}" ')
    return (f'<!DOCTYPE html><html lang="{lang}"><head><meta charset="utf-8"><title>{title}</title>'
            f'<base href="{HERE.as_uri()}/"><link rel="stylesheet" href="style.css">{FIT}{extra}</head><body>{html}</body></html>')

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=pathlib.Path, default=HERE.parents[1] / "output/pdf")
    out = parser.parse_args().out.resolve()
    failed = False
    with tempfile.TemporaryDirectory() as tmp:
        for lang, (name, title) in MANUALS.items():
            if not (HERE / f"{lang}.html").exists(): continue
            page = pathlib.Path(tmp) / f"{lang}.html"
            page.write_text(document(lang, title, REPORT))
            dom = chrome(f"{tmp}/profile", "--virtual-time-budget=8000", "--dump-dom", page.as_uri()).stdout
            free = json.loads(re.search(r'id="m">(\[\[.*?)</pre>', dom)[1])
            print(name, " ".join(f"{p}:{f}({size})" for p, f, size in free))
            if any(f < 0 for _, f, _ in free):
                print("  content does not fit on:", [p for p, f, _ in free if f < 0]); failed = True
            page.write_text(document(lang, title))
            chrome(f"{tmp}/profile", "--no-pdf-header-footer", "--virtual-time-budget=8000", f"--print-to-pdf={out / name}", page.as_uri())
            if not (out / name).exists(): raise SystemExit(f"{name} was not created")
    raise SystemExit(1 if failed else 0)
main()
