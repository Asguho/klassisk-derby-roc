// Feed real server responses through the UI formatters with a minimal DOM.
// This checks the data contract without a browser or a running server.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createContext, runInContext } from 'node:vm';

const frames = JSON.parse(readFileSync(0, 'utf8'));
const nodes = new Map();
const document = {
  addEventListener() {},
  getElementById(id) {
    if (!nodes.has(id)) nodes.set(id, {
      innerHTML: '',
      addEventListener() {},
      insertAdjacentHTML(where, html) {
        assert.equal(where, 'beforeend');
        this.innerHTML += html;
      },
    });
    return nodes.get(id);
  },
};

const context = createContext({
  document,
  fetch: async () => ({ ok: true, json: async () => frames[0] }),
});
const source = readFileSync(new URL('../web/app.js', import.meta.url), 'utf8');
await runInContext(source, context);
const node = (id) => document.getElementById(id);
assert.equal(node('save-game').hidden, true);
assert.equal(node('opponent-label').hidden, false);
assert.equal(node('opponent').value, 'sprint');
assert.match(node('opponent').innerHTML, /champion-v2/);
assert.match(node('opponent').innerHTML, /<optgroup label="General search">/);
assert.match(node('opponent').innerHTML, /<optgroup label="Quick play">/);
assert.deepEqual(Object.values(frames[0].bot_groups).flat(), frames[0].bots);
assert.equal(new Set(frames[0].bots).size, frames[0].bots.length);

for (const frame of frames.slice(1)) {
  context.frame = frame;
  runInContext('ui.game = frame; render()', context);
  assert.equal(node('save-game').href, '/api/save?v=' + frame.version);
  assert.match(node('race').innerHTML, /Remaining cards/);
  for (const id of ['decision', 'optlist', 'race', 'horses', 'review', 'results', 'stables', 'log']) {
    assert.doesNotMatch(node(id).innerHTML, /undefined|NaN|\[object Object\]/);
  }
  if (frame.status === 'over') {
    assert.match(node('decision').innerHTML, /Final wealth/);
    assert.match(node('review').innerHTML, /Save position before this move/);
    assert.match(node('review').innerHTML, /fresh simulations/);
    assert.match(node('review').innerHTML, /scored higher in/);
  } else {
    assert.match(node('optlist').innerHTML, /data-take=/);
    if (frame.plans) {
      assert.match(node('decision').innerHTML, /Pre-race plans/);
      if (frame.plans.all_lines_bound) {
        assert.match(node('decision').innerHTML, /combinations checked/);
      }
      if (frame.plans.shortlist.length > 3) {
        assert.match(node('decision').innerHTML, /more plans?/);
      }
      assert.match(node('decision').innerHTML, /Play first move/);
      assert.match(node('decision').innerHTML, /Expected replies/);
      if (frame.plans.confirmation) {
        assert.match(node('decision').innerHTML, /Reference plan/);
        assert.match(node('decision').innerHTML, /through settlement/);
      } else {
        assert.match(node('decision').innerHTML, /data-action="check-plans"/);
      }
      assert.match(node('decision').innerHTML, new RegExp(`data-take="${frame.plans.shortlist[0].id}"`));
    } else if (frame.advice.plan_draws) {
      assert.match(node('decision').innerHTML, /data-action="plan"/);
    } else {
      assert.doesNotMatch(node('decision').innerHTML, /data-action="plan"/);
    }
    if (frame.race_forecast) {
      assert.match(node('decision').innerHTML, /Race forecast and expected payouts/);
      assert.match(node('decision').innerHTML, /Gross per kr/);
    }
    if (frame.advice.method === 'exact') {
      assert.match(node('optlist').innerHTML, /Exact win share/);
      if (frame.advice.exact_policy === 'best-vs-sprint') {
        assert.match(node('decision').innerHTML, /Both rivals follow Sprint/);
      }
    } else {
      assert.match(node('optlist').innerHTML, /Sampling standard error/);
      assert.match(node('decision').innerHTML, /The ranking simulates Sprint/);
      assert.match(node('decision').innerHTML, /Sprint plays your remaining moves/);
      if (frame.advice.proof) {
        assert.match(node('decision').innerHTML, /Proven endgame choice/);
        assert.match(node('decision').innerHTML, /The full tree is unfinished/);
        assert.match(node('decision').innerHTML, new RegExp(`data-take="${frame.advice.proof.id}"`));
      }
      if (frame.certificate) {
        assert.match(node('decision').innerHTML, /95% confidence/);
        assert.match(node('decision').innerHTML, /Play this choice/);
      } else {
        assert.match(node('decision').innerHTML, /data-action="check-all"/);
      }
      if (frame.comparison) {
        assert.match(node('decision').innerHTML, /Full-game comparison/);
        assert.match(node('decision').innerHTML, /Gap vs first/);
      } else {
        assert.match(node('decision').innerHTML, /data-action="compare"/);
      }
      if (frame.robust) {
        assert.match(node('decision').innerHTML, /Compromise win share/);
        assert.match(node('decision').innerHTML, /Leader in this sample/);
        assert.match(node('decision').innerHTML, new RegExp(`data-take="${frame.robust.id}"`));
      } else {
        assert.match(node('decision').innerHTML, /data-action="scenarios"/);
      }
    }
  }
}
