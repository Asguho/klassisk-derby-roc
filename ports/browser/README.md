# Browser host

`src/WebMain.roc` passes the supplied public game transcript to `LiveTable.menu` or `LiveTable.table`. The browser and Linux CLI share the Roc rules, strategy and training code. The platform in this directory handles memory and UTF-8 buffers.

Install the compiler from `toolchain/lock.json` with `scripts/toolchain-install`. Run `scripts/build-browser-engine` from the project root to build `game-web/engine.wasm` with the bundled relocatable host object. To rebuild that small object from `host.zig`, use Zig 0.15.2 and run `scripts/build-browser-engine --rebuild-host`. `DERBY_ZIG` can select a particular Zig executable.

The module imports `env.panic(pointer,length)` for runtime diagnostics. The host must throw when it receives a panic. For each evaluation, instantiate the compiled WebAssembly module with fresh memory, perform these operations, and discard the instance after decoding the result.

1. Encode the transcript as UTF-8 and call `input_alloc(byte_length)`. Write the bytes into exported `memory` at the returned address.
2. Call `evaluate(mode,byte_length)`, using 0 for the legal menu and 1 for the action table. It returns an offset for the JSON result.
3. Read `result_len()` bytes starting at that offset using the current `memory.buffer`. The allocator can grow the memory during evaluation. Valid gameplay returns the same JSON schema as the CLI. A rejected transcript returns an object with an `error` string.

The JS worker can cache a compiled `WebAssembly.Module` across turns. `host.zig` uses Zig's page-backed WebAssembly allocator and stores each allocation's base and length for Roc's deallocation and reallocation callbacks. The host accommodates both heap and small-string return values. Input strings have a zero refcount and live until the instance is discarded. The platform depends on the pinned compiler's three-word `RocStr` layout. [Compiler string layout](https://github.com/roc-lang/roc/blob/ee835686f9eae076bee7422c26e7cf8deb20aa0e/src/builtins/str.zig)
