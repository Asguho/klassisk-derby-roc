/* Local game saves contain the deal and public choices. Roc computes the next
   state from that transcript, including every draw and financial transaction. */
(() => {
  "use strict";
  const saveKey = "klassisk-derby-tournament-v1";
  const seat = 0;
  let game = null, menu = null, busy = false, error = "", storageWarning = "";
  let lastSave = null, generation = 0, worker, nextId = 0;
  const pending = new Map();
  let analyst=null, analysis=null;

  function render() {
    const summaries = menu?.race_results || [];
    window.DerbyView.render({
      menu, busy, error, storageWarning, analysis, seed: game?.seed ?? null, seat,
      history: game?.history || [], summaries,
      finishedRaces: menu?.completed_races ?? Math.max(0, (menu?.race || 1) - 1),
      canUndo: Boolean(game?.history.some(turn => !turn.auto)) && !busy
    });
  }

  function resetWorker() {
    worker?.terminate();
    worker = null;
    for (const job of pending.values()) job.reject(new Error("Game session changed."));
    pending.clear();
  }

  function ask(transcript) {
    if (!worker) {
      worker = new Worker("./engine-worker.js");
      worker.onmessage = ({data}) => {
        const job = pending.get(data.id);
        if (!job) return;
        pending.delete(data.id);
        if (data.error) job.reject(new Error(data.error));
        else job.resolve(data.result);
      };
      worker.onerror = () => {
        for (const job of pending.values()) job.reject(new Error("The game engine could not be loaded. Check your connection and try again."));
        pending.clear();
        resetWorker();
      };
    }
    return new Promise((resolve, reject) => {
      const id = ++nextId;
      pending.set(id, {resolve, reject});
      worker.postMessage({id, transcript});
    });
  }

  function load(raw) {
    if (raw === null) return null;
    const value = JSON.parse(raw);
    if (value?.version !== 1 || !/^\d{1,20}$/.test(value.seed) ||
        !Array.isArray(value.history) || !value.history.every(t => t && Number.isSafeInteger(t.id) &&
          t.id >= 0 && typeof t.auto === "boolean" && typeof t.label === "string"))
      throw new Error("The saved game could not be read. You can start a new game.");
    return value;
  }

  function persist(next) {
    const raw = JSON.stringify(next);
    try {
      if (localStorage.getItem(saveKey) !== lastSave) {
        throw new Error("This game changed in another tab. Reload to continue from its latest move.");
      }
      localStorage.setItem(saveKey, raw);
      lastSave = raw;
      storageWarning = "";
    } catch (err) {
      if (err.message.includes("another tab")) throw err;
      storageWarning = "Browser storage is unavailable. Keep this tab open to finish this game.";
    }
    game = next;
  }

  function transcript(samples=16) {
    return ["training "+samples+" 11813", "game " + game.seed + " 0 strict", "policies cash shares horses",
      ...game.history.map(t => "answer " + t.id)].join("\n") + "\n";
  }

  function record(id, auto) {
    const action = menu.actions.find(a => a.id === id);
    if (!action) throw new Error("That choice is unavailable at this turn.");
    persist({...game, history: [...game.history, {race:menu.race, phase:menu.phase, seat:menu.seat,
      id:action.id, label:action.label, auto}]});
  }

  function clearAnalysis() {
    analyst?.terminate();
    analyst=null;
    analysis=null;
  }
  function cancelAnalysis() { clearAnalysis(); render(); }
  function analyze() {
    if (busy || error || menu?.status !== "menu" || menu.seat !== seat || analysis?.status === "working") return;
    clearAnalysis();
    const samples=Math.max(1,Math.min(16,Math.floor(256/menu.actions.length)));
    analysis={status:"working",samples};
    render();
    try {
      const active=new Worker("./engine-worker.js");
      analyst=active;
      const finish=outcome=>{
        if (analyst !== active) return;
        active.terminate();
        analyst=null;
        analysis={samples,...outcome};
        render();
      };
      active.onmessage=({data})=>finish(data.error ? {status:"error",error:data.error} : {status:"ready",data:data.result});
      active.onerror=()=>finish({status:"error",error:"Could not compare the moves. You can still play this turn."});
      active.postMessage({id:1,transcript:transcript(samples),mode:"actions"});
    } catch(err) {clearAnalysis(); analysis={status:"error",samples,error:err.message}; render();}
  }

  async function advance(before) {
    if (busy) return;
    clearAnalysis();
    const run = ++generation;
    busy = true;
    error = "";
    try {
      if (before) before();
      render();
      while (run === generation) {
        const result = await ask(transcript());
        if (run !== generation) return;
        if (!result || !["menu","terminal","frontier"].includes(result.status) ||
            result.answers_consumed !== game.history.length) throw new Error("The game engine returned an inconsistent turn. Retry to replay your saved moves.");
        menu = result;
        if (menu.status !== "menu" || menu.seat === seat) break;
        record(menu.policy_action_id, true);
      }
    } catch (err) {
      if (run === generation) error = err.message || "Could not load the turn.";
    } finally {
      if (run === generation) { busy = false; render(); }
    }
  }

  function start(value) {
    if (busy) return;
    const seed = String(value ?? crypto.getRandomValues(new Uint32Array(1))[0]);
    if (!/^\d{1,20}$/.test(seed) || BigInt(seed) > 18446744073709551615n) return;
    return advance(() => { persist({version:1,seed,history:[]}); menu=null; });
  }
  function choose(id) {
    if (error || menu?.status !== "menu" || menu.seat !== seat) return;
    return advance(() => record(id, false));
  }
  function undo() {
    if (!game || busy) return;
    let i = game.history.length - 1;
    while (i >= 0 && game.history[i].auto) i--;
    if (i < 0) return;
    return advance(() => { persist({...game,history:game.history.slice(0,i)}); menu=null; });
  }
  function resume() {
    generation++;
    clearAnalysis();
    resetWorker();
    busy=false; error=""; menu=null; game=null;
    try {
      lastSave=localStorage.getItem(saveKey);
      game=load(lastSave);
    } catch(err) {
      if (lastSave !== null) error=err.message;
      else storageWarning="Browser storage is unavailable. Keep this tab open to finish this game.";
    }
    if (game) return advance();
    render();
  }

  window.DerbyGame = {start,choose,undo,retry:resume,analyze,cancelAnalysis};
  window.addEventListener("storage", e => { if(e.key === saveKey || e.key === null) resume(); });
  resume();
})();
