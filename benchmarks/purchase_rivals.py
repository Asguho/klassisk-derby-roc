"""Replay exact cancelled-final purchase, pass and buyer-order counterfactuals."""
import argparse
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
CASES = {
    "bond": ("purchase-rival-bond.txt", "bond 25000", [28500,25000,1000], [26000,27500,1000], 165),
    "horse": ("purchase-rival-horse-scheduled.txt", "Cassiopeja", [100000,99500,83500], [100000,102000,83500], 161),
    "no-coupon horse": ("purchase-rival-horse.txt", "Cassiopeja", [68500,67500,1000], [68500,70000,1000], 169)
}


def study(binary, output):
    records = []
    with TemporaryDirectory() as tmp:
        f = Path(tmp)/"position.txt"

        def solve(source, label, wealth=None):
            f.write_text(source)
            r = json.loads(subprocess.check_output([binary, "cancelled", f]))
            assert r["status"] == "exact_conditional_management" and r["lower"] == r["upper"]
            if wealth is not None: assert r["wealth_sixths"] == [6*x for x in wealth]
            records.append(dict(case=label, line=r["principal_variation"], utility_sixths=r["lower"],
                                wealth_sixths=r["wealth_sixths"], nodes=r["nodes"], terminals=r["terminal_states"]))
            return r

        for case, (name, target, win, lost, count) in CASES.items():
            source = (ROOT/"data"/name).read_text()
            solve(source, case, win)
            solve(source.replace("order 0 1 2", "order 1 2"), case+" after first manager passes", lost)
            solve(source.replace("order 0 1 2", "order 1 2 0"), case+" rotated", lost)
            f.write_text(source)
            table = json.loads(subprocess.check_output([binary,"actions",f]))
            assert table["status"] == "exact-conditional" and table["legal_action_count"] == count
            winning = [a for a in table["actions"] if a["win_probability"] == 1]
            assert len(winning) == 3 and all("buy "+target in a["label"] for a in winning)
            assert all(a["win_probability"] in (0,1) for a in table["actions"])
            records.append(dict(case=case+" action table", count=count, winning=[
                {"plan":a["label"],"own_wealth":a["expected_final_wealth_kr"]} for a in winning]))
            if case == "bond":
                solve(source.replace("grouped scheduled","grouped none"), "bond, no coupons", [26000,25000,1000])

        toto=(ROOT/"data/cancelled-management.txt").read_text()
        r=solve(toto, "three managers, Toto")
        assert r["wealth_sixths"] == [236000,206000,198800]
        r=solve(toto.replace("order 0 1 2","order 1 2"), "Toto after first manager passes")
        assert r["wealth_sixths"] == [132000,276000,268800]
        one=(ROOT/"data/cancelled-share-contest.txt").read_text()
        solve(one, "last manager, Toto", [7700,7700,9600])
        stress=(ROOT/"data/purchase-rival-private-bank.txt").read_text()
        solve(stress,"private-bank interest disappears", [65500,70000,61000])
    output.write_text(json.dumps(records, indent=2)+"\n")


if __name__ == "__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--binary",type=Path,default=ROOT/"derby")
    p.add_argument("--output",type=Path,default=ROOT/"benchmarks/purchase-rivals.json")
    args=p.parse_args()
    study(args.binary.resolve(), args.output)
