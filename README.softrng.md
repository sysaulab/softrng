```
                                               SoftRNG




                 :"'._..---.._.'";
                 `.             .'
                 .'    ^   ^    `.
                :      a   a      :                 __....._
                :     _.-0-._     :---'""'"-....--'"        '.
                 :  .'   :   `.  :                          `,`.
                  `.: '--'--' :.'                             ; ;
                   : `._`-'_.'                                ;.'
                   `.   '"'                                   ;
                    `.               '                        ;
                     `.     `        :           `            ;
                      .`.    ;       ;           :           ;
                    .'    `-.'      ;            :          ;`.
                __.'      .'      .'              :        ;   `.
______________.'      __.'      .'`--..__      _._.'      ;      ;______________________________________________________________
              `......'        .'         `'""'`.'        ;......-'
             jgs    `.......-'                 `........'
```
# SoftRNG: A Modular Toolkit for Entropy, Pseudorandomness, and Assessment

**Document I of IV — Toolkit Manual**

**Version:** 0.1 (draft)  
**Audience:** Users, tool integrators, and reviewers who need the design rationale before the research claims in Documents II–IV.  
**Companion documents:**  

- [**Reader's Map**](README.md) — orientation, glossary, bibliography.
- [**Document II**](README.softrng.md) — *speedy64: A Userspace Entropy Source from Scheduler Jitter* (mechanism and measurements for the Seedy64 family).
- [**Document III**](PAPER.min-entropy.md) — *The Estimator's Envelope* (min-entropy assessment methodology).
- [**Document IV**](PAPER.system.md) — *Boundaries* (timer granularity, `randfs`, parallel output).

---

## 1. Introduction

### 1.1 What SoftRNG is

SoftRNG is a Cargo workspace containing a suite of command-line tools and supporting libraries for **generating**, **transforming**, **limiting**, and **testing** streams of random bytes. Every tool is a standalone binary. Every tool follows the Unix convention: read from standard input, write to standard output, use standard error for diagnostics or progress. The tools compose through pipes.

The suite is organised by **role prefix**:

- **`s-`** — **sources**. Produce data. Require no stdin (or take a file argument).
- **`f-`** — **filters**. Read stdin, transform, write stdout.
- **`t-`** — **terminators**. Consume stdin; produce no data on stdout, or produce a human-readable summary on stderr.

This three-way split is not decoration. It encodes a contract: a source may be used anywhere a file may be used, a filter may be inserted anywhere in a pipeline without changing the contract of the surrounding tools, and a terminator may be placed at the end of any pipeline to consume output. The contract is what makes the suite usable as a laboratory rather than as a collection of unrelated programs.

### 1.2 What SoftRNG is not

- **Not a replacement for `getrandom`.** The kernel's CSPRNG is the correct tool for cryptographic randomness. SoftRNG includes tools that wrap it (`s-entropy`), tools that are statistically clean but not cryptographically secure (`s-seedy64`, `s-speedy64`), and tools that are deterministic PRNGs (`f-biski64`, `f-xoshiro`, `f-pcg`, `f-qxo64`, `f-sirius64`).
- **Not a library-first design.** The libraries (`qxo64`, `seedy64`, `speedy64`) exist because the binaries need them. They are documented in Appendix B but the primary interface is the command line.
- **Not a cryptographic toolkit.** The security section (§8) is short and non-negotiable: none of the entropy-source tools are suitable for keys, tokens, nonces, IVs, passwords, or session IDs. This applies even when the tools pass statistical tests, and even when the tools report high min-entropy.
- **Not cross-platform in every corner.** Most tools build and run on Linux, macOS, and Windows. The parallel filters (`f-pbiski64`, `f-pqxo64`) and `s-file-loop` rely on POSIX features (`fcntl`, `O_APPEND`, `libc`). The `randfs` utility requires FUSE. The manual notes platform dependencies where they exist.

### 1.3 How this document is organised

- **Part I — Foundations** (§1–3): what the suite is, how it is built, and the composition model that governs the tool contracts.
- **Part II — Tool reference** (§4–6): sources, deterministic PRNGs, filters, and terminators, grouped by role.
- **Part III — Design and practice** (§7–9): performance notes, security posture, and instructions for extending the suite.
- **Appendices**: full CLI reference (Appendix A), library APIs (Appendix B), glossary (Appendix C), bibliography (Appendix D).

Cross-references to Documents II–IV appear where a tool's *mechanism* or *measurement methodology* is documented elsewhere.

### 1.4 Reading guide

- **If you want to run pipelines today:** read §2 (build), §3 (composition), and skim §4–6. The CLI reference in Appendix A is complete.
- **If you are evaluating a source's quality:** read §4, then Document II for the Seedy64 family and Document III for the assessment methodology. The measurement discipline matters more than any single number.
- **If you are adding a tool:** read §3, §7, and §9.
- **If you are reviewing the security posture:** read §8 and the corresponding section of Document II (§7).

---

## 2. Workspace and Build

### 2.1 Layout

The workspace root contains `Cargo.toml`, `Cargo.lock`, a top-level `README.md`, a licence file, and the member directories. Every member is either a binary crate, a library crate, or both.

```
softrng/
├── Cargo.toml              (workspace root)
├── Cargo.lock
├── README.md
├── LICENCE.md
├── install.sh
├── f-biski64/              (filter: Biski64 PRNG)
├── f-file/                 (filter: tee stdin to file)
├── f-hex/                  (filter: binary → hex)
├── f-limit/                (filter: byte-count limiter)
├── f-pbiski64/             (filter: parallel Biski64)
├── f-pcg/                  (filter: PCG family)
├── f-peek/                 (filter: throughput monitor)
├── f-pqxo64/               (filter: parallel QXO64)
├── f-qxo64/                (filter: QXO64)
├── f-reduce/               (filter: bit-width reduction)
├── f-sirius64/             (filter: Sirius64 PRNG)
├── f-xoshiro/              (filter: xoshiro/xoroshiro family)
├── qxo64/                  (library: table-based PRNG)
├── randfs/                 (utility: FUSE infinite PRNG filesystem)
├── seedy64/                (library: polling entropy source)
├── speedy64/               (library: yield-per-emit entropy source)
├── s-entropy/              (source: kernel entropy)
├── s-file/                 (source: file reader)
├── s-file-loop/            (source: looping file reader)
├── s-seedy64/              (source: polling Seedy64 stream)
├── s-seedy64-reset/        (source: reset-per-value Seedy64, for testing)
├── s-speedy64/             (source: yield-per-emit speedy64 stream)
├── s-zeros/                (source: infinite zeros)
├── softrng/                (utility: manual pager)
├── t-bits/                 (terminator: occupancy/birthday test)
├── t-hole/                 (terminator: discard)
├── t-min-entropy/          (terminator: SP 800-90B harness)
├── t-nist-all/             (terminator: full NIST SP 800-22)
├── t-nist-quick/           (terminator: NIST subset)
└── timer-profile/          (utility: OS timer granularity profiler)
```

### 2.2 Build

Requires a stable Rust toolchain (1.70 or later recommended) and, for the parallel filters, a POSIX environment.

```bash
cargo build --release
```

Compiled binaries appear in `target/release/`. To build a single tool:

```bash
cargo build --release -p f-peek
```

To build the whole workspace:

```bash
cargo build --release
```

### 2.3 Install

The `install.sh` script moves the release binaries into `/usr/local/bin`:

```sh
#!/bin/sh
mv target/release/f-biski64          /usr/local/bin
mv target/release/f-pbiski64         /usr/local/bin
# ... (all binaries)
mv target/release/timer-profile      /usr/local/bin
```

Run `cargo build --release` first. The script is deliberately simple and does not validate. If you prefer a different install prefix, edit the script or copy the binaries manually.

### 2.4 Platform support

| Component | Linux | macOS | Windows | Notes |
|---|---|---|---|---|
| `s-entropy` | ✓ | ✓ | ✓ | Uses `getrandom`. |
| `s-file`, `s-file-loop`, `s-zeros` | ✓ | ✓ | ✓ | `s-file-loop` needs seek; works everywhere. |
| `s-seedy64`, `s-seedy64-reset`, `s-speedy64` | ✓ | ✓ | ✓ | Uses `std::thread` only. |
| `f-biski64`, `f-qxo64`, `f-pcg`, `f-xoshiro`, `f-sirius64` | ✓ | ✓ | ✓ | Pure Rust. |
| `f-hex`, `f-limit`, `f-reduce`, `f-peek`, `f-file` | ✓ | ✓ | ✓ | Pure Rust. |
| `f-pbiski64`, `f-pqxo64` | ✓ | ✓ | ✗ | Uses `libc::fcntl`, `O_APPEND`. |
| `t-bits`, `t-hole`, `t-nist-quick` | ✓ | ✓ | ✓ | Pure Rust. |
| `t-nist-all` | ✓ | ✓ | ✓ | Pure Rust. |
| `t-min-entropy` | ✓ | ✓ | ✓ | Requires the SP 800-90B `ea_non_iid` helper on `PATH`. |
| `randfs` | ✓ | ✓ | ✗ | FUSE; macOS requires macFUSE. |
| `timer-profile` | ✓ | ✓ | ✓ | Pure Rust. |
| `softrng` | ✓ | ✓ | ✓ | Uses `minus` pager. |

The parallel filters and `randfs` are Unix-only. Everything else builds and runs on the three major platforms.

---

## 3. The Composition Model

### 3.1 The Unix contract, restated

Every tool obeys a small set of rules:

1. **Read from stdin, write to stdout.** No tool reads or writes a fixed filename unless a filename is given as an argument. This is what makes pipelines work.
2. **Diagnostics and progress go to stderr.** A tool may display a live throughput counter, a progress bar, or an error message. None of these appear on stdout. The data stream is never contaminated.
3. **A tool exits cleanly on EOF of its input, or when stdout closes.** If a downstream consumer (e.g. `head -c 1000`) closes the pipe, the upstream tool receives `EPIPE` on its next write and exits. This is the intended shutdown signal, not an error. `s-speedy64` in particular treats `BrokenPipe` as `ExitCode::SUCCESS`.
4. **Buffering is bounded.** Every tool uses a fixed-size buffer (typically 64 KiB, or 16 MiB for parallel filters). No tool buffers unbounded data in memory.
5. **Error handling is explicit.** A read error, a write error, or a malformed input is reported to stderr with a clear message, and the tool exits with a non-zero status. Errors are never silently ignored.

### 3.2 Roles and contracts

**Sources (`s-*`)** produce data without requiring stdin. They may take arguments (a filename, an offset). They must be safe to use as the first element of any pipeline. Some are infinite (`s-entropy`, `s-zeros`, `s-seedy64`, `s-speedy64`); some terminate at EOF (`s-file`); one loops forever (`s-file-loop`).

**Filters (`f-*`)** read stdin, transform it, and write stdout. They must be safe to insert anywhere in a pipeline without changing the *semantic* contract of the surrounding tools. A filter may change the *rate* (e.g. `f-limit` truncates), the *representation* (e.g. `f-hex` encodes binary as hex), or the *width* (e.g. `f-reduce` folds 64-bit words to 32-bit words), but it must not silently drop data or produce output that is unrelated to its input. `f-peek` is the canonical "transparent" filter: it passes data through unchanged and only observes.

**Terminators (`t-*`)** consume stdin and produce no data on stdout (or produce a summary on stdout for human consumption, as `t-bits` and `t-nist-*` do). They are the end of a pipeline. `t-hole` is the simplest: discard everything. `t-bits`, `t-nist-quick`, `t-nist-all`, and `t-min-entropy` are the analytical terminators.

**Utilities** (`randfs`, `softrng`, `timer-profile`) do not fit the three-role model. They are documented separately in §6.5.

### 3.3 Pipeline patterns

**Generation and storage.** A source piped through a limiting filter and a representation filter, written to a file:

```bash
s-entropy | f-limit 1M | f-hex > entropy.hex
```

**Generation and monitoring.** A source piped through a monitor, discarded:

```bash
s-seedy64 | f-peek > /dev/null
```

**Deterministic PRNG with a seed.** A seed read from a file, a PRNG selected by flag, output limited:

```bash
s-file seed.bin | f-xoshiro --xoshiro256 | f-limit 1G > stream.bin
```

**Testing a stream.** A source or PRNG piped into a statistical test:

```bash
f-xoshiro --xoshiro256 < seed.bin | t-bits 24
```

**Assessment with a baseline.** The same pipeline applied to `/dev/urandom` and to a source, with results compared (see Document III for the methodology):

```bash
head -c 100000000 /dev/urandom > urandom.bin
split -b 1000000 urandom.bin uslice_
for f in uslice_*; do ea_non_iid -i -a "$f" 8; done
```

### 3.4 Buffer sizes

Buffer sizes are chosen for throughput, latency, and memory. The conventions:

| Tool class | Typical buffer | Rationale |
|---|---|---|
| Sources and simple filters | 64 KiB | Balances syscall overhead against latency. |
| `f-biski64`, `f-pbiski64` | 16 MiB | High-throughput PRNGs; large blocks amortise raw `write(2)`. |
| `f-pqxo64` | 1 MiB per write | `O_APPEND` block atomicity; each thread writes a complete block. |
| `t-bits` | 64 KiB | Direct memory mapping to `u64`; matches the input rate. |
| `t-nist-quick` | 1 MiB block | SP 800-22 test sequences operate on ~1 MiB. |
| `t-nist-all` | 4 MiB block | Full suite requires more data per block; 4 MiB is the default. |

The buffer size is not a user-tunable parameter for most tools. It is chosen to match the tool's purpose. Where a size is configurable (`t-nist-all --block-size`), the constraint is documented.

### 3.5 Progress display

`f-peek` and some terminators display live progress on stderr. The discipline:

- **Throttled.** `f-peek` refreshes at ~30 FPS using an atomic timestamp updated by a background thread. The main data path never calls a syscall for timing.
- **Non-blocking.** A slow terminal does not block the data path; the display is best-effort.
- **Off by default in analytical tools.** `t-bits` suppresses progress updates with `-q`. `t-nist-quick` updates once per block. `t-min-entropy` prints one line per slice.

### 3.6 Error and shutdown conventions

- **`EPIPE` on write is normal.** A tool whose consumer has exited receives `SIGPIPE` (default) or `EPIPE` (if `SIGPIPE` is ignored). SoftRNG tools treat this as end-of-stream and exit cleanly. `s-speedy64` catches `BrokenPipe` explicitly.
- **EOF on read is normal.** A filter reading from a closed pipe receives `0` from `read(2)` and exits.
- **A read or write error other than `EPIPE` is reported.** The tool prints a message to stderr and exits with a non-zero status.
- **No silent truncation.** `f-limit` truncates by design and stops cleanly. A tool that encounters a malformed input (e.g. an undersized seed for a PRNG) errors out rather than producing garbage. `f-xoshiro` and `f-pcg`, for example, require a seed of exactly the correct size and will fail if stdin closes early.

---

## 4. Sources (`s-`)

### 4.1 `s-entropy` — kernel entropy

**Contract.** Reads from `getrandom(2)` and writes raw bytes to stdout. Infinite. No arguments.

**Implementation.** Uses the `getrandom` crate. Reads in 256-byte chunks, writes each to stdout, flushes.

**Intended use.** The canonical "trusted" source in the suite. Use it to seed deterministic PRNGs, to generate test vectors, and as a baseline when evaluating other sources. It is the *only* source in the suite that is suitable for cryptographic use.

**Caveats.** The kernel's CSPRNG blocks until the entropy pool is initialised on first use; after that it is effectively instantaneous. On a system with a hardware RNG and a properly initialised pool, `s-entropy` is limited by the kernel's own throughput, not by SoftRNG.

**Example.**

```bash
# Seed a QXO64 stream
s-entropy | f-qxo64 | f-limit 1G > stream.bin
```

### 4.2 `s-file` — file reader with optional offset

**Contract.** `s-file <FILE> [OFFSET]`. Outputs the raw contents of `FILE`, optionally starting at byte `OFFSET`. Terminates at EOF.

**Implementation.** 64 KiB buffer. `File::open`, optional `seek`, then read/write loop.

**Intended use.** Feed a file into a pipeline without using shell redirection. The optional offset is useful for extracting seed material from a larger file, or for reading a large file in chunks.

**Example.**

```bash
# Read 32 bytes starting at offset 1024 of a larger file
s-file data.bin 1024 | f-limit 32 > seed.bin
```

### 4.3 `s-file-loop` — looping file reader

**Contract.** `s-file-loop <FILE>`. Outputs the raw contents of `FILE` in an infinite loop. No options. Runs forever until killed.

**Implementation.** 64 KiB buffer. Reads until EOF, seeks to byte 0, repeats.

**Intended use.** Turn a finite test vector into a continuous stream. Useful for stressing downstream filters with repeated data, or for feeding a test that requires more input than the file contains.

**Caveats.** An empty file produces no output and spins in a tight read/seek loop. A file that is modified while the loop is running may produce a mixed stream (the loop re-reads from the current file state on each pass).

**Example.**

```bash
# Feed a repeating pattern into a bit-spectrum test
s-file-loop pattern.bin | f-limit 100M | t-bits 24
```

### 4.4 `s-zeros` — infinite zeros

**Contract.** Writes an infinite stream of zero bytes to stdout. No arguments.

**Implementation.** Writes a 64 KiB zero buffer in a loop.

**Intended use.** A control source. Useful for verifying that a filter or terminator handles a degenerate input correctly. Not useful for producing randomness.

**Caveats.** `t-bits` and the NIST tests will reject the output, as they should. This is the point.

### 4.5 `s-seedy64` — polling Seedy64 stream

**Contract.** Writes raw bytes from a `Seedy64` generator to stdout. Infinite. No arguments.

**Implementation.** Uses `seedy64::Seedy64::new()` (default timings: 1 ms initialisation, 5 µs sampling interval). Fills a 64 KiB buffer, flushes, repeats.

**Intended use.** The original polling design. Retained for comparison with `s-speedy64`. Its quality is *conditional*: on some hosts and under some loads it produces high-quality output; on others the timer path quantises and quality collapses. See Document II for the measurements.

**Security.** **Not suitable for cryptographic use.** See §8.

### 4.6 `s-seedy64-reset` — reset-per-value Seedy64 (testing only)

**Contract.** Writes an infinite stream of 64-bit values, each generated from a *fresh* `Seedy64` instance. No arguments.

**Implementation.** Constructs a new `Seedy64::with_timings(10_000, 10_000)` for each 8-byte output, fills exactly one word, drops the generator, and repeats.

**Intended use.** **Testing only.** Exercises the distribution of the *first* output of the Seedy64 engine after initialisation. Useful for detecting an initialisation bias that would be masked by the steady-state stream. Not intended for production use, and not a substitute for `s-seedy64`.

**Caveats.** Extremely slow (constructs and destroys a generator per 8 bytes). The output is not a stream in any useful sense; it is a sequence of independent first samples.

### 4.7 `s-speedy64` — yield-per-emit speedy64 stream

**Contract.** Writes raw 64-bit words to stdout. Infinite. Exits when stdout closes.

**Options.**

| Flag | Argument | Default | Meaning |
|---|---|---|---|
| *(positional)* | `SKIP` | `1` | Mixing passes between emitted words. |
| *(positional)* | `INIT_NS` | `1000000` | Warm-up duration in nanoseconds. |
| `--big-endian` | — | off | Emit byteswapped words. |
| `--no-yield` | — | off | Disable the pre-emit scheduler yield. For negative-control experiments only. |

**Implementation.** Uses `speedy64::Generator`. Three threads race on a ring of `AtomicU64` nodes; thread 0 mixes, yields, and emits. See Document II for the mechanism.

**Intended use.** The recommended userspace entropy source in the suite, for statistical (not cryptographic) applications. Robust on bare metal and VMs with sufficient concurrent execution. Degrades monotonically under reduced concurrency; see Document II §6.

**Security.** **Not suitable for cryptographic use.** See §8 and Document II §7.

**Example.**

```bash
# Default stream
s-speedy64 > stream.bin

# Bounded output for testing
s-speedy64 | head -c 100000000 > stream.bin

# Big-endian for a network-ordered pipeline
s-speedy64 --big-endian | f-limit 1M | f-hex > stream.hex
```

---

## 5. Deterministic PRNGs

The deterministic generators in the suite read a seed from stdin and write an infinite stream of pseudorandom bytes to stdout. They are not entropy sources; given the same seed, they produce the same output every time. They are appropriate for simulations, procedural generation, testing, and any application where reproducibility is a feature.

### 5.1 `f-biski64` — Biski64

**Contract.** Reads a 32-byte seed from stdin, writes an endless stream of raw bytes. No options.

**Implementation.** Uses the `biski64` crate's `Biski64Rng`. 16 MiB output buffer.

**Intended use.** A fast general-purpose PRNG. The parallel variant (`f-pbiski64`) is preferred when throughput matters and reproducibility does not.

**Security.** Not cryptographic.

**Example.**

```bash
s-entropy | f-limit 32 | f-biski64 | f-limit 1G > stream.bin
```

### 5.2 `f-pbiski64` — parallel Biski64

**Contract.** `f-pbiski64 [NUM_THREADS]`. Reads a 32-byte master seed from stdin. Spawns `NUM_THREADS` worker threads (default 2). Each thread derives a thread-local seed by XORing the master seed with the thread index, constructs its own `Biski64Rng`, fills a 16 MiB buffer, and writes it to stdout via raw `write(2)` with `O_APPEND` set.

**Implementation.** Each thread writes complete 16 MiB blocks. `O_APPEND` ensures that concurrent writes do not interleave within a block; the kernel guarantees atomicity of appends for writes below `PIPE_BUF` (and, for regular files, for larger writes in practice on Linux). The blocks are interleaved nondeterministically between threads.

**Intended use.** Maximum throughput on multi-core hosts, at the cost of reproducibility. The output is *not* repeatable across runs: thread scheduling determines the order in which blocks are appended.

**Caveats.**
- **Unix-only.** Uses `libc::fcntl` and `O_APPEND`.
- **Not reproducible.** Same seed produces a different byte stream on each run, because the interleaving of thread blocks is nondeterministic.
- **Not cryptographic.**

**Example.**

```bash
s-entropy | f-limit 32 | f-pbiski64 8 | f-limit 100G > stream.bin
```

### 5.3 `f-qxo64` — table-based QXO64

**Contract.** Reads a 2 MiB seed from stdin, writes an endless stream of 64-bit words. No options.

**Implementation.** Uses the `qxo64` library. Reads the seed into a `Qxo64` instance, then fills an 8192-word buffer (`BUFLEN = 8192`) and writes it via `bytemuck::cast_slice`. The buffer is a `Vec<u64>`; casting to bytes is zero-copy.

**Intended use.** A fast PRNG that leaves the CPU's heavy-arithmetic ports free for other work. See `qxo64/README.md` and Document III for the statistical assessment.

**Security.** Not cryptographic. QXO64 passes most standard statistical tests but exhibits a detectable bias in the NIST *Longest Run of Ones* test. It is explicitly not a cryptographic generator.

**Example.**

```bash
s-entropy | f-limit 2M | f-qxo64 | f-limit 10G > stream.bin
```

### 5.4 `f-pqxo64` — parallel QXO64

**Contract.** `f-pqxo64 <num_threads>`. Reads a 2 MiB seed from stdin. Spawns `num_threads` workers, each with its own copy of the QXO64 table and a disjoint counter range. Each worker fills a 1 MiB buffer and writes it via raw `write(2)` with `O_APPEND`.

**Implementation.** Counter-space is split evenly: thread `t` starts at `t * (u64::MAX / num_threads)`. Each thread fills its 1 MiB block word-by-word and writes it in one `write(2)`. The main thread joins the workers, which never terminate.

**Intended use.** Saturate high-bandwidth storage (NVMe). See Document IV for the throughput discussion.

**Caveats.** **Highly experimental.** Not thoroughly tested. The output is non-repeatable across runs. Unix-only. Requires 2 MiB of seed *per thread* (each thread clones the seed). Not cryptographic.

### 5.5 `f-xoshiro` — xoshiro/xoroshiro family

**Contract.** Reads a seed of the correct size from stdin, writes an endless stream of raw bytes. The seed size depends on the variant.

| Flag | Variant | Seed size |
|---|---|---|
| `--xoroshiro128` | xoroshiro128\*\* | 16 bytes |
| `--xoroshiro128_plus` | xoroshiro128+ | 16 bytes |
| `--xoshiro128` | xoshiro128\*\* | 16 bytes |
| `--xoshiro128_plus` | xoshiro128+ | 16 bytes |
| `--xoshiro256` *(default)* | xoshiro256\*\* | 32 bytes |
| `--xoshiro256_plus` | xoshiro256+ | 32 bytes |
| `--xoshiro512` | xoshiro512\*\* | 64 bytes |
| `--xoshiro512_plus` | xoshiro512+ | 64 bytes |

**Implementation.** Uses the `rand_xoshiro` crate. The variant is selected at runtime; the RNG is boxed as `Box<dyn RngCore + Send>`. 64 KiB output buffer.

**Intended use.** A family of well-studied, fast, non-cryptographic PRNGs. Useful for simulations and for comparing quality across variants.

**Caveats.** The seed must be exactly the required size. If stdin closes early, the tool errors out rather than padding. **Not cryptographic.**

### 5.6 `f-pcg` — PCG family

**Contract.** Reads a seed of the correct size from stdin, writes an endless stream of raw bytes.

| Flag | Variant | Seed size |
|---|---|---|
| `--pcg32` | PCG32 | 16 bytes |
| `--pcg64` *(default)* | PCG64 | 32 bytes |
| `--pcg64_mcg` | PCG64-MCG | 16 bytes |

**Implementation.** Uses the `rand_pcg` crate. 64 KiB output buffer. Variant selected by flag; the RNG is boxed.

**Intended use.** A family with good statistical properties and small state. PCG64-MCG is the fastest variant; PCG64 has a larger state.

**Caveats.** Not cryptographic.

### 5.7 `f-sirius64` — Sirius64

**Contract.** Reads an 8-byte seed from stdin, writes an endless stream of raw 64-bit words. No options.

**Implementation.** A direct port of the C reference `sirius64` function. `state = state + 0x9e3779b97f4a7c15`, then a mix with two multiplications and two shifts. 4096-word buffer (`8 * 4096` bytes).

**Intended use.** A very fast, very small-state PRNG. Useful for generating large volumes of test data at negligible cost, and for comparison with the more elaborate generators in the suite.

**Caveats.** The 64-bit state means the generator has a period of 2⁶⁴. Not suitable for applications that need a long period or a large state. **Not cryptographic.**

---

## 6. Filters and Terminators

### 6.1 Representation and limiting filters

**`f-hex`** — reads binary stdin, writes lowercase hexadecimal (two hex digits per byte). Uses the `faster-hex` crate. 64 KiB input buffer, 128 KiB output buffer. No options.

**`f-limit <SIZE>`** — passes the first `SIZE` bytes of stdin to stdout. Supports decimal suffixes (`k`, `m`, `g`, `t`) and binary suffixes (`K`, `M`, `G`, `T`). Fractional sizes are accepted (`1.5M`). Stops cleanly on EOF or when the limit is reached. See Appendix A for the full suffix table.

**`f-reduce <0|1|2|3>`** — reduces the bit width of a 64-bit-word stream by XOR-folding. `0` is pass-through; `1` folds to 32-bit; `2` to 16-bit; `3` to 8-bit. See `f-reduce/README.md` for the exact folding operations. **Warning:** the tool is destructive. It can introduce biases and is intended for controlled degradation, not for improving a stream.

**`f-file <FILE>`** — tees stdin to `FILE` while passing the same bytes to stdout. Useful for capturing an intermediate stage of a pipeline without interrupting the flow. 64 KiB buffer.

### 6.2 Monitoring filter

**`f-peek`** — passes stdin to stdout unchanged. Displays on stderr a live preview of the first 8 bytes of the most recent chunk, the total bytes transferred, and the current throughput. Refreshes at ~30 FPS using an atomic timestamp updated by a background thread. 64 KiB buffer. See `f-peek/README.md` for the throughput measurements.

### 6.3 Statistical terminators

**`t-bits [BITS]`** — occupancy/birthday test. Reads binary stdin, interprets it as 64-bit words, extracts low and high 32-bit halves, masks to the target bit width, and tracks unique values in a bitset. Reports a score that is the ratio of actual unique values to the expected unique values for uniform random data. Progresses through 11 stages (0–10). Default: 24 bits, stage 0.

| Option | Meaning |
|---|---|
| `[BITS]` | Bit width (1–34). Default 24. |
| `-s, --stage-max <N>` | Stop after stage `N` (0–10). Default 0. |
| `-l, --log <FILE>` | CSV progress log. |
| `-r, --results <FILE>` | Final stage scores. Default `bits.txt`. |
| `-q, --quiet` | Suppress progress display. |
| `-u, --update-interval <SECS>` | Progress update interval. Default 0.1. |

The full methodology and interpretation are in `t-bits/README.md`. Document III discusses the relationship between `t-bits` and the SP 800-90B estimators.

**`t-nist-quick`** — runs a subset of NIST SP 800-22 on 1 MiB blocks read from stdin: Frequency, Block Frequency, Runs, Longest Run of Ones, Cumulative Sums (forward and backward). Updates a per-block pass-rate display on stdout. Terminates at EOF; discards any partial final block. No options. 64 KiB read buffer, 1 MiB test block.

**`t-nist-all`** — runs the full NIST SP 800-22 suite on stdin. Uses the `rng-entropy` crate's NIST implementation. Requires `--block-size` (default 4 MiB, minimum 125 000 bytes), `--runs` (default 10, `0` for until-EOF), and `--csv <PATH>` (required; detailed per-test results). Reports a ranked list of pass rates from worst to best. See `t-nist-all/details.csv` for an example output.

**`t-min-entropy`** — a harness for the SP 800-90B non-IID (`ea_non_iid`) and IID (`ea_iid`) estimators. Reads `SLICE_SIZE` bytes at a time from stdin, writes each slice to disk, invokes the helper (via `--tool` or by name on `PATH`), and reports min/max/mean/spread of the resulting bounds across `COUNT` slices. Parallel across slices via rayon; each child process is pinned to one OpenMP thread. The full methodology, including the `/dev/urandom` baseline and the qxo64 worked example, is in Document III and in `t-min-entropy/README.md`.

| Option | Meaning |
|---|---|
| `-n, --count <N>` | Number of slices. Default 10. |
| `-s, --slice-size <BYTES>` | Bytes per slice. Default 1 048 576. |
| `-b, --bits-per-symbol <N>` | Bits per symbol (1–8). Default 8. |
| `--tool <PATH>` | Path to `ea_non_iid` or `ea_iid`. Default `ea_non_iid`. |
| `--outdir <DIR>` | Output directory. Default `results`. |
| `--csv <PATH>` | CSV file for per-slice results. Default `results/results.csv`. |
| `--keep` | Keep slice files after assessment. |
| `-c, --conditioned` | Use the conditioned sequential dataset estimate. |
| `-a, --all-bits` | Forward `-a` to the helper. |
| `-t, --truncate` | Forward `-t` to the helper. |
| `-j, --jobs <N>` | Parallel slices. 0 = auto. |
| `-q, --quiet` | Suppress per-slice progress. |
| `-v, --verbose` | Increase helper verbosity. |

### 6.4 Discard terminator

**`t-hole`** — reads stdin and discards it. Equivalent to `> /dev/null`, but as a pipeline element. Uses `io::copy` to `io::sink()`. No options.

### 6.5 Utilities

**`softrng`** — opens an interactive pager (`minus`) with the formatted contents of `softrng/assets/manual.txt`. No arguments. The pager is the user-facing entry point to the suite's built-in documentation.

**`timer-profile`** — profiles OS sleep-timer granularity by running a sequence of `thread::sleep` calls with decaying requested durations and computing an RMSE-based fidelity score. See Document IV and `timer-profile/PAPER.md` for the methodology and results.

| Option | Meaning |
|---|---|
| `-n, --iterations <N>` | Trials per delay step (10–1000). Default 100. |
| `-s, --start-delay-ms <MS>` | Starting delay (1–1000 ms). Default 100. |
| `-f, --progress-factor <F>` | Multiplier per step (0.1–0.9). Default 0.5. |
| `--csv <FILE>` | Optional CSV output. |

**`randfs`** — a FUSE filesystem that serves infinite, deterministic, seekable pseudorandom data from a directory of 32-byte seed files. Each seed file becomes a virtual file of size `i64::MAX`, with content derived from ChaCha20 keyed on the seed. See `randfs/README.md` and Document IV.

---

## 7. Design and Performance Notes

### 7.1 Buffering and copying

- **Zero-copy where possible.** `f-qxo64` fills a `Vec<u64>` and writes it with `bytemuck::cast_slice`. `t-bits` reinterprets its byte buffer as a `&[u64]` with `std::slice::from_raw_parts`. Both avoid a copy that a naive byte-by-byte loop would incur.
- **Fixed-size buffers.** Every tool allocates its buffer once and reuses it. No tool grows a buffer dynamically in the hot path.
- **Direct `write(2)` in parallel filters.** `f-pbiski64` and `f-pqxo64` bypass `std::io::Write` and call `libc::write` directly. This avoids the locking and buffering that `BufWriter` would add, and it makes the `O_APPEND` semantics explicit.

### 7.2 Parallel output

- **Block-atomic writes.** Each worker writes a complete block (16 MiB for Biski64, 1 MiB for QXO64) in a single `write(2)` call. With `O_APPEND` set, the kernel guarantees that the block is appended atomically; concurrent writes from different threads do not interleave within a block.
- **Disjoint counter spaces.** For QXO64, the 64-bit counter space is split evenly among threads. For Biski64, each thread derives a distinct seed from the master seed. Both approaches ensure that the per-thread streams are independent.
- **Non-repeatability.** The interleaving of blocks across threads is nondeterministic. The output is not reproducible across runs. This is a design trade-off, not a bug.

### 7.3 Progress display

- **Atomic timestamp.** `f-peek` uses an `Arc<AtomicU64>` updated by a background thread. The data path reads the atomic with `Ordering::Relaxed`; no syscall is made in the hot loop.
- **Throttled refresh.** The display is only updated when the atomic timestamp has advanced by at least the display interval. The first chunk is always displayed.

### 7.4 Memory footprint

| Tool | Typical RSS |
|---|---|
| `s-entropy`, `s-zeros` | < 1 MiB |
| `s-file`, `s-file-loop` | < 1 MiB |
| `s-seedy64`, `s-speedy64` | < 1 MiB |
| `f-biski64`, `f-xoshiro`, `f-pcg` | < 20 MiB |
| `f-qxo64` | ~2 MiB (seed table) + 64 KiB |
| `f-pqxo64` (N threads) | N × (2 MiB + 1 MiB) |
| `f-pbiski64` (N threads) | N × 16 MiB |
| `t-bits` (24 bits) | ~2 MiB (bitset) + 64 KiB |
| `t-bits` (34 bits) | ~2 GiB (bitset) |
| `t-min-entropy` (N jobs) | N × slice size + overhead |
| `randfs` | ~2 MiB per mounted seed file |

## 8. Security

This section is short and applies to every tool in the suite. It is repeated in Document II §7 for the Seedy64 family and in the individual tool READMEs where relevant.

### 8.1 Statistical vs cryptographic quality

A stream can pass every statistical test in the suite and still be trivially predictable to an adversary. The NIST SP 800-22 tests, PractRand, `t-bits`, and the SP 800-90B min-entropy estimators all measure *statistical* properties. They do not measure *unpredictability against an adversary*.

The suite contains three classes of tool:

1. **Cryptographically suitable.** `s-entropy` (kernel `getrandom`). This is the only source in the suite that should be used for cryptographic purposes. It is not a SoftRNG contribution; it wraps the OS CSPRNG.
2. **Statistically clean, not cryptographically secure.** `s-speedy64` (and, conditionally, `s-seedy64`). These pass statistical tests and report high min-entropy, but their entropy is harvested from shared scheduler state that a co-resident adversary can observe and influence.
3. **Explicitly non-cryptographic.** `f-biski64`, `f-pbiski64`, `f-qxo64`, `f-pqxo64`, `f-xoshiro`, `f-pcg`, `f-sirius64`. These are deterministic PRNGs. They are suitable for simulations, procedural generation, and testing. They are not suitable for any security-relevant use.

### 8.2 The co-resident threat model

For `s-seedy64` and `s-speedy64`, the entropy source is the scheduler's decision about a yielding thread. Any process on the same machine can influence that decision (by being runnable, by consuming CPU, by being placed on the same core) and can observe the same channels. A co-resident adversary can, in principle, reconstruct enough of the scheduler state to predict the output.

This is not a defect to be fixed. It is a property of the mechanism. Document II §7 discusses the threat model in full, and Document II §8 item 8 poses it as an open contest.

### 8.3 What not to do

Do **not** use any of the following for keys, tokens, nonces, IVs, passwords, session IDs, or any other security-relevant output:

- `s-seedy64`
- `s-seedy64-reset`
- `s-speedy64`
- `f-biski64`, `f-pbiski64`
- `f-qxo64`, `f-pqxo64`
- `f-xoshiro`, `f-pcg`, `f-sirius64`
- Any stream produced by a pipeline that does not originate in `s-entropy` or an equivalent OS CSPRNG.

Do **not** expose the output of any of these tools to a remote observer and assume it is unpredictable because it looks random. Do **not** use them as a primary entropy source for a DRBG.

### 8.4 What is safe

`s-entropy` wraps the OS CSPRNG. It is safe to use wherever the OS CSPRNG is safe. The statistical and analytical terminators (`t-bits`, `t-nist-*`, `t-min-entropy`) are safe to run on any data; they do not produce security-relevant output. The deterministic PRNGs are safe to use for their intended non-cryptographic purposes.

### 8.5 The "last-resort seeding" case

An earlier version of the project documentation listed "last-resort seeding of a proper DRBG when no other source is available" as an intended use for the Seedy64 family. This is not endorsed. If the environment is trusted, the OS CSPRNG is available and should be used. If the OS CSPRNG is unavailable, the environment is not one in which "trusted" is a meaningful property. There is no configuration in which a Seedy64-family output is the right input to a security-relevant DRBG.

---

## 9. Extending the Suite

### 9.1 Adding a source

A source produces data without requiring stdin. To add one:

1. Create a new crate `s-<name>` with a `main.rs` that writes to `std::io::stdout().lock()`.
2. Use a fixed-size buffer (64 KiB is the convention).
3. Handle `EPIPE` as end-of-stream.
4. Add the crate to the workspace `members` list in the root `Cargo.toml`.
5. Document the tool in this manual (a section in §4) and add it to `softrng/assets/manual.txt`.
6. If the source has a mechanism that warrants a paper, cross-reference Document II or IV.

### 9.2 Adding a filter

A filter reads stdin, transforms, writes stdout. To add one:

1. Create a new crate `f-<name>`.
2. Use a 64 KiB buffer unless there is a reason to deviate; document the deviation.
3. Preserve the contract: do not silently drop data, do not produce unrelated output, do not write to stdout except for the transformed stream.
4. Add to the workspace, the manual, and the built-in manual text.
5. If the filter has a security warning (e.g. `f-reduce`), state it prominently in both the manual and the crate's `README.md`.

### 9.3 Adding a terminator

A terminator consumes stdin. To add one:

1. Create a new crate `t-<name>`.
2. Read from stdin; produce no output on stdout (or, for human-readable summaries, produce the summary on stdout and the progress on stderr).
3. Use a fixed-size read buffer.
4. Add to the workspace and documentation as above.
5. If the terminator is an analytical tool, describe its methodology in Document III (if it relates to min-entropy or statistical testing) or Document IV (if it relates to timing or systems).

### 9.4 Adding a library

A library crate (`qxo64`, `seedy64`, `speedy64`) supports one or more binaries. To add one:

1. Create the crate with a `src/lib.rs` exposing a minimal, documented API.
2. Avoid pulling in unnecessary dependencies. `qxo64` depends only on `libc` and `anyhow`; `seedy64` has no dependencies; `speedy64` has no dependencies beyond the standard library.
3. Document the API in the crate's `README.md` and in Appendix B of this manual.
4. If the library implements a novel mechanism, write a paper (Document II) or a case study (Document IV).

### 9.5 Conventions

- **Naming.** Role prefix + hyphen + descriptive name. `s-`, `f-`, `t-` for binaries; the library name without a prefix for libraries that are consumed by filters (`qxo64`) or sources (`seedy64`, `speedy64`).
- **CLI.** Use `clap` with `derive` for argument parsing. Provide `--help`. Provide `--version`.
- **Errors.** Use `anyhow::Result` in binaries. Print a clear message to stderr and exit non-zero.
- **Licence.** The suite is distributed under AGPL-3.0. Individual libraries may be MIT/Apache-2.0 dual-licensed if they are intended for reuse outside the suite (as `qxo64` is).
- **Tests.** Unit tests live next to the code. Integration tests, where they exist, exercise the CLI as a subprocess. The suite does not have a comprehensive test harness; contributions are welcome.

---

## Appendix A — CLI Reference

This appendix lists every binary, its arguments, its options, and its I/O contract. It is generated from the tools' `--help` output and the source. Where a tool has no options, only the contract is shown.

### A.1 Sources

#### `s-entropy`

```
s-entropy
```

Reads from the OS CSPRNG. Writes raw bytes to stdout. Infinite.

#### `s-file`

```
s-file <FILE> [OFFSET]
```

Writes the contents of `FILE` to stdout, starting at byte `OFFSET` (default 0). Terminates at EOF.

#### `s-file-loop`

```
s-file-loop <FILE>
```

Writes the contents of `FILE` to stdout repeatedly, in an infinite loop. Runs until killed.

#### `s-seedy64`

```
s-seedy64
```

Writes raw bytes from a polling Seedy64 generator to stdout. Infinite. Not cryptographically secure.

#### `s-seedy64-reset`

```
s-seedy64-reset
```

Writes 64-bit values, each from a fresh Seedy64 instance. Testing only. Extremely slow. Not cryptographically secure.

#### `s-speedy64`

```
s-speedy64 [SKIP] [INIT_NS] [--big-endian] [--no-yield]
```

Writes raw 64-bit words to stdout. Infinite. Exits when stdout closes. Not cryptographically secure.

| Argument | Default | Meaning |
|---|---|---|
| `SKIP` | 1 | Mixing passes between emitted words. |
| `INIT_NS` | 1 000 000 | Warm-up duration in nanoseconds. |
| `--big-endian` | off | Emit byteswapped words. |
| `--no-yield` | off | Disable the pre-emit yield. Negative-control only. |

#### `s-zeros`

```
s-zeros
```

Writes an infinite stream of zero bytes. Control source.

### A.2 Filters

#### `f-biski64`

```
f-biski64
```

Reads a 32-byte seed from stdin. Writes an endless stream of raw bytes. Not cryptographic.

#### `f-pbiski64`

```
f-pbiski64 [NUM_THREADS]
```

Reads a 32-byte seed from stdin. Spawns `NUM_THREADS` (default 2) workers. Each writes 16 MiB blocks via `O_APPEND`. Unix-only. Not reproducible. Not cryptographic.

#### `f-file`

```
f-file <FILE>
```

Tees stdin to `FILE` and stdout.

#### `f-hex`

```
f-hex
```

Reads binary stdin. Writes lowercase hexadecimal to stdout.

#### `f-limit`

```
f-limit <SIZE>
```

Passes the first `SIZE` bytes of stdin to stdout. Supports suffixes: `k`, `m`, `g`, `t` (decimal) and `K`, `M`, `G`, `T` (binary). Fractional sizes (`1.5M`) are accepted.

| Suffix | Multiplier |
|---|---|
| *(none)*, `b`, `B` | 1 |
| `k`, `kb` | 1 000 |
| `m`, `mb` | 1 000 000 |
| `g`, `gb` | 1 000 000 000 |
| `t`, `tb` | 10¹² |
| `p`, `pb` | 10¹⁵ |
| `e`, `eb` | 10¹⁸ |
| `K`, `KiB` | 1 024 |
| `M`, `MiB` | 1 048 576 |
| `G`, `GiB` | 2³⁰ |
| `T`, `TiB` | 2⁴⁰ |
| `P`, `PiB` | 2⁵⁰ |
| `E`, `EiB` | 2⁶⁰ |

#### `f-pcg`

```
f-pcg [--pcg32 | --pcg64 | --pcg64_mcg]
```

Reads a seed from stdin (16 or 32 bytes depending on variant). Writes an endless stream. Default variant: `--pcg64`. Not cryptographic.

#### `f-peek`

```
f-peek
```

Passes stdin to stdout. Displays a hex preview, total bytes, and throughput on stderr, ~30 FPS.

#### `f-pqxo64`

```
f-pqxo64 <NUM_THREADS>
```

Reads a 2 MiB seed from stdin. Spawns `NUM_THREADS` workers, each with a disjoint counter range and its own 1 MiB block. Unix-only. Non-repeatable. Not cryptographic.

#### `f-qxo64`

```
f-qxo64
```

Reads a 2 MiB seed from stdin. Writes an endless stream of 64-bit words. Not cryptographic.

#### `f-reduce`

```
f-reduce <0|1|2|3>
```

Reduces the bit width of a 64-bit stream. `0` pass-through, `1` to 32-bit, `2` to 16-bit, `3` to 8-bit. Destructive; can introduce biases.

#### `f-sirius64`

```
f-sirius64
```

Reads an 8-byte seed from stdin. Writes an endless stream of 64-bit words. Not cryptographic.

#### `f-xoshiro`

```
f-xoshiro [--xoroshiro128 | --xoroshiro128_plus |
           --xoshiro128 | --xoshiro128_plus |
           --xoshiro256 | --xoshiro256_plus |
           --xoshiro512 | --xoshiro512_plus]
```

Reads a seed of 16, 32, or 64 bytes from stdin (variant-dependent). Writes an endless stream. Default: `--xoshiro256`. Not cryptographic.

### A.3 Terminators

#### `t-bits`

```
t-bits [BITS] [-s STAGE_MAX] [-l FILE] [-r FILE] [-q] [-u SECS]
```

| Option | Default | Meaning |
|---|---|---|
| `[BITS]` | 24 | Bit width to test (1–34). |
| `-s, --stage-max` | 0 | Maximum stage (0–10). |
| `-l, --log` | none | CSV progress log. |
| `-r, --results` | `bits.txt` | Final stage scores. |
| `-q, --quiet` | off | Suppress progress. |
| `-u, --update-interval` | 0.1 | Progress interval, seconds. |

#### `t-hole`

```
t-hole
```

Discards stdin.

#### `t-min-entropy`

```
t-min-entropy [-n N] [-s BYTES] [-b N] [--tool PATH] [--outdir DIR]
              [--csv PATH] [--keep] [-c] [-a] [-t] [-j N] [-q] [-v]
```

See §6.3 for the full option table.

#### `t-nist-all`

```
t-nist-all [-b BYTES] [-r RUNS] -c CSV
```

| Option | Default | Meaning |
|---|---|---|
| `-b, --block-size` | 4 194 304 | Bytes per block. Minimum 125 000. |
| `-r, --runs` | 10 | Blocks to test. 0 = until EOF. |
| `-c, --csv` | *(required)* | CSV output path. |

#### `t-nist-quick`

```
t-nist-quick
```

Runs the NIST SP 800-22 subset on 1 MiB blocks read from stdin. No options.

### A.4 Utilities

#### `softrng`

```
softrng
```

Opens the built-in manual in an interactive pager.

#### `timer-profile`

```
timer-profile [-n N] [-s MS] [-f F] [--csv FILE]
```

| Option | Default | Meaning |
|---|---|---|
| `-n, --iterations` | 100 | Trials per step (10–1000). |
| `-s, --start-delay-ms` | 100 | Starting delay (1–1000 ms). |
| `-f, --progress-factor` | 0.5 | Multiplier per step (0.1–0.9). |
| `--csv` | none | CSV output. |

#### `randfs`

```
randfs [OPTIONS] <MOUNT_POINT> --ghost-dir <DIR>
```

| Option | Meaning |
|---|---|
| `--ghost-dir <DIR>` | Directory of 32-byte seed files. |
| `--auto-unmount` | Unmount on process exit. |
| `--allow-root` | Allow root access. |
| `--n-threads <N>` | Worker threads (default 1). |
| `--clone-fd` | Use `FUSE_DEV_IOC_CLONE` (Linux 4.5+). |

---

## Appendix B — Library APIs

### B.1 `qxo64`

**Constants.**

| Name | Value | Meaning |
|---|---|---|
| `TABLE_ENTRIES` | 65536 | Entries per table. |
| `NUM_TABLES` | 4 | Number of tables. |
| `MAP_SIZE` | `TABLE_ENTRIES * NUM_TABLES * 8` | 2 MiB. |

**Type.** `Qxo64` holds the four tables.

**Methods.**

| Method | Signature | Description |
|---|---|---|
| `new_from_data` | `(bytes: &[u8]) -> Result<Self>` | Construct from a 2 MiB slice. |
| `new_from_file` | `(path: &Path) -> Result<Self>` | Construct from a file. |
| `read_chunk` | `(&self, idx: u64) -> u64` | Return the `u64` at index `idx`. |
| `fill_u64s` | `(&self, buf: &mut [u64], start: u64)` | Fill a buffer with consecutive chunks. |
| `fill_bytes` | `(&self, buf: &mut [u8], off: u128)` | Fill a byte buffer starting at byte offset `off`. |

**Safety.** `new_from_data` uses an `unsafe` block to copy the seed into a `Vec<u64>` via a byte view. The invariants are documented in `qxo64/README.md`.

**Licence.** MIT or Apache-2.0 (dual).

### B.2 `seedy64`

**Type.** `Seedy64` holds three `Arc<AtomicU64>` nodes and two timing parameters.

**Methods.**

| Method | Signature | Description |
|---|---|---|
| `new` | `() -> Self` | Default timings (1 ms init, 5 µs interval). |
| `with_timings` | `(init_ns: u64, interval_ns: u64) -> Self` | Custom timings. |
| `fill_buffer` | `(&mut self, buffer: &mut [u8])` | Fill a buffer with output. |

**Mechanism.** Three threads race on the ring. The emitter sleeps between samples. See Document II.

**Security.** Not cryptographic. See §8.

### B.3 `speedy64`

**Types.**

- `Config` — `skip: u64`, `init_duration: Duration`, `emit_yield: bool`, `big_endian: bool`.
- `Generator` — holds the ring, the `run` flag, the config, and the worker handles.

**Methods.**

| Method | Signature | Description |
|---|---|---|
| `new` | `(config: Config) -> Self` | Construct without spawning threads. |
| `with_defaults` | `() -> Self` | Construct with default config. |
| `stream_to` | `<W: Write>(&mut self, w: &mut W) -> io::Result<u64>` | Write words until the writer errors. |
| `fill` | `(&mut self, buf: &mut [u8]) -> io::Result<u64>` | Fill a byte buffer. |
| `stop` | `(&mut self)` | Stop and join worker threads. |
| `config` | `(&self) -> &Config` | Return the config. |

`Generator` implements `Drop`, which calls `stop`.

**Constants.** `PRIMES: [u64; 128]` — the prime table used by the mixing step.

**Security.** Not cryptographic. See §8 and Document II §7.

---

## Appendix C — Glossary

**Source (`s-`).** A tool that produces data without requiring stdin.

**Filter (`f-`).** A tool that reads stdin, transforms it, and writes stdout.

**Terminator (`t-`).** A tool that consumes stdin and produces no data on stdout, or produces a human-readable summary.

**Racing ring.** The three-node shared-memory structure used by `seedy64` and `speedy64`. Each node is an `AtomicU64`; each thread reads one node, mixes, and writes to another. The threads do not synchronise.

**Yield-per-emit.** The sampling discipline of `speedy64`: `sched_yield()` is called immediately before each emission. The scheduler's decision at that instant is the entropy source.

**Polling predecessor.** The original `seedy64` design, which samples the ring from a fourth thread that sleeps for a fixed interval. Quality is conditional on the timer path not quantising.

**Two-ingredient model.** The claim that the Seedy64 family requires both a large state space (the racing ring) and an unpredictable sampling instant (the yield). Neither alone is sufficient. See Document II §3.

**Min-entropy bound.** The conservative estimate `min(H_original, 8 × H_bitstring)` reported by the SP 800-90B non-IID estimators, in bits per byte. It is a lower bound under the estimator's assumptions, not the true min-entropy of the source.

**Estimator envelope.** The ceiling and floor that belong to the estimator, not the source. On 1 MB slices, the non-IID estimator saturates around 7.47 and has a floor around 6.12; the IID estimator saturates around 7.88 with a floor around 7.86. See Document III.

**Statistical quality.** A property measured by NIST SP 800-22, PractRand, `t-bits`, and the min-entropy estimators. It is orthogonal to cryptographic security.

**Cryptographic security.** Unpredictability against an adversary. Not measured by any tool in the suite. `s-entropy` is the only source suitable for cryptographic use.

**`O_APPEND`.** The POSIX file-status flag that causes writes to be appended atomically. Used by the parallel filters to prevent interleaving within a block.

**`EPIPE`.** The error a process receives when it writes to a pipe whose read end has closed. Treated as end-of-stream by SoftRNG tools.

---

## Appendix D — Bibliography

1. NIST, *A Statistical Test Suite for Random and Pseudorandom Number Generators for Cryptographic Applications*, SP 800-22 Rev. 1a, 2010.
2. NIST, *Recommendation for the Entropy Sources Used for Random Bit Generation*, SP 800-90B, 2018.
3. NIST, *SP 800-90B Entropy Assessment* (reference C++ implementation), `usnistgov/SP800-90B_EntropyAssessment`.
4. PractRand, *Practically Random: A Statistical Test Suite*, `pracrand.sourceforge.net`.
5. TestU01, *A Library for Empirical Testing of Random Number Generators*, ACM TOMS, 2007.
6. `rand_core`, `rand_xoshiro`, `rand_pcg`, `biski64` — Rust crate documentation, `docs.rs`.
7. `fuser` — Rust FUSE bindings, `github.com/cberner/fuser`.
8. `chacha20` — Rust ChaCha20 implementation, `docs.rs/chacha20`.
9. `clap` — Rust command-line argument parser, `docs.rs/clap`.
10. `bytemuck` — Rust zero-copy casting, `docs.rs/bytemuck`.
11. `minus` — Rust terminal pager, `docs.rs/minus`.
12. `termimad` — Rust Markdown terminal renderer, `docs.rs/termimad`.
13. SoftRNG Document II, *speedy64: A Userspace Entropy Source from Scheduler Jitter*.
14. SoftRNG Document III, *The Estimator's Envelope: Practical Min-Entropy Assessment at Slice Scale*.
15. SoftRNG Document IV, *Boundaries: Timer Granularity, Seekable Random Filesystems, and Parallel Output*.
16. `seedy64/PAPER.md`, `speedy64/PAPER.md`, `timer-profile/PAPER.md`, `seedy64/PHILOSOPHY.md` — repository-internal papers.
17. `qxo64/README.md`, `t-bits/README.md`, `t-min-entropy/README.md`, `randfs/README.md`, `f-peek/README.md`, `f-reduce/README.md`, `f-pqxo64/README.md`, `s-file-loop/README.md` — repository-internal tool documentation.
