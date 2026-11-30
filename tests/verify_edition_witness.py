"""Cross-check two reached terminal payoffs against replay and manual arithmetic."""
import argparse
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def json_run(*args):
    return json.loads(subprocess.check_output(args, text=True))


def vector(row):
    return [row[f"p{i}"] for i in range(3)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("witness", type=Path, help="Compiled EditionWitness application")
    parser.add_argument("game", type=Path, help="Compiled Main application")
    args = parser.parse_args()
    project = Path(__file__).resolve().parents[1]
    for mode, name in (("cancel", "cancellation"), ("estate", "estate")):
        fixture = project / "data" / f"edition-{name}.game"
        actual = json_run(args.witness.resolve(), mode, fixture)
        assert actual == json.loads((project / "benchmarks" / f"edition_{name}.json").read_text())
        played = json_run(args.game.resolve(), "play", fixture)
        assert played["status"] == "sampled-terminal" and played["eliminated_seats"] == []
        outcomes = [event for event in played["history"] if "result" in event]
        assert [e["race"] for e in outcomes] == list(range(1, 11))
        if mode == "cancel":
            assert [e["winner"] for e in outcomes[:9]] == [
                "Tristan", "Figaro", "Orkan", "Rapid", "Comet", "Comet", "Caruso", "Whispering", "Isolde"
            ]
            assert outcomes[-1] == {"race": 10, "result": "cancelled", "entries": [6]}
            assert actual["prior_identical_cancellations"] == []
            assert [b["debt"] for b in actual["balances"]] == [40000, 18000, 24000]
            assert all(b["shares"] == 0 for b in actual["balances"])
            assert actual["pot"] == played["final_toto"] == 130000
            base = vector(actual["no_income"]["wealth_sixths"])
            assert base == [60000, -13800, 56400]
            # These three interest rows are independently read from the physical board.
            adjusted = [v - 6 * charge for v, charge in zip(base, [5000, 2000, 3000])]
            assert adjusted == vector(actual["scheduled"]["wealth_sixths"]) == played["wealth_sixths"]
            assert vector(actual["scheduled"]["utility_sixths"]) == [0, 0, 6]
            assert vector(actual["no_income"]["utility_sixths"]) == [6, 0, 0]
            with TemporaryDirectory() as scratch:
                for clause, score in [("scheduled", "scheduled"), ("none", "no_income")]:
                    alternative = Path(scratch) / "cancel.game"
                    alternative.write_text(fixture.read_text() + f"\ncancel-income {clause}\n")
                    replay = json_run(args.game.resolve(), "play", alternative)
                    assert replay["cancel_income"] == clause
                    assert replay["wealth_sixths"] == vector(actual[score]["wealth_sixths"])
                    assert replay["utility_sixths"] == vector(actual[score]["utility_sixths"])
                    assert replay["history"] == played["history"]
                    # Last decision belongs to seat 2, facing Rapid's single entry.
                    prefix = fixture.read_text().replace("choose 10 entry 2 0\n", "")
                    alternative.write_text(f"registration 2\n{prefix}cancel-income {clause}\n")
                    advice = json_run(args.game.resolve(), "entry-advice", alternative)
                    assert advice["cancel_income"] == clause
                    assert advice["guaranteed_cancellation_options"] == [[]]
                    assert advice["withdrawal_certifies_unique_win"] == (clause == "scheduled")
                    assert advice["both_income_rules_certify_win"] is False

        else:
            assert all(e["result"] == "finished" for e in outcomes)
            net = played["wealth_sixths"]
            assert net == vector(actual["net"]["wealth_sixths"]) == [266400, 112800, -225600]
            assert actual["debt"] == [18000, 90000, 100000]
            assert [v + 6 * d for v, d in zip(net, actual["debt"])] == vector(actual["gross_sixths"])
            assert vector(actual["gross_utility_sixths"]) == [0, 6, 0] and played["utility_sixths"] == [6, 0, 0]
        print(f"Verified {name} from the opening through race ten")


if __name__ == "__main__":
    main()
