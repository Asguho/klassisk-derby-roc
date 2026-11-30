"""Static exercise cards for attachment previews that disable scripts."""
from html import escape


def exercise(table):
    info = table["practice"]
    state = {**table.get("state", {}), **info.get("context", {})}
    sampled = table["status"].startswith("estimated")
    title = escape(info["title"])
    prompt = escape(info["prompt"])
    kind = "Estimated" if sampled else "Exact for this position"
    ref = next(a for a in table["actions"] if a["id"] == table["reference_id"])
    best = next(a for a in table["actions"] if a["id"] == table["recommended_id"])
    context = []
    pot = state.get("toto", state.get("pot"))
    if pot is not None:
        context.append(f"Toto balance {pot:,} kr.")
    for index, seat in enumerate(state.get("seats", [])):
        name = "Your stable" if index == table["seat"] else f"Seat {index}"
        context.append(f'{name} · {seat["cash"]:,} kr. cash · {seat["debt"]:,} kr. debt · {seat["shares"]} Toto shares')
    account = "<br>".join(context)
    head = f'<h2>{title}</h2><p>{prompt}</p>'
    if account:
        head += f'<p class="phone-facts">{account}</p>'
    rows = []
    for row in table["actions"]:
        win = f'{100 * row["win_probability"]:.2f}%'
        change = f'{row["delta_pp"]:+.2f}' if row["delta_pp"] else "0.00"
        wealth = f'{row["expected_final_wealth_kr"]:,.2f} kr.'
        if sampled:
            low, high = row["delta_interval_pp"]
            verdict = f'Estimated change {change} percentage points versus {escape(ref["label"])}. The 95% interval is {low:+.2f} to {high:+.2f} points.'
        elif row["id"] == best["id"]:
            verdict = 'This is the recommended move for this position.'
        else:
            verdict = f'The recommended move is <b>{escape(best["label"])}</b>.'
        feedback = f'<p><b>{win}</b> chance of winning the ten-race game. {verdict}</p><p>Expected final wealth {wealth}.</p>'
        rows.append((escape(row["label"]), feedback))
    return dict(title=title, head=head, kind=kind, rows=rows, explanation=escape(info["explanation"]))


def cards(tables):
    articles = []
    for t in tables:
        c = exercise(t)
        moves = ''.join(f'<details><summary>{label}</summary>{body}<p>{c["explanation"]}</p></details>' for label, body in c["rows"])
        articles.append(f'<article><small>{c["kind"]} · Seat {t["seat"]}</small>{c["head"]}<h3>Your move</h3>{moves}</article>')
    return '<section id="phone-practice" class="phone-practice"><p class="phone-how"><b>How to play</b><br>Read the position, then tap the move you would make to see its winning chance. Scroll down for the next position.</p>' + ''.join(articles) + '</section>'


style = """
.phone-practice{max-width:48rem;margin:auto}.phone-practice article,.phone-how{border-bottom:1px solid var(--rule);padding:1rem 0 1.5rem}.phone-practice article h2{font:32px/1.1 'DM Serif Text',Georgia,serif;color:var(--green);margin:.4rem 0}.phone-practice article p{margin:.7em 0}.phone-practice h3{font-size:1.1rem}.phone-practice details{background:var(--white);border:1px solid var(--rule);border-radius:6px;margin:.55em 0;padding:0 12px}.phone-practice details p{font-size:.95rem}.phone-practice summary{width:100%;padding:12px 0}.phone-facts,.phone-practice small{font-size:.85rem;color:var(--sage)}
html:not(.trainer-ready) #practice-view,html:not(.trainer-ready) #history-view,html:not(.trainer-ready) .nav nav,html:not(.trainer-ready) #import,.trainer-ready #phone-practice{display:none!important}
"""
