"""Solve the same chronological checkpoint under each supported integer payout."""
import csv
import json
import subprocess
import sys
import tempfile
from fractions import Fraction
from pathlib import Path

root = Path(__file__).resolve().parents[1]
exe = Path(sys.argv[1]).resolve()
output = Path(sys.argv[2]) if len(sys.argv)>2 else root/"benchmarks/reached-thresholds.csv"
base = (root/"data/played-final.game").read_text().replace(" verify","")
with tempfile.TemporaryDirectory() as tmp, output.open("w") as stream:
    p = Path(tmp)/"current.game"
    w = csv.writer(stream,lineterminator="\n")
    w.writerow(["gross","action","status","seat2_lower","seat2_upper","nodes"])
    origin = None
    for odds in range(101):
        p.write_text(base.replace("0 strict",f"0 {odds}"))
        x = json.loads(subprocess.check_output([exe,"played-final",p]))
        observed = [x["opening_through_entry"],x["observed_final_events"],x["checkpoint"]]
        if origin is None:
            origin = observed
        assert origin == observed
        s = x["solution"]
        den = int(s["denominator"])
        lo = Fraction(int(s["win_lower_numerators"][2]),den)
        hi = Fraction(int(s["win_upper_numerators"][2]),den)
        w.writerow([odds,s["root_action"],s["status"],lo,hi,s["visited"]])
