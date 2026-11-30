"""Compare browser-facing interactive recaps at every menu with ordinary play."""
import json
import re
from pathlib import Path
import subprocess
import sys
import tempfile


def run(binary, command, source, path):
    path.write_text(source)
    return json.loads(subprocess.check_output([binary, command, path], text=True))


def check(binary, game, path, initial_pot):
    audit = run(binary, "play", game, path)
    expected = []
    pot = initial_pot
    for e in audit["history"]:
        event = e.get("result")
        if event not in ("finished", "cancelled", "all-out"):
            continue
        # A pre-registration cancellation takes no Toto stake or payout.
        if event != "cancelled":
            pot = e["toto"]
        expected.append({"race":e["race"], "status":{"finished":"played","cancelled":"cancelled","all-out":"abandoned"}[event],
                         "winner":e["winner"] if event == "finished" else None,
                         "round":e.get("round"), "odds":e.get("odds"), "toto":pot})
    transcript = "training 1 90001\n" + game
    menus = 0
    while True:
        reply = run(binary, "training-menu", transcript, path)
        if reply["status"] in ("terminal", "frontier"):
            assert reply["race_results"] == expected
            assert reply["completed_races"] == len(expected)
            if reply["status"] == "terminal":
                assert reply["toto"] == expected[-1]["toto"]
                assert reply["utility_sixths"] == audit["utility_sixths"]
            table = run(binary, "actions", transcript, path)
            assert table["race_results"] == expected
            return menus, expected
        if reply["phase"] in ("manage1", "manage2"):
            for move in reply["actions"][1:]:
                assert re.search(r"\d+ kr", move["label"]), move
        elif reply["phase"] == "insurance":
            assert reply["actions"][1]["label"] in (
                "Insure the stable for 0 kr.", "Insure the stable for 500 kr."
            )
        earlier = [e for e in expected if e["race"] < reply["race"]]
        assert reply["race_results"] == earlier, (reply["phase"], reply["race_results"], earlier)
        if menus == 0 or (reply["phase"] == "manage1" and reply["race"] == 2 and reply["seat"] == 0):
            # Bound QA work while covering both opening and nonempty histories.
            if reply["legal_action_count"] <= 3:
                assert run(binary, "actions", transcript, path)["race_results"] == earlier
        transcript += f"answer {reply['policy_action_id']}\n"
        menus += 1
        assert menus < 1500


if __name__ == "__main__":
    binary = str(Path(sys.argv[1]).resolve())
    observed = []
    menus = 0
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "public.game"
        for seed, policies in [(1,"cash cash cash"),(10,"cash cash cash"),(24,"shares cash horses")]:
            count, results = check(binary, f"game {seed} 3100 strict\npolicies {policies}\n", path, 3100)
            menus += count
            observed.extend(results)
    assert {e["status"] for e in observed} == {"played","cancelled","abandoned"}
    assert any(e["status"] == "played" and e["odds"] == 0 and e["winner"] for e in observed)
    assert all(e["round"] is not None for e in observed if e["status"] == "abandoned")
    print(f"Verified {len(observed)} settled recaps, {menus} public menus and three terminal training tables.")
