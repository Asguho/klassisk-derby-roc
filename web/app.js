'use strict';

const SEAT_NAMES = ['You', 'Computer 1', 'Computer 2'];
const PHASE_NAMES = {
  manage1: 'Management, first action',
  manage2: 'Management, second action',
  entry: 'Entries',
  jockey: 'Star jockey',
  bet: 'Bet',
  insurance: 'Insurance',
  order: 'Horse order',
  card: 'Chance card choice',
  sale: 'Forced sale',
};
const COMPANY_NAMES = {
  jockey_service: 'Jockey service',
  stable: 'Stable',
  insurer: 'Insurer',
  trainer: 'Trainer',
  private_bank: 'Private bank',
  horse_agency: 'Horse agency',
};
const OWNER_ORDER = ['You', 'Computer 1', 'Computer 2', 'Bank'];
const TOP_N = 15;
const NOISY_SAMPLES = 32;
const MIN_BAR_SPAN_PP = 2;

const ui = {
  game: null,
  lastState: null,     // most recent `state` seen, kept for display once the game is over
  busy: null,         // text describing the request in flight, or null
  error: null,
  confirmNew: false,
  filter: '',
  showAll: false,
  reviewSort: null,    // 'time' | 'loss'; null = default (loss once the game is over)
  mistakesOnly: false,
  expanded: new Set(),
  logOpen: new Map(),
  logMine: false,
};

/* ---------- formatting ---------- */

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const nf = new Intl.NumberFormat('en-US');
const kr = (n) => `${nf.format(n)} kr`;
const pct = (v) => `${(v * 100).toFixed(1)}%`;
const ppText = (d) => `${d.toFixed(1)} pp`;
const compactKr = (n) => (n >= 1000 ? `${nf.format(Math.round(n / 100) / 10)}k` : nf.format(n));
const seatName = (n) => SEAT_NAMES[n] ?? `Seat ${n}`;
const lossClass = (pp) => (pp <= 0.5 ? 'good' : pp <= 2 ? 'warn' : 'bad');
const lossOf = (review) => Math.max(0, (review.best.value - review.chosen.value) * 100);

function phaseName(phase) {
  return PHASE_NAMES[String(phase).split('-')[0]] ?? phase;
}

function ownerName(owner) {
  const m = /^Player\((\d+)\)$/.exec(owner);
  return m ? seatName(Number(m[1])) : owner;
}

function companyOwner(owner) {
  if (owner === 'bank') return 'Bank';
  const m = /^seat (\d+)$/.exec(owner);
  return m ? seatName(Number(m[1])) : owner;
}

function swatch(color) {
  return color ? `<span class="swatch c-${esc(color)}" title="${esc(color)}"></span>` : '';
}

/* The server sends no `state` once the game is over; show the last one seen, marked as such. */
function displayState(g) {
  if (!g || g.status === 'none') return null;
  return g.state ?? ui.lastState;
}

function staleNote(g) {
  return g.state ? '' : '<span class="sub">as at your last decision</span>';
}

function horseIndex(state) {
  return new Map((state?.horses ?? []).map((h) => [h.name, h]));
}

const COMPANY_HOLDINGS = {
  'Jockey-tjenesten': COMPANY_NAMES.jockey_service,
  Galopstald: COMPANY_NAMES.stable,
  Galopforsikringen: COMPANY_NAMES.insurer,
  Traenertjenesten: COMPANY_NAMES.trainer,
  'Den private bank': COMPANY_NAMES.private_bank,
  Hesteagenturet: COMPANY_NAMES.horse_agency,
};

function holdingName(holding) {
  const name = holding.replace(/\s*\(slot \d+\)$/, '');
  return COMPANY_HOLDINGS[name] ?? name;
}

function methodNote(method, samples, count, refinedCount = 0, refinedSamples = 0) {
  const opts = count === undefined ? '' : `${nf.format(count)} option${count === 1 ? '' : 's'} · `;
  if (method === 'model') return `${opts}valued directly by the fitted model`;
  const replay = `each option replayed over the same ${nf.format(samples)} simulated rest-of-race streams, then valued by the model at the next race`;
  if (refinedCount > 0) {
    return `${opts}${replay}. The ${refinedCount} shortlisted options (the best screens and the checklist pick) were then re-scored on ${nf.format(refinedSamples)} fresh streams, and the best is chosen among those; the other values are rough screens (marked ~).`;
  }
  const noisy = samples < NOISY_SAMPLES ? `<span class="noise">only ${samples} samples: small gaps are noise</span>` : '';
  return `${opts}${replay} ${noisy}`;
}

// Samples behind the re-scored options of a decision (race 10 uses fewer).
const refinedSamplesFor = (race) => (race === 10 ? 64 : 256);

/* ---------- server ---------- */

class StaleGame extends Error {}

async function fetchGame(method, path) {
  let res;
  try {
    res = await fetch(path, { method, headers: { Accept: 'application/json' } });
  } catch (e) {
    throw new Error(`Could not reach the server (${e.message}). Is it still running?`);
  }
  let body;
  try {
    body = await res.json();
  } catch {
    throw new Error(`The server answered ${res.status} without JSON.`);
  }
  if (res.status === 409) throw new StaleGame(body.error);
  if (!res.ok || body.error) throw new Error(body.error || `The server answered ${res.status}.`);
  return body;
}

async function send(method, path, busyText, { fresh = false } = {}) {
  if (ui.busy) return;
  ui.busy = busyText;
  ui.error = null;
  ui.confirmNew = false;
  render();
  try {
    ui.game = await fetchGame(method, path);
    ui.filter = '';
    ui.showAll = false;
    if (fresh) {
      ui.expanded.clear();
      ui.logOpen.clear();
      ui.reviewSort = null;
      ui.lastState = null;
    }
    if (ui.game.state) ui.lastState = ui.game.state;
    const reviewCount = ui.game.reviews?.length ?? 0;
    for (const i of ui.expanded) if (i >= reviewCount) ui.expanded.delete(i);
  } catch (e) {
    ui.error = e.message;
    if (e instanceof StaleGame) {
      try { ui.game = await fetchGame('GET', '/api/game'); if (ui.game.state) ui.lastState = ui.game.state; } catch {}
    }
  } finally {
    ui.busy = null;
    render();
  }
}

function startNewGame() {
  const raw = $('seed').value.trim();
  if (raw !== '' && !/^\d+$/.test(raw)) {
    ui.error = 'The seed must be a whole number of 0 or more (or empty for a random game).';
    render();
    return;
  }
  send('POST', raw === '' ? '/api/new' : `/api/new?seed=${raw}`, 'Dealing a new game…', { fresh: true });
}

function requestNewGame() {
  if (ui.game?.status === 'decision') {
    ui.confirmNew = true;
    render();
  } else {
    startNewGame();
  }
}

function takeOption(id) {
  const label = ui.game?.labels?.[id];
  if (label === undefined) return;
  send('POST', `/api/act?id=${id}&v=${ui.game.version}`, `Playing “${label}” and thinking about the next decision…`);
}

function undo() {
  send('POST', `/api/undo?v=${ui.game?.version ?? 0}`, 'Taking back your last decision…');
}

/* ---------- header & banners ---------- */

function renderHeader() {
  const g = ui.game;
  const parts = [];
  if (g && g.status !== 'none') {
    parts.push(`<span class="pill num">Race ${g.race} of 10</span>`);
    if (g.status === 'decision') parts.push(`<span class="pill">${esc(phaseName(g.phase))}</span>`);
    if (g.status === 'over') parts.push('<span class="pill">Game over</span>');
    if (g.status === 'frontier') parts.push('<span class="pill">Outside the model</span>');
  }
  if (ui.busy) parts.push('<span class="spinner" aria-label="Thinking"></span>');
  $('where').innerHTML = parts.join('');

  const reviews = g?.reviews ?? [];
  $('undo-btn').disabled = Boolean(ui.busy) || reviews.length === 0;
  $('new-btn').disabled = Boolean(ui.busy);
  $('seed').disabled = Boolean(ui.busy);

  $('confirm-new').hidden = !ui.confirmNew;
  $('error').hidden = !ui.error;
  $('error-text').textContent = ui.error ?? '';
}

/* ---------- decision panel ---------- */

function busyOverlay() {
  return ui.busy
    ? `<div class="busy-overlay"><div class="busy-card"><span class="spinner"></span><span>${esc(ui.busy)}</span></div></div>`
    : '';
}

function renderDecisionPanel() {
  const g = ui.game;
  const el = $('decision');
  if (!g) {
    el.innerHTML = `<div class="panel-head"><h2 class="title">Loading…</h2></div>${busyOverlay()}`;
    return;
  }
  if (g.status === 'none') el.innerHTML = startScreen();
  else if (g.status === 'over') el.innerHTML = overScreen(g);
  else if (g.status === 'frontier') el.innerHTML = frontierScreen(g);
  else el.innerHTML = decisionScreen(g);
  el.insertAdjacentHTML('beforeend', busyOverlay());
  if (g.status === 'decision') renderOptionList();
}

function startScreen() {
  return `<div class="start">
    <div class="panel-head"><h2 class="title">Play Klassisk Derby against two computer stables</h2></div>
    <p>You play the first stable over ten races. At every decision the backward-induction model estimates your chance
    to win the game for each option, so you can see where your choices cost you. Everything you decide is reviewed afterwards.</p>
    <p class="muted">Each answer from the server can take a couple of seconds while it computes advice for your next decision.</p>
    <div class="start-form">
      <button type="button" class="btn primary" data-action="new" ${ui.busy ? 'disabled' : ''}>Start a game</button>
      <span class="muted">Set a seed in the header to replay a specific deal.</span>
    </div>
  </div>`;
}

function frontierScreen(g) {
  return `<div class="panel-head"><h2 class="title">The game left what the model covers</h2></div>
    <p>${esc(g.reason || 'The engine reached a position it cannot continue from.')}</p>
    <p class="muted">You can take back your last decision and choose differently, or start a new game.</p>
    <div class="actions">
      <button type="button" class="btn" data-action="undo" ${ui.busy || !(g.reviews ?? []).length ? 'disabled' : ''}>Undo last decision</button>
      <button type="button" class="btn primary" data-action="new" ${ui.busy ? 'disabled' : ''}>New game</button>
    </div>`;
}

function decisionScreen(g) {
  const count = g.labels.length;
  const round = g.state?.race_state?.round;
  const event = g.state?.event;
  const eventText = event && event !== g.phase ? esc(event) : '';
  const facts = [eventText, round !== undefined ? `Round ${round}` : ''].filter(Boolean).join(' · ');
  const filter = count > TOP_N
    ? `<div class="filter">
        <input type="search" id="opt-filter" placeholder="Filter, e.g. “Red” or “1000”" value="${esc(ui.filter)}" aria-label="Filter options">
        <button type="button" class="btn small toggle" data-action="show-all" aria-pressed="${ui.showAll}">${ui.showAll ? `Top ${TOP_N} only` : 'Show all'}</button>
      </div>`
    : '';
  return `<div class="panel-head">
      <h2 class="title">Your move: ${esc(phaseName(g.phase))}</h2>
      <span class="sub">Race ${g.race} of 10</span>
    </div>
    ${facts ? `<p class="event">${facts}</p>` : ''}
    <p class="method-note">${methodNote(g.advice.method, g.advice.samples, count, g.advice.refined?.length ?? 0, refinedSamplesFor(g.race))}</p>
    ${filter}
    <ol class="options" id="optlist"></ol>
    <div class="list-foot" id="optfoot"></div>
    <details class="explain">
      <summary>What do these numbers mean?</summary>
      <p><b>Win chance</b> is the model's estimate of your chance to win the whole game if you take that option and everyone plays on as the model expects. Higher is better.</p>
      <p><b>Δ</b> is how many percentage points (pp) the option is behind the best one. That gap is what the decision costs you; your review adds it up.</p>
      <p><b>Best</b> marks the model's top option; <b>Checklist</b> marks what the simple rule-of-thumb checklist would pick.</p>
      <p>“Valued by the model” means the fitted model scores the position directly. “Replayed over N streams” means the rest of the race was simulated N times for every option (the same random streams for each) and the model scored the position at the next race. With few streams, differences of a point or two can be luck.</p>
      <p>The bar shows how far behind the best an option is: the best fills it, and it empties towards the option furthest behind among those shown (the scale always covers at least ${MIN_BAR_SPAN_PP} pp, so near-ties stay visibly long). Bar colour: green within 0.5 pp of the best, amber within 2 pp, red more than 2 pp behind.</p>
    </details>`;
}

// Re-scored options rank above rough screens: a rough value can look higher only by luck.
function rankedOptions(g) {
  const values = g.advice.values;
  const refined = new Set(g.advice.refined ?? []);
  const rough = (id) => refined.size > 0 && !refined.has(id);
  return values
    .map((value, id) => ({ id, value, label: g.labels[id], rough: rough(id) }))
    .sort((a, b) => a.rough - b.rough || b.value - a.value || a.id - b.id)
    .map((o, i) => ({ ...o, rank: i + 1 }));
}

function renderOptionList() {
  const g = ui.game;
  const list = $('optlist');
  if (!list) return;
  const ranked = rankedOptions(g);
  const bestValue = g.advice.values[g.advice.best];
  const terms = ui.filter.toLowerCase().split(/\s+/).filter(Boolean);
  let shown;
  if (terms.length) {
    shown = ranked.filter((o) => terms.every((t) => o.label.toLowerCase().includes(t)));
  } else if (ui.showAll || ranked.length <= TOP_N) {
    shown = ranked;
  } else {
    shown = ranked.slice(0, TOP_N);
    const checklist = ranked.find((o) => o.id === g.advice.checklist);
    if (checklist && checklist.rank > TOP_N) shown.push(checklist);
  }
  const span = Math.max(MIN_BAR_SPAN_PP, ...shown.filter((o) => !o.rough).map((o) => (bestValue - o.value) * 100));
  list.innerHTML = shown.map((o) => optionRow(o, g, bestValue, span)).join('')
    || '<li class="empty">No option matches the filter.</li>';

  const foot = $('optfoot');
  if (ranked.length > TOP_N) {
    const extra = !terms.length && !ui.showAll && shown.length > TOP_N ? ' (plus the checklist pick)' : '';
    foot.textContent = `Showing ${nf.format(shown.length)} of ${nf.format(ranked.length)} options${extra}.`;
  } else {
    foot.textContent = '';
  }
}

function optionRow(o, g, bestValue, span) {
  const delta = (bestValue - o.value) * 100;
  const barWidth = 4 + 96 * Math.min(1, Math.max(0, 1 - delta / span));
  const cls = lossClass(delta);
  const isBest = o.id === g.advice.best;
  const badges = (isBest ? '<span class="badge best">BEST</span>' : '')
    + (o.id === g.advice.checklist ? '<span class="badge cl">CHECKLIST</span>' : '');
  return `<li><button type="button" class="opt${isBest ? ' is-best' : ''}" data-take="${o.id}" ${ui.busy ? 'disabled' : ''}
      title="Take this option">
    <span class="opt-rank num">${o.rank}</span>
    <span class="opt-label">${esc(o.label)}${badges}</span>
    <span class="opt-bar ${cls}" aria-hidden="true"><span style="width:${barWidth.toFixed(1)}%"></span></span>
    <span class="opt-pct num">${o.rough ? '~' : ''}${pct(o.value)}</span>
    <span class="opt-delta num ${o.rough ? '' : cls}">${isBest ? 'best' : o.rough ? 'rough' : delta < 0.05 ? 'tied' : `−${ppText(delta)}`}</span>
  </button></li>`;
}

/* ---------- game over ---------- */

function overScreen(g) {
  const u = g.utility_sixths ?? [];
  const top = Math.max(...u);
  const winners = u.map((v, i) => (v === top && v > 0 ? i : -1)).filter((i) => i >= 0);
  let verdict;
  let cls = '';
  if (winners.length === 1 && winners[0] === 0) { verdict = 'You won the game!'; cls = 'win'; }
  else if (winners.includes(0)) { verdict = `You shared the win with ${winners.filter((i) => i).map(seatName).join(' and ')}.`; cls = 'win'; }
  else if (winners.length === 1) { verdict = `${seatName(winners[0])} won the game.`; cls = 'lose'; }
  else if (winners.length) { verdict = `${winners.map(seatName).join(' and ')} shared the win.`; cls = 'lose'; }
  else verdict = 'Nobody won the game.';

  const resultText = (v) => (v === 6 ? 'Sole winner' : v > 0 ? `Shared win (${v}/6)` : '—');
  const rows = (g.wealth ?? []).map((w, i) => `<tr class="${i === 0 ? 'mine' : ''}">
      <td>${seatName(i)}</td><td class="r num">${kr(w)}</td><td>${resultText(u[i] ?? 0)}</td></tr>`).join('');

  const reviews = g.reviews ?? [];
  const worst = reviews.map((r, i) => ({ r, i, loss: lossOf(r) }))
    .filter((x) => x.loss > 0.5)
    .sort((a, b) => b.loss - a.loss)
    .slice(0, 5);
  const mistakes = worst.length
    ? `<ol class="mistakes">${worst.map(({ r, i, loss }) => `<li><button type="button" class="mistake" data-review="${i}">
        <span class="loss ${lossClass(loss)}" style="width:4.4em">−${loss.toFixed(1)}</span>
        <span><span class="rv-where">Race ${r.race} · ${esc(phaseName(r.phase))}</span><br>
        You chose <b>${esc(r.chosen.label)}</b> (${pct(r.chosen.value)}); best was <b>${esc(r.best.label)}</b> (${pct(r.best.value)}).</span>
      </button></li>`).join('')}</ol>`
    : '<p class="empty">No decision cost more than 0.5 pp. A clean game by the model\'s measure.</p>';

  return `<div class="panel-head"><h2 class="title">Game over</h2><span class="sub">after race ${g.race}</span></div>
    <p class="verdict ${cls}">${esc(verdict)}</p>
    <div class="table-wrap"><table>
      <thead><tr><th>Stable</th><th class="r">Final wealth</th><th>Result</th></tr></thead>
      <tbody>${rows}</tbody>
    </table></div>
    <p class="muted">Final Toto pot: ${kr(g.toto ?? 0)}</p>
    <h3>Your biggest mistakes</h3>
    ${reviewStats(reviews)}
    ${mistakes}
    <div class="actions">
      <button type="button" class="btn primary" data-action="new" ${ui.busy ? 'disabled' : ''}>New game</button>
      <button type="button" class="btn" data-action="undo" ${ui.busy || !reviews.length ? 'disabled' : ''}>Undo last decision</button>
    </div>`;
}

/* ---------- review ---------- */

function reviewStats(reviews) {
  if (!reviews.length) return '';
  const losses = reviews.map(lossOf);
  const total = losses.reduce((a, b) => a + b, 0);
  const matched = reviews.filter((r) => r.chosen.id === r.best.id).length;
  const bad = losses.filter((l) => l > 2).length;
  return `<div class="stats">
    <div class="stat"><b>${reviews.length}</b><span>decisions</span></div>
    <div class="stat"><b>${total.toFixed(1)} pp</b><span>total loss</span></div>
    <div class="stat"><b>${(total / reviews.length).toFixed(2)} pp</b><span>average loss</span></div>
    <div class="stat"><b>${Math.round((matched / reviews.length) * 100)}%</b><span>matched best</span></div>
    <div class="stat"><b>${bad}</b><span>over 2 pp</span></div>
  </div>`;
}

function renderReview() {
  const g = ui.game;
  const el = $('review');
  if (!g || g.status === 'none') { el.innerHTML = ''; return; }
  const reviews = g.reviews ?? [];
  const sort = ui.reviewSort ?? (g.status === 'over' ? 'loss' : 'time');
  let items = reviews.map((r, i) => ({ r, i, loss: lossOf(r) }));
  if (ui.mistakesOnly) items = items.filter((x) => x.loss > 0.5);
  if (sort === 'loss') items.sort((a, b) => b.loss - a.loss || a.i - b.i);
  else items.reverse();

  const body = !reviews.length
    ? '<p class="empty">Your decisions will be scored here as you play.</p>'
    : items.length
      ? `<ol class="reviews">${items.map(reviewItem).join('')}</ol>`
      : '<p class="empty">No mistakes over 0.5 pp so far.</p>';

  el.innerHTML = `<div class="panel-head"><h2>Your decisions</h2><span class="sub">loss = best − chosen win chance</span></div>
    ${reviewStats(reviews)}
    ${reviews.length ? `<div class="review-controls" role="group" aria-label="Sort and filter">
      <button type="button" class="btn small toggle" data-sort="time" aria-pressed="${sort === 'time'}">Newest first</button>
      <button type="button" class="btn small toggle" data-sort="loss" aria-pressed="${sort === 'loss'}">Biggest loss</button>
      <label><input type="checkbox" id="mistakes-only" ${ui.mistakesOnly ? 'checked' : ''}> Mistakes only</label>
    </div>` : ''}
    ${body}`;
}

function reviewItem({ r, i, loss }) {
  const pick = (name, o) => {
    const d = (r.best.value - o.value) * 100;
    return `<dt>${name}</dt><dd>${esc(o.label)}</dd>
      <dd class="v">${pct(o.value)}${d > 0.0001 ? `<small>−${ppText(d)}</small>` : ''}</dd>`;
  };
  const top = (r.top ?? []).map((o) => `<li>${esc(o.label)} <span class="num muted">${pct(o.value)}</span>${o.id === r.chosen.id ? ' <span class="badge you">YOU</span>' : ''}</li>`).join('');
  return `<li id="rev-${i}"><details data-review="${i}" ${ui.expanded.has(i) ? 'open' : ''}>
    <summary>
      <span class="loss ${lossClass(loss)}">${loss > 0.05 ? `−${loss.toFixed(1)}` : '0.0'}</span>
      <span><span class="rv-where">#${i + 1} · Race ${r.race} · ${esc(phaseName(r.phase))}</span><br>
      <span class="rv-label">${esc(r.chosen.label)}</span></span>
    </summary>
    <div class="rv-body">
      <dl class="rv-picks">${pick('YOU', r.chosen)}${pick('BEST', r.best)}${pick('CHECKLIST', r.checklist)}</dl>
      ${top ? `<h4 class="muted" style="margin-top:8px;font-size:.8rem">Top options</h4><ol>${top}</ol>` : ''}
      <p class="muted" style="margin:6px 0 0">${r.refined_samples ? `${nf.format(r.count)} options · your choice, the best and the checklist pick compared on the same ${nf.format(r.refined_samples)} fresh simulated races` : methodNote(r.method, r.samples, r.count)}</p>
    </div>
  </details></li>`;
}

function focusReview(i) {
  ui.expanded.add(i);
  render();
  const li = $(`rev-${i}`);
  if (!li) return;
  li.scrollIntoView({ behavior: 'smooth', block: 'center' });
  li.classList.remove('flash');
  void li.offsetWidth;
  li.classList.add('flash');
}

/* ---------- state panels ---------- */

function renderStables() {
  const g = ui.game;
  const s = displayState(g);
  const el = $('stables');
  if (!s) { el.innerHTML = ''; return; }
  const horses = horseIndex(s);
  const cards = s.seats.map((seat) => {
    const counts = new Map();
    for (const h of seat.holdings) {
      const name = holdingName(h);
      counts.set(name, (counts.get(name) ?? 0) + 1);
    }
    const holdings = [...counts].map(([name, n]) => {
      const horse = horses.get(name);
      return `<span class="chip">${horse ? swatch(horse.color) : ''}${esc(name)}${n > 1 ? `&nbsp;×${n}` : ''}</span>`;
    }).join('');
    return `<div class="stable${seat.seat === 0 ? ' you' : ''}${seat.eliminated ? ' out' : ''}">
      <h3><span>${seatName(seat.seat)}</span>${seat.eliminated ? '<span class="badge cl">OUT</span>' : ''}</h3>
      <dl class="kv">
        <dt>Cash</dt><dd>${kr(seat.cash)}</dd>
        <dt>Debt</dt><dd>${kr(seat.debt)}</dd>
        <dt>Shares</dt><dd>${seat.shares}</dd>
        <dt>Insured</dt><dd>${seat.insured ? 'Yes' : 'No'}</dd>
      </dl>
      ${holdings ? `<div class="chips">${holdings}</div>` : '<div class="chips"><span class="muted" style="font-size:.82rem">No holdings</span></div>'}
    </div>`;
  }).join('');
  el.innerHTML = `<div class="panel-head"><h2>Stables</h2>${staleNote(g)}</div><div class="stables">${cards}</div>`;
}

function renderCompanies() {
  const g = ui.game;
  const el = $('companies');
  if (!g || g.status === 'none' || !g.companies) { el.innerHTML = ''; return; }
  const rows = Object.keys(COMPANY_NAMES).filter((k) => k in g.companies).map((k) => {
    const owner = companyOwner(g.companies[k]);
    return `<dt>${COMPANY_NAMES[k]}</dt><dd class="${owner === 'You' ? 'owner-you' : ''}">${esc(owner)}</dd>`;
  }).join('');
  el.innerHTML = `<div class="panel-head"><h2>Companies</h2></div><dl class="companies">${rows}</dl>`;
}

function renderResults() {
  const g = ui.game;
  const el = $('results');
  if (!g || g.status === 'none') { el.innerHTML = ''; return; }
  const results = g.race_results ?? [];
  const horses = horseIndex(displayState(g));
  const rows = results.map((r) => {
    const horse = horses.get(r.winner);
    const mine = horse && ownerName(horse.owner) === 'You';
    return `<tr class="${mine ? 'mine' : ''}">
      <td class="num">${r.race}</td>
      <td class="wrap">${r.status === 'played' ? `${horse ? swatch(horse.color) : ''}${esc(r.winner ?? '—')}` : `<span class="muted">${esc(r.status)}</span>`}</td>
      <td class="r num">${r.round ?? ''}</td>
      <td class="r num">${r.odds ? `${r.odds}:1` : '—'}</td>
      <td class="r num" title="${r.toto ? kr(r.toto) : ''}">${r.toto ? compactKr(r.toto) : '—'}</td>
    </tr>`;
  }).join('');
  el.innerHTML = `<div class="panel-head"><h2>Race results</h2></div>
    ${results.length ? `<div class="table-wrap"><table class="compact">
      <thead><tr><th title="Race">#</th><th>Winner</th><th class="r" title="Rounds">Rd</th><th class="r">Odds</th><th class="r" title="Toto payout (kr)">Toto</th></tr></thead>
      <tbody>${rows}</tbody></table></div>` : '<p class="empty">No races run yet.</p>'}`;
}

function renderRace() {
  const g = ui.game;
  const s = displayState(g);
  const el = $('race');
  if (!s) { el.innerHTML = ''; return; }
  const horses = horseIndex(s);
  const horseCell = (name) => {
    const h = horses.get(name);
    return `${h ? swatch(h.color) : ''}${esc(name)}`;
  };
  const facts = [
    `<span class="pill">Toto pot <b class="num">${kr(s.pot ?? 0)}</b></span>`,
    `<span class="pill">Entry fee <b class="num">${kr(s.entry_fee_kr ?? 0)}</b></span>`,
    s.race_state?.round !== undefined ? `<span class="pill">Round ${s.race_state.round}</span>` : '',
    s.seat_order?.length ? `<span class="pill">Turn order: ${s.seat_order.map(seatName).join(' → ')}</span>` : '',
  ].join('');

  const entered = (s.entries ?? []).flat();
  const entries = entered.length
    ? `<div class="chips">${entered.map((n) => {
      const h = horses.get(n);
      return `<span class="chip">${horseCell(n)}&nbsp;<span class="muted">· ${esc(h ? ownerName(h.owner) : '?')}</span></span>`;
    }).join('')}</div>`
    : '<p class="empty">No horses entered yet.</p>';

  const bySeat = new Map();
  for (const b of s.bets ?? []) {
    if (!bySeat.has(b.seat)) bySeat.set(b.seat, []);
    bySeat.get(b.seat).push(b);
  }
  const bets = bySeat.size
    ? `<div class="bets">${[...bySeat].map(([seat, list]) => `<div><span class="who">${seatName(seat)}</span>
        ${list.map((b) => `<span class="chip">${swatch(b.color)}${nf.format(b.kr)}</span>`).join(' ')}
        <span class="muted num" style="white-space:nowrap">= ${kr(list.reduce((a, b) => a + b.kr, 0))}</span></div>`).join('')}</div>`
    : '<p class="empty">No bets placed yet.</p>';

  const positions = s.positions ?? [];
  const posTable = positions.length
    ? `<div class="table-wrap"><table>
        <thead><tr><th>Horse</th><th>Owner</th><th class="r">Field</th><th class="r">Last move</th><th>Status</th><th>Notes</th></tr></thead>
        <tbody>${[...positions].sort((a, b) => b.field - a.field).map((p) => {
          const h = horses.get(p.horse);
          const owner = h ? ownerName(h.owner) : '';
          const notes = [p.star && 'star jockey', p.steady && 'steady', p.skip && 'skips', p.waiting && p.waiting !== 'Free' && esc(p.waiting)].filter(Boolean).join(', ');
          return `<tr class="${owner === 'You' ? 'mine' : ''}"><td>${horseCell(p.horse)}</td><td>${esc(owner)}</td>
            <td class="r num">${p.field}</td><td class="r num">${p.last_move}</td><td>${esc(p.status)}</td><td>${notes || '<span class="muted">—</span>'}</td></tr>`;
        }).join('')}</tbody></table></div>`
    : '';

  el.innerHTML = `<div class="panel-head"><h2>Race ${g.race}</h2><span class="sub">${g.state ? esc(s.event ?? '') : 'as at your last decision'}</span></div>
    <div class="race-facts">${facts}</div>
    <h3>Entries</h3>${entries}
    <h3>Bets</h3>${bets}
    ${posTable ? `<h3>On the track</h3>${posTable}` : ''}`;
}

function renderHorses() {
  const g = ui.game;
  const s = displayState(g);
  const el = $('horses');
  if (!s) { el.innerHTML = ''; return; }
  const rank = (owner) => {
    const i = OWNER_ORDER.indexOf(ownerName(owner));
    return i < 0 ? OWNER_ORDER.length : i;
  };
  const list = [...s.horses].sort((a, b) => rank(a.owner) - rank(b.owner) || a.age - b.age || a.name.localeCompare(b.name));
  const rows = list.map((h) => {
    const owner = ownerName(h.owner);
    return `<tr class="${owner === 'You' ? 'mine' : ''}">
      <td>${swatch(h.color)}${esc(h.name)}</td><td>${esc(h.color)}</td>
      <td class="r num">${h.age}</td><td class="r num">${h.wins}</td><td class="r num">${kr(h.value_kr)}</td>
      <td>${esc(owner)}</td><td>${h.sick ? '<span class="badge cl">SICK</span>' : ''}</td></tr>`;
  }).join('');
  const mine = list.filter((h) => ownerName(h.owner) === 'You').length;
  el.innerHTML = `<div class="panel-head"><h2>Horses</h2><span class="sub">you own ${mine} · yours first${g.state ? '' : ' · as at your last decision'}</span></div>
    <div class="table-wrap"><table>
      <thead><tr><th>Name</th><th>Colour</th><th class="r">Age</th><th class="r">Wins</th><th class="r">Value</th><th>Owner</th><th>Sick</th></tr></thead>
      <tbody>${rows}</tbody></table></div>`;
}

function renderLog() {
  const g = ui.game;
  const el = $('log');
  if (!g || g.status === 'none') { el.innerHTML = ''; return; }
  const entries = (g.log ?? []).filter((e) => ui.logMine || e.seat !== 0);
  const byRace = new Map();
  for (const e of entries) {
    if (!byRace.has(e.race)) byRace.set(e.race, []);
    byRace.get(e.race).push(e);
  }
  const races = [...byRace.keys()].sort((a, b) => b - a);
  const groups = races.map((race) => {
    const open = ui.logOpen.get(race) ?? race === g.race;
    const list = byRace.get(race);
    return `<details data-log-race="${race}" ${open ? 'open' : ''}>
      <summary>Race ${race} <span class="muted">· ${list.length} move${list.length === 1 ? '' : 's'}</span></summary>
      <ol>${list.map((e) => `<li class="${e.seat === 0 ? 'mine' : ''}"><span>${seatName(e.seat)}<br><span class="ph">${esc(phaseName(e.phase))}</span></span><span>${esc(e.label)}</span></li>`).join('')}</ol>
    </details>`;
  }).join('');
  el.innerHTML = `<div class="panel-head"><h2>Computer moves</h2>
      <label class="log-toggle"><input type="checkbox" id="log-mine" ${ui.logMine ? 'checked' : ''}> include mine</label></div>
    <div class="log">${groups || '<p class="empty">No moves yet.</p>'}</div>`;
}

/* ---------- render & events ---------- */

function render() {
  renderHeader();
  renderDecisionPanel();
  renderRace();
  renderHorses();
  renderStables();
  renderCompanies();
  renderResults();
  renderReview();
  renderLog();
  document.title = ui.game?.status === 'decision'
    ? `Race ${ui.game.race} · ${phaseName(ui.game.phase)} — Klassisk Derby`
    : 'Klassisk Derby';
}

$('new-form').addEventListener('submit', (e) => {
  e.preventDefault();
  requestNewGame();
});
$('undo-btn').addEventListener('click', undo);
$('confirm-new-yes').addEventListener('click', startNewGame);
$('confirm-new-no').addEventListener('click', () => { ui.confirmNew = false; render(); });
$('error-close').addEventListener('click', () => { ui.error = null; render(); });

document.addEventListener('click', (e) => {
  const take = e.target.closest('[data-take]');
  if (take && !take.disabled) { takeOption(Number(take.dataset.take)); return; }
  const action = e.target.closest('[data-action]');
  if (action && !action.disabled) {
    if (action.dataset.action === 'new') requestNewGame();
    else if (action.dataset.action === 'undo') undo();
    else if (action.dataset.action === 'show-all') {
      ui.showAll = !ui.showAll;
      action.setAttribute('aria-pressed', String(ui.showAll));
      action.textContent = ui.showAll ? `Top ${TOP_N} only` : 'Show all';
      renderOptionList();
    }
    return;
  }
  const sort = e.target.closest('[data-sort]');
  if (sort) { ui.reviewSort = sort.dataset.sort; renderReview(); return; }
  const mistake = e.target.closest('button[data-review]');
  if (mistake) focusReview(Number(mistake.dataset.review));
});

document.addEventListener('input', (e) => {
  if (e.target.id === 'opt-filter') { ui.filter = e.target.value; renderOptionList(); }
});

document.addEventListener('change', (e) => {
  if (e.target.id === 'mistakes-only') { ui.mistakesOnly = e.target.checked; renderReview(); }
  else if (e.target.id === 'log-mine') { ui.logMine = e.target.checked; renderLog(); }
});

document.addEventListener('toggle', (e) => {
  const d = e.target;
  if (d.dataset?.review !== undefined && d.tagName === 'DETAILS') {
    const i = Number(d.dataset.review);
    if (d.open) ui.expanded.add(i); else ui.expanded.delete(i);
  } else if (d.dataset?.logRace !== undefined) {
    const race = Number(d.dataset.logRace);
    if (d.open === (race === ui.game?.race)) ui.logOpen.delete(race);
    else ui.logOpen.set(race, d.open);
  }
}, true);

send('GET', '/api/game', 'Loading the current game…');
