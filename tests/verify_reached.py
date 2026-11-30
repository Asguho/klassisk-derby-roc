"""Verify replay-derived public states, rational values and conditional choice bounds."""
from fractions import Fraction
from pathlib import Path
import json
import subprocess
import sys
import tempfile
import re

root = Path(__file__).resolve().parents[1]
exe = Path(sys.argv[1]).resolve()

def run(cmd, path):
    return json.loads(subprocess.check_output([exe, cmd, str(path)], cwd=root))

def fractions(result, key):
    return [Fraction(int(n), int(result["denominator"])) for n in result[key]]

exact_cases = [("played-exact", [0, Fraction(7457,8580),Fraction(1123,8580)]),
               ("played-ninths", [Fraction(8,9), Fraction(1,9), 0])]
for name,expected in exact_cases:
    file = root/"data"/(name+".game")
    x = run("advise", file)
    grid, big = x["solution"], x["exact_check"]
    assert x["checkpoint"]["phase"] == "Blue(Stretch)" and x["checkpoint"]["blue_unknown"]
    assert big["status"] == grid["status"] == "exact-conditional"
    assert expected == fractions(big, "win_numerators") == fractions(grid, "win_lower_numerators")
    assert expected == fractions(grid, "win_upper_numerators")
    assert fractions(big, "expected_wealth_kr_numerators") == fractions(grid, "expected_wealth_lower_kr_numerators")
    # A checkpoint immediately after each whole realized race reproduces
    # the terminal game score with a fresh recomputation of terminal payments.
    with tempfile.TemporaryDirectory() as temp:
        p = Path(temp)/"g"
        game = file.read_text().split("\n",1)[1]
        p.write_text(game)
        full = run("play",p)
        p.write_text("checkpoint 10000 0 1\n"+game)
        marker = subprocess.run([exe,"played-final",p],capture_output=True,text=True)
        match = re.search(r"ended at step (\d+)", marker.stderr)
        assert match and marker.returncode
        p.write_text(f"checkpoint {match[1]} 0 1 verify\n"+game)
        last = run("played-final",p)["exact_check"]
        assert fractions(last,"win_numerators") == [Fraction(n,6) for n in full["utility_sixths"]]
        assert fractions(last,"expected_wealth_kr_numerators") == [Fraction(n,6) for n in full["wealth_sixths"]]
pair = run("played-final",root/"data/played-final.game")
assert [z['horse'] for z in pair['checkpoint']['positions']] == ['Caruso','Tristan']
assert pair['checkpoint']['pending'] == 'ChooseOrder(2)' and pair['solution']['root_action'] == 'HorseOrder(True)'
keep,swap = pair['alternatives']
assert fractions(swap['solution'],'win_lower_numerators')[2] - fractions(keep['solution'],'win_upper_numerators')[2] > Fraction(597,1000)
assert pair['exact_check']['status'] == 'exact-conditional'
assert fractions(pair['exact_check'], 'win_numerators') == [Fraction(449,14560), 0, Fraction(14111,14560)]
assert fractions(keep['solution'],'win_lower_numerators')[2] == fractions(keep['solution'],'win_upper_numerators')[2] == Fraction(4291,18720)
assert fractions(swap['solution'],'win_lower_numerators')[2] == fractions(swap['solution'],'win_upper_numerators')[2] == Fraction(14111,14560)
print("Three reachable played-race checkpoints, two exact rational vectors, two complete settlement replays and exact values for both horse orders verified.")

with tempfile.TemporaryDirectory() as temp:
    p = Path(temp)/"rules.game"
    base = (root/"data/missing-runner.game").read_text()
    common = None
    for multiplier in ["strict", "2", "20"]:
        p.write_text(base.replace("0 strict", f"0 {multiplier}"))
        game = run("played-final", p)
        observed = (game["checkpoint"], game["observed_final_events"], game["opening_through_entry"])
        assert common is None or common == observed
        common = observed
        exact = game["exact_check"]
        assert exact["status"] == "exact-conditional" and exact["root_action"] == "RedChoice(Pass)"
        assert fractions(exact, "win_numerators") == [0, 1, 0]
        refusal, offer = [a["solution"] for a in game["alternatives"]]
        for action in (refusal, offer):
            assert fractions(action, "win_lower_numerators") == fractions(action, "win_upper_numerators") == [0, 1, 0]
        advantage = fractions(refusal, "expected_wealth_lower_kr_numerators")[1] - fractions(offer, "expected_wealth_upper_kr_numerators")[1]
        assert advantage == Fraction(728200, 819)
print("Sole-finisher payout verified across strict and two unmarked-field profiles. Passing the tip gains exactly 728200/819 kr. in expectation.")

entry = run("entry-advice",root/"data/entry-registration.game")
assert entry["withdrawal_certifies_unique_win"] and entry["both_income_rules_certify_win"]
assert entry["guaranteed_cancellation_options"] == [[]] and entry["entry_options"] == [[],[1]]
b = run("play",root/"data/entry-win-strict.game")
assert b["utility_sixths"] == [0,0,6] and b["history"][-1]["result"]=="cancelled"
with tempfile.TemporaryDirectory() as tmp:
    file=Path(tmp)/"baseline"
    file.write_text((root/"data/entry-win-strict.game").read_text().replace("protect-lead","finish-aware"))
    old=run("play",file)
    assert old["history"][-1]["winner"] == "Caruso" and old["utility_sixths"] == [0,6,0]
print("A reachable race-ten registration guarantees a unique game win under both cancellation-income conventions.")
