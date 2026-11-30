"""Compare full observed distributions and Linux resource use of two Roc algorithms."""
import json
import os
from pathlib import Path
import tempfile

from joint_track_census import BIN, OUT, ROOT, cells, save
from native_measure import measure


def compare(pair):
    with tempfile.NamedTemporaryFile("w") as state:
        state.write("20 1200000 joint\n" + "\n".join(pair) + "\n")
        state.flush()
        choices = [(BIN,[*pair,"20","1200000"]), (ROOT/".build/derby-r6",["duel",state.name])]
        records = []
        baseline = None
        for exe,args in choices:
            text,wall,cpu,rss = measure(exe,args)
            result = json.loads(text)
            assert result["unresolved"] == "0"
            current = cells(result)
            if baseline is None:
                baseline = current
            else:
                assert current == baseline
            records.append({"binary":exe.name, "seconds":round(wall,4),
                            "cpu_seconds":round(cpu,4), "peak_kib":rss, "arcs":result["arcs"]})
        return {"order":pair, "equal_exact_joint_cells":len(baseline), "runs":records}


if __name__=="__main__":
    os.sched_setaffinity(0,{max(os.sched_getaffinity(0))})
    os.nice(5)
    results=[]
    for pair in [["Rusch","Rose Room"],["Figaro","Tristan"]]:
        results.append(compare(pair))
        save(OUT/"comparison.json",results)
        print(results[-1],flush=True)
