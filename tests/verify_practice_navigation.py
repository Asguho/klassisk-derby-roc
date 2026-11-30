"""Exercise large menus, viewports, keyboard selection, and refresh from the rendered UI."""
import argparse
import csv
import json
from pathlib import Path
from playwright.sync_api import expect, sync_playwright

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("html", type=Path)
    parser.add_argument("--table", type=Path, help="large Roc management table to import")
    args = parser.parse_args()
    url = "http://127.0.0.1/strategy"
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path="/usr/bin/chromium", args=["--no-sandbox"])
        page = browser.new_page(viewport={"width": 375, "height": 812})
        errors = []
        page.on("pageerror", lambda err: errors.append(str(err)))
        page.route(url, lambda route: route.fulfill(content_type="text/html", body=args.html.read_bytes()))
        page.goto(url)
        opened = page.locator("#selector")
        opened.select_option("3")
        page.get_by_role("radio").last.check()
        page.reload()
        expect(page.get_by_role("radio").last).to_be_checked()
        page.locator("#check").click()
        expect(page.locator("#result-title")).to_have_text("The estimate is inconclusive")
        for width in [320, 375, 660, 768, 1280]:
            page.set_viewport_size({"width": width, "height": 800})
            assert page.evaluate("document.documentElement.scrollWidth <= innerWidth"), width
            box = page.locator("#result .compare-box")
            assert box.evaluate("n => n.scrollWidth <= n.clientWidth + 1"), width
        page.reload()
        expect(page.locator("#result")).to_be_visible()
        page.locator("#history-tab").click()
        expect(page.locator("#history-count")).to_contain_text("1 recorded decision")
        page.reload()
        expect(page.locator("#history-view")).to_be_visible()
        page.locator("#practice-tab").click()
        expect(page.locator("#title")).to_have_text("Enter Isolde in the opener?")

        if args.table:
            raw = json.loads(args.table.read_text())
        else:
            # A fixture with enough exact actions to exercise pagination on any release.
            raw = json.loads(page.locator("#cases").text_content())[0]
            raw["actions"] = [dict(raw["actions"][i % 2], id=i, label=f"Move {i} token") for i in range(38)]
            raw["legal_action_count"] = 38
            raw["practice"]["title"] = "Pagination fixture"
        page.locator("#file").set_input_files(dict(name="decisions.json",mimeType="application/json",buffer=json.dumps(raw).encode()))
        search = page.locator("#move-filter")
        expect(search).to_be_visible()
        picker = page.locator("#options select")
        first_label = raw["actions"][0]["label"]
        search.fill(first_label)
        picker.select_option(str(raw["actions"][0]["id"]))
        expect(page.locator("#check")).to_be_enabled()
        search.fill("unmatched words 9124")
        expect(picker).to_be_disabled()
        expect(page.locator("#check")).to_be_disabled()
        search.fill("")
        picker.select_option(str(raw["actions"][0]["id"]))
        page.locator("#check").click()
        page.reload()
        expect(page.locator("#result")).to_be_visible()
        expect(page.locator("#comparison tr")).to_have_count(12)
        assert page.locator("#next").bounding_box()["y"] < page.locator("#comparison").bounding_box()["y"]
        expected_first = raw["actions"][12]["label"]
        page.locator("#next-page").click()
        expect(page.locator("#comparison tr").first).to_contain_text(expected_first)
        page.locator("#prev-page").click()
        page.locator("#results-order").select_option("chance")
        top = max(raw["actions"], key=lambda r:r["win_probability"])
        expect(page.locator("#comparison tr").first).to_contain_text(top["label"])
        page.locator("#results-filter").fill("no such move 45673")
        expect(page.locator("#comparison tr")).to_have_count(0)
        expect(page.locator("#range-label")).to_contain_text("No matching")
        with page.expect_download() as export:
            page.locator("#table-export").click()
        with export.value.path().open(encoding="utf-8-sig", newline="") as f:
            exported=list(csv.DictReader(f))
        assert [r["action"] for r in exported] == [row["label"] for row in raw["actions"]]
        page.locator("#results-filter").fill("")
        expect(page.locator("#comparison tr")).to_have_count(12)
        expect(page.locator("#prev-page")).to_be_disabled()
        assert not errors, errors
        browser.close()
    print("Verified search, ordered result pages, same-tab resume, single-attempt history, and responsive results at five widths.")

if __name__ == "__main__":
    main()
