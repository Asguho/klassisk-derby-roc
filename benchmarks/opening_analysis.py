"""Summarize exact field-zero kernels for the 60 ordered age-two trios."""
from collections import defaultdict
import csv
import itertools
from pathlib import Path
from statistics import mean
import argparse
import math

from opening_census import NAMES
from opening_summary import rows


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--directory",type=Path,default=Path(__file__).with_name("opening-census"))
    p.add_argument("--report",type=Path,default=Path(__file__).resolve().parents[1]/"research/OPENING_LINEUPS.md")
    p.add_argument("--plot",type=Path,default=Path(__file__).resolve().parents[1]/"research/figures/opening-order.png")
    opts=p.parse_args()
    data=list(rows(opts.directory))
    if any(r[3]!="exact" for r in data):
        raise SystemExit(f"Complete census required: {sum(r[3]=='exact' for r in data)} of 60 closed")
    units=math.factorial(20)
    probs={tuple(r[:3]):dict(zip(r[:3],r[5:8])) for r in data}
    # A literal 180-row lookup retains the stable labels. Each of the 60
    # projected lineups must occur once with each possible starting stable.
    with (opts.directory/"deal-seats.csv").open("w") as fp:
        writer = csv.writer(fp)
        writer.writerow(["stable0","stable1","stable2","starter","units","stable0_wins","stable1_wins","stable2_wins"])
        totals = [0,0,0]
        for assigned in itertools.permutations(NAMES,3):
            for starter in range(3):
                movement = assigned[starter:]+assigned[:starter]
                award = [probs[movement][name] for name in assigned]
                writer.writerow([*assigned,starter,units,*award])
                for i,won in enumerate(award):
                    totals[i] += won
        assert totals == [60*units]*3
    by_horse = {(name,i):[p[name]/units for order,p in probs.items() if order[i]==name] for name in NAMES for i in range(3)}
    assert all(len(xs)==12 for xs in by_horse.values())
    slot_means = [mean(p[o[i]]/units for o,p in probs.items()) for i in range(3)]
    best_prediction = sum(max(cs.values()) for cs in probs.values())/(60*units)
    fav=defaultdict(int)
    other_field_first=0
    for o,counts in probs.items():
        max_win=max(counts.values())
        for name,val in counts.items():
            if val==max_win: fav[name]+=1
        if "Figaro" not in o and counts[o[0]]==max_win:
            other_field_first += 1
    order_diffs=[]
    index_diffs=defaultdict(list)
    for h,a,b in itertools.permutations(NAMES,3):
        first=(h,a,b);middle=(a,h,b);last=(a,b,h)
        delta=(probs[first][h]-probs[last][h])/units
        order_diffs.append((delta,h,a,b,probs[first][h]/units,probs[last][h]/units))
        # Hold runner slot and opponent identities fixed; swap only the opponents.
        index_diffs[h].append(abs(probs[first][h]-probs[h,b,a][h])/units)
        index_diffs[h].append(abs(probs[middle][h]-probs[b,h,a][h])/units)
        index_diffs[h].append(abs(probs[last][h]-probs[b,a,h][h])/units)
    smallest=min(order_diffs); largest=max(order_diffs)
    min_run=min((v/units,h,o) for o,counts in probs.items() for h,v in counts.items())
    max_run=max((v/units,h,o) for o,counts in probs.items() for h,v in counts.items())
    pct=lambda x:f"{100*x:.2f}%"
    rows_md=["| Horse | First | Second | Third | Most likely winner, of 36 appearances |",
             "|---|---:|---:|---:|---:|"]
    for name in NAMES:
        vals=[pct(mean(by_horse[name,i])) for i in range(3)]
        rows_md.append("| "+" | ".join([name,*vals,str(fav[name])])+" |")
    reversal=sum(d[0]<0 for d in order_diffs)
    equal=sum(d[0]==0 for d in order_diffs)
    tech=[r for r in data if r[10]>0]
    corrected=sum(r[10] for r in data)
    peak=max(data,key=lambda r:r[14])
    cpu=sum(r[11] for r in data)
    report=[
        "# Opening lineup and move order",
        "Each of the 60 ordered age-two trios was played from field zero under the solvent base track profile. All four winner/abandonment masses are exact integer counts over 20! physical Galop permutations. Chance effects are marginalized under the fixed solvency and participation condition. The opening setup assigns a two-year-old to each player. The table assumes all three players enter their assigned horses without switching them, one runner per stable, with no star jockeys.",
        "## How much does the starting slot matter?",
        "A row averages the twelve ordered opponent pairs for that horse and slot. Every unordered matchup has all six permutations in the census. The last column counts lineups in which this horse has maximal winning probability, among the 36 containing it.",
        "\n".join(rows_md),
        f"Averaged over the full deal, the first, second and third slots win {', '.join(map(pct,slot_means))} respectively. A forecaster always selecting the most likely winner in each observed matchup predicts {pct(best_prediction)} correctly, compared with {pct(slot_means[0])} for always selecting the first horse. This forecast ignores payment multipliers and cannot identify a winning-probability-optimal bet. A named player is equally likely to occupy each starting slot under the random deal. Her unconditional race win probability is therefore one third when all three enter and no race is abandoned. Seat-conditional race results provide no direct proof concerning management or betting policies.",
        f"Moving a focal horse from the third slot to the first, while preserving the order of its two opponents, increases its winning probability in {60-reversal-equal} of 60 comparisons, decreases it in {reversal} and leaves it equal in {equal}. The smallest change is {100*smallest[0]:+.2f} percentage points for {smallest[1]} against {smallest[2]} followed by {smallest[3]} ({pct(smallest[5])} to {pct(smallest[4])}). The largest is {100*largest[0]:+.2f} points for {largest[1]} against {largest[2]} followed by {largest[3]} ({pct(largest[5])} to {pct(largest[4])}).",
        f"The least likely individual winner is {min_run[1]} at {pct(min_run[0])} in the order {', '.join(min_run[2])}. The most likely is {max_run[1]} at {pct(max_run[0])} in {', '.join(max_run[2])}. Swapping only the opponents while keeping the focal horse in its original slot can change its probability by as much as {100*max(max(xs) for xs in index_diffs.values()):.2f} points.",
        f"Figaro has the highest win probability in {fav['Figaro']} of its 36 opening trios. In the 24 lineups drawn from the other four horses, the first mover is most likely to win in {other_field_first}. Its inexpensive initial price is shared by all five two-year-olds, and the opening deal gives the horse to its owner. These results test track strength; additional purchases, entry decisions, prizes, bets, syndicate exposure and the opportunity to sell a horse determine its economic value.",
        "![Mean winning chance and range across opponents](figures/opening-order.png)",
        "## Computational evidence",
        f"A total of {sum(r[13] for r in data):,} weighted Galop arcs across the 60 prefix calculations used {cpu:,.1f} aggregate worker CPU seconds, including queue corrections. The largest live prefix frontier held {peak[14]:,} state–inventory pairs for {', '.join(peak[:3])}. The largest measured worker RSS was {max(r[12] for r in data):,} KiB. Actual ordered returned queues were needed in {len(tech)} lineups. Across all 60 equiprobable lineups these tails account for {corrected:,}/(60 × 20!) of the probability mass. All known-queue continuations completed with zero detected cycles.",
        "Every lineup, integer mass and resource measurement is saved in benchmarks/opening-census/resolved.csv. The companion deal-seats.csv lists the three labelled stable win masses for each of the 180 original assignments and starting-player selections. Mathematical scope, the independent Figaro/Caruso/Tristan verification, tail feasibility bound, and production commands are documented in FACTORED_TRACK.md. Run python benchmarks/opening_analysis.py after finishing the census to reproduce this report and figure.",
    ]
    assert sum(r[8] for r in data)==0
    opts.report.write_text("\n\n".join(report)+"\n")
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    colors=["#176B6A","#AE5B2C","#6B547E"]
    fig,ax=plt.subplots(figsize=(7.2,4.5),layout="constrained")
    for i,label in enumerate(["First","Second","Third"]):
        positions=[j+0.19*(i-1) for j in range(len(NAMES))]
        groups=[by_horse[name,i] for name in NAMES]
        means=[100*mean(x) for x in groups]
        errors=[[m-100*min(x) for m,x in zip(means,groups)],[100*max(x)-m for m,x in zip(means,groups)]]
        ax.errorbar(positions,means,yerr=errors,fmt="o",markersize=5,capsize=3,color=colors[i],label=label)
    ax.axhline(100/3,ls="--",color=".64",lw=.8)
    ax.set_xticks(range(len(NAMES)),NAMES)
    ax.set_ylabel("Chance of winning the race (%)")
    ax.set_title("Win probability by horse and movement slot",loc="left",fontweight="bold")
    ax.grid(axis="y",alpha=.18)
    ax.spines[["top","right"]].set_visible(False)
    ax.legend(title="Slot",ncols=3,frameon=False)
    fig.text(0.02,-.035,"Points show exact means. Bars span the twelve ordered opponent pairs in each cell.",size=9)
    opts.plot.parent.mkdir(parents=True,exist_ok=True)
    fig.savefig(opts.plot,dpi=170,bbox_inches="tight")
    plt.close(fig)


if __name__=="__main__":
    main()
