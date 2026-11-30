"""Render the Roc engine's action values. Calculations stay in Roc."""
import csv
import sys


def value(number, interval, scale=1, unit="", signed=False):
    def display(x):
        return f"{x * scale:+.2f}" if signed and x else f"{x * scale:.2f}"
    if number is None:
        return f"[{display(interval[0])}, {display(interval[1])}]{unit}"
    return f"{display(number)}{unit}"


def summary(doc):
    seats = f"Seat {doc['seat']}" if doc.get('seat') is not None else ""
    race = f"Race {doc['race']}" if doc.get('race') is not None else ""
    print(" · ".join(str(v) for v in (race, seats, doc.get('phase'), doc.get('status')) if v))
    if doc.get("model") or doc.get("objective"):
        print(doc.get("model") or doc["objective"])
    samples = doc.get("samples_per_action", doc.get("paired_trials_per_action"))
    if samples:
        policies = doc.get("continuation_policies", doc.get("policies", []))
        print(f"{samples} paired simulations per action. Policies by seat: {', '.join(policies) if isinstance(policies,list) else policies}.")
    if doc.get("actions"):
        reference = next(r for r in doc["actions"] if r["id"] == doc["reference_id"])
        print(f"Changes are percentage points versus [{reference['id']}] {reference['label']}.")
        if doc.get("confidence") or "rollout" in doc.get("status", "") or "estimated" in doc.get("status", ""):
            print("Intervals include sampling uncertainty. The rollout uses the named continuation policies.")
        else:
            print("Bounds are conditional on the supplied state and model.")


def score_table(doc, rows=None):
    rows = doc["actions"] if rows is None else rows
    if not rows:
        print("There is no player decision at this state.")
        return
    print(" ID   Win chance           Change (pp)           Action")
    for r in rows:
        win = value(r.get('win_probability'), r['win_interval'],100,'%')
        delta = value(r.get('delta_pp'), r['delta_interval_pp'],signed=True)
        if (doc.get("samples_per_action") or doc.get("paired_trials_per_action")) and r.get("delta_pp") is not None and r["delta_interval_pp"][0] != r["delta_interval_pp"][1]:
            delta += " " + value(None,r["delta_interval_pp"],signed=True)
        print(f"{r['id']:>3}   {win:<20} {delta:<21} {r['label']}")
    best = doc.get("recommended_id")
    if best is not None:
        row = next(r for r in doc["actions"] if r['id'] == best)
        print(f"Recommendation ({doc.get('recommendation_basis') or doc.get('selection_status') or doc['status']}): [{best}] {row['label']}")


CSV_FIELDS = ["race", "seat", "phase", "status", "reference_id", "recommended_id", "id", "label",
              "win_probability", "win_lower", "win_upper", "delta_pp", "delta_lower_pp", "delta_upper_pp",
              "expected_final_wealth_kr", "samples_per_action", "model", "policies"]


def export_csv(doc, out=sys.stdout):
    w = csv.DictWriter(out,fieldnames=CSV_FIELDS)
    w.writeheader()
    for row in doc.get("actions", []):
        payload = {k:doc.get(k) for k in CSV_FIELDS}
        payload.update({k:row.get(k) for k in ("id","label","win_probability","delta_pp","expected_final_wealth_kr")})
        payload["win_lower"],payload["win_upper"] = row["win_interval"]
        payload["delta_lower_pp"],payload["delta_upper_pp"] = row["delta_interval_pp"]
        payload["samples_per_action"] = doc.get("samples_per_action", doc.get("paired_trials_per_action"))
        payload["policies"] = doc.get("policies", doc.get("continuation_policies"))
        if not payload["model"]:
            payload["model"] = doc.get("objective", doc["status"])
        w.writerow(payload)
