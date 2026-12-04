// Replay real 10-race sessions in Node and cross-check every player decision
// against the pinned native Roc CLI. No browser or network is required.
// node tests/verify_game_web.mjs --binary PATH_TO_MATCHING_NATIVE_BUILD
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Worker as NodeWorker } from 'node:worker_threads';
import { runInNewContext } from 'node:vm';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const argv = process.argv.slice(2);
function option(name, fallback) {
  const i = argv.indexOf(name);
  return i === -1 ? fallback : argv[i + 1];
}
const bin = resolve(option('--binary', join(root, 'derby')));
const tmp = mkdtempSync(join(tmpdir(), 'derby-web-test-'));
let nativeCalls = 0;

function native(operation, text) {
  const path = join(tmp, 'transcript.txt');
  writeFileSync(path, text);
  nativeCalls++;
  const output = execFileSync(bin, [operation, path], {
    encoding: 'utf8', maxBuffer: 32 * 1024 * 1024, stdio: ['ignore', 'pipe', 'pipe']
  });
  return JSON.parse(output);
}

function assertFinal(result) {
  assert.equal(result.status, 'terminal');
  assert.equal(result.phase, 'terminal');
  assert.equal(result.completed_races, 10);
  assert.equal(result.race, 10);
  assert.deepEqual(result.actions, []);
  assert.equal(result.legal_action_count, 0);
  assert.equal(result.seat, null);
  assert.equal(result.wealth_sixths.length, 3);
  assert.ok(result.wealth_sixths.every(Number.isSafeInteger));
  assert.deepEqual([...new Set(result.active_seats)], result.active_seats);
  assert.ok(result.active_seats.length > 0);
  const top = Math.max(...result.active_seats.map(i => result.wealth_sixths[i]));
  const winners = result.active_seats.filter(i => result.wealth_sixths[i] === top);
  assert.deepEqual(result.utility_sixths, [0, 1, 2].map(i => winners.includes(i) ? 6 / winners.length : 0));
}

function comparePlay(profile, changes, result) {
  // Game.run and TrainingPlay traverse a round by two distinct control paths.
  // Only actual deviations require a Game.run choose override.
  const play = native('play', [profile, ...changes].join('\n'));
  assert.equal(play.status, 'sampled-terminal');
  assert.equal(play.completed_races, 10);
  assert.deepEqual(play.wealth_sixths, result.wealth_sixths);
  assert.deepEqual(play.utility_sixths, result.utility_sixths);
  assert.equal(play.final_toto, result.toto);
  assert.deepEqual(result.active_seats, [0, 1, 2].filter(i => !play.eliminated_seats.includes(i)));
  const races = play.history.filter(e => Object.hasOwn(e, 'result'));
  assert.deepEqual(races.map(r => r.race), [1,2,3,4,5,6,7,8,9,10]);
  let pot = play.initial_toto;
  assert.equal(result.race_results.length, 10);
  for (const r of races) {
    pot = r.toto ?? pot; // A cancellation generates no Toto receipt.
    assert.ok(['finished', 'all-out', 'cancelled'].includes(r.result));
    const cancelled = r.result === 'cancelled', played = r.result === 'finished';
    assert.deepEqual(result.race_results[r.race - 1], {
      race:r.race, status:played ? 'played' : (cancelled ? 'cancelled' : 'abandoned'), winner:played ? r.winner : null,
      round:cancelled ? null : r.round, odds:played ? r.odds : null, toto:pot
    });
    assert.ok(Array.isArray(r.entries));
    if (r.result === 'cancelled') {
      assert.ok(r.entries.length < 2);
    } else {
      assert.ok(r.entries.length >= 2);
      assert.ok(r.round > 0 && Number.isSafeInteger(r.round));
      assert.ok(r.toto >= 0);
      if (r.result === 'finished') assert.ok(r.winner && Number.isFinite(r.odds));
    }
  }
  return races;
}

const transcript = (profile, answers) => [
  'training 1 11813', profile, ...answers.map(id => 'answer ' + id)
].join('\n');
function roll(seed) {
  let s = seed >>> 0;
  return () => (s = (Math.imul(s, 1664525) + 1013904223) >>> 0);
}

async function session(menu, seed, randomSeat) {
  const profile = 'game ' + seed + ' 0 strict\npolicies cash shares horses';
  const rng = roll(seed), answers = [], changes = [], phases = new Set();
  const history = [];
  let lastRace = 0, nChecks = 0, userChoices = 0, autos = 0;
  const eliminated = new Set();
  for (;;) {
    assert.ok(answers.length < 1600, 'Tournament failed to terminate');
    const saved = JSON.stringify({profile, answers});
    const text = transcript(profile, answers);
    const response = await menu(text);
    const oracle = native('training-menu', text);
    assert.deepEqual(response, oracle, 'public transcript mismatch at step ' + answers.length);
    assert.equal(response.answers_consumed, answers.length);
    assert.ok(response.race >= lastRace && response.race <= 10);
    lastRace = response.race;
    const previous = history.at(-1)?.race_results ?? [];
    assert.deepEqual(response.race_results.slice(0, previous.length), previous);
    assert.equal(response.race_results.length, response.status === 'menu' ? response.race - 1 : 10);
    history.push(response);
    if (response.status !== 'menu') {
      assertFinal(response);
      const races = comparePlay(profile, changes, response);
      assert.ok([...eliminated].every(id => !response.active_seats.includes(id)));
      if (seed === '17694035953553548110') assert.deepEqual(response.active_seats, [0, 1]);
      assert.ok(phases.has('entry') && phases.has('bet') && phases.has('manage1'));
      if (randomSeat != null) assert.ok(changes.length > 0 && autos > 0 && userChoices > 0);
      return {seed, answers: answers.length, deviations: changes.length, autos, userChoices,
              checkpoints: nChecks, phases: [...phases], raceResults: races.map(r => r.result),
              active: response.active_seats, final: response.wealth_sixths, utility: response.utility_sixths};
    }
    const {actions, policy_action_id: policy, seat} = response;
    assert.equal(actions.length, response.legal_action_count);
    assert.ok(actions.length >= 2 && actions.some(a => a.id === policy));
    assert.deepEqual(actions.map(a => a.id), Array.from({length: actions.length}, (_,i) => i));
    assert.ok(actions.every(a => a.label.length > 0));
    assert.equal(response.state.seats[seat].eliminated, false);
    for (const player of response.state.seats) {
      if (player.eliminated) eliminated.add(player.seat);
      else assert.ok(!eliminated.has(player.seat), 'Eliminated seat re-entered');
    }
    phases.add(response.phase.replace(/-[0-9]+$/, ''));
    // A serialized save is only the profile and committed indices. Re-open an
    // actual earlier state and branch from it without touching the original.
    if ([0, 9, 31].includes(answers.length)) {
      const restored = JSON.parse(saved);
      assert.deepEqual(await menu(transcript(restored.profile, restored.answers)), response);
      if (answers.length > 0) {
        restored.answers.pop();
        assert.deepEqual(await menu(transcript(profile, restored.answers)), history.at(-2));
      }
      const alt = actions[(policy + 1) % actions.length].id;
      const branchText = transcript(profile, [...answers, alt]);
      assert.deepEqual(await menu(branchText), native('training-menu', branchText));
      assert.deepEqual(JSON.parse(saved).answers, answers);
      nChecks++;
    }
    let pick = policy;
    if (seat === randomSeat) {
      userChoices++;
      // Bound departures without excluding any alternative when we do branch.
      if ((rng() >>> 0) % 4 === 0) pick = (policy + 1 + rng() % (actions.length - 1)) % actions.length;
    } else {
      autos++;
    }
    if (pick !== policy) changes.push('choose ' + [response.race, response.phase, seat, pick].join(' '));
    answers.push(pick);
  }
}

function workerMenu() {
  // Reuse the local fetch and worker-global test adapter. This runs the actual
  // engine-worker.js and engine.wasm distributed in the static site.
  const worker = new NodeWorker(new URL('./verify_web_worker.mjs', import.meta.url));
  let serial = 0;
  const wait = new Map();
  worker.on('message', ({id, result, error}) => {
    const callback = wait.get(id);
    if (!callback) return;
    wait.delete(id);
    if (error) callback.reject(new Error(error));
    else callback.resolve(result);
  });
  worker.on('error', err => {
    for (const callback of wait.values()) callback.reject(err);
    wait.clear();
  });
  return {
    menu: (transcript, mode = 'training-menu') => new Promise((resolve, reject) => {
      const id = ++serial;
      wait.set(id, {resolve, reject});
      worker.postMessage({id, transcript, mode});
    }),
    close: () => worker.terminate(),
  };
}


const saveKey = 'klassisk-derby-tournament-v1';
function memoryStorage() {
  const values = new Map();
  return {getItem: k => values.get(k) ?? null, setItem: (k,v) => values.set(k,v)};
}

// Execute the production controller unmodified. Only browser-provided storage,
// Worker and the render target are injected; game decisions still run in Roc.
function controller(storage, evaluate) {
  let model, onStorage;
  class LocalWorker {
    constructor(url) { assert.equal(url, './engine-worker.js'); }
    postMessage({id, transcript, mode = 'training-menu'}) {
      evaluate(transcript, mode).then(
        result => { if (!this.stopped) this.onmessage({data:{id,result}}); },
        err => { if (!this.stopped) this.onmessage({data:{id,error:err.message}}); }
      );
    }
    terminate() { this.stopped = true; }
  }
  const window = {
    DerbyView: {render: state => { model = structuredClone(state); }},
    addEventListener: (name, callback) => { if (name === 'storage') onStorage = callback; },
  };
  const source = readFileSync(join(root, 'game-web/game.js'), 'utf8');
  runInNewContext(source, {window, localStorage:storage, Worker:LocalWorker, crypto}, {filename:'game.js'});
  return {api:window.DerbyGame, state:() => model, notifyStorage:() => onStorage({key:saveKey})};
}

async function idle(ui) {
  const end = Date.now() + 30_000;
  // resume() runs at script load. Every public action thereafter returns its
  // completion promise, so the only polling needed is after a cold restore.
  while (!ui.state() || ui.state().busy) {
    assert.ok(Date.now() < end, 'Controller stayed busy after restoration');
    await new Promise(resolve => setTimeout(resolve, 1));
  }
}

async function checkController(evaluate) {
  const storage = memoryStorage();
  let ui = controller(storage, evaluate);
  assert.equal(ui.state().menu, null);
  // Open the first human decision, change it, rewind over all intervening
  // computer turns, and branch. Double-submission while busy has no effect.
  await ui.api.start('3');
  assert.equal(ui.state().menu.seat, 0);
  assert.equal(ui.state().canUndo, false);
  const first = structuredClone(ui.state().menu);
  const initialSave = storage.getItem(saveKey);
  ui.api.analyze();
  assert.equal(ui.state().analysis.status, 'working');
  const analysisDeadline = Date.now() + 120_000;
  while (ui.state().analysis.status === 'working') {
    assert.ok(Date.now() < analysisDeadline, 'Opening analysis did not return');
    await new Promise(resolve => setTimeout(resolve, 10));
  }
  assert.equal(ui.state().analysis.status, 'ready');
  const comparison = ui.state().analysis.data;
  assert.ok(['estimated', 'estimated-fixed-policy', 'exact-conditional'].includes(comparison.status));
  assert.deepEqual(comparison.actions.map(a => a.label), first.actions.map(a => a.label));
  assert.equal(storage.getItem(saveKey), initialSave, 'Consulting the analysis changed the tournament');
  ui.api.cancelAnalysis();
  assert.equal(ui.state().analysis, null);
  const pending = ui.api.choose(0);
  const duplicate = ui.api.choose(0);
  await Promise.all([pending, duplicate]);
  assert.equal(ui.state().history.filter(a => !a.auto).length, 1);
  assert.ok(ui.state().history.some(a => a.auto));
  await ui.api.undo();
  assert.deepEqual(ui.state().menu, first);
  assert.deepEqual(ui.state().history, []);

  // A real stale index is rejected without consuming the saved decision.
  await ui.api.choose(99999);
  assert.match(ui.state().error, /choice is unavailable/);
  assert.deepEqual(ui.state().history, []);
  await ui.api.retry();
  assert.equal(ui.state().error, '');
  const rng = roll(312);
  let n = 0;
  const changes = [];
  while (ui.state().menu.status === 'menu') {
    const view = ui.state(), m = view.menu;
    assert.equal(m.seat, 0);
    assert.ok(!view.busy && !view.error);
    const policy = m.policy_action_id;
    const pick = n === 0 ? 1 : (rng() % 3 === 0 ? (policy + 1 + rng() % (m.actions.length - 1)) % m.actions.length : policy);
    if (pick !== policy) changes.push('choose ' + [m.race,m.phase,m.seat,pick].join(' '));
    // Reload from the committed storage in the middle of a game.
    if (n === 8) {
      const old = structuredClone(view);
      ui = controller(storage, evaluate);
      await idle(ui);
      assert.deepEqual(ui.state(), old);
    }
    await ui.api.choose(pick);
    ++n;
    assert.ok(n < 800);
  }
  const end = ui.state();
  assertFinal(end.menu);
  assert.equal(end.finishedRaces, 10);
  assert.deepEqual(end.summaries, end.menu.race_results);
  assert.equal(end.history.length, end.menu.answers_consumed);
  assert.ok(end.history.every(h => h.auto === (h.seat !== 0)));
  assert.ok(end.history.filter(a => a.auto).length > 0);
  const saved = JSON.parse(storage.getItem(saveKey));
  assert.equal(saved.seed, '3');
  assert.deepEqual(saved.history, end.history);
  const profile = 'game 3 0 strict\npolicies cash shares horses';
  const races = comparePlay(profile, changes, end.menu);
  const restored = controller(storage, evaluate);
  await idle(restored);
  assert.deepEqual(restored.state(), end);
  const target = end.history.findLastIndex(a => !a.auto);
  await restored.api.undo();
  assert.deepEqual(restored.state().history, end.history.slice(0, target));
  await restored.api.choose(end.history[target].id);
  assert.deepEqual(restored.state(), end);

  // Inject a write by another tab between submit and the storage event. The
  // previous tab may read the new save, but must never overwrite it.
  const other = JSON.stringify({version:1,seed:'76',history:[]});
  storage.setItem(saveKey, other);
  await restored.api.undo();
  assert.match(restored.state().error, /another tab/);
  assert.equal(storage.getItem(saveKey), other);
  restored.notifyStorage();
  await idle(restored);
  assert.equal(restored.state().seed, '76');
  assert.equal(restored.state().menu.race, 1);
  const broken = memoryStorage();
  broken.setItem(saveKey, '{');
  const bad = controller(broken, evaluate);
  assert.ok(bad.state().error);
  await bad.api.start('3');
  assert.equal(bad.state().menu.status, 'menu');
  return {human:n, auto:end.history.length - n, deviations:changes.length,
          final:end.menu.wealth_sixths, raceCount:races.length};
}

async function run() {
  const nativeOnly = argv.includes('--native-only');
  const engine = nativeOnly
    ? {menu: async (text, mode = 'training-menu') => native(mode, text), close: async () => {}}
    : workerMenu();
  try {
    const rows = [];
    for (const [seed, randomSeat] of [[3, null], [76, null], [2023, 0], ['17694035953553548110', null], [11, null]]) {
      rows.push(await session(engine.menu, seed, randomSeat));
    }
    const ui = await checkController(engine.menu);
    console.log(JSON.stringify({backend: nativeOnly ? 'native sanity check' : 'Roc WASM worker', nativeCalls, sessions: rows, controller:ui}, null, 2));
  } finally {
    await engine.close();
  }
}
try { await run(); } finally { rmSync(tmp, {recursive:true,force:true}); }
