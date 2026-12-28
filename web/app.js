'use strict';

const SEAT_NAMES = ['You', 'Computer 1', 'Computer 2'];
const PHASE_NAMES = {
  manage: 'Management plan', fall: 'Star jockey fall',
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

function methodNote(method, samples, count, refinedCount = 0, refinedSamples = 0, exactPolicy = null) {
  const opts = count === undefined ? '' : `${nf.format(count)} option${count === 1 ? '' : 's'} · `;
  if (method === 'exact') {
    if (exactPolicy === 'best-vs-sprint' || exactPolicy === 'best-vs-checklist') {
      const rival = exactPolicy === 'best-vs-sprint' ? 'Sprint' : 'Checklist';
      return `${opts}exact final-race search. You maximize your win share at each later choice. Both rivals follow ${rival} for the rest of the race.`;
    }
    return `${opts}exact final-race search. Each seat maximizes its own win share and takes the first listed action on a tie.`;
  }
  if (method === 'native') return `${opts}${nf.format(samples)} shared race simulations per option. The neural model estimates win share after the race. The final race uses actual payouts.`;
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
  const params = new URLSearchParams();
  if (raw) params.set('seed', raw);
  if (ui.game?.bots) {
    params.set('bot', $('opponent').value);
    params.set('v', ui.game.version);
  }
  send('POST', params.size ? `/api/new?${params}` : '/api/new', 'Dealing a new game…', { fresh: true });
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
  const save = $('save-game');
  if (save) {
    save.hidden = !g?.can_save || Boolean(ui.busy);
    if (!save.hidden) save.href = `/api/save?v=${g.version}`;
  }
  $('undo-btn').disabled = Boolean(ui.busy) || reviews.length === 0;
  $('new-btn').disabled = Boolean(ui.busy);
  $('seed').disabled = Boolean(ui.busy);
  const opponent = $('opponent');
  $('opponent-label').hidden = !g?.bots;
  if (g?.bots && !opponent.innerHTML) {
    const options = bots => bots.map(bot => `<option value="${esc(bot)}">${esc(bot)}</option>`).join('');
    opponent.innerHTML = g.bot_groups
      ? Object.entries(g.bot_groups).map(([label, bots]) =>
          `<optgroup label="${esc(label)}">${options(bots)}</optgroup>`).join('')
      : options(g.bots);
    opponent.value = g.bot;
  }
  opponent.disabled = Boolean(ui.busy);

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
    <p>You play the first stable over ten races. At every decision the advisor estimates your chance
    to win the game for each option. You can review each decision afterwards.</p>
    ${ui.game.bot_groups ? `<p class="muted">Choose Quick play for short turns or General search for tougher opponents.
      The trained specialists expect to face the named rival. Changing the selection takes effect in the next game.</p>`
      : '<p class="muted">The server can take a few seconds to compute advice for your next decision.</p>'}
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

function raceForecast({ runners, expected_gross_per_krone: payouts, assumption }) {
  const rows = Object.entries(payouts).sort((a, b) => b[1] - a[1]);
  return `<details class="explain">
    <summary>Race forecast and expected payouts</summary>
    <div class="table-wrap">
      <table class="compact">
        <thead><tr><th>Colour</th><th>Runner and win chance</th><th class="r">Gross per kr</th></tr></thead>
        <tbody>${rows.map(([colour, gross]) => {
          const field = runners.filter(r => r.color === colour);
          return `<tr><td>${swatch(colour)}${esc(colour)}</td>
            <td class="wrap">${field.map(r => `${esc(r.horse)} ${pct(r.first)}`).join('<br>')}</td>
            <td class="r">${gross.toFixed(2)} kr</td></tr>`;
        }).join('')}</tbody>
      </table>
    </div>
    <p>These estimates cover this race. A colour pays if any of its runners wins. The choice rankings below use the whole game's winning chances.</p>
    <p class="muted">${esc(assumption)}</p>
  </details>`;
}

function comparisonPanel(g) {
  const samples = g.advice.compare_samples;
  if (!samples) return '';
  const rivals = esc(g.advice.audit_rival ?? 'sprint');
  const continuation = `Sprint plays your remaining moves against two ${rivals} opponents.`;
  if (!g.comparison) {
    const count = Math.min(4, g.labels.length);
    return `<p><button class="btn small" type="button" data-action="compare" ${ui.busy ? 'disabled' : ''}>
      Check the top ${count} in full games</button> <small class="muted">${nf.format(samples)} fresh draws per choice. ${continuation}</small></p>`;
  }
  const rows = g.comparison.map((row, i) => {
    const [low, high] = row.simultaneous_ci95.map(v => ppText(v * 100));
    const interval = i === 0 ? 'Reference' : `${low} to ${high}`;
    const score = row.unresolved ? `${pct(row.win)}–${pct(row.upper)}` : pct(row.win);
    return `<tr><td class="wrap">${esc(g.labels[row.id])}</td><td class="r">${score}</td><td class="wrap">${interval}</td></tr>`;
  });
  return `<details class="explain" open>
    <summary>Full-game comparison</summary>
    <div class="table-wrap">
      <table class="compact"><thead><tr><th>Choice</th><th class="r">Win share</th><th>Gap vs first</th></tr></thead>
      <tbody>${rows.join('')}</tbody></table>
    </div>
    <p>Each choice used the same ${nf.format(samples)} fresh draws. ${continuation}
       The 95% intervals cover all comparisons here. A gap that spans zero leaves the order uncertain.</p>
    ${g.comparison.some(r => r.unresolved) ? '<p class="noise">Ranges in win share include games that reached unresolved rules.</p>' : ''}
  </details>`;
}

function confidencePanel(g) {
  const budget = g.advice.check_budget;
  if (!budget) return '';
  const result = g.certificate;
  if (!result) {
    return `<p><button class="btn small" type="button" data-action="check-all" ${ui.busy ? 'disabled' : ''}>
      Check all ${nf.format(g.labels.length)} choices</button>
      <small class="muted">Use up to ${nf.format(budget)} full games to bound the gap to the best choice.</small></p>`;
  }
  // Round the reported upper bound outwards.
  const gap = (Math.ceil(result.regret_upper * 10000) / 100).toFixed(2);
  const conclusion = result.regret_upper === 0
    ? 'No other choice has a higher expected win share at 95% confidence.'
    : `At 95% confidence, another choice could improve expected win share by at most ${gap} percentage points.`;
  return `<details class="explain" open>
    <summary>Full-menu result · ${nf.format(result.spent)} games</summary>
    <p><b>${esc(g.labels[result.id])}</b></p>
    <p>${conclusion} ${result.within_tolerance ? '' : 'The budget ran out before the gap reached one point.'}</p>
    <p>Sprint plays your remaining moves against two ${esc(g.advice.audit_rival)} opponents.
      The list below keeps the original quick estimates.</p>
    ${result.unresolved ? `<p class="noise">The bound allows for ${nf.format(result.unresolved)} unresolved games.</p>` : ''}
    <button class="btn small" type="button" data-take="${result.id}" ${ui.busy ? 'disabled' : ''}>Play this choice</button>
  </details>`;
}

function scenarioPanel(g) {
  const budget = g.advice.scenario_budget;
  if (!budget) return '';
  const result = g.robust;
  if (!result) {
    return `<details class="explain">
      <summary>Would different opponents change the choice?</summary>
      <p>Find one move that holds up across several matchups. Sprint plays your remaining turns.
        Both opponents use the same style in each test (${g.advice.styles.map(esc).join(', ')}).</p>
      <button class="btn small" type="button" data-action="scenarios" ${ui.busy ? 'disabled' : ''}>
        Compare opponent styles</button>
      <small class="muted">Up to ${nf.format(budget)} full games</small>
    </details>`;
  }
  const rows = result.by_scenario.map((scenario, i) => {
    const r = result.estimates[i];
    const score = r.unresolved ? `${pct(r.win)}–${pct(r.upper)}` : pct(r.win);
    return `<tr><td>${esc(scenario.policies[1])}</td><td class="r">${score}</td>
      <td class="wrap">${esc(g.labels[scenario.id])}</td></tr>`;
  });
  const points = bound => (Math.ceil(bound * 10000) / 100).toFixed(2);
  return `<details class="explain" open>
    <summary>Opponent styles · ${nf.format(result.spent)} games</summary>
    <p>Suggested compromise <b>${esc(g.labels[result.id])}</b></p>
    <div class="table-wrap">
      <table class="compact"><thead><tr><th>Opponents</th><th class="r">Compromise win share</th>
      <th>Leader in this sample</th></tr></thead><tbody>${rows.join('')}</tbody></table>
    </div>
    <p>The estimate uses Sprint for your later turns. Choose one move before knowing the matchup.
      The aim is to keep the largest drop from any matchup’s best move as small as possible.</p>
    <p>At 95% confidence the largest drop is at most ${points(result.regret_upper)} percentage points.
      A different compromise could reduce it by at most ${points(result.minimax_gap_upper)} points.</p>
    ${!result.within_tolerance ? '<p class="noise">The test ran out of games before it could narrow the choice to one point.</p>' : ''}
    ${result.unresolved ? `<p class="noise">Bounds include ${nf.format(result.unresolved)} games with unresolved rules.</p>` : ''}
    <button class="btn small" type="button" data-take="${result.id}" ${ui.busy ? 'disabled' : ''}>Play this choice</button>
  </details>`;
}

function planPanel(g) {
  const pilot = g.advice.plan_draws;
  if (!pilot) return '';
  if (!g.plans) {
    const goal = {
      manage: 'entries, jockey, bets and insurance',
      entry: 'jockey, bets and insurance',
      jockey: 'bets and insurance',
      bet: 'insurance after each bet',
    }[g.phase];
    return `<p><button class="btn small" type="button" data-action="plan" ${ui.busy ? 'disabled' : ''}>
      Plan ahead</button> <small class="muted">Try all legal combinations of ${goal}.</small></p>`;
  }
  const { count, samples, shortlist, check_samples: checkSamples, confirmation, all_lines_bound: bound } = g.plans;
  const options = shortlist.map((choice, i) => {
    const own = choice.line.filter(m => m.policy === 'planned');
    const rivals = choice.line.filter(m => m.policy !== 'planned');
    const sequence = own.length ? own.map(m => esc(m.label)).join(' → ') : 'No later pre-race choice';
    const responses = rivals.map(m => `${seatName(m.seat)} · ${esc(m.label)}`).join('<br>');
    const audit = confirmation?.[i];
    let comparison = '';
    if (audit) {
      const [low, high] = audit.simultaneous_ci95;
      const verdict = !i ? 'Reference plan' : low > 0 ? 'Ahead of plan 1' : high < 0 ? 'Behind plan 1' : 'Gap uncertain';
      const gap = i ? ` · ${ppText(low * 100)} to ${ppText(high * 100)}` : '';
      comparison = `<p><b>${verdict}</b> · ${pct(audit.win)}${audit.unresolved ? `–${pct(audit.upper)}` : ''} through settlement${gap}</p>`;
    }
    return `<section class="plan-row">
      <div><b>${i + 1}. ${esc(g.labels[choice.id])}</b> · <span class="num">${pct(choice.win)}</span></div>
      <p>${sequence}</p>
      ${responses ? `<details><summary>Expected replies</summary><p>${responses}</p></details>` : ''}
      <small class="muted">Sampling error ±${ppText(choice.se * 100)}${choice.unresolved ? ` · ${choice.unresolved} unresolved` : ''}</small>
      ${comparison}
      <button class="btn small" type="button" data-take="${choice.id}" ${ui.busy ? 'disabled' : ''}>Play first move</button>
    </section>`;
  });
  const extra = options.slice(3);
  const showExtra = confirmation?.slice(3).some(r => r.simultaneous_ci95[0] > 0);
  return `<details class="explain" open>
    <summary>Pre-race plans · ${nf.format(count)} combinations</summary>
    <p>Each choice uses ${nf.format(pilot)} pilot draws to plan your later moves against two ${esc(g.advice.rollout_rival)} players.
      The scores use ${nf.format(samples)} fresh simulations per selected plan. Only the first move is played.
      Reconsider if a rival responds differently.</p>
    ${bound ? `<p><b>All ${nf.format(bound.lines)} combinations checked.</b> At 95% confidence,
      the most plan 1 could lose to a better pre-race plan is ${ppText(Math.ceil(bound.regret_upper * 1000) / 10)}
      with these opponents and Sprint playing your remaining turns.</p>` : ''}
    ${options.slice(0, 3).join('')}
    ${extra.length ? `<details ${showExtra ? 'open' : ''}>
      <summary>${extra.length} more ${extra.length === 1 ? 'plan' : 'plans'}</summary>
      ${extra.join('')}
    </details>` : ''}
    ${confirmation
      ? `<p>The settlement check used ${nf.format(checkSamples)} fresh games per plan and kept each line fixed through your last planned decision.
        The 95% intervals compare every other plan with plan 1. Sprint plays your later turns.</p>`
      : `<button class="btn small" type="button" data-action="check-plans" ${ui.busy ? 'disabled' : ''}>
        Check these plans in ${nf.format(checkSamples)} full games each</button>`}
    <p>The main list below keeps the original estimates with Sprint choosing your later moves.</p>
  </details>`;
}

function endgameProof(g) {
  const { proof, exact_policy: policy } = g.advice;
  if (!proof) return '';
  const assumption = policy === 'maxn'
    ? 'Each player maximizes their own win share and breaks ties in legal order.'
    : `You optimize your later choices against two ${policy === 'best-vs-sprint' ? 'Sprint' : 'Checklist'} players.`;
  return `<details class="explain" open>
    <summary>Proven endgame choice</summary>
    <p><b>${esc(g.labels[proof.id])}</b> is optimal under this assumption. ${assumption}</p>
    <p>After ${nf.format(proof.nodes)} nodes the lower bound is ${pct(proof.lower)}.
      The highest upper bound for any alternative is ${pct(proof.other_upper)}.
      The full tree is unfinished. The table below estimates a separate policy.</p>
    <button class="btn small" type="button" data-take="${proof.id}" ${ui.busy ? 'disabled' : ''}>Play this choice</button>
  </details>`;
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
    ${endgameProof(g)}
    <p class="method-note">${methodNote(g.advice.method, g.advice.samples, count, g.advice.refined?.length ?? 0, refinedSamplesFor(g.race), g.advice.exact_policy)}</p>
    ${g.bot ? `<p class="muted">Playing against two <b>${esc(g.bot)}</b> opponents.
      ${g.advice.method === 'exact' ? 'Hover over a choice for its exact fraction.' : `
        The ranking simulates Sprint against two ${esc(g.advice.rollout_rival ?? 'sprint')} players.
        ${g.advice.estimator ? `It uses the ${g.advice.calibrated ? 'calibrated ' : ''}${esc(g.advice.estimator)} model at the next market.` : ''}
        Hover over a choice for its sampling error.`}
    </p>` : ''}
    ${g.advice.unresolved ? `<p class="noise">${nf.format(g.advice.unresolved)} option simulations reached an unresolved rule. Each counts as zero in the estimate.</p>` : ''}
    ${g.race_forecast ? raceForecast(g.race_forecast) : ''}
    ${planPanel(g)}
    ${comparisonPanel(g)}
    ${confidencePanel(g)}
    ${scenarioPanel(g)}
    ${filter}
    <ol class="options" id="optlist"></ol>
    <div class="list-foot" id="optfoot"></div>
    <details class="explain">
      <summary>What do these numbers mean?</summary>
      <p><b>Win chance</b> is the model's estimate of your chance to win the whole game if you take that option and everyone plays on as the model expects. Higher is better.</p>
      <p><b>Δ</b> is the estimated gap from the highest prediction in percentage points (pp). Small gaps may come from sampling noise. Adding gaps across turns does not give a game's lost win probability.</p>
      <p><b>Best</b> marks the model's top option. <b>Checklist</b> marks the simple rule-of-thumb choice.</p>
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
  const se = g.advice.errors?.[o.id];
  const missing = g.advice.missing?.[o.id] ?? 0;
  const fraction = g.advice.fractions?.[o.id];
  const hint = fraction ? `Exact win share ${fraction}` : se == null ? 'Take this option' : `Sampling standard error ${ppText(100 * se)}. Excludes model error.${missing ? ' Unresolved draws ' + missing + '.' : ''}`;
  const badges = (isBest ? '<span class="badge best">BEST</span>' : '')
    + (o.id === g.advice.checklist ? '<span class="badge cl">CHECKLIST</span>' : '');
  return `<li><button type="button" class="opt${isBest ? ' is-best' : ''}" data-take="${o.id}" ${ui.busy ? 'disabled' : ''}
      title="${esc(hint)}">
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
        You chose <b>${esc(r.chosen.label)}</b> (${pct(r.chosen.value)}). The advisor preferred <b>${esc(r.best.label)}</b> (${pct(r.best.value)}).</span>
      </button></li>`).join('')}</ol>`
    : '<p class="empty">No estimated gap exceeded 0.5 percentage points.</p>';

  return `<div class="panel-head"><h2 class="title">Game over</h2><span class="sub">after race ${g.race}</span></div>
    <p class="verdict ${cls}">${esc(verdict)}</p>
    <div class="table-wrap"><table>
      <thead><tr><th>Stable</th><th class="r">Final wealth</th><th>Result</th></tr></thead>
      <tbody>${rows}</tbody>
    </table></div>
    <p class="muted">Final Toto pot: ${kr(g.toto ?? 0)}</p>
    <h3>Largest estimated gaps</h3>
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
    <div class="stat"><b>${Math.max(...losses).toFixed(1)} pp</b><span>largest estimated gap</span></div>
    <div class="stat"><b>${(total / reviews.length).toFixed(2)} pp</b><span>average estimated gap</span></div>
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
      : '<p class="empty">No estimated gaps over 0.5 pp so far.</p>';

  el.innerHTML = `<div class="panel-head"><h2>Your decisions</h2><span class="sub">estimated gap = best − chosen win share</span></div>
    ${reviewStats(reviews)}
    ${reviews.length ? `<div class="review-controls" role="group" aria-label="Sort and filter">
      <button type="button" class="btn small toggle" data-sort="time" aria-pressed="${sort === 'time'}">Newest first</button>
      <button type="button" class="btn small toggle" data-sort="loss" aria-pressed="${sort === 'loss'}">Largest gap</button>
      <label><input type="checkbox" id="mistakes-only" ${ui.mistakesOnly ? 'checked' : ''}> Gaps over 0.5 pp</label>
    </div>` : ''}
    ${body}`;
}

function auditNote(r) {
  const a = r.audit;
  if (!a || r.best.id === r.chosen.id) return '';
  if (a.missing) return '<p class="noise">Some audit games reached an unresolved rule. No reliable paired comparison is available.</p>';
  const gap = a.difference * 100;
  const radius = 1.96 * a.paired_se * 100;
  const [low, high] = a.simultaneous_ci95?.map((v) => 100 * v) ?? [gap - radius, gap + radius];
  const interpretation = low <= 0 && high >= 0
    ? 'The follow-up could not separate the two choices.'
    : gap > 0 ? 'The follow-up favored your choice.' : 'The follow-up favored the recommendation.';
  const counts = a.better === undefined ? '' : ` Your choice scored higher in ${nf.format(a.better)} pairs, lower in ${nf.format(a.worse)} and the same in ${nf.format(a.equal)}.`;
  return `<p class="muted"><b>${interpretation}</b> On ${nf.format(a.samples)} fresh simulations to the end of the game with Sprint against two ${esc(a.rival ?? 'sprint')} opponents, your choice scored ${pct(a.win)} and the recommendation scored ${pct(a.baseline)}.${counts} Your estimated difference was ${gap > 0 ? '+' : ''}${ppText(gap)} (95% sampling interval ${ppText(low)} to ${ppText(high)}).</p>`;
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
      ${auditNote(r)}
      ${ui.game?.can_save ? `<a class="btn small" href="/api/save?v=${ui.game.version}&amp;decision=${i}" download="derby-race-${r.race}-decision-${i+1}.game">Save position before this move</a>` : ''}
      ${top ? `<h4 class="muted" style="margin-top:8px;font-size:.8rem">Top options</h4><ol>${top}</ol>` : ''}
      <p class="muted" style="margin:6px 0 0">${r.refined_samples ? `${nf.format(r.count)} options · your choice, the best and the checklist pick compared on the same ${nf.format(r.refined_samples)} fresh simulated races` : methodNote(r.method, r.samples, r.count, 0, 0, r.exact_policy)}</p>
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
    const mine = r.winner_seat != null ? r.winner_seat === 0 : horse && ownerName(horse.owner) === 'You';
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
      <thead><tr><th title="Race">#</th><th>Winner</th><th class="r" title="Rounds">Rd</th><th class="r">Odds</th><th class="r" title="Toto balance (kr)">Toto</th></tr></thead>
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
  const decks = s.galop && s.chance ? `<details class="explain"><summary>Remaining cards</summary>
    ${[['Galop', s.galop], ['Chance', s.chance]].map(([name, d]) => `<p><b>${name}</b> · ${d.unknown.length} unseen<br>
      ${d.unknown.join(' · ') || 'None'}<br>Known returns in order · ${d.returns.join(' · ') || 'None'}</p>`).join('')}</details>` : '';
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
    ${posTable ? `<h3>On the track</h3>${posTable}` : ''}${decks}`;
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
    else if (action.dataset.action === 'plan') {
      send('POST', `/api/plan?v=${ui.game.version}`, 'Comparing plans through insurance…');
    }
    else if (action.dataset.action === 'check-plans') {
      send('POST', `/api/check-plans?v=${ui.game.version}`, 'Playing each plan through final settlement…');
    }
    else if (action.dataset.action === 'compare') {
      send('POST', `/api/compare?v=${ui.game.version}`, 'Testing the leading choices through the finish…');
    }
    else if (action.dataset.action === 'check-all') {
      send('POST', `/api/check-all?v=${ui.game.version}`, 'Checking all choices in full games…');
    }
    else if (action.dataset.action === 'scenarios') {
      send('POST', `/api/scenarios?v=${ui.game.version}`, 'Comparing opponent styles in full games…');
    }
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
