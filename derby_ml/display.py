"""Human-readable public state and action descriptions for the CLI and web UI."""

from .engine import PHASES

HORSES = [
    "Caruso",
    "Tristan",
    "Figaro",
    "Rigoletto",
    "Isolde",
    "Orkan",
    "Rapid",
    "Vitesse",
    "Comet",
    "Rusch",
    "Avalon",
    "Whispering",
    "Solitude",
    "Sweet Sue",
    "Rose Room",
    "Cassiopeja",
    "Castor",
    "Aldebaran",
    "Rigel",
    "Pollux",
]
COMPANIES = [
    "jockey_service",
    "stable",
    "insurer",
    "trainer",
    "private_bank",
    "horse_agency",
]
ASSETS = (
    HORSES
    + [c.replace("_", " ").capitalize() for c in COMPANIES]
    + ["Toto share"] * 10
    + ["25,000 kr bond", "50,000 kr bond"]
    + ["Star jockey"] * 5
)
COLORS = ["Blue", "Black", "White", "Yellow", "Red"]
DEBTS = [
    0,
    2000,
    4000,
    8000,
    12000,
    18000,
    24000,
    30000,
    40000,
    50000,
    60000,
    70000,
    80000,
    90000,
    100000,
]


def trade(s, a):
    if a == 0:
        return "Pass"
    if a == 1:
        row = DEBTS.index(s[15 + 5 * s[1]])
        return f"Borrow {DEBTS[row + 1] - DEBTS[row]:,} kr"
    if a < 16:
        return f"Repay to {DEBTS[a - 2]:,} kr debt"
    buying = a < 64
    i = a - (16 if buying else 64)
    price = s[172 + i]
    if buying and i < 20 and s[54] == s[1]:
        price //= 2
    return f"{'Buy' if buying else 'Sell'} {ASSETS[i]} for {price:,} kr"


def label(s, action):
    a = int(action)
    phase = PHASES[s[0]]
    if phase == "manage":
        first, second = a & 255, a >> 8
        if first == 1 and 2 <= second < 16:
            return trade(s, second)
        name = trade(s, first)
        if not second:
            return name
        mid = list(s)
        if 2 <= first < 16:
            mid[15 + 5 * s[1]] = DEBTS[first - 2]
        if first == 64 + 25:
            mid[54] = 3
        return name + " → " + trade(mid, second)
    if phase == "entry":
        return (
            "Enter " + ", ".join(HORSES[h - 1] for h in (a & 255, a >> 8) if h)
            if a
            else "No entries"
        )
    if phase == "jockey":
        own = [s[i] for i in range(95, 95 + s[7] * 8, 8) if s[i + 1] == s[1]]
        return "Assign star to " + HORSES[own[a - 1]] if a else "No star"
    if phase == "bet":
        chips = [(a >> (3 * i)) & 7 for i in range(4)]
        return (
            " + ".join(
                f"{v} on {COLORS[c - 1]}"
                for c, v in zip(chips, [100, 200, 500, 1000])
                if c
            )
            or "No bet"
        )
    if phase == "insurance":
        return "Buy insurance" if a else "Skip insurance"
    if phase == "order":
        return "Move " + HORSES[s[95 + (s[94] + a) * 8]] + " first"
    if phase == "fall":
        return "Accept fall" if a else "Use star to avoid fall"
    if phase == "sale" or s[5] in (10, 25, 29):
        return trade(s, a)
    if not a:
        return "Pass"
    if 20 <= s[5] <= 24:
        return "Stake 1000 kr on " + COLORS[s[5] - 20]
    verb = "Sell" if s[5] in (17, 18) else "Acquire"
    price = {5: s[171 + a] // 2, 13: s[171 + a], 14: 0, 17: s[171 + a], 18: 10000}[s[5]]
    return f"{verb} {HORSES[a - 1]} for {price:,} kr"


def public(s):
    s = list(map(int, s))
    seats = []
    for p in range(3):
        cash, debt, shares, out, insured = s[14 + 5 * p : 19 + 5 * p]
        holdings = [ASSETS[i] for i, q in enumerate(s[29:72]) if q == p]
        seats.append(
            {
                "seat": p,
                "cash": cash,
                "debt": debt,
                "shares": shares,
                "eliminated": bool(out),
                "insured": bool(insured),
                "holdings": holdings,
            }
        )
    horses = [
        {
            "name": name,
            "owner": "Bank" if s[29 + i] == 3 else f"Player({s[29 + i]})",
            "age": 2 + i // 5,
            "wins": s[72 + i],
            "color": COLORS[i % 5],
            "sick": bool(s[92] & (1 << i)),
            "value_kr": s[172 + i],
        }
        for i, name in enumerate(HORSES)
    ]
    positions = []
    for i in range(s[7]):
        h, p, pos, star, skip, wait, steady, out = s[95 + i * 8 : 103 + i * 8]
        positions.append(
            {
                "horse": HORSES[h],
                "seat": p,
                "field": pos,
                "star": bool(star),
                "skip": bool(skip),
                "waiting": "Fallen" if wait == 15 else "Waiting" if wait else "Free",
                "steady": bool(steady),
                "status": "Out" if out else "Running",
                "last_move": s[166 + i],
            }
        )
    bets = [
        {"seat": i // 5, "color": COLORS[i % 5], "kr": v}
        for i, v in enumerate(s[143:158])
        if v
    ]
    return {
        "pot": s[3],
        "seats": seats,
        "horses": horses,
        "positions": positions,
        "bets": bets,
        "entries": [x["horse"] for x in positions],
        "entry_fee_kr": s[215],
        "seat_order": s[163 : 163 + s[162]],
        "event": f"Chance {s[5]}" if s[5] else PHASES[s[0]],
        "race_state": {"round": s[93] + 1} if 5 <= s[0] <= 8 else {},
    }
