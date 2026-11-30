"""Measure exact Roc mechanical/deck factorization at a user-supplied memory guard."""
import argparse
import json
from pathlib import Path
import tempfile

from native_measure import measure


def main():
    p = argparse.ArgumentParser()
    p.add_argument("executable", type=Path)
    p.add_argument("--depth", type=int, default=20)
    p.add_argument("--cap", type=int, default=25000000)
    p.add_argument("--prefix", type=int, nargs="*",default=[])
    p.add_argument("--names", nargs=3, default=["Figaro","Caruso","Tristan"])
    p.add_argument("--output",type=Path,default=Path(__file__).with_name("factored"))
    a=p.parse_args()
    lines=[f"{a.depth} {a.cap}",*a.names]
    if a.prefix:
        lines.append(" ".join(map(str,a.prefix)))
    request="\n".join(lines)+"\n"
    with tempfile.NamedTemporaryFile(mode="w") as f:
        f.write(request); f.flush()
        raw,wall,cpu,rss=measure(a.executable.resolve(),["track-factor",f.name])
    x=json.loads(raw)
    assert sum(map(int,x["won_and_abandoned"]))+int(x["open"]) == int(x["units"])
    x.update(wall_s=wall,cpu_s=cpu,peak_KiB=rss,depth=a.depth,cap=a.cap,request=request)
    a.output.mkdir(parents=True,exist_ok=True)
    ident="initial" if not a.prefix else "prefix-"+"-".join(map(str,a.prefix))
    path=a.output/f"{ident}-d{a.depth}-cap{a.cap}.json"
    path.write_text(json.dumps(x,indent=2)+"\n")
    print(x)


if __name__ == "__main__":
    main()
