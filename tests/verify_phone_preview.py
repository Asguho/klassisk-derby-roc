"""Verify moves with scripts blocked, removed, or running normally on a phone viewport."""
import sys
from pathlib import Path
import re
from playwright.sync_api import expect, sync_playwright

with sync_playwright() as pw:
    b = pw.chromium.launch(executable_path="/usr/bin/chromium", args=["--no-sandbox"])
    for path, js, strip, static in [(sys.argv[1], False, False, True), (sys.argv[1], True, True, True),
                                    (sys.argv[1], True, False, False), (sys.argv[2], True, False, True)]:
        tab = b.new_page(java_script_enabled=js, viewport={"width": 375, "height": 812})
        html = Path(path).read_text()
        if strip:
            html = re.sub(r"<script\b[^>]*>.*?</script>", "", html, flags=re.DOTALL)
        tab.route("http://127.0.0.1/practice",lambda route:route.fulfill(body=html,content_type="text/html"))
        tab.goto("http://127.0.0.1/practice")
        if static:
            expect(tab.locator("#selector")).to_be_hidden()
            cards = tab.locator("#phone-practice article")
            expect(cards).to_have_count(6)
            for card in cards.all():
                first = card.locator("summary").first
                expect(first).to_be_visible()
                first.click()
                expect(card.locator("details[open] p").first).to_contain_text("chance of winning")
            expect(cards.first).to_contain_text("22.92%")
        else:
            expect(tab.locator("#phone-practice")).to_be_hidden()
            tab.get_by_role("radio",name="Move Tristan first").check()
            tab.locator("#check").click()
            expect(tab.locator("#metrics")).to_contain_text("96.92%")
        tab.close()
    b.close()
print("Six phone exercises passed in script-disabled and script-stripped previews; interactive check passed.")
