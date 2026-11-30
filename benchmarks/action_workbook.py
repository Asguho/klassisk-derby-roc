"""Present the Roc action CSVs in a sortable workbook; requires xlsxwriter."""
import argparse
import ast
import csv
from pathlib import Path

import xlsxwriter

CASES = [
    ("Opening entry", "opening", "opening-entry-analysis.training"),
    ("Movement order", "horse-order", "played-final.game"),
    ("Management", "management", "management-advice.txt"),
    ("Betting", "betting", "opening-betting-actions.game"),
]
COLUMNS = [
    ("ID", "id", 7), ("Legal move", "label", 66),
    ("Win chance", "win_probability", 15), ("Win lower", "win_lower", 15),
    ("Win upper", "win_upper", 15), ("Change (pp)", "delta_pp", 17),
    ("Change lower (pp)", "delta_lower_pp", 21), ("Change upper (pp)", "delta_upper_pp", 21),
    ("Expected wealth (kr.)", "expected_final_wealth_kr", 23),
]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("csv_directory", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
with xlsxwriter.Workbook(str(args.output), {"strings_to_formulas": False, "strings_to_urls": False}) as wb:
    title = wb.add_format({"bold": True, "font_size": 16, "font_color": "#FFFFFF", "bg_color": "#164638", "valign": "vcenter"})
    note = wb.add_format({"font_color": "#21463A", "bg_color": "#E7F1E8", "valign": "vcenter"})
    headers = wb.add_format({"bold": True, "font_color": "#FFFFFF", "bg_color": "#326352", "valign": "vcenter"})
    formats = [None, None] + [wb.add_format({"num_format":"0.00%"})] * 3 + [
        wb.add_format({"num_format":'+0.00;-0.00;0.00'})] * 3 + [wb.add_format({"num_format":"#,##0.00"})]
    for name, slug, source in CASES:
        with (args.csv_directory / f"derby-{slug}-actions.csv").open(newline="", encoding="utf-8") as f:
            rows = list(csv.DictReader(f))
        r = rows[0]
        baseline = next(item["label"] for item in rows if item["id"] == r["reference_id"])
        sheet = wb.add_worksheet(name)
        sheet.hide_gridlines(2)
        sheet.merge_range("A1:I1", f"Race {r['race']}  ·  {name}  ·  Seat {r['seat']}", title)
        sheet.set_row(0, 33)
        model = ("Exact conditional values under public sequential choices." if not r["samples_per_action"] else
                 f"{r['samples_per_action']} paired simulations per move. Policies by seat: {', '.join(ast.literal_eval(r['policies']))}. Bounds are simultaneous 95% intervals.")
        lines = [
            model,
            f"Change compares each move with “{baseline}”. Values are percentage points. Tied winners share the win.",
            f"{len(rows)} legal moves. File in release: data/{source}",
        ]
        for line_no, line in enumerate(lines, 1):
            sheet.merge_range(line_no, 0, line_no, 8, line, note)
            sheet.set_row(line_no, 20)
        for col, (label, _, width) in enumerate(COLUMNS):
            sheet.set_column(col, col, width)
            sheet.write(5, col, label, headers)
        sheet.set_row(5, 25)
        for num, item in enumerate(rows, 6):
            for col, (_, key, _) in enumerate(COLUMNS):
                raw = item[key]
                if key == "label":
                    sheet.write_string(num, col, raw)
                elif raw:
                    sheet.write_number(num, col, float(raw), formats[col])
        sheet.autofilter(5, 0, 5 + len(rows), 8)
        sheet.freeze_panes(6, 2)
