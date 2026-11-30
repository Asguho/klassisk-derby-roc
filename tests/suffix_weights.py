#!/usr/bin/env python3
"""Generate Roc assertions with Python arbitrary-precision integer answers."""
from pathlib import Path
import random
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
rng = random.Random(2903)
branches = ["import Weight", "SuffixWeightOracle := {}"]
cases = 0
for case in range(80):
    factors = [rng.choice([0, 1, 2**32-1, rng.randint(2, 2**32-1)])
               for _ in range(rng.randint(1, 7))]
    # Force carry chains spanning many limbs in a quarter of cases.
    if case % 4 == 0:
        factors = [2**32-1] * (case // 4 + 1)
    expected = 1
    expr = "Weight.one"
    for f in factors:
        expected *= f
        expr = f"Weight.times({expr},{f})"
    extra = rng.randrange(2**32)
    expr = f"Weight.plus({expr},Weight.times(Weight.one,{extra}))"
    expected += extra
    divisor = rng.choice([0,1,2,17,2**32-1,rng.randrange(1,2**32)])
    q = f"Weight.div_exact(n,{divisor})"
    truth = (f'{q}.map_ok(Weight.decimal) == Ok("{expected // divisor}")'
             if divisor and expected % divisor == 0 else f"{q}.is_err()")
    # Round-trip an exact division independently of nondivisible test cases.
    exact = rng.randrange(1,2**32)
    branches.append(f'''expect {{
        n = {expr}
        Weight.decimal(n) == "{expected}" and {truth} and
        Weight.div_exact(Weight.times(n,{exact}),{exact}).map_ok(Weight.decimal) == Ok("{expected}")
    }}''')
    cases += 1

with tempfile.TemporaryDirectory() as temp:
    folder = Path(temp)
    shutil.copy(root / "src/Weight.roc", folder / "Weight.roc")
    target = folder / "SuffixWeightOracle.roc"
    target.write_text("\n\n".join(branches)+"\n")
    subprocess.run([root / "scripts/roc", "test", target], check=True)
print(f"{cases} generated big-integer cases passed; seed 2903.")
