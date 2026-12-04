#!/usr/bin/env python3
"""Independent small-game oracle. Give an already-compiled Derby CLI as argv[1]."""
import itertools
import json
import random
import subprocess
import sys
import tempfile
from pathlib import Path

CHIPS = (100, 200, 500, 1000)
SEED = 20231109

def legal(colors, cash):
    return [b for b in itertools.product(range(-1, colors), repeat=4)
            if sum(v for v, dest in zip(CHIPS, b) if dest >= 0) <= cash]

def returns(bet, outcome):
    _, winner, odds, *_ = outcome
    if winner == -1:
        return 0
    return sum((odds * (dest == winner) - 1) * chip
               for dest, chip in zip(bet, CHIPS) if dest != -1)

def oracle(rows, budgets, colors, scale):
    actions = [legal(colors, cash) for cash in budgets]
    tables = {}
    for a, b, c in itertools.product(*actions):
        profile = (a, b, c)
        utilities = [0, 0, 0]
        wealths = [0, 0, 0]
        for row in rows:
            mass = row[0]
            w = [row[3+i] + scale * returns(bet, row) for i,bet in enumerate(profile)]
            top = max(w)
            winners = w.count(top)
            for i in range(3):
                wealths[i] += mass * w[i]
                if w[i] == top:
                    utilities[i] += (6 // winners) * mass
        tables[profile] = tuple(zip(utilities, wealths))
    # Different implementation: group payoff table by rivals and take max,
    # then compute all intersections independently of the sequential recursion.
    responses = [{} for _ in range(3)]
    for profile, v in tables.items():
        for seat in range(3):
            rival = profile[:seat] + profile[seat+1:]
            responses[seat][rival] = max(responses[seat].get(rival, (-1, 0)), v[seat])
    pure = {p for p, v in tables.items() if all(
        v[i] == responses[i][p[:i]+p[i+1:]] for i in range(3))}
    def recurse(history):
        seat = len(history)
        if seat == 3:
            return history
        children = (recurse(history+(bet,)) for bet in actions[seat])
        return max(children, key=lambda p: tables[p][seat])
    roots = [recurse((bet,)) for bet in actions[0]]
    roots.sort(key=lambda p: tables[p][0], reverse=True)
    return tables, roots[:4], pure

def run(cli, path, mode, budgets, colors, rows, scale):
    label = mode + (' sixths' if scale == 6 else '')
    path.write_text('\n'.join([label, ' '.join(map(str,budgets)), str(colors)] +
                              [' '.join(map(str,row)) for row in rows])+'\n')
    return json.loads(subprocess.check_output([cli,'advise',path],text=True))

def verify_profile(row, p, payoff):
    assert tuple(map(tuple,row['chips'])) == p
    assert list(zip(row['win_numerators'],row['wealth_numerators'])) == list(payoff)

def main():
    engine = sys.argv[1]
    rng = random.Random(SEED)
    pure_counts = []
    total = 0
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp)/'kernel.txt'
        for case in range(48):
            scale = [1,6][case%2]
            colors = rng.randint(1,3)
            budgets = [rng.choice([0,99,100,199,200,300,500]) for _ in range(3)]
            rows = []
            for _ in range(rng.randint(1,6)):
                winner = rng.randrange(-1,colors)
                odds = 0 if winner < 0 else rng.choice([2,3,4,5,10,20])
                rows.append((rng.randint(1,11),winner,odds,*[rng.choice([-1,0,1,2,3])*100*scale+rng.choice([0,0,0,1]) for _ in range(3)]))
            if case % 4 == 0:
                mass0, color0, odds0, *wealth0 = rows[0]
                rows.append((mass0+1,color0,odds0,*[x+73*scale for x in wealth0]))
            tables, ranks, pure = oracle(rows,budgets,colors,scale)
            total += len(tables)
            pure_counts.append(len(pure))
            mass = sum(row[0] for row in rows)
            for mode in ['sequential','sequential-raw','simultaneous-pure','best-response','simultaneous-mixed=12']:
                result = run(engine,path,mode,budgets,colors,rows,scale)
                if mode.startswith('simultaneous-mixed'):
                    n = result['mix_denominator']
                    assert result['win_denominator'] == mass*6*n**3
                    assert result['wealth_denominator'] == mass*scale*n
                    weights = [{tuple(x['chips']):x['count'] for x in seat} for seat in result['seat_mixtures']]
                    assert all(sum(w.values()) == n for w in weights)
                    mixed = [0]*3
                    money = [0]*3
                    responses = [{} for _ in range(3)]
                    for p, vp in tables.items():
                        f = [w.get(b,0) for w,b in zip(weights,p)]
                        for i in range(3):
                            other = f[(i+1)%3]*f[(i+2)%3]
                            gain,ev = responses[i].get(p[i],(0,0))
                            responses[i][p[i]] = (gain+vp[i][0]*other,ev+vp[i][1]*other)
                            mixed[i] += vp[i][0]*other*f[i]
                            money[i] += vp[i][1]*other*f[i]
                    assert result['win_numerators'] == mixed
                    assert [e*n*n for e in result['wealth_numerators']] == money
                    for i in range(3):
                        best = max(responses[i].values())
                        assert responses[i][tuple(result['best_response_chips'][i])] == best
                        regret = best[0]*n-mixed[i]
                        assert regret == result['unilateral_win_gain_numerators'][i]
                        diff = best[1]*n-money[i] if regret == 0 else 0
                        assert diff == result['tie_wealth_gain_numerators_when_win_gain_zero'][i]*n*n
                    continue
                assert result['win_denominator'] == mass*6
                assert result['wealth_denominator'] == mass*scale
                if mode == 'simultaneous-pure':
                    assert result['pure_equilibria'] == len(pure)
                    for row in result['examples']:
                        p = tuple(map(tuple,row['chips']))
                        assert p in pure
                        verify_profile(row,p,tables[p])
                else:
                    ranking = ranks if mode != 'best-response' else sorted(
                        (p for p in tables if all(x == (-1,-1,-1,-1) for x in p[1:])),
                        key=lambda p: tables[p][0], reverse=True)[:4]
                    assert len(result['ranked_root_actions']) == len(ranking)
                    for row,p in zip(result['ranked_root_actions'],ranking):
                        verify_profile(row,p,tables[p])
                        assert row['seat0_gap_numerator'] == tables[ranking[0]][0][0] - tables[p][0][0]
    witness = Path(__file__).parent/'kernels/lexicographic.txt'
    certified = json.loads(subprocess.check_output([engine,'advise',witness],text=True))
    found = json.loads(subprocess.check_output([engine,'advise',witness.with_name('support-discovery.txt')],text=True))
    assert found['method'] == 'exact_support_enumeration' and found['seat_mixtures'] == certified['seat_mixtures']
    assert found['unilateral_win_gain_numerators'] == [0,0,0]
    with tempfile.TemporaryDirectory() as tmp:
        census=Path(tmp)/'census'
        census.write_text(witness.with_name('support-discovery.txt').read_text().replace('simultaneous-support','simultaneous-pure'))
        result=json.loads(subprocess.check_output([engine,'advise',census],text=True))
        assert result['pure_equilibria']==0 and result['proved_no_lexicographic_equilibrium']
    den = certified['win_denominator']
    assert certified['primary_equilibrium'] and not certified['lexicographic_equilibrium']
    assert certified['unilateral_win_gain_numerators'] == [0,0,0]
    assert [v*119 for v in certified['win_numerators']] == [87*den,32*den,0]
    assert certified['tie_wealth_gain_numerators_when_win_gain_zero'] == [1100,4400,0]
    print(json.dumps({'seed':SEED, 'kernels':len(pure_counts), 'modes_per_kernel':5,
                      'reference_terminal_profiles':total, 'no_pure_equilibrium':pure_counts.count(0),
                      'multiple_pure_equilibria':sum(n>1 for n in pure_counts)}))

if __name__ == '__main__':
    main()
