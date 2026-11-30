// One compiled Roc module is shared across messages. Each evaluation gets fresh memory.
"use strict";

const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true });
let compilation;

async function loadEngine() {
  if (!compilation) {
    compilation = (async () => {
      const response = await fetch(new URL("./engine.wasm", self.location.href));
      if (!response.ok) throw new Error(`Could not load the Roc engine (HTTP ${response.status}).`);
      const mime = response.headers.get("content-type")?.split(";")[0].trim();
      if (mime === "application/wasm" && WebAssembly.compileStreaming) {
        return WebAssembly.compileStreaming(response);
      }
      return WebAssembly.compile(await response.arrayBuffer());
    })().catch(error => {
      compilation = undefined;
      throw error;
    });
  }
  return compilation;
}

async function evaluate(transcript, mode) {
  if (typeof transcript !== "string") throw new Error("The game transcript must be a string.");
  if (mode !== "training-menu" && mode !== "actions") throw new Error("Unknown engine mode.");

  const module = await loadEngine();
  let engine;
  function readString(pointer, length) {
    return decoder.decode(new Uint8Array(engine.memory.buffer, pointer >>> 0, length >>> 0));
  }
  const instance = await WebAssembly.instantiate(module, {
    env: { panic: (pointer, length) => { throw new Error(readString(pointer, length)); } },
  });
  engine = instance.exports;
  const input = encoder.encode(transcript);
  const pointer = engine.input_alloc(input.length) >>> 0;
  new Uint8Array(engine.memory.buffer, pointer, input.length).set(input);
  const resultPointer = engine.evaluate(mode === "actions" ? 1 : 0, input.length);
  // evaluate may grow memory. Resolve the output view against the new buffer.
  const result = JSON.parse(readString(resultPointer, engine.result_len()));
  if (!result || typeof result !== "object" || Array.isArray(result)) {
    throw new Error("The Roc engine returned an invalid response.");
  }
  if ("error" in result) throw new Error(String(result.error));
  return result;
}

self.onmessage = async ({ data }) => {
  const id = data?.id;
  try {
    const result = await evaluate(data?.transcript, data?.mode ?? "training-menu");
    self.postMessage({ id, result });
  } catch (error) {
    self.postMessage({ id, error: error instanceof Error ? error.message : String(error) });
  }
};
