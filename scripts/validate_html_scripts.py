#!/usr/bin/env python3
"""Extract inline JavaScript from HTML files and ask Node.js to syntax-check it."""
from html.parser import HTMLParser
from pathlib import Path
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

def main():
    html_files = sorted(ROOT.glob("*.html"))
    if not html_files:
        print("No root HTML files found.")
        return 1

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

    print(f"Validated {checked} inline JavaScript block(s) across {len(html_files)} HTML file(s).")
    return 0

if __name__ == "__main__":
    sys.exit(main())
