"""Public prompts and Roc action tables for the marker and share exercises."""
import json
import subprocess


def exact_table(binary, path):
    table = json.loads(subprocess.check_output([binary, "actions", path]))
    if table["status"] != "exact-conditional" or table["legal_action_count"] != len(table["actions"]):
        raise ValueError(f"Incomplete exact practice case: {path.name}")
    return table


def betting(root, binary):
    path = root / "data" / "practice-last-bets.txt"
    table = exact_table(binary, path)
    colors = ["white", "black"]
    scenarios = []
    lines = path.read_text().splitlines()
    cash = list(map(int, lines[1].split()))
    for line in lines[3:]:
        weight, color, gross, *wealth = map(int, line.split())
        scenarios.append(dict(weight=weight, color=colors[color], gross_multiplier=gross,
                              wealth_before_bets_kr=wealth))
    total = sum(row["weight"] for row in scenarios)
    for row in scenarios:
        row["probability"] = row["weight"] / total

    if cash != [300, 0, 0] or [(s["probability"], s["gross_multiplier"], s["wealth_before_bets_kr"]) for s in scenarios] != [
        (0.6, 3, [2600, 2650, 2500]), (0.4, 4, [2600, 2650, 2500])
    ]:
        raise ValueError("Revise the betting prompt for the changed kernel")
    for action in table["actions"]:
        labels = [f"{denomination} kr on {colors[color]}"
                  for denomination, color in zip((100, 200, 500, 1000), action["chips"]) if color >= 0]
        action["label"] = ", ".join(labels) if labels else "Pass"
    table["practice"] = dict(
        source="data/" + path.name, short="Betting markers", title="Where do your last two markers go?",
        prompt=("You have 300 kr. to bet. Before personal bets, final wealth is 2,600 kr. for you, "
                "2,650 kr. for seat 1 and 2,500 kr. for seat 2. Neither rival can bet. In this exercise "
                "white wins 60% of the time and pays 3×, black wins 40% and pays 4×. The payout includes "
                "the winning stake. Where do you put the 100 and 200 kr. markers? You may leave either unused."),
        explanation=("With 200 kr. on white and 100 kr. on black, your final wealth is 2,900 kr. on white "
                     "and 2,700 kr. on black. Both beat 2,650 kr. Putting all 300 kr. on white yields "
                     "20 kr. more in expectation but wins only 60% of the time."),
        provenance="Constructed two-outcome final-bet exercise · Supplied probabilities and fixed nonbet wealth",
        context=dict(marker_cash_kr=cash, outcomes=scenarios, personal_bets=[]))
    return table


def management(root, binary):
    path = root / "data" / "practice-last-share.txt"
    table = exact_table(binary, path)
    lines = [line.split() for line in path.read_text().splitlines() if line and not line.startswith("#")]
    seats = [dict(seat=i, cash=int(row[1]), debt=int(row[2]), shares=int(row[3]), holdings=["Toto share"])
             for i, row in enumerate(row for row in lines if row[0] == "seat")]
    pot = next(int(row[1]) for row in lines if row[0] == "toto")
    if (pot != 10000 or [s["cash"] for s in seats] != [6500, 6500, 8000]
            or [s["debt"] for s in seats] != [0, 0, 2000] or [s["shares"] for s in seats] != [1, 1, 1]
            or ["used", "buy"] not in lines or ["order", "2"] not in lines):
        raise ValueError("Revise the share prompt for the changed accounts")
    labels = {"Pass": "Pass", "borrow one step": "Borrow another 2,000 kr.",
              "repay to 0": "Repay your 2,000 kr. debt", "sell Toto share (slot 28)": "Sell your Toto share"}
    for action in table["actions"]:
        action["label"] = labels[action["label"]]
    table["practice"] = dict(
        source="data/" + path.name, short="Final management", title="One action before the final accounts",
        prompt=("You manage last and have already bought this turn. No horse qualifies for race ten, so it "
                "will be cancelled. Your share sells for 6,000 kr. At settlement each retained share pays "
                "10% of the pot. The largest holders split what remains equally. The shares then expire. "
                "Under this exercise's scheduled-interest rule, interest is 200 kr. on 2,000 kr. of debt "
                "or 400 kr. on 4,000 kr. Principal also counts against your final wealth. What do you do?"),
        explanation=("Selling leaves you with 14,000 kr. cash. After 200 kr. of interest and 2,000 kr. "
                     "of principal, you finish on 11,800 kr. Each rival collects half the pot and finishes "
                     "on 11,500 kr. Repaying saves interest, but retaining your share leaves the pot split three ways."),
        provenance="Constructed final management state · No eligible entrants · Interest charged on cancellation",
        context=dict(seats=seats, toto=pot, remaining_managers=[2], used_management_actions=["buy"],
                     bank_inventory="All horses, companies, bonds and jockeys; seven unissued Toto shares."))
    return table


def exercises(root, binary):
    return [betting(root, binary), management(root, binary)]
