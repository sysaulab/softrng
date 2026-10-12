# Boundaries: Timer Granularity, Seekable Random Filesystems, and Parallel Output

**Document IV of IV — Systems Case Studies**

**Version:** 0.1 (draft)  
**Author:** Sylvain Saucier  
**Companion documents:**  

- [**Reader's Map**](README.md) — orientation, glossary, bibliography.
- [**Document I**](README.softrng.md) — *SoftRNG: A Modular Toolkit* (the toolkit manual).
- [**Document II**](PAPER.speedy64.md) — *speedy64: A Userspace Entropy Source from Scheduler Jitter*.
- [**Document III**](PAPER.system.md) — *The Estimator's Envelope: Practical Min-Entropy Assessment at Slice Scale*.

---

## Abstract

Three systems artefacts — a timer-granularity profiler, a seekable pseudorandom filesystem, and a family of parallel output filters — share a single concern: the operating system is the instrument, and the boundaries between randomness and the OS are where the interesting failures live. This document presents each as a case study. The timer profiler quantifies the effective resolution of `thread::sleep` on macOS (7.6 µs granularity threshold; 5 ms fidelity threshold) and motivates the yield-per-emit design in Document II. `randfs` serves infinite, deterministic, seekable pseudorandom files to tools that were never designed for them, exposing the difference between *enormous* and *infinite*. The parallel filters (`f-pbiski64`, `f-pqxo64`) trade reproducibility for throughput by exploiting `O_APPEND` block atomicity, and in doing so make explicit what "parallel randomness" can and cannot mean. The document closes with a synthesis: what the three cases share, what each says about the toolkit's design assumptions, and where the OS becomes part of the measurement rather than a substrate beneath it.

---

## 1. Introduction

### 1.1 The theme

The SoftRNG toolkit is built on Unix conventions: tools read stdin, write stdout, compose through pipes. Document I documents the conventions. Documents II and III document the entropy sources and the assessment methodology. What remains is a set of artefacts that do not fit the tool/manual/paper structure, but that share a concern the other documents do not address directly.

That concern is: **the operating system is not a passive substrate for randomness work; it is an instrument with its own resolution, its own semantics, and its own failure modes.**

- The **timer** has a granularity. Below it, `sleep` calls do not do what the caller asked. The gap between the request and the actual wake-up is the substrate on which the Seedy64 family either succeeds or collapses.
- The **filesystem** has a notion of size that is finite. `randfs` exists because some tools break in interesting ways when a file is larger than anything they were designed to handle, and because "infinite" is a useful stress test that is not the same as "very large."
- The **POSIX write path** has an atomicity guarantee (`O_APPEND`) that is narrower than most people assume. The parallel filters exist to exercise that guarantee at block scale, and to make explicit what non-reproducibility actually means.

Each of these is a boundary case. This document treats them as such.

### 1.2 What this document is not

- It is not a paper on the Seedy64 family. That is Document II. The timer profiler is presented here because its result *motivates* the yield mechanism, but the mechanism itself is not re-derived.
- It is not a paper on min-entropy. That is Document III. The parallel filters produce streams that could be assessed by the methods of Document III, but no assessment is presented here.
- It is not a complete reference for the utilities. Document I covers the CLI surface. This document covers the *design*, the *measurements* where they exist, and the *limits*.

### 1.3 Structure

- §2 — **Timer granularity profiling.** The `timer-profile` utility, its method, its macOS results, and what they imply for the yield-per-emit design.
- §3 — **`randfs`, a seekable pseudorandom filesystem.** The design, the guarantees, the edge cases, and the testing recipes.
- §4 — **Parallel output filters.** `f-pbiski64` and `f-pqxo64`, the `O_APPEND` guarantee, counter-space splitting, and the trade-offs.
- §5 — **Synthesis.** What the three cases share; where the OS becomes part of the measurement.
- Appendices — CLI references, code-listings pointers, and the exact commands for reproducing each case study.

---

## 2. Case Study: Timer Granularity Profiling

### 2.1 Motivation

Document II's central design claim is that the polling predecessor of speedy64 has a collapse mode because its sampling instant depends on the *timer*, and the timer's jitter is conditionally unpredictable. When the timer quantises, the sampling instants become nearly deterministic and the ring structure leaks through.

That claim is only meaningful if the timer's granularity is understood. `timer-profile` exists to measure it.

### 2.2 Method

The tool runs a sequence of decreasing requested delays. At each step, it performs `N` independent trials of `thread::sleep(D)` and records the actual elapsed time for each. For each delay, it computes the root-mean-square error over the trials:

```
RMSE = sqrt( (1/N) * Σ (T_i - D)² )
```

and assigns a **fidelity score**:

```
S = max(0, 1 - RMSE/D)
```

- `S = 1.0` — perfect timing (RMSE = 0).
- `S = 0.5` — RMSE is 50% of the requested delay.
- `S = 0.0` — RMSE ≥ D.

A step is considered *passing* if `S ≥ 0.1`. When a step fails, the tool stops. The **granularity threshold** is the smallest `D` that still passed.

The score penalises both bias (constant over- or under-sleep) and variance, in units of the requested delay. The threshold of 0.1 corresponds to an RMSE of 90% of `D`, i.e. the actual sleep duration typically differs by almost as much as the request itself.

### 2.3 Parameters

| Parameter | Default | Range | Meaning |
|---|---|---|---|
| `-n, --iterations` | 100 | 10–1000 | Trials per delay step. |
| `-s, --start-delay-ms` | 100 | 1–1000 | Starting delay, milliseconds. |
| `-f, --progress-factor` | 0.5 | 0.1–0.9 | Multiplier per step. |
| `--csv` | none | — | Optional CSV output. |

The default progress factor (0.5, halving) is convenient but **too coarse** to resolve the granularity cliff at microsecond scale. A halving sequence jumps from ~13 µs directly to ~6.5 µs, stepping over the threshold. A factor of **0.9** is required to resolve the cliff.

### 2.4 Results on macOS

Evaluated on an Apple Silicon Mac (macOS 26) under idle conditions, with a start delay of 100 ms, 100 iterations per step, and a progress factor of 0.9.

| Regime | Score range | Delay range | Interpretation |
|---|---|---|---|
| High fidelity | S ≥ 0.9 | > ~5 ms | Timing is reliable to within 10% of the request. |
| Usable but degraded | 0.5 ≤ S < 0.9 | ~4.7 ms – ~12.9 µs | Mean tracks the request; jitter is substantial. |
| Cliff | 0.1 ≤ S < 0.5 | ~12.9 µs – ~7.6 µs | The score collapses rapidly. |
| Below threshold | S < 0.1 | < ~7.6 µs | The actual sleep is dominated by fixed overhead. |

**Granularity threshold: 7.6 µs** — the last delay with score ≥ 0.1 (score 0.424). At the next step (6.856 µs) the score is 0.0 and the tool stops.

**Fidelity threshold: ~5 ms** — the last delay at which score ≥ 0.9.

Key observations:

1. **The cliff is sharp.** The transition from "usable" (12.9 µs, S = 0.554) to "dead" (6.9 µs, S = 0.000) happens over a factor of less than 2 in requested delay. The dense sweep is what makes it visible.
2. **The absolute limit is ~7.6 µs.** For requests shorter than this, `thread::sleep` still returns, but the actual duration is dominated by fixed scheduling overhead and is not controllable by the caller.
3. **High fidelity requires delays above ~5 ms.** This is the range in which the requested delay and the actual delay agree to within 10%.
4. **The mean is a poor guide.** In the degraded regime, the mean tracks the request reasonably well while the standard deviation is a substantial fraction of the delay. Reporting only the mean would hide the jitter.

### 2.5 Relation to speedy64

The polling predecessor of speedy64 sampled at a default interval of 5 µs — inside the degraded regime, close to the cliff. Its throughput was bounded by `nanosleep` returning *after at least* the requested duration, frequently after more, with the kernel timer wheel, wake-up latency, and scheduler placement adding to the effective interval.

The measurement above explains why the polling predecessor's quality was conditional. The sampling instants were not deterministic in a strict sense — the actual sleep durations varied — but the *range* of variation was narrow, and its shape was determined by the timer wheel rather than by the scheduler's run-queue state. When the timer wheel aligned with the kernel tick, the sampling instants could become nearly periodic, and the ring state at those instants encoded little about anything not already determined by the period.

speedy64 replaces the timer with a scheduler decision. The scheduler's decision varies continuously with the run queue and the thread's recent runtime accounting. It does not have a quantisation regime in the same sense. This is the mechanistic distinction the two-ingredient model predicted, and the timer measurement is the empirical basis for the claim that the timer path is conditionally unpredictable while the scheduler path is not.

### 2.6 Limitations

- The measurement characterises `thread::sleep` on macOS on Apple Silicon. Linux and Windows have different timer implementations, different scheduling policies, and different granularity. The tool runs on all three platforms; the results above are macOS-only.
- System load shifts the thresholds. The measurements were taken on a quiet machine. Under load, the mean delay increases and the variance increases; the *shape* of the cliff is preserved but its location moves.
- The RMSE-based score does not highlight worst-case outliers (e.g. p99 latency). A variant that reported percentiles would give a more complete picture; it has not been built.
- Raw hardware timer capabilities may differ from `thread::sleep` overhead. The tool measures the latter, which is what applications that rely on `sleep` actually experience.

---

## 3. Case Study: `randfs`, a Seekable Pseudorandom Filesystem

### 3.1 Motivation

Real files are boring. They end. They fit in RAM. They do not live at offset 2⁶³. Testing a hex editor's scrollbar, a backup tool's sparse-detection heuristic, or a `pread` loop's chunking logic requires a file that is:

- **Enormous.** Larger than any test machine's disk.
- **Reproducible.** Same bytes at the same offset, every time.
- **Random-access.** Supports `lseek` + `read` without materialising everything before the offset.
- **Mutable in metadata.** Permissions, ownership, mtime can be changed at will.

`randfs` is a FUSE filesystem that provides exactly this. Each 32-byte seed file in a "ghost" directory becomes one virtual file. The virtual file's bytes are derived from the seed via ChaCha20. The file's reported size is `i64::MAX` (not `u64::MAX`, because many userspace tools do signed arithmetic on `st_size`). The file is read-only by design.

### 3.2 The PRNG

ChaCha20 in IETF mode (96-bit nonce, 32-bit block counter) is the underlying PRNG. It gives a pseudorandom stream that can be jumped into at any byte offset via `StreamCipherSeek::seek`.

One catch: the 32-bit block counter only covers 2³⁸ bytes (~256 GiB) before it wraps. `randfs` handles this by splitting the 64-bit address space into 2³²-byte chunks. Chunk `N` uses the same key (the seed) and a nonce derived from `N`. Within a chunk, the in-chunk byte offset is always `< 2³²`, which fits the counter comfortably.

```
offset 0x1_0000_0000  →  chunk 1, in-chunk offset 0x0000_0000
offset 0x2_FFFF_FFFF  →  chunk 2, in-chunk offset 0xFFFF_FFFF
```

Reads that straddle a chunk boundary are split and stitched together transparently in the `fill_random` helper.

The result is that `read(offset, size)` is **O(size)**, not **O(offset)**. Reading byte 10¹⁸ costs the same as reading byte 0.

### 3.3 Inode layout

| Inode | Meaning |
|---|---|
| 1 | Root directory |
| 2 | Synthetic per-thread read-counter file (`.metadata_never_index`) |
| 3..N+2 | One per seed file, sorted by filename |

Inodes are assigned by sorted `readdir` order, so they are stable across mounts regardless of the underlying filesystem's directory ordering. The synthetic file at inode 2 is a diagnostic: it contains one line per FUSE worker thread with the number of reads that thread has served.

### 3.4 Attribute overrides

`attr_for` stats the seed file and copies its `mode`, `uid`, `gid`, `atime`, `mtime`, and `ctime` into the returned `FileAttr`, then overwrites:

- `size = i64::MAX` (not `u64::MAX`).
- `blocks = i64::MAX / 512` (looks dense, so sparse-aware tools still read us).

If the seed file is deleted while mounted, the attribute fallback is `(UNIX_EPOCH, 0o444, uid=501, gid=20)`. Reads still succeed because the seed is cached in memory at startup.

The TTL (time-to-live) for attributes is **zero**, so the kernel re-asks on every lookup. This means `touch` and `chmod` on the ghost directory are reflected immediately on the mounted filesystem. It costs a `stat` per lookup; for a test harness, that is the right trade.

### 3.5 Edge cases handled

| Case | Behaviour |
|---|---|
| `read` at `offset >= i64::MAX` | Empty reply. |
| `read` near `i64::MAX` | Capped to remaining bytes. |
| Read straddling a 2³²-byte PRNG chunk | Split and stitched correctly. |
| Pathological `size` from the kernel | Capped at 1 MiB per call. |
| Zero-length read | Empty reply. |
| `getattr` on the root inode | Returns `ROOT_ATTR`. |
| `lookup` with non-root parent | `ENOENT`. |
| `readdir` on a non-directory | `ENOTDIR`. |
| `open` with `O_WRONLY` / `O_RDWR` | `EACCES`. |
| Seed file has wrong size | Refuse to mount with a clear error. |
| Seed file deleted after mount | Attrs fall back; reads still work. |
| Seed file symlinked | Followed (`metadata()` not `file_type()`). |
| `readdir` past the end | Empty iteration, `ok`. |
| Seed dir missing | Exit before mounting with an error. |

The `open` check deserves comment: fuser 0.18 wraps the raw `open(2)` flags in `OpenFlags`, and the access-mode mask is `0o3`. Values 1 (`O_WRONLY`) and 2 (`O_RDWR`) return `EACCES`; the file is read-only.

### 3.6 Testing recipes

**Determinism across offsets.** A read at offset `X` twice must produce the same bytes:

```sh
A=$(dd if=/tmp/rand/alpha.bin bs=1 skip=1000000 count=64 2>/dev/null | md5)
B=$(dd if=/tmp/rand/alpha.bin bs=1 skip=1000000 count=64 2>/dev/null | md5)
[ "$A" = "$B" ] && echo OK
```

**Chunk-boundary continuity.** A read spanning the 2³² boundary must equal the concatenation of a read before and a read after:

```sh
# 128 bytes starting 64 before the 2^32 boundary
dd if=/tmp/rand/alpha.bin bs=1 skip=4294967232 count=128 2>/dev/null \
    | dd bs=1 skip=64 count=64 2>/dev/null | md5
# 64 bytes starting at the boundary
dd if=/tmp/rand/alpha.bin bs=1 skip=4294967296 count=64 2>/dev/null | md5
# These must match.
```

**Near-EOF behaviour.**

```sh
dd if=/tmp/rand/alpha.bin bs=1 skip=9223372036854775744 count=64 2>/dev/null | wc -c
# 64
dd if=/tmp/rand/alpha.bin bs=1 skip=9223372036854775807 count=64 2>/dev/null | wc -c
# 0
```

**Live attribute changes.**

```sh
touch /tmp/ghost/alpha.bin
stat /tmp/rand/alpha.bin          # mtime updates immediately
chmod 600 /tmp/ghost/alpha.bin
stat /tmp/rand/alpha.bin          # perm updates immediately
```

**Thread dispatch diagnostics.** With `--n-threads 8 --clone-fd`, the synthetic file at `.metadata_never_index` reports per-thread read counts. Divergence across threads indicates how the kernel is spreading requests.

### 3.7 Non-goals

- **Writing.** Read-only by design.
- **Real file content.** The seed's bytes are key material; the file's contents are derived.
- **Performance.** The per-thread counters and the `Vec` rebuild in `readdir` are fine for a test harness and wasteful in production.
- **Stability.** No promises about mount behaviour under memory pressure, sudden `SIGKILL`, or exotic kernels.

### 3.8 Relation to the toolkit

`randfs` is not a source or a filter in the `s-`/`f-`/`t-` sense. It is a *service* that other tools can consume as if it were a file. It is documented here because it exercises the same boundary the rest of the toolkit lives on: the OS's file API is the interface, and the interesting questions are what happens at the edges — enormous size, live metadata, chunk boundaries, read-only enforcement.

---

## 4. Case Study: Parallel Output Filters

### 4.1 Motivation

A single-threaded PRNG on a modern CPU can produce several GB/s. A modern NVMe drive can absorb several GB/s. If the goal is to saturate the drive, the generator must be parallel. The toolkit provides two parallel filters — `f-pbiski64` and `f-pqxo64` — that trade reproducibility for throughput by having multiple threads write to stdout concurrently.

The design question is how to make concurrent writes to a single file descriptor produce a stream that is composed of complete blocks rather than interleaved garbage. The answer is `O_APPEND`.

### 4.2 The `O_APPEND` guarantee

POSIX specifies that if a file is opened with `O_APPEND`, a `write(2)` call appends to the file atomically with respect to other writers to the same file. The guarantee is exactly what the parallel filters need: each thread writes a complete block in a single `write(2)`, and the kernel interleaves *blocks* rather than *bytes within blocks*.

The guarantee is not unlimited. For regular files, the atomicity of `O_APPEND` is defined in terms of the append operation, and on Linux it is enforced for writes up to a kernel-dependent size. For the filters' purposes, the block sizes (1 MiB for QXO64, 16 MiB for Biski64) are within the range where `O_APPEND` atomicity is preserved in practice on Linux and macOS. The filters document the assumption explicitly.

`f-pbiski64` and `f-pqxo64` set `O_APPEND` on file descriptor 1 (stdout) before spawning their workers:

```rust
let flags = unsafe { libc::fcntl(stdout_fd, libc::F_GETFL) };
if unsafe { libc::fcntl(stdout_fd, libc::F_SETFL, flags | libc::O_APPEND) } == -1 {
    anyhow::bail!("fcntl(F_SETFL, O_APPEND) failed: {}", std::io::Error::last_os_error());
}
```

Each worker writes its block with `libc::write`:

```rust
let mut written = 0;
while written < BLOCK_SIZE {
    let res = unsafe {
        libc::write(1, buffer[written..].as_ptr() as *const libc::c_void, BLOCK_SIZE - written)
    };
    if res < 0 { /* report and return */ }
    written += res as usize;
}
```

The raw `write` avoids the locking and buffering that `BufWriter` would add. The loop handles partial writes, which can occur for large writes or under `SIGPIPE` handling.

### 4.3 `f-pbiski64`

**Contract.** Reads a 32-byte master seed from stdin. Spawns `NUM_THREADS` workers (default 2). Each thread derives a thread-local seed by XORing the master seed with its thread index (little-endian, first 8 bytes of the 32-byte seed), constructs a `Biski64Rng` from the derived seed, fills a 16 MiB buffer, and writes it via `libc::write`.

**Thread-local seeds.** The derivation is intentionally simple:

```rust
let mut seed = master_seed;
let thread_bytes = (t as u64).to_le_bytes();
for (i, b) in thread_bytes.iter().enumerate() {
    if i < SEED_SIZE { seed[i] ^= b; }
}
```

XORing the thread index into the low bytes of the seed ensures that each thread's stream is distinct. The derivation is not cryptographic; it is a way to give each thread a different starting point without requiring more seed material from the caller.

**Block size.** 16 MiB. Large enough to amortise the per-write syscall overhead; small enough that the buffer fits comfortably in L3.

**Non-repeatability.** The interleaving of blocks across threads is determined by the scheduler. The same master seed produces a different byte stream on every run. This is a design choice: reproducibility would require either a single thread or explicit block ordering, both of which sacrifice throughput.

### 4.4 `f-pqxo64`

**Contract.** Reads a 2 MiB seed from stdin. Spawns `NUM_THREADS` workers. Each thread clones the seed table, is assigned a disjoint range of the 64-bit counter space, fills a 1 MiB buffer with QXO64 output, and writes it via `libc::write`.

**Counter-space splitting.** The 64-bit counter space is divided evenly:

```rust
let counter_step = u64::MAX / num_threads as u64;
let start_counter = t as u64 * counter_step;
```

Thread `t` starts at `t * (u64::MAX / num_threads)` and advances its own counter. The ranges are disjoint. Since QXO64 is deterministic given a seed and a counter, each thread produces a distinct subsequence, and the union of all subsequences covers the space without overlap.

**Block size.** 1 MiB. Smaller than `f-pbiski64`'s because each thread holds its own copy of the 2 MiB table plus a 1 MiB buffer, and memory grows linearly with the thread count.

**Non-repeatability.** Same as `f-pbiski64`. The interleaving of 1 MiB blocks across threads is nondeterministic.

**Memory footprint.** Per thread: ~3 MiB (2 MiB seed table + 1 MiB buffer). With 16 threads, that is 48 MiB, which is negligible on modern hardware but worth stating.

### 4.5 Throughput and use

Neither filter includes a formal throughput measurement in this document. The qualitative expectations:

- **`f-pbiski64`** — tens of GB/s with 8 threads on a modern x86_64 host, limited by memory bandwidth and the write path.
- **`f-pqxo64`** — comparable. The QXO64 generator itself is faster than Biski64 per word, but the 1 MiB block size and the per-thread seed table add overhead.

Both filters are designed to saturate high-bandwidth storage. The intended use is:

```bash
# Fill an NVMe drive at maximum rate
f-pqxo64 16 < seed.bin | dd of=/dev/nvme0n1 bs=1M status=progress

# Generate 100 GiB of test data
f-pbiski64 8 < seed.bin | f-limit 100G > data.bin
```

A quantitative benchmark is a natural extension; it has not been run with the rigor of Document II's measurements.

### 4.6 Trade-offs

| Property | Single-threaded | Parallel |
|---|---|---|
| Throughput | Generator-limited | Storage-limited |
| Reproducibility | Yes | No |
| Seed size | 32 B (Biski64) / 2 MiB (QXO64) | Same, but cloned per thread |
| Memory | < 20 MiB | N × 16 MiB (Biski64) or N × 3 MiB (QXO64) |
| Portability | Cross-platform | Unix-only |
| Block atomicity | n/a | Depends on `O_APPEND` |

The parallel filters are not a replacement for the single-threaded variants. They are a different tool for a different purpose. When reproducibility matters, use the single-threaded version. When throughput matters and reproducibility does not, use the parallel version.

### 4.7 What the parallel filters demonstrate

The parallel filters are a case study in a particular kind of boundary: the boundary between *statistical* randomness and *compositional* randomness.

A single-threaded PRNG produces a deterministic sequence given a seed. The sequence is reproducible. Its statistical properties are well-defined.

A parallel PRNG produces a stream that is *the interleaving of several deterministic sequences in an order determined by the scheduler*. The stream is not reproducible. Its statistical properties are still well-defined (each block is drawn from a statistically-good source; the interleaving does not introduce correlations *within* blocks), but they are properties of the *ensemble* of runs, not of any single run.

This distinction matters for assessment. A single run of `f-pqxo64` cannot be assessed against a reference vector; only the ensemble can. The min-entropy methodology of Document III applies to the ensemble, not to any particular byte stream. The statistical tests of Document I §6.3 likewise apply to the ensemble. A reader who treats a single `f-pqxo64` output as "the output of QXO64" has made a category error.

The filters make this explicit by their design. The `O_APPEND` block atomicity is the guarantee that makes the ensemble well-defined: without it, the interleaving would be at byte granularity, and the statistical properties of the stream would depend on the interleaving pattern in ways that are not tractable.

---

## 5. Synthesis

### 5.1 What the three cases share

Each case study is a boundary between a randomness-related design and the OS's implementation of a primitive:

| Case | OS primitive | Boundary |
|---|---|---|
| `timer-profile` | `nanosleep` | Requested vs actual delay. |
| `randfs` | `lseek` / `read` | Finite vs infinite file size. |
| Parallel filters | `write(2)` with `O_APPEND` | Single-writer vs multi-writer atomicity. |

In each case, the OS is not a passive substrate. It has a resolution (the timer's granularity), a semantic limit (the filesystem's size type), and a guarantee (the append atomicity) that is narrower than it might appear. The design of the toolkit is shaped by these boundaries, and the tools exist to probe them.

### 5.2 What each says about the toolkit's design assumptions

**From `timer-profile`:** the toolkit's entropy sources cannot assume that `sleep` or `yield` behaves in a platform-independent way. The yield-per-emit design of speedy64 is not a universal answer; it is a *specific* answer to the observation that the timer path has a quantisation regime and the scheduler path does not (on Linux and macOS, at the time of measurement). A future platform where `sched_yield()` quantises would require a different mechanism.

**From `randfs`:** the toolkit's tools are designed for streams, not for files. `randfs` is the bridge. It shows that a stream can be presented as a file if the stream is seekable, and that seekability is a property of the PRNG (ChaCha20 with a per-chunk nonce), not of the OS. The toolkit's own sources are not seekable in this sense; `randfs` composes with them by keying ChaCha20 on a seed drawn from them.

**From the parallel filters:** the toolkit's tools compose through pipes, and pipes have their own atomicity guarantees (`PIPE_BUF`, typically 4 KiB). The parallel filters bypass pipes for stdout because block atomicity requires `O_APPEND`, which is a file property, not a pipe property. This is a design choice: the filters are not intended to be piped into another filter at block granularity, only to be written to a file or device. The `f-limit` filter downstream still works, but at its own buffer granularity, not the filters'.

### 5.3 Where the OS becomes part of the measurement

The deepest shared lesson is that in each case the OS's behaviour is part of the measurement, not a background condition.

- The timer profiler's result — 7.6 µs granularity — is a property of macOS on Apple Silicon, not of the tool. The tool measures the OS.
- `randfs`'s chunk-boundary continuity is a property of the PRNG's design, but its seekability is a property of the FUSE interface. The filesystem exposes the OS's `lseek` semantics.
- The parallel filters' non-reproducibility is a property of the scheduler's thread placement. The filters measure the scheduler, in a sense, by exposing its nondeterminism at block granularity.

This is why the three artefacts belong in a single document rather than being scattered as appendices. They share a concern: **the OS is an instrument, and the interesting failures live at its boundaries.**

### 5.4 Open questions

1. **`timer-profile` on Linux.** The macOS measurement has not been repeated on Linux. The kernel's hrtimer implementation and CFS scheduling are different; the granularity threshold and the fidelity threshold will differ. A cross-platform comparison would be valuable.

2. **`randfs` performance.** The current implementation rebuilds a `Vec` on every `readdir` and stats the seed file on every `getattr`. Neither is a bottleneck for the test-harness use case, but a performance-oriented variant could be built.

3. **Parallel filter throughput.** No formal benchmark exists. A measured comparison against `f-qxo64` and `f-biski64` on the same hardware would quantify the parallel speedup.

4. **`O_APPEND` atomicity limits.** The filters assume block atomicity up to 16 MiB. The actual limit depends on the kernel and the filesystem. A measurement of the atomicity threshold on Linux ext4, XFS, and btrfs would make the assumption precise.

5. **`randfs` with cryptographic PRNGs.** The current design uses ChaCha20 in IETF mode. A variant using a faster non-cryptographic PRNG (e.g. QXO64) would serve the same purpose at higher throughput, at the cost of losing the cryptographic-strength property that makes `randfs` suitable for testing tools that expect high-quality pseudorandomness. Whether the trade is worth making depends on the use case; it has not been explored.

---

## Appendix A — `timer-profile` CLI Reference

```
timer-profile [-n N] [-s MS] [-f F] [--csv FILE]
```

| Option | Default | Range | Meaning |
|---|---|---|---|
| `-n, --iterations` | 100 | 10–1000 | Trials per delay step. |
| `-s, --start-delay-ms` | 100 | 1–1000 | Starting delay, milliseconds. |
| `-f, --progress-factor` | 0.5 | 0.1–0.9 | Multiplier per step. |
| `--csv` | none | — | CSV output path. |

Output is CSV-formatted on stdout: `D_ms, mean_T_ms, RMSE_ms, score`. If `--csv` is given, the same rows are also written to the file, with a header.

The final line is a human-readable summary:

```
Granularity threshold: 7618.000 ns (last delay with score >= 0.1: 0.007618 ms)
```

## Appendix B — `randfs` CLI Reference

```
randfs [OPTIONS] <MOUNT_POINT> --ghost-dir <DIR>
```

| Option | Meaning |
|---|---|
| `<MOUNT_POINT>` | Where to mount the filesystem. |
| `--ghost-dir <DIR>` | Directory of 32-byte seed files. |
| `--auto-unmount` | Automatically unmount on process exit. |
| `--allow-root` | Allow the root user to access the filesystem. |
| `--n-threads <N>` | Number of worker threads (default 1). |
| `--clone-fd` | Use `FUSE_DEV_IOC_CLONE` so each worker gets its own fd (Linux 4.5+). |

Example:

```sh
mkdir -p /tmp/ghost /tmp/rand
head -c 32 /dev/urandom > /tmp/ghost/alpha.bin
head -c 32 /dev/urandom > /tmp/ghost/beta.bin
./target/release/randfs /tmp/rand --ghost-dir /tmp/ghost
```

Unmount:

```sh
umount /tmp/rand              # Linux
diskutil unmount /tmp/rand    # macOS
```

## Appendix C — Parallel Filter CLI Reference

```
f-pbiski64 [NUM_THREADS]
```

Reads a 32-byte master seed from stdin. `NUM_THREADS` defaults to 2.

```
f-pqxo64 <NUM_THREADS>
```

Reads a 2 MiB seed from stdin. `NUM_THREADS` is required.

Both filters set `O_APPEND` on stdout and write complete blocks via `libc::write`. Both run until killed; neither terminates on its own.

Example:

```bash
# 16-thread QXO64, 100 GiB output
s-entropy | f-limit 2M | f-pqxo64 16 | f-limit 100G > data.bin

# 8-thread Biski64, to an NVMe device
s-entropy | f-limit 32 | f-pbiski64 8 | dd of=/dev/nvme0n1 bs=1M status=progress
```

## Appendix D — Code Listings Pointers

The following source files are the primary references for the implementations described in this document:

| Component | Source file |
|---|---|
| `timer-profile` | `timer-profile/src/main.rs` |
| `randfs` | `randfs/src/main.rs`, `randfs/src/common/args.rs` |
| `f-pbiski64` | `f-pbiski64/src/main.rs` |
| `f-pqxo64` | `f-pqxo64/src/main.rs` |
| `f-qxo64` | `f-qxo64/src/main.rs` |
| `qxo64` library | `qxo64/src/lib.rs` |

Document I §5.3 describes the QXO64 API; Document I §5.2 describes Biski64. Document II Appendix B describes the speedy64 library, which shares design assumptions with the parallel filters (relaxed atomics, no synchronisation on the fast path).

## Appendix E — Reproduction

**Timer profile.**

```bash
cargo build --release -p timer-profile
./target/release/timer-profile -n 100 -s 100 -f 0.9 --csv timer.csv
```

The `-f 0.9` is essential; the default 0.5 will step over the cliff.

**randfs.**

```bash
cargo build --release -p randfs
mkdir -p /tmp/ghost /tmp/rand
for i in alpha beta gamma; do head -c 32 /dev/urandom > /tmp/ghost/$i.bin; done
./target/release/randfs /tmp/rand --ghost-dir /tmp/ghost --n-threads 4 &
```

Then run the recipes from §3.6. Unmount with `umount /tmp/rand`.

**Parallel filters.**

```bash
cargo build --release -p f-pbiski64 -p f-pqxo64

# Biski64, 8 threads, 10 GiB
s-entropy | f-limit 32 | f-pbiski64 8 | f-limit 10G > biski.bin

# QXO64, 16 threads, 10 GiB
s-entropy | f-limit 2M | f-pqxo64 16 | f-limit 10G > qxo.bin
```

The outputs are non-repeatable. To verify determinism of the *per-thread* streams, use the single-threaded variants and compare against reference vectors.

---

## Appendix F — Relationship to the Other Documents

- **Document I** covers the CLI surface of `timer-profile`, `randfs`, and the parallel filters. This document covers their design and their limits.
- **Document II** depends on §2 (timer granularity) for the motivation of the yield-per-emit design. The mechanism itself is documented there.
- **Document III** provides the methodology for assessing the parallel filters' output if desired. The filters' non-reproducibility means the assessment applies to the ensemble, not to a single run.
- **The Reader's Map** contains the glossary entries for `O_APPEND`, `EPIPE`, and the other OS-level terms used here.

---

*End of Document IV.*

---

## A note on the four-document set

With Document IV complete, the four documents are:

- **I — SoftRNG: A Modular Toolkit.** The practitioner's manual and the design rationale for the whole suite.
- **II — speedy64: A Userspace Entropy Source from Scheduler Jitter.** The most publishable document, with the mechanism, the negative controls, and the measurements.
- **III — The Estimator's Envelope.** The methodology paper for min-entropy assessment, motivated by the measurement discipline of Document II and applicable to any source.
- **IV — Boundaries.** The systems case studies, tying the toolkit to the OS primitives it exercises.

Together with the **Reader's Map** (orientation, glossary, bibliography), the four documents constitute a technical monograph. They can be read in any order, but the Reader's Map is the intended entry point, and Documents II and III are the research core.

The remaining work to bring the set to a publishable state:

1. **The Reader's Map.** Not yet drafted. It is the glue: the glossary, the bibliography, the cross-references, the reading guide.
2. **Quantitative benchmarks for the parallel filters.** Document IV §4 is qualitative; a measured comparison would strengthen it.
3. **A Linux timer-profile measurement.** Document IV §2 is macOS-only.
4. **Extraction of the `.ods` and `.pdf` assets.** Several binary files in the repository contain data that may want to be included in the documents. They are currently unreadable as text.
5. **A consistent build pipeline.** Pandoc or mdBook from Markdown is the natural choice given the repository's Markdown-heavy style.

If the four documents are to be submitted as separate papers, Documents II and III are the ones most likely to find external venues. Documents I and IV are better suited to a project monograph or a technical report series.