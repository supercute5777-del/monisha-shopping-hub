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
        if not src or not (ROOT / src.lstrip("/")).is_file():
            return fail(f"Manifest icon is missing: {src!r}")

    sw_path = ROOT / "firebase-messaging-sw.js"
    if not sw_path.is_file():
        return fail("firebase-messaging-sw.js is missing.")

    index_path = ROOT / "index.html"
    if not index_path.is_file():
        return fail("index.html is missing.")
    index_html = index_path.read_text(encoding="utf-8")
    if 'rel="manifest"' not in index_html and "rel='manifest'" not in index_html:
        return fail("index.html does not link the PWA manifest.")

    # Authentication regression guards: transient outages must never erase a valid saved session.
    auth_checks = {
        "Customer restore must preserve refresh tokens after temporary failures": (
            "async function mshRestoreCustomerSession()",
            "Customer session restore deferred:",
            "catch(err){localStorage.removeItem('msh_customer_auth')",
            "if(invalid){localStorage.removeItem('msh_customer_auth')",
        ),
        "Manager restore must preserve refresh tokens after temporary failures": (
            "async function mshRestoreManagerSession()",
            "Manager session restore deferred:",
            "catch(err){localStorage.removeItem('msh_manager_auth')",
            "if(invalid)localStorage.removeItem('msh_manager_auth')",
        ),
    }
    for label, (start_marker, end_marker, forbidden, allowed_invalid_cleanup) in auth_checks.items():
        start = index_html.find(start_marker)
        end = index_html.find(end_marker, start + len(start_marker)) if start >= 0 else -1
        if start < 0 or end < 0:
            return fail(f"Authentication regression guard could not locate: {label}")
        function_block = index_html[start:end]
        if forbidden in function_block or allowed_invalid_cleanup not in function_block:
            return fail(f"{label}: destructive cleanup must happen only for an explicitly invalid refresh token.")

    customer_auth_start = index_html.find("async function customerAuth(")
    customer_auth_end = index_html.find("async function mshSetCustomerSession(", customer_auth_start)
    if customer_auth_start < 0 or customer_auth_end < 0:
        return fail("Customer authentication flow could not be located.")
    customer_auth_block = index_html[customer_auth_start:customer_auth_end]
    if "localStorage.removeItem('msh_manager_auth')" in customer_auth_block:
        return fail("Failed Customer login must not erase the saved Manager session.")

    manager_auth_start = index_html.find("async function managerAuthSubmit(")
    manager_auth_end = index_html.find("async function mshRestoreManagerSession(", manager_auth_start)
    if manager_auth_start < 0 or manager_auth_end < 0:
        return fail("Manager authentication flow could not be located.")
    manager_auth_block = index_html[manager_auth_start:manager_auth_end]
    if manager_auth_block.find("if(!claimData.success||!claimData.shop?.id)") < 0:
        return fail("Manager login must verify the approved-shop claim.")
    if manager_auth_block.find("localStorage.removeItem('msh_customer_auth')") < manager_auth_block.find("if(!claimData.success||!claimData.shop?.id)"):
        return fail("Failed Manager login must not erase the saved Customer session.")

    if "async function mshRestoreManagerSession()" not in index_html or "await mshRestoreManagerSession()" not in index_html:
        return fail("Startup must await role-specific Manager session restoration.")
    if "await mshRestoreCustomerSession()" not in index_html:
        return fail("Startup must await role-specific Customer/Partner session restoration.")
    if "localStorage.removeItem('msh_customer_auth')" not in index_html[index_html.find("async function deliveryLogout()"):]:
        return fail("Delivery sign-out must clear the saved refresh token.")

    # A previous delivery GPS watcher must never reuse a newly signed-in Customer/Manager token.
    customer_session_start = index_html.find("async function mshSetCustomerSession(")
    customer_session_end = index_html.find("async function mshRestoreCustomerSession(", customer_session_start)
    customer_session_block = index_html[customer_session_start:customer_session_end]
    if "stopDeliveryTracking();" not in customer_session_block:
        return fail("Replacing an Auth identity must stop the previous Delivery GPS watcher.")
    customer_logout_start = index_html.find("async function customerLogout()")
    customer_logout_end = index_html.find("function managerSetup(", customer_logout_start)
    if customer_logout_start < 0 or customer_logout_end < 0 or "stopDeliveryTracking();" not in index_html[customer_logout_start:customer_logout_end]:
        return fail("Customer logout must stop any active Delivery GPS watcher.")
    manager_claim = index_html.find("if(!claimData.success||!claimData.shop?.id)")
    manager_claim_end = index_html.find("async function mshRestoreManagerSession()", manager_claim)
    if manager_claim < 0 or manager_claim_end < 0 or "stopDeliveryTracking();" not in index_html[manager_claim:manager_claim_end]:
        return fail("Switching into Manager must stop any active Delivery GPS watcher.")
    delivery_rpc_start = index_html.find("async function mshDeliveryRpc(")
    delivery_rpc_end = index_html.find("let mshDeliveryDashboard", delivery_rpc_start)
    delivery_rpc_block = index_html[delivery_rpc_start:delivery_rpc_end]
    if "status:response.status" not in delivery_rpc_block:
        return fail("Delivery RPC errors must preserve HTTP status for GPS watcher shutdown.")
    if "if(err.status===401||err.status===403)stopDeliveryTracking();" not in index_html:
        return fail("Unauthorized GPS updates must stop the watcher instead of retrying forever.")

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
