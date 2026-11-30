"""Complete deterministic Galop queue tails that survived the first permutation."""
import argparse
import json
from pathlib import Path
import tempfile

from native_measure import measure


def complete(executable, base_path):
    base = json.loads(base_path.read_text())
    expected = int(base["open"])
    if base["capped"] or expected == 0 or base.get("first") is not None:
        return
    target = base_path.with_name("-".join(base["lineup"])+"-tail.json")
    if target.exists():
        data = json.loads(target.read_text())
        assert int(data["eligible_permutations"]) == expected
        return
    request = "tail\n"+"\n".join(base["lineup"])+"\n"
    with tempfile.NamedTemporaryFile(mode="w") as f:
        f.write(request)
        f.flush()
        raw,wall,cpu,rss = measure(executable.resolve(),["track-factor",f.name])
    result = json.loads(raw)
    assert int(result["eligible_permutations"]) == expected
    result.update(lineup=base["lineup"],request=request,cpu_s=cpu,wall_s=wall,peak_KiB=rss)
    temp = target.with_suffix(".tmp")
    temp.write_text(json.dumps(result,indent=2)+"\n")
    temp.replace(target)
    print(" ".join(base["lineup"]),expected,result["tail_wins_and_abandoned"],"cycles",result["cycle"],f"{cpu:.2f} CPU s",flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("executable",type=Path)
    parser.add_argument("--directory",type=Path,default=Path(__file__).with_name("opening-census"))
    args = parser.parse_args()
    for path in sorted(args.directory.glob("*-cap*.json")):
        complete(args.executable,path)
