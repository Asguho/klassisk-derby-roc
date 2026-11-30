"""Exercise the public simulate/replay/bound entry points on a hand-solvable suffix."""
import json
import subprocess
from pathlib import Path

project = Path(__file__).resolve().parents[1]


def run(mode, sample):
    return json.loads(subprocess.check_output([str(project / "derby"), mode, str(project / "data" / sample)], cwd=project))


trace = run("replay", "figaro.match")
assert trace == run("replay", "figaro.match")
events = trace["events"]
assert events[0]["fields_before"] == [0, 0, 0]
assert all(e["fields_after"] == f["fields_before"] for e, f in zip(events, events[1:]))
assert trace["outcome"]["round"] == events[-1]["round"]
for types, count in [({"chance"}, 30), ({"field-galop", "finish-galop"}, 20)]:
    draws = [e["physical_card"] for e in events if e["event"] in types]
    assert draws and all(1 <= n <= count for n in draws)
    assert len(set(draws[:count])) == len(draws[:count])

exact = run("bound", "half-finish.suffix")
assert exact["status"] == "exact-conditional" and exact["unresolved"] == "0"
assert sorted((r["event"].split("|")[1].split("@")[0], int(r["weight"])) for r in exact["terminal"]) == [
    ("Caruso", 1), ("Figaro", 1)]
sample = run("simulate", "half-finish.match")
rows = {r["outcome"]["winner"]: r for r in sample["joint"]}
assert set(rows) == {"Figaro", "Caruso"}
assert rows["Figaro"]["outcome"]["gross_odds"] == 20 and rows["Caruso"]["outcome"]["gross_odds"] == 10
assert rows["Figaro"]["count"] + rows["Caruso"]["count"] == sample["samples"]
# Reproducible fixed seed. Discrepancy is about 0.83 standard errors.
assert rows["Figaro"]["count"] == 15072
print("Replay, physical draws and exact two-branch race kernel agree.")
