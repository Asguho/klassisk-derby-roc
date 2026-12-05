# Reproducing the Roc environment

The project pins Roc 0.1.0, the first numbered release (published 2026-11-30 at 02:25 UTC). Its binary reports `Roc compiler version 0.1.0`, and the `0.1.0` tag resolves to commit `ee835686f9eae076bee7422c26e7cf8deb20aa0e`. The project pins the x86-64 Linux release, basic-cli 0.28.1 and its HTTP 1.0.0 dependency. Each archive's SHA-256 is in `toolchain/lock.json`. [Compiler release](https://github.com/roc-lang/roc/releases/tag/0.1.0) · [Compiler commit](https://github.com/roc-lang/roc/commit/ee835686f9eae076bee7422c26e7cf8deb20aa0e) · [Platform release](https://github.com/roc-lang/basic-cli/releases/tag/0.28.1) · [HTTP release](https://github.com/roc-lang/http/releases/tag/1.0.0)

From the project root on x86-64 Linux with Python 3, bash, curl, GNU tar and zstd installed, run:

```sh
scripts/toolchain-install
scripts/toolchain-smoke
scripts/roc test engine/Board.roc
```

The SHA-verified installation occupies about 362 MiB. The initial `roc check` failed with `DownloadFailed` when the compiler fetched the platform, and the same error recurred on the HTTP package after replacing the platform. Curl downloaded both artifacts. The wrapper uses the compiler's own `--replace-dep` on both pinned URLs. The unmodified package trees reside under `.toolchain/`. Run the installer once for each checkout, then the wrapper works offline.

The smoke test compiles a native program, passes its input filename as a CLI argument, reads a Danish UTF-8 string through the platform, and compares the stdout bytes with the input file. It also runs one project-defined top-level expectation. `roc test` recursively includes platform and package tests, yielding 759 expectations at this entry point. Platform expectations must be separated from Derby-specific coverage claims.

## Membership lookup experiment

A board field can be checked against six marked positions by scanning a short list, indexing a dense Boolean list, searching a Roc Set, or examining a bit of a U64. Membership is equivalent across all four representations for these integer coordinates. The test traverses all 32 probe coordinates exactly twice and verifies 12 hits in each implementation. As a separate check the Python harness verifies every full-run hit count from the coordinate sequence. The experiment varies representation while keeping the probes and observable fixed.

```sh
python3 benchmarks/membership.py > /tmp/membership.csv
```

Measurements on an Intel Xeon Platinum 8573C with 5 visible CPUs, x86-64 Linux, Roc nightly `nightly-2026-11-27-f79ae91`, `--opt=speed`. Each process executes 32 million probes and the expected answer is six million hits. Five repetitions rotate the execution order. Medians include process startup. OS-reported CPU time and 2 ms samples of the process's Linux VmHWM accompany wall time. The executable's runtime and libraries contribute to the RSS. Full observations are in `benchmarks/membership-linux-x64.csv`.

| Representation | Wall s | CPU s | Peak RSS KiB (sampled) | Million lookups/s |
|---|---:|---:|---:|---:|
| List of six positions | 0.0468 | 0.0455 | 4,948 | 684 |
| Indexed Boolean list | 0.0437 | 0.0419 | 4,968 | 732 |
| Set of positions | 0.9325 | 0.9319 | 4,932 | 34.3 |
| U64 mask | 0.0314 | 0.0303 | 4,936 | 1,018 |

The mask reduced median lookup wall time by about one third against this small list. Constants and the regular probe pattern allow optimizer specialization. These rates do not estimate a complete race iteration, a large cache lookup, or the value of replacing lists inside a general game state.
