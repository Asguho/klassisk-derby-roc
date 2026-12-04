"""Check compiled entry points against hand calculations, including the adverse jockey decision."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path
from fractions import Fraction

ROOT = Path(__file__).resolve().parents[1]
BIN = Path(sys.argv[1]).resolve()


def run(*args):
    return json.loads(subprocess.check_output([BIN, *args], cwd=ROOT))


def changed(command, fixture, replace, new):
    with tempfile.NamedTemporaryFile(mode='w', suffix='.txt') as file:
        s = (ROOT/'data'/fixture).read_text()
        assert replace in s
        file.write(s.replace(replace, new))
        file.flush()
        return run(command, file.name)


opens = run('openings')
assert len({(tuple(x['horses']), x['first']) for x in opens['states']}) == opens['denominator'] == 180
assert [x['entry_fee'] for x in run('programme')] == [200,200,200,500,200,1000,1000,1500,1000,2000]
score = run('settle', '100000','90000','120000','400000','2','1','0')
assert score['wealth_sixths'] == [460000*6,130000*6,120000*6]
jockey = run('finale','data/jockey.final')
assert jockey['root_action'] == 'accept-fall'
a,b = jockey['alternatives']
assert list(map(int,a['expected_wealth_kr_numerators'])) == [x*6 for x in [239000,106000,154000]]
assert list(map(int,b['expected_wealth_kr_numerators'])) == [x*6 for x in [116000,14000,169000]]
assert a['win_lower_numerators'] == a['win_upper_numerators'] == ['6','0','0']
assert b['win_lower_numerators'] == b['win_upper_numerators'] == ['0','0','6']
assert changed('finale','jockey.final','seat 0 0 1 0 1','seat 0 0 0 0 1')['root_action'] == 'ignore-fall'
tip = run('financial','data/tip.financial')
den = int(tip['denominator'])
assert tip['win_upper_numerators'] == tip['win_lower_numerators']
assert list(map(int,tip['win_lower_numerators'])) == [den*2//3,den//3,0]
assert list(map(int,tip['expected_wealth_lower_kr_numerators'])) == [x*den for x in (112000,106000,29000)]
f = run('play','data/three-stables.game')
assert f == run('replay','data/three-stables.game') and f['status'] == 'sampled-terminal'
assert f['completed_races'] == 10 and f['unmarked_odds'] == 0
race7 = next(h for h in f['history'] if h.get('race') == 7 and h.get('winner') == 'Caruso')
assert race7['odds'] == 0 and not race7['odds_assumed']
complete = changed('play','three-stables.game','0 strict','0 2')
alternate7 = next(h for h in complete['history'] if h.get('race') == 7 and h.get('winner') == 'Caruso')
assert alternate7['odds'] == 2 and alternate7['odds_assumed']
assert complete['completed_races'] == 10 and sum(complete['utility_sixths']) == 6
print('Opening configurations, programme, settlement, star-jockey counterfactual, red/blue financial suffix and ten-race replay verified.')

# A full red fee, paid in order, and an operating-profit card swap the
# championship winner. Enumerate the two equally likely unseen red cards.
def ratios(report, key):
    return [Fraction(int(n), int(report['denominator'])) for n in report[key]]

branch_file = ROOT / 'data/default-branch.financial'
mixed = run('financial', branch_file)
assert mixed['status'] == 'exact-conditional'
fixture, _ = branch_file.read_text().rsplit('---\n', 1)
expected = {
    1: ([0, 0, 1], [-71000, -100000, 6000]),
    16: ([0, 1, 0], [-71000, -5000, -61000]),
}
for card, (win, wealth) in expected.items():
    known = ' '.join(str(i) for i in range(1, 31) if i != card)
    with tempfile.NamedTemporaryFile(mode='w', suffix='.financial') as one:
        one.write(f'{fixture}---\n{card}\n{known}\n')
        one.flush()
        value = run('financial', one.name)
    assert ratios(value, 'win_lower_numerators') == ratios(value, 'win_upper_numerators') == win
    assert ratios(value, 'expected_wealth_lower_kr_numerators') == ratios(value, 'expected_wealth_upper_kr_numerators') == wealth
assert ratios(mixed, 'win_lower_numerators') == ratios(mixed, 'win_upper_numerators') == [0, Fraction(1, 2), Fraction(1, 2)]
assert ratios(mixed, 'expected_wealth_lower_kr_numerators') == ratios(mixed, 'expected_wealth_upper_kr_numerators') == [-71000, -52500, -27500]
word = run('certify', branch_file)
assert int(word['covered_permutations']) == int(word['total_permutations']) == 2
assert ratios(word, 'win_lower_numerators') == ratios(word, 'win_upper_numerators') == ratios(mixed, 'win_lower_numerators')
real = run('played-final', ROOT / 'data/reached-after-default.game')
assert 'RedCard(28)' in real['observed_final_events'] and real['checkpoint']['seats'][2]['eliminated']
big = real['exact_check']
assert big['status'] == real['solution']['status'] == 'exact-conditional'
assert ratios(big, 'win_numerators') == ratios(real['solution'], 'win_lower_numerators') == [Fraction(628, 15015), Fraction(14387, 15015), 0]
assert ratios(big, 'expected_wealth_kr_numerators') == ratios(real['solution'], 'expected_wealth_upper_kr_numerators') == [Fraction(-1032100, 273), Fraction(408576550, 3003), -83000]
print('Mid-race default branches, permutation certificates and a replay-reached post-default championship suffix verified.')
