"""Plot the saved game trajectories used in research/TOTO_PATHS.md."""
import csv
import gzip
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

BASE = Path(__file__).resolve().parent / "toto"


def values(policy, strip):
    with gzip.open(BASE / f"{policy}-2-{strip}.csv.gz", "rt") as stream:
        return sorted(int(row["toto"]) / 1000 for row in csv.DictReader(stream)
                      if row["status"] == "terminal")


def plot(ax, lines):
    for label, policy, strip, color in lines:
        data = values(policy, strip)
        # Count completed games at or above the threshold, including ties.
        last = max(data)
        xs = [0.] + sorted(set(data)) + [last + 1, 700]
        ys = [100 * sum(v >= x for v in data) / len(data) for x in xs]
        ax.step(xs, ys, where="pre", color=color, linewidth=2,
                label=f"{label}  (n={len(data)})")
    ax.axvline(400, color="#343c42", linestyle="dotted", linewidth=1.1)
    ax.set_xlim(0, 700)
    ax.set_ylim(0, 102)
    ax.set_xlabel("Final Toto balance threshold (thousand kr.)")
    ax.spines[["top", "right"]].set_visible(False)
    ax.grid(axis="y", color="#dde2e6", linewidth=0.7)
    ax.legend(frameon=False, fontsize=9)


def main():
    fig, ax = plt.subplots(figsize=(5.6, 4.2))
    ax.set_title("Policy comparison (race 10 bets every colour)", loc="left", fontsize=11)
    ax.set_ylabel("Completed games reaching threshold (%)")
    plot(ax, [("Cash", "cash", "race-10-all", "#2a7581"),
              ("Shares", "shares", "race-10-all", "#c68a24"),
              ("Horses", "horses", "race-10-all", "#444386")])
    fig.tight_layout()
    fig.savefig(BASE / "balance.png", dpi=160)
    plt.close(fig)


if __name__ == "__main__":
    main()
