"""Independent small Python oracle, restricted to the fresh age-two track-only duel.

The Roc implementation supplies none of the transition code or numerical inputs
to this oracle. The final equality check reads the per-event Roc result.
"""
from collections import defaultdict
from functools import cache
import json
from math import factorial
from pathlib import Path
from typing import NamedTuple


PROGRAMMES = {
    "Figaro": (4,3,2,3,2,3,4,1,4,3,2,1),
    "Caruso": (1,2,3,3,4,2,4,3,1,3,2,4),
    "Isolde": (4,1,2,3,3,4,2,3,1,4,2,3),
    "Rigoletto": (3,2,3,4,4,2,3,1,1,3,2,4),
    "Tristan": (4,3,2,2,2,3,2,4,2,3,1,4),
}
BLUE = {2,6,12,17,22,27}
CARDS = (1,6,7,8,9,10,11,12,15,16,17,18,19,20)
COUNTS = (5,1,1,1,1,1,1,3,1,1,1,1,1,1)
RADICES = tuple(8**i for i in range(len(CARDS)))
FRESH = sum(scale*n for scale,n in zip(RADICES,COUNTS))


@cache
def deck_choices(word):
    choices = []
    for card,scale in zip(CARDS,RADICES):
        count = (word//scale) % 8
        if count:
            choices.append((card,count,word-scale))
    return choices


class Track(NamedTuple):
    pos: tuple  # -1 lame, -2 disqualified, otherwise physical field
    round: int  # starts at zero
    slot: int
    skip: int   # bit mask
    steady: int
    wait: int
    draw: int   # 0 dispatch next turn, positive previous field move, negative finish proposal


class End(NamedTuple):
    round: int
    pos: tuple


def move_slot(s):
    if all(p < 0 for p in s.pos):
        return End(s.round+1,s.pos)
    return s._replace(slot=1-s.slot,round=s.round+s.slot,draw=0)


def set_position(s,p):
    i,j = s.slot,1-s.slot
    old = list(s.pos)
    old[i] = p
    mask = s.wait
    for waiting,other in [(i,j),(j,i)]:
        if old[waiting] < 0 or old[other] < 0 or old[other] >= old[waiting]:
            mask &= ~(1<<waiting)
    return s._replace(pos=tuple(old),wait=mask)


def land(s,steps):
    i = s.slot
    p = min(32,s.pos[i]+steps)
    a = set_position(s,p)
    if p == 32:
        return End(s.round+1,a.pos)
    if p in BLUE and not (s.steady>>i)&1:
        return a._replace(draw=p-s.pos[i])
    # Red outcomes are irrelevant to this track projection.
    return move_slot(a)


def compute(order):
    progs = [PROGRAMMES[name] for name in order]

    def dispatch(s):
        while isinstance(s,Track) and not s.draw:
            i = s.slot
            bit = 1<<i
            if s.pos[i]<0 or s.wait&bit:
                s = move_slot(s)
            elif s.skip&bit:
                s = move_slot(s._replace(skip=s.skip^bit))
            else:
                distance = 4 if s.steady&bit else progs[i][s.round%12]
                if s.pos[i]+distance >= 32:
                    return s._replace(draw=-distance)
                s = land(s,distance)
        return s

    @cache
    def resolve(s,card):
        i,j = s.slot,1-s.slot
        bit = 1<<i
        p,q = s.pos[i],s.pos[j]
        leads = p>q or (p==q and i<j)
        behind = 0<=q<p
        stretch = s.draw<0
        if card == 20 or (card == 18 and stretch):
            state = move_slot(set_position(s,-1 if card==20 else -2))
        elif card == 15 or (card==19 and not stretch):
            if behind:
                state = move_slot(s._replace(wait=s.wait|bit))
            else:
                state = land(s,-s.draw) if stretch else move_slot(s)
        elif card == 12 or (card==11 and stretch):
            state = move_slot(s if stretch else s._replace(skip=s.skip|bit))
        elif stretch:
            if card==19 and leads:
                state = move_slot(s)
            elif card==8:
                state = land(s,min(2,-s.draw))
            else:
                # Every other Galop finishes a normally completing two-year-old.
                state = land(s,32-p)
        elif card in (1,6,7,17):
            state = land(s,{1:2,6:4,7:5,17:1}[card])
        elif card==9:
            state = move_slot(s._replace(steady=s.steady|bit))
        elif card==10 and not leads:
            state = land(s,s.draw)
        elif card==16 and not leads and q-1>p:
            state = land(s,q-1-p)
        else:
            state = move_slot(s)
        return dispatch(state)

    init = dispatch(Track((0,0),0,0,0,0,0,0))
    frontier = {(init,FRESH):factorial(20)}
    ends = defaultdict(int)
    count = 20
    while frontier:
        assert count >= 2, "An additional draw would contradict the geometric draw bound"
        successor = defaultdict(int)
        for (state,inventory),mass in frontier.items():
            unit,remainder = divmod(mass,count)
            assert remainder == 0
            for card,n,remaining in deck_choices(inventory):
                target = resolve(state,card)
                if isinstance(target,End):
                    ends[target] += unit*n
                else:
                    successor[target,remaining] += unit*n
        frontier = successor
        count -= 1
    assert sum(ends.values()) == factorial(20)
    return ends


def verify(packet):
    names = tuple(packet["order"])
    observed = {}
    for row in packet["joint"]:
        event = row["outcome"]
        p = []
        for name in names:
            if name in event["lame"]:
                p.append(-1)
            elif name in event["disqualified"]:
                p.append(-2)
            elif name == event["winner"]:
                p.append(32)
            else:
                assert name == event["runner_up"]
                p.append(event["runner_up_field"])
        if event["status"] == "won":
            expected = {31:20,30:10,29:5,28:4,27:3,26:2}.get(event["runner_up_field"])
            if event["runner_up"] is None:
                # Saved pre-ruling packets used null for this known-zero event.
                assert event["runner_up_field"] is None and event["gross_odds"] in (None, 0)
            else:
                if expected is None:
                    # The archive predates confirmation of zero beyond the last band.
                    assert event["gross_odds"] in (None, 0)
                else:
                    assert event["gross_odds"] == expected
        k = End(event["round"],tuple(p))
        assert k not in observed
        observed[k] = int(row["mass"])
    reference = compute(names)
    assert observed == reference, list((observed.items() ^ reference.items()))[:4]
    print("Independent graph agrees for", names, "on all", len(observed), "terminal cells.")


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]/"benchmarks/duels"
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--all", action="store_true", help="Verify all 20 ordered physical kernels.")
    parser.add_argument("--pair", nargs=2, help="Verify one ordered age-two matchup.")
    args = parser.parse_args()
    if args.all:
        paths = sorted(root.glob("*-joint600000.json"))
        assert len(paths) == 20
    elif args.pair:
        paths = [root/("-".join(args.pair)+"-joint600000.json")]
    else:
        paths = [root/f"{order}-joint1000000.json" for order in ("Figaro-Tristan","Tristan-Figaro")]
    for path in paths:
        verify(json.loads(path.read_text()))
