#!/usr/bin/env python3
"""Check actual CSV downloads from the standalone practice page in headless Chromium."""

import argparse
import csv
import io
import json
import shutil
import tempfile
from fractions import Fraction
from pathlib import Path

from playwright.sync_api import expect, sync_playwright

TEXT_COLUMNS = [
    "id",
    "action",
    "seat",
    "status",
    "reference",
    "win_chance",
    "delta_vs_reference_pp",
    "expected_wealth_kr",
    "win_exact",
    "delta_exact_pp",
]


def act_and_download(page, folder):
    page.locator("#options input").first.check()
    page.locator("#check").click()
    with page.expect_download() as event:
        page.locator("#table-export").click()
    assert event.value.suggested_filename == "derby-action-table.csv"
    target = folder / "download.csv"
    event.value.save_as(target)
    buf = target.read_bytes()
    assert buf.startswith(b"\xef\xbb\xbf") and b"\r\n" in buf
    reader = csv.DictReader(io.StringIO(buf.decode("utf-8-sig"), newline=""))
    assert reader.fieldnames[: len(TEXT_COLUMNS)] == TEXT_COLUMNS
    return list(reader)


def import_case(page, table):
    data = json.dumps(table, ensure_ascii=False).encode()
    page.locator("#file").set_input_files(
        {"name": "case.json", "mimeType": "application/json", "buffer": data}
    )
    expect(page.locator("#title")).to_have_text(table["practice"]["title"])


def check_ratio(row, low, high, key, interval, denominator, multiplier=1):
    if low is None:
        assert all(row[col] == "" for col in (key, *interval))
        return
    lo, hi = (
        Fraction(multiplier * int(low), denominator),
        Fraction(multiplier * int(high), denominator),
    )
    # Decimal endpoints are conservative and have at least 17 significant digits even
    # for a single quantum of mass. Exact integer pairs handle recurring decimals.
    tol = Fraction(1, 10 ** (len(str(denominator)) + 17))
    assert 0 <= lo - Fraction(row[interval[0]]) < tol
    assert 0 <= Fraction(row[interval[1]]) - hi < tol
    if lo == hi:
        assert abs(Fraction(row[key]) - lo) <= tol / 2
    else:
        assert row[key] == ""


def compare_exact(table, rows):
    den, wd = int(table["win_denominator"]), int(table["wealth_denominator"])
    ref = next(r for r in table["actions"] if r["id"] == table["reference_id"])
    assert len(rows) == table["legal_action_count"]
    for src, row in zip(table["actions"], rows):
        assert int(row["id"]) == src["id"] and int(row["seat"]) == table["seat"]
        assert row["win_denominator"] == str(den) and row["wealth_denominator"] == str(
            wd
        )
        for field in (
            "win_lower_numerator",
            "win_upper_numerator",
            "wealth_lower_numerator",
            "wealth_upper_numerator",
        ):
            assert row[field] == (src[field] if src[field] is not None else "")
        lo, hi = int(src["win_lower_numerator"]), int(src["win_upper_numerator"])
        diffs = (
            (0, 0)
            if src is ref
            else (
                lo - int(ref["win_upper_numerator"]),
                hi - int(ref["win_lower_numerator"]),
            )
        )
        assert (
            tuple(
                int(row[col])
                for col in ("delta_lower_numerator", "delta_upper_numerator")
            )
            == diffs
        )
        check_ratio(row, lo, hi, "win_probability", ("win_lower", "win_upper"), den)
        check_ratio(
            row, *diffs, "delta_pp", ("delta_lower_pp", "delta_upper_pp"), den, 100
        )
        check_ratio(
            row,
            src["wealth_lower_numerator"],
            src["wealth_upper_numerator"],
            "expected_final_wealth_kr",
            ("wealth_lower_kr", "wealth_upper_kr"),
            wd,
        )
        assert row["source"] == table["practice"].get("source", "")
        assert row["samples_per_action"] == row["analysis_seed"] == ""


def check_sampled(table, rows):
    assert len(rows) == len(table["actions"])
    for src, row in zip(table["actions"], rows):
        for k in ("win_probability", "delta_pp", "expected_final_wealth_kr"):
            if src[k] is None:
                assert row[k] == ""
            else:
                assert float(row[k]) == src[k]
        for k, vals in [
            ("win_interval", ("win_lower", "win_upper")),
            ("delta_interval_pp", ("delta_lower_pp", "delta_upper_pp")),
        ]:
            assert [float(row[v]) for v in vals] == src[k]
        assert all(
            row[k] == ""
            for k in (
                "win_denominator",
                "wealth_denominator",
                "wealth_lower_kr",
                "wealth_upper_kr",
                "delta_lower_numerator",
            )
        )
        assert int(row["reference_id"]) == table["reference_id"]
        assert row["analysis_seed"] == str(table["analysis_seed"])
        assert int(row["samples_per_action"]) == table["paired_trials_per_action"]
        assert (
            json.loads(row["continuation_policies"]) == table["continuation_policies"]
        )
        assert float(row["simultaneous_confidence"]) == table["simultaneous_confidence"]
        assert int(row["unresolved_trials"]) == src["unresolved"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("html", type=Path)
    parser.add_argument(
        "--chromium",
        default=shutil.which("chromium"),
        help="path to Chromium; default uses PATH or Playwright",
    )
    args = parser.parse_args()
    url = "http://127.0.0.1/derby-practice.html"
    with sync_playwright() as pw, tempfile.TemporaryDirectory() as tmp:
        browser = pw.chromium.launch(
            executable_path=args.chromium,
            args=["--no-sandbox", "--disable-dev-shm-usage"],
        )
        page = browser.new_page()
        page.route(
            url,
            lambda route: route.fulfill(
                content_type="text/html;charset=utf-8", body=args.html.read_text()
            ),
        )
        errors = []
        page.on("pageerror", lambda err: errors.append(str(err)))
        page.goto(url)
        cases = json.loads(page.locator("#cases").text_content())
        original = cases[0]
        rows = act_and_download(page, Path(tmp))
        compare_exact(original, rows)
        assert rows[1]["delta_vs_reference_pp"].endswith("73.99 pp")
        assert Fraction(rows[1]["win_lower_numerator"]) / int(
            rows[1]["win_denominator"]
        ) == Fraction(14111, 14560)

        exact = json.loads(json.dumps(original))
        exact.update(
            status="bounded-conditional",
            win_denominator=str(10**73 + 3),
            wealth_denominator="13",
            recommended_id=None,
        )
        exact["practice"] = {"title": "Bounded values"}
        first, second = exact["actions"]
        first.update(
            win_lower_numerator="1",
            win_upper_numerator=str(10**73),
            wealth_lower_numerator=None,
            wealth_upper_numerator=None,
        )
        second.update(
            label='=tag, "horse"\nsecond line',
            win_lower_numerator="0",
            win_upper_numerator="0",
            wealth_lower_numerator="-4",
            wealth_upper_numerator="-2",
        )
        import_case(page, exact)
        rows = act_and_download(page, Path(tmp))
        compare_exact(exact, rows)
        assert (
            rows[1]["action"] == "'" + second["label"]
            and rows[1]["recommended_id"] == ""
        )
        assert (
            Fraction(rows[0]["win_lower"]) > 0
            and Fraction(rows[1]["delta_upper_pp"]) < 0
        )

        # Exercise the bundled estimate and then a sampled row with missing paths.
        idx = next(
            i for i, c in enumerate(cases) if c["status"] == "estimated-fixed-policy"
        )
        page.locator("#selector").select_option(str(idx), force=True)
        check_sampled(cases[idx], act_and_download(page, Path(tmp)))
        sample = json.loads(json.dumps(cases[idx]))
        sample["practice"] = {"title": "Partial sample"}
        sample["analysis_seed"] = "18446744073709551615"
        sample["actions"][0].update(
            win_probability=0.12345678901234568,
            win_interval=[0.0000123456789012345, 0.9000000000000001],
            expected_final_wealth_kr=-12345.67890123456,
        )
        sample["actions"][1].update(
            win_probability=None,
            win_interval=[0.12345678901234568, 0.9999999999999999],
            delta_pp=None,
            delta_interval_pp=[-27.1234567890123, 44.123456789012345],
            expected_final_wealth_kr=None,
            unresolved=1,
        )
        import_case(page, sample)
        check_sampled(sample, act_and_download(page, Path(tmp)))
        assert errors == [], errors
        browser.close()
    print(
        "Verified four browser downloads: original exact and sampled positions, 74-digit interval denominator, bounded wealth, negative numeric values, unknowns, metadata, CSV quoting and label escaping."
    )


if __name__ == "__main__":
    main()
