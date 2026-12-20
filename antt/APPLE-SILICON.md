# AnTT on Apple Silicon

This is a community fork of [Anthropic’s Rattle research preview](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56). AnTT is the proof assistant Anthropic built for Rattle. We wanted to recheck Aether’s garbage collection proofs with both of AnTT’s kernels on an ARM64 Mac. The fast kernel worked. The second stopped with a Linux-only diagnostic, and the cache could not identify the executable.

This fork contains the Mac changes from those experiments, combined and tested together. The scope is **AnTT on Apple Silicon**. Rattle’s compiler and verified backends still target x86-64 Linux. The [later Aether blind challenge](https://github.com/hehamalainen/aether-blind-challenge) uses Verus for its Rust proofs.

## Build and run the checks

Use a native arm64 terminal, Apple’s Command Line Tools for Xcode and [rustup](https://rustup.rs/). The [toolchain file](rust-toolchain.toml) pins the Rust nightly. The first build needs network access to fetch the toolchain and locked crates. All proof inputs for this check come from Anthropic’s existing fixtures.

```sh
git clone --depth 1 https://github.com/hehamalainen/antt-macos.git
cd antt-macos/antt
export CARGO_PROFILE_RELEASE_LTO=off
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16
export CARGO_PROFILE_RELEASE_OPT_LEVEL=2
cargo build --locked --release -p antt -p antt-core
bash tools/check-apple-silicon.sh
```

These settings shorten the build. Keep the workspace’s **overflow checks enabled**. If your Cargo target directory is elsewhere, pass the path of its release directory as the script’s first argument. The [script](tools/check-apple-silicon.sh) checks the architecture of both executables and creates a fresh, private cache. A successful run prints five lines.

```text
PASS new accepted the valid fixture and rejected the invalid one
PASS proved accepted the valid fixture and rejected the invalid one
PASS process memory limit stopped the checker with status 3
PASS Mach-O UUID, cold check, 7/7 warm cache hits and uncached check
PASS both kernels rechecked all 30 freshly exported core items
```

We also ran the script against the original binaries on this Mac. It stopped when the second kernel refused to start. Pairing the adapted checker with the original cache code made it stop at the warm cache check. Both controls passed the fast kernel check.

Try an individual check from the same directory.

```sh
target/release/antt-core --kernel both fixtures/accept/core/AClosedCallIsNoStuckTermTwin.core.antt
target/release/antt-core --kernel proved fixtures/reject/core/AClosedCallIsNoStuckTerm.core.antt
```

The first command must print both kernel names and pass. The second should exit **1** with `TypeMismatch` at the definition `bad`. A launch failure, unsupported platform or missing input counts as a failed test.

## What changed

| At the upstream revision | In this fork |
| --- | --- |
| The [core checker](crates/antt-core/src/lib.rs) allowed the second kernel only on Linux. | It also permits `--kernel proved` and `--kernel both` on `aarch64-apple-darwin`. |
| The [memory store](kernels/proved/store/src/raw.rs) used Linux memory mapping flags and a Linux huge-page hint. | On Darwin it uses `MAP_PRIVATE \| MAP_ANON` and omits that hint. The logical rules are unchanged. |
| The [artifact cache](crates/antt-elab/src/artifact.rs) looked for an ELF build ID via `/proc/self/exe`. | On Apple Silicon it combines the existing source stamp with the thin arm64 executable’s Mach-O `LC_UUID`. Missing, duplicate or invalid UUIDs disable reuse. The Linux code path remains intact. |
| The [process memory monitor](crates/antt-meter/src/lib.rs) expected Linux process statistics. | macOS reports resident bytes through [`proc_pidinfo`](crates/antt-process-sys/src/lib.rs). The default limit uses 90% of physical RAM. Pass `--process-memory` for a smaller budget. |

We added memory monitoring when testing the public fork. The earlier experiments used separate checker and cache patches. The monitor samples usage periodically. A process can temporarily exceed the limit between samples. Darwin’s resident bytes and a Linux cgroup budget measure different things.

### Additional checks

Run these in the same shell after building. The macOS core integration tests use the system Perl for a five-minute deadline. The smoke check above does not need Perl.

```sh
cargo test --locked --release -p antt-proved-store -p antt-core -p antt-meter -p antt-process-sys
cargo test --locked --release -p antt-elab --lib artifact::header_tests
cargo test --locked --release -p antt --test cli_cache_on_trust --test cli_dir_cache
```

The upstream store test that starts subprocesses with Linux `ulimit -v` and `-d` is marked ignored on macOS. Darwin lacks the corresponding Linux `/proc` accounting. The [Mac test](kernels/proved/store/src/life/tests.rs) fills a bounded heap, checks its contents, resets it and repeats across the 16 MiB discard threshold. The separate memory monitor tests cover resident usage, the process limit and the diagnostic on exit.

## What to trust

The two kernels share infrastructure. Agreement on examples is evidence about this port. The [upstream theorem](docs/kernel/proved.md) concerns translated checking rules. It does not cover these Mac memory or cache changes. The port has been exercised on an Apple Silicon Mac running macOS 26.7.3. Intel Macs, universal binaries and other operating systems were outside this test.

AnTT can reuse previously admitted declarations **on trust**. Use only a private cache, keep the executable and its path immutable during a run, and use `antt check --no-cache` to check everything afresh. A linker UUID identifies a build for cache reuse. It provides no authentication. To recheck a proof with both kernels, export fresh terms using `antt print --no-cache` and pass the resulting `.core.antt` file to `antt-core --kernel both`. Keep that file unchanged between checks. See [the checker guide](docs/core-checker.md) for native extensions and axioms.

This is experimental software for trusted inputs. See [Anthropic’s original README](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56), the [Apache 2.0 license](../LICENSE), the [upstream notice](../NOTICE) and [third-party notices](NOTICE.md). The Mac adaptations are released under Apache 2.0. The fork is independent of Anthropic.
