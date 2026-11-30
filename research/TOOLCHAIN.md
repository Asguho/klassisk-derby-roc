# Reproducing the Roc environment

As of 2026-11-29, the latest standard release reported by the official nightly repository was `nightly-2026-11-27-f79ae91` (published 2026-11-27 at 19:38 UTC). Its binary reported the identical version. GitHub resolved the source commit to `f79ae91d2f6aa4a25df8b96096d6bb8d7f6388e0`. The project pins the x86-64 Linux release, basic-cli 0.28.1 and its HTTP 1.0.0 dependency. Each archive's SHA-256 is in `toolchain/lock.json`. [Nightly release](https://github.com/roc-lang/nightlies/releases/tag/nightly-2026-11-27-f79ae91) · [Compiler commit](https://github.com/roc-lang/roc/commit/f79ae91d2f6aa4a25df8b96096d6bb8d7f6388e0) · [Platform release](https://github.com/roc-lang/basic-cli/releases/tag/0.28.1) · [HTTP release](https://github.com/roc-lang/http/releases/tag/1.0.0)

From the project root on x86-64 Linux with Python 3, bash, curl, GNU tar and zstd installed, run:

```sh
scripts/toolchain-install
scripts/toolchain-smoke
scripts/roc test src/Board.roc
```

The SHA-verified installation occupies about 353 MiB. The initial `roc check` failed with `DownloadFailed` when the compiler fetched the platform, and the same error recurred on the HTTP package after replacing the platform. Curl downloaded both artifacts. The wrapper uses the compiler's own `--replace-dep` on both pinned URLs. The unmodified package trees reside under `.toolchain/`. Run the installer once for each checkout, then the wrapper works offline.

The smoke test compiles a native program, passes its input filename as a CLI argument, reads a Danish UTF-8 string through the platform, and compares the stdout bytes with the input file. It also runs one project-defined top-level expectation. `roc test` recursively includes platform and package tests, yielding 759 expectations at this entry point. Platform expectations must be separated from Derby-specific coverage claims.

## Membership lookup experiment

A board field can be checked against six marked positions by scanning a short list, indexing a dense Boolean list, searching a Roc Set, or examining a bit of a U64. Membership is equivalent across all four representations for these integer coordinates. The test traverses all 32 probe coordinates exactly twice and verifies 12 hits in each implementation. As a separate check the Python harness verifies every full-run hit count from the coordinate sequence. The experiment varies representation while keeping the probes and observable fixed.

```sh
python3 benchmarks/membership.py > /tmp/membership.csv
```

Measurements on an Intel Xeon Platinum 8573C with 5 visible CPUs, x86-64 Linux, nightly above, `--opt=speed`. Each process executes 32 million probes and the expected answer is six million hits. Five repetitions rotate the execution order. Medians include process startup. OS-reported CPU time and 2 ms samples of the process's Linux VmHWM accompany wall time. The executable's runtime and libraries contribute to the RSS. Full observations are in `benchmarks/membership-linux-x64.csv`.

| Representation | Wall s | CPU s | Peak RSS KiB (sampled) | Million lookups/s |
|---|---:|---:|---:|---:|
| List of six positions | 0.0468 | 0.0455 | 4,948 | 684 |
| Indexed Boolean list | 0.0437 | 0.0419 | 4,968 | 732 |
| Set of positions | 0.9325 | 0.9319 | 4,932 | 34.3 |
| U64 mask | 0.0314 | 0.0303 | 4,936 | 1,018 |

The mask reduced median lookup wall time by about one third against this small list. Constants and the regular probe pattern allow optimizer specialization. These rates do not estimate a complete race iteration, a large cache lookup, or the value of replacing lists inside a general game state.
