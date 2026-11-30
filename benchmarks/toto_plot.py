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
    fig, axes = plt.subplots(1, 2, figsize=(10.8, 4.2), sharey=True)
    axes[0].set_title("Policy comparison with the strip as laid", loc="left", fontsize=11)
    axes[1].set_title("Color-strip comparison with horse purchases", loc="left", fontsize=11)
    axes[0].set_ylabel("Completed games reaching threshold (%)")
    plot(axes[0], [("Cash", "cash", "as-laid", "#2a7581"),
                   ("Shares", "shares", "as-laid", "#c68a24"),
                   ("Horses", "horses", "as-laid", "#444386")])
    plot(axes[1], [("As laid", "horses", "as-laid", "#444386"),
                   ("Rotated", "horses", "upright", "#b05a35"),
                   ("Historical", "horses", "historical", "#298969")])
    fig.tight_layout()
    fig.savefig(BASE / "balance.png", dpi=160)
    plt.close(fig)


if __name__ == "__main__":
    main()
