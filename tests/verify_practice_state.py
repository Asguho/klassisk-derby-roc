#!/usr/bin/env python3
"""Check player-visible facts against the four bundled positions and a live Roc export."""
import argparse
import json
from pathlib import Path
import subprocess

from playwright.sync_api import expect, sync_playwright


ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("html", type=Path)
    parser.add_argument("binary", type=Path)
    args = parser.parse_args()
    live = json.loads(subprocess.check_output([args.binary.resolve(), "actions", ROOT / "data/decision-live-exact.game"]))
    assert "practice" not in live
    assert live["state"]["entries"] == [[], [], ["Caruso", "Tristan"]]
    html = args.html.read_text()
    url = "http://127.0.0.1/derby-practice.html"
    with sync_playwright() as automation:
        browser = automation.chromium.launch(executable_path="/usr/bin/chromium", args=["--no-sandbox", "--disable-dev-shm-usage"])
        tab = browser.new_page(viewport={"width": 375, "height": 812})
        errors = []
        tab.on("pageerror", lambda error: errors.append(str(error)))
        tab.route(url, lambda route: route.fulfill(content_type="text/html;charset=utf-8", body=html))
        tab.goto(url)
        accounts, runners, facts, details = [tab.locator("#" + name) for name in ("accounts", "runners", "state-facts", "state-details")]

        def fits():
            assert tab.evaluate("document.documentElement.scrollWidth <= innerWidth"), "State overflows mobile viewport"
            assert tab.locator("#context").is_hidden(), "Player should not need raw JSON"

        expect(runners).to_contain_text("Caruso · Blue · seat 2 · field 30 of 32 · printed move 1 this round")
        expect(runners).to_contain_text("Tristan · Black · seat 2 · field 30 of 32 · printed move 4 this round")
        expect(accounts).to_contain_text("Toto share × 4")
        expect(accounts).to_contain_text("Caruso, Tristan, Figaro")
        expect(facts).to_contain_text("Blue and Black · 10,000 kr. per color")
        expect(facts).to_contain_text("None placed")
        fits()
        tab.locator("#selector").select_option("1")
        expect(runners).to_contain_text("Caruso · Blue · entered by seat 0 · field 25 of 32 · printed move 1 this round")
        expect(runners).to_contain_text("Isolde · Red · entered by seat 2 · field 17 of 32 · Lame")
        expect(facts).to_contain_text("Chance card 20")
        tab.locator("#detail > summary").click()
        expect(details).to_contain_text("Chance deck")
        expect(details).to_contain_text("Held card IDs20")
        fits()
        tab.locator("#selector").select_option("2")
        expect(runners).to_contain_text("Isolde · Red · seat 0 · field 31 of 32 · star jockey")
        expect(runners).to_contain_text("Figaro · White · seat 2 · field 31 of 32")
        tab.locator("#detail > summary").click()
        expect(details).to_contain_text("Unseen effectsNone")
        expect(details).to_contain_text("Held card IDs15")
        fits()
        tab.locator("#selector").select_option("3")
        for horse in ("Isolde", "Tristan", "Caruso"):
            expect(accounts).to_contain_text(horse)
        expect(facts).to_contain_text("200 kr. per horse")
        expect(facts).to_contain_text("No entries announced")
        fits()

        tab.locator("#detail > summary").click()
        tab.get_by_text("Horse register (20)", exact=True).click()
        expect(details).to_contain_text("Red · age 2 · seat 0 · 0 wins · 2,000 kr.")
        fits()
        tab.locator("#selector").select_option("4")
        expect(facts).to_contain_text("Seat 0 · 300 kr.")
        expect(facts).to_contain_text("60% chance · 3× gross payout")
        expect(facts).to_contain_text("seat 1 2,650 kr.")
        fits()
        tab.locator("#selector").select_option("5")
        expect(facts).to_contain_text("Already usedbuy")
        expect(facts).to_contain_text("seven unissued Toto shares")
        fits()

        def upload(data, file):
            tab.locator("#file").set_input_files(dict(name=file, mimeType="application/json", buffer=json.dumps(data).encode()))

        upload(live, "public-exact-live.json")
        expect(tab.locator("#title")).not_to_contain_text("Enter Isolde")
        expect(tab.locator("#byline")).to_contain_text("Round 13")
        expect(tab.locator("#pot")).to_contain_text("75,000 kr.")
        expect(accounts).to_contain_text("40,400")
        expect(accounts).to_contain_text("Toto share × 4")
        expect(runners).to_contain_text("Caruso · Blue · seat 2 · field 30 of 32 · printed move 1 this round")
        expect(facts).to_contain_text(live["state"]["event"])
        tab.locator("#detail > summary").click()
        expect(details).to_contain_text("Current slotCaruso")
        expect(details).to_contain_text("1 → 10 → 12 → 12")
        fits()
        live["state"]["seats"][2]["holdings"].append("<img src=x onerror='window.injected=true'>")
        upload(live, "hostile-state.json")
        expect(accounts).to_contain_text("<img src=x")
        assert not tab.locator("#accounts img").count()
        assert not tab.evaluate("Boolean(window.injected)")
        assert not errors, errors
        print("Six public positions, horse register, native live import, escaped holdings and 375px layout passed.")
        browser.close()


if __name__ == "__main__":
    main()
