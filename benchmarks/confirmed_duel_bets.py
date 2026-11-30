"""Revalue the 20 archived two-year-old track kernels under the two zero rulings."""
import json
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

from duel_betting import ROOT, check, extract, fixture

sys.path.insert(0, str(ROOT / "tests"))
from verify_duel_betting import oracle

def main(binary):
    records = []
    with TemporaryDirectory() as temp:
        case = Path(temp) / "equal-wealth.bets"
        for path in sorted((ROOT / "benchmarks/duels").glob("*-joint600000.json")):
            packet = json.loads(path.read_text())
            order = packet["order"]
            cells = extract(packet)
            odds, cash, wealth, awards = [0, 0], [1800]*3, [100000]*3, [0]*3
            case.write_text(fixture(order, cells, odds, cash, wealth, awards))
            result = json.loads(subprocess.check_output([binary, "duel-bets", case]))
            row = dict(order=order, odds=odds, cash=cash, wealth=wealth,
                       exposure=awards, result=result)
            check(cells, row)
            oracle(row)
            records.append(row)
    assert len(records) == 20
    print(json.dumps(records, indent=2))

if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
