#!/usr/bin/env python3
"""Validate Monisha Shopping Hub HTML scripts and PWA release assets."""
from html.parser import HTMLParser
from pathlib import Path
import json
import subprocess
import tempfile
import sys

ROOT = Path(__file__).resolve().parents[1]

class ScriptExtractor(HTMLParser):
    def __init__(self):
        super().__init__()
        self.current = None
        self.scripts = []

    def handle_starttag(self, tag, attrs):
        if tag.lower() != "script":
            return
        attrs = dict(attrs)
        if attrs.get("src"):
            self.current = None
            return
        kind = attrs.get("type", "").lower()
        if kind and kind not in ("text/javascript", "application/javascript", "module"):
            self.current = None
            return
        self.current = []

    def handle_data(self, data):
        if self.current is not None:
            self.current.append(data)

    def handle_endtag(self, tag):
        if tag.lower() == "script" and self.current is not None:
            code = "".join(self.current).strip()
            if code:
                self.scripts.append(code)
            self.current = None

def fail(message):
    print(f"FAIL: {message}")
    return 1

def main():
    html_files = sorted(ROOT.glob("*.html"))
    if not html_files:
        return fail("No root HTML files found.")

    manifest_path = ROOT / "manifest.json"
    if not manifest_path.is_file():
        return fail("manifest.json is missing.")
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        return fail(f"manifest.json is invalid: {error}")

    for key in ("name", "short_name", "start_url", "scope", "display", "icons"):
        if key not in manifest:
            return fail(f"manifest.json is missing required key: {key}")
    if not isinstance(manifest["icons"], list) or not manifest["icons"]:
        return fail("manifest.json must define at least one icon.")

    for icon in manifest["icons"]:
        src = icon.get("src") if isinstance(icon, dict) else None
        if not src:
            return fail("Manifest icon entry has no src.")
        icon_path = ROOT / src.lstrip("/")
        # Raster PNGs are generated from the checked-in SVG master icons
        # during the deployment workflow, so validate the source artwork here.
        svg_source = icon_path.with_suffix(".svg") if icon_path.suffix.lower() == ".png" else None
        if not icon_path.is_file() and not (svg_source and svg_source.is_file()):
            return fail(f"Manifest icon and source artwork are missing: {src!r}")

    sw_path = ROOT / "firebase-messaging-sw.js"
    if not sw_path.is_file():
        return fail("firebase-messaging-sw.js is missing.")

    index_path = ROOT / "index.html"
    if not index_path.is_file():
        return fail("index.html is missing.")
    index_html = index_path.read_text(encoding="utf-8")
    if 'rel="manifest"' not in index_html and "rel='manifest'" not in index_html:
        return fail("index.html does not link the PWA manifest.")

    checked = 0
    with tempfile.TemporaryDirectory() as temp_dir:
        temp = Path(temp_dir)
        for html_file in html_files:
            parser = ScriptExtractor()
            parser.feed(html_file.read_text(encoding="utf-8"))
            for index, code in enumerate(parser.scripts, start=1):
                js_file = temp / f"{html_file.stem}-{index}.js"
                js_file.write_text(code, encoding="utf-8")
                result = subprocess.run(
                    ["node", "--check", str(js_file)],
                    text=True,
                    capture_output=True,
                )
                if result.returncode:
                    print(f"FAIL: {html_file.name} inline script #{index}")
                    print(result.stderr.strip())
                    return result.returncode
                checked += 1
            print(f"OK: {html_file.name} ({len(parser.scripts)} inline script(s))")

        sw_check = subprocess.run(
            ["node", "--check", str(sw_path)],
            text=True,
            capture_output=True,
        )
        if sw_check.returncode:
            print("FAIL: firebase-messaging-sw.js")
            print(sw_check.stderr.strip())
            return sw_check.returncode

    print(f"OK: manifest.json ({len(manifest['icons'])} icon(s)); PWA assets present.")
    print(f"Validated {checked} inline JavaScript block(s), service worker syntax, and {len(html_files)} HTML file(s).")
    return 0

if __name__ == "__main__":
    sys.exit(main())
