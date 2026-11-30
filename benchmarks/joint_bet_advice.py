"""Export an exact native three-seat sequential betting game from a saved joint kernel."""
import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess
from tempfile import NamedTemporaryFile

from joint_track_census import ROOT, load


def encode(packet, cash, wealth, conditional=None):
    if int(packet["unresolved"]) or packet["status"]!="exact-conditional":
        raise ValueError("A complete joint kernel is required")
    horses = {h["name"]: h["color"] for h in json.loads((ROOT/"data/horses.json").read_text())}
    colors = list(dict.fromkeys(horses[name] for name in sorted(packet["order"])))
    groups = Counter()
    if conditional is None:
        conditional = {}
    elif set(conditional) != {json.dumps(row["outcome"],sort_keys=True,separators=(",",":")) for row in packet["joint"]}:
        raise ValueError("Conditional wealth file must supply every joint outcome exactly once")
    for row in packet["joint"]:
        event = row["outcome"]
        label = json.dumps(event,sort_keys=True,separators=(",",":"))
        base = conditional.get(label,wealth)
        if len(base)!=3 or not all(type(v) is int for v in base):
            raise ValueError("Three integer terminal wealths needed for each event")
        if event["status"] == "abandoned":
            winner, odds = -1,0
        else:
            winner, odds = colors.index(event["color"]), event["gross_odds"]
            if type(odds) is not int:
                raise ValueError("Unresolved gross payout")
        groups[winner,odds,*base] += int(row["mass"])
    assert sum(groups.values())==int(packet["units"])
    lines = [str(len(colors))," ".join(map(str,cash))]
    lines += [" ".join(map(str,[mass,*k])) for k,mass in sorted(groups.items())]
    return colors,"\n".join(lines)+"\n"


def solve(packet, cash, wealth, conditional=None):
    colors,contents=encode(packet,cash,wealth,conditional)
    with NamedTemporaryFile("w") as source:
        source.write(contents)
        source.flush()
        result = json.loads(subprocess.check_output([ROOT/".build/joint-bets",source.name],timeout=300))
    result.update(order=packet["order"], colors=colors, cash=cash)
    if conditional is None:
        result["constant_prebet_terminal_wealth"] = wealth
    return result


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("kernel",type=Path)
    p.add_argument("--cash",type=int,nargs=3,default=[1800]*3)
    p.add_argument("--wealth",type=int,nargs=3,default=[100000]*3)
    p.add_argument("--wealth-file",type=Path,help="JSON list with {outcome,wealth} for every joint kernel cell")
    p.add_argument("--save-input",type=Path,help="Export the exact text input for the native Roc CLI")
    args = p.parse_args()
    packet=load(args.kernel)
    conditional=None
    if args.wealth_file:
        rows=json.loads(args.wealth_file.read_text())
        conditional={json.dumps(r["outcome"], sort_keys=True,separators=(",",":")):r["wealth"] for r in rows}
        if len(conditional)!=len(rows):
            raise ValueError("Duplicate event in conditional wealth table")
    if args.save_input:
        args.save_input.write_text(encode(packet,args.cash,args.wealth,conditional)[1])
    print(json.dumps(solve(packet,args.cash,args.wealth,conditional),indent=2))


if __name__=="__main__":
    main()
