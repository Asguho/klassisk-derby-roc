// Run against the shipped web engine: node tests/verify_web_worker.mjs [native-binary]
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { isMainThread, parentPort, Worker } from "node:worker_threads";

const root = fileURLToPath(new URL("../", import.meta.url));
const wasmURL = new URL("../game-web/engine.wasm", import.meta.url);
const scriptURL = new URL("../game-web/engine-worker.js", import.meta.url);

if (!isMainThread) {
  // Provide precisely the browser worker interfaces the production adapter uses.
  globalThis.self = {
    location: { href: scriptURL.href },
    postMessage: (reply) => parentPort.postMessage(reply),
  };
  globalThis.fetch = async (url) => {
    assert.equal(url.href, wasmURL.href);
    return new Response(await readFile(wasmURL), { headers: { "Content-Type": "application/wasm" } });
  };
  await import(scriptURL);
  parentPort.on("message", (data) => self.onmessage({ data }));
} else {
  const scratch = await mkdtemp(join(tmpdir(), "derby-worker-"));
  const path = join(scratch, "transcript.game");
  const binary = process.argv[2] || join(root, "derby");
  const worker = new Worker(new URL(import.meta.url));
  let id = 0;
  async function request(transcript, mode = "training-menu") {
    const requestId = ++id;
    return new Promise((resolve, reject) => {
      const receive = (reply) => {
        if (reply.id !== requestId) return;
        worker.off("message", receive);
        worker.off("error", reject);
        resolve(reply);
      };
      worker.on("message", receive);
      worker.once("error", reject);
      worker.postMessage({ id: requestId, transcript, mode });
    });
  }
  async function compare(transcript, mode = "training-menu") {
    await writeFile(path, transcript);
    const native = JSON.parse(execFileSync(binary, [mode, path], { encoding: "utf8" }));
    const reply = await request(transcript, mode);
    assert.equal(reply.error, undefined);
    assert.deepEqual(reply.result, native);
    return native;
  }
  try {
    const profile = "training 1 2024\ngame 2023 0 strict\npolicies cash shares horses\n";
    let transcript = profile;
    let sawBet = false;
    let steps = 0;
    while (true) {
      const menu = await compare(transcript);
      assert.equal(menu.answers_consumed, steps);
      if (menu.status === "terminal") {
        assert.equal(menu.completed_races, 10);
        break;
      }
      assert.equal(menu.status, "menu");
      assert(menu.actions.some(a => a.id === menu.policy_action_id));
      sawBet ||= menu.phase === "bet";
      transcript += `answer ${menu.policy_action_id}\n`;
      steps++;
    }
    assert(sawBet);
    // A different opening registration gives another real branch. An invalid answer
    // fails inside the Roc engine and does not poison the subsequent valid request.
    const alternate = await compare(profile + "answer 0\n");
    assert.equal(alternate.answers_consumed, 1);
    const negative = await request(profile + "answer 123456789\n");
    assert.equal(typeof negative.error, "string");
    assert.equal(negative.result, undefined);
    const estimate = await compare(profile, "actions");
    const exact = await compare(await readFile(join(root, "data", "decision-live-exact.game"), "utf8"), "actions");
    console.log(`Roc worker matched native for ${steps} decisions, terminal settlement, a different entry, an invalid answer, and two tables (${estimate.status}, ${exact.status}).`);
  } finally {
    await worker.terminate();
    await rm(scratch, { recursive: true, force: true });
  }
}
