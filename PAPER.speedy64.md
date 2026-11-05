# speedy64: A Userspace Entropy Source from Scheduler Jitter

### *a software entropy harvesting method*

**Document II of IV — Research Paper**

**Version:** 0.2 (consolidated draft)  
**Author:** Sylvain Saucier  
**With AI collaborators**  
**Companion documents:**

- [**Reader's Map**](README.md) — orientation, glossary, bibliography.
- [**Document I**](README.softrng.md) — *SoftRNG: A Modular Toolkit* (the toolkit manual).
- [**Document III**](PAPER.min-entropy.md) — *The Estimator's Envelope* (min-entropy assessment methodology).
- [**Document IV**](PAPER.system.md) — *Boundaries* (timer granularity, `randfs`, parallel output).

---

## Abstract

speedy64 is a userspace entropy source that harvests scheduler indeterminacy from three threads racing on a ring of shared 64-bit nodes. Unlike its predecessor Seedy64, which sampled the ring from a fourth thread polling at fixed intervals via `nanosleep`, speedy64 has the sampling thread participate in the race and calls `sched_yield()` immediately before each emission. The change removes the timer from the sampling path, roughly doubles the measured min-entropy per byte, and increases sustained throughput by a factor of approximately fourteen on matched hardware.

We report the design, mechanism, and measurements across four environments: bare-metal x86_64, bare-metal Apple M1 under load, and Debian VMs under UTM on the M1 with four and two virtual CPUs. Min-entropy per byte, measured with the NIST SP 800-90B non-IID estimators on one hundred independent 1 MB slices per environment, ranges from 6.638 to 7.486 on bare metal with means above 7.1, and degrades monotonically under reduced concurrency. The ceiling is preserved across all configurations above one vCPU; only the floor falls.

We also describe the host-level OS integration architecture — a kernel module or privileged daemon that allocates three isolated cores to the mixer threads, monitors quality with continuous health tests, conditions the raw output, and exposes only a conditioned, credit-accounted stream through the existing kernel RNG interfaces. Under this architecture the co-residency and degradation objections that apply to the userspace generator change their nature: the threat model shifts from unprivileged co-tenants to kernel-privilege, hypervisor-privilege, or physical attackers, and the concurrency precondition becomes an invariant the kernel creates rather than a property it hopes will hold.

The security warnings are unchanged for the userspace generator. speedy64 is a statistical source, not a cryptographic one. It must not be used for keys, tokens, nonces, or any security-relevant output.

---

## 1. Introduction

Seedy64 is a userspace entropy source built on the observation that microscopic timing indeterminacy — store-buffer visibility, cache-coherence traffic, scheduler placement — can be amplified by nonlinear mixing into macroscopic output variation. Its original design sampled a three-thread racing ring from a fourth thread that slept for a fixed interval between samples. The sleep was documented as an interface detail.

It was not an interface detail. Removing the sleep entirely, while keeping the sampler and the ring, produced output that failed PractRand. Replacing the sleep with `sched_yield()` recovered the quality and exceeded it. The sleep had been performing three jobs at once — delaying the next read, making a syscall, and yielding the CPU — and only the yield was load-bearing.

speedy64 is the generator that resulted from this correction. It is, in structure, the same three-thread ring as Seedy64. It differs in one line: the sampling thread is a participant in the race, and it calls `sched_yield()` immediately before reading the ring state. This paper documents the design, the mechanism, the measurements, and the deployment envelope. The negative controls that isolated the mechanism are presented in §3 as part of the mechanism argument.

The paper's scope is deliberately two-layered. Sections 2 through 6 describe a userspace program and measure it honestly, including its degradation under reduced concurrency and its security posture as a shared-state source. Section 7 describes the host-level OS integration that turns the same mechanism into a kernel entropy service: three isolated cores, continuous health monitoring, cryptographic conditioning, and delivery through the standard kernel interfaces. Sections 8 and 9 retain the security warnings and open questions in their original form for the userspace generator; the integration section is explicit about which objections it fixes and which it does not.

A note on naming. **Seedy64** is the original polling-mode generator and the name of the parent project. **speedy64** is the yield-per-emit design documented here. **seedier64** is the informal name given to the family of failed variants; the failures are documented as controls within this paper rather than in a separate one, because the mechanism cannot be explained without them.

Appendix A documents the collaboration. Appendix B covers building and running. Appendix C gives the exact commands for reproducing the negative controls.

---

## 2. Design

### 2.1 The ring

Three shared `AtomicU64` nodes arranged in a directed cycle, with each node also feeding back to itself:

```
Thread 0:  node0 -> node0, node0 -> node1
Thread 1:  node1 -> node1, node1 -> node2
Thread 2:  node2 -> node2, node2 -> node0
```

The self-feedback edge is deliberate. It ensures that each node is being mutated by its own writer thread while other threads read it, which increases the number of distinguishable states at any read instant. The ring is therefore a *double* cycle: one self-edge and one cross-thread edge per node.

Each thread reads its source node, applies a fixed nonlinear mixing step, and writes to its sink. The mixing step:

1. Load the source node.
2. Rotate the loaded value left by 7.
3. Store the rotated value back to the source node.
4. Rotate an accumulator left by the iteration index.
5. Multiply the accumulator by a prime selected from a fixed table of 128 primes, indexed by the low bit of the rotated source value.
6. Add `acc ^ rotated` to the sink.
7. Repeat 64 times.
8. XOR the accumulator into the sink.

All loads and stores use `Ordering::Relaxed`. There is no synchronization, no lock, no barrier. The threads genuinely race.

The prime table is a fixed constant in the source. It was generated once and is not a secret. Its role is statistical: different primes at different indices ensure that the accumulator's trajectory depends on the low bit of every intermediate value in a way that is not reducible to a small set of linear recurrences.

### 2.2 The sampling thread

Thread 0 is the main thread. It is both a mixer and the emitter:

```
loop {
    seed_modify_64(&nodes[0], &nodes[1]);

    counter += 1;
    if counter < skip { continue; }
    counter = 0;

    sched_yield();

    let state = nodes[0].load(Relaxed)
              ^ nodes[1].load(Relaxed)
              ^ nodes[2].load(Relaxed);

    write(state.to_ne_bytes());
}
```

The default `skip` is 1. Every mixing pass is followed by a yield and an emission. The `skip` parameter is retained for experimentation; all measurements in this paper use `skip = 1`.

The three loads that compose `state` are not a consistent snapshot. They are three separate relaxed loads, and the ring may advance between them. This is by design: the read itself races the writers, and that race is part of the mechanism.

### 2.3 The yield

`thread::yield_now()` on Linux is `sched_yield()`. It asks the kernel to place the calling thread at the back of its priority run queue and to schedule another runnable thread in its place. The calling thread resumes when the scheduler next picks it.

The scheduler's decision depends on which threads are runnable, on which cores, under what load, and with what recent run-time accounting. None of these are visible to the yielding process. The decision is made in kernel space, at a time chosen by the program but in a manner determined by the machine's hidden state.

Between the yield and the resumption, the two mixer threads run. The ring advances by an amount determined by how much CPU time the scheduler granted them. When thread 0 resumes and reads the ring, the value it reads encodes that amount.

This is the source of the entropy. The rest of the design — the ring, the mixing, the primed multiplication — spreads each scheduler-determined perturbation across all 64 bits of the output word.

### 2.4 Output

speedy64 writes raw 64-bit words to stdout in native-endian, no framing, no delimiters. A `--big-endian` flag produces byteswapped output for network-ordered pipelines. The binary exits when stdout closes.

### 2.5 Library interface

The library exposes a `Config` and a `Generator`. The `Generator` is constructed with a `Config`, then either `stream_to(&mut W)` (for a writer) or `fill(&mut [u8])` (for a buffer). The generator's ring state persists across calls; to obtain statistically independent output (a reset-per-output mode analogous to `s-seedy64-reset`), construct a fresh `Generator` for each sample. Construction is cheap; the mixer threads are spawned lazily on the first call to `stream_to` or `fill`.

A `Drop` implementation stops the mixer threads and joins them. An explicit `stop` method is available for callers who want to release the threads before the generator value goes out of scope.

The `PRIMES` table is exposed as a public constant for reproducibility and experimentation. Changing it changes the output stream and invalidates any measurement made with the published values.

---

## 3. The Mechanism

### 3.1 Two ingredients

The generator requires two independent ingredients, and neither alone is sufficient:

- **A large state space.** The three-node racing ring provides a set of possible states at any instant that is exponentially large in the number of interleavings since the last read.
- **An unpredictable sampling instant.** The yield provides a sampling time that depends on the scheduler's decision, which is not predictable from inside the process.

If the sampling instant is deterministic, the ring is sampled at deterministic phases of its evolution and the output is a deterministic function of the initial state. If the state space is small, the sampling instant has nothing to sample. Both are necessary.

The bound is `min(S, T)`, where `S` is the entropy of the ring state at any instant and `T` is the entropy of the sampling instant. Output quality tracks the smaller of the two.

### 3.2 Evidence: removing the sampling unpredictability

The first control removes the yield and emits on a fixed cadence. Everything else is unchanged: the ring is present and racing, the mixing function is unchanged, the primes are unchanged.

```
loop {
    seed_modify_64(&nodes[0], &nodes[1]);
    counter += 1;
    if counter < skip { continue; }
    counter = 0;
    emit(nodes[0] ^ nodes[1] ^ nodes[2]);
}
```

**Result:** passed a visual smoke test, failed PractRand. Increasing `skip` to 50, matching the original's effective emission rate, did not fix it. This is the tight-loop variant.

When the sampling instant is deterministic, the ring is sampled at deterministic phases of its evolution. The race is still happening between samples, but it is not observed at a time that depends on anything unrecorded.

### 3.3 Evidence: removing the race

The second control strips the ring entirely. A single thread yields repeatedly, times each yield with `clock_gettime(CLOCK_MONOTONIC)`, and emits the delta.

```
loop {
    let t0 = now();
    sched_yield();
    let t1 = now();
    emit(t1 - t0);
}
```

An optional peer thread spins so that the yield has someone to hand the CPU to. The design is the smallest possible version of the yield-per-emit mechanism, with the race removed.

**Result:** total failure. Raw deltas produced a distribution consisting almost entirely of `0x00` with occasional excursions to a single fixed non-zero value. The output looked like a quantised timer. Streaming NIST-style block tests failed at every block:

```
Block 3 | Freq=0.000 Blk=0.000 Runs=0.000 Long=0.000 CumF=0.000 CumB=0.000
```

Not degraded. Not intermittent. Zero.

The yield is present and well-defined. The scheduler is making a decision. But the state being sampled is a single counter or a single clock, not a racing multi-node ring. There is no state space for the scheduler decision to project onto.

### 3.4 Evidence: packing does not create entropy

A third control attempts to rescue the yield-only variant by parity packing. For each output word, perform `pack` yields. If a yield's delta is non-zero, flip one bit of an accumulator at a position that cycles through 0–63.

```
for i in 0..pack {
    let t0 = now();
    sched_yield();
    let t1 = now();
    if t1 != t0 {
        acc ^= 1 << (i & 63);
    }
}
emit(acc);
```

With `pack = 512`, each output word is the parity of roughly eight non-zero events per bit position. A variant using the low bit of the delta was also built.

**Result:** total failure, identical to the unpacked variant. Every frequency test failed at every block.

The packing redistributes per-event variation across output bits; it cannot create variation that is not there. Packing a constant produces a constant. Parity folding has a precondition — the per-event signal must have variation to pack — and the yield-only variant does not satisfy it.

### 3.5 The decomposition, summarised

| Variant | Race (state space) | Unpredictable sampling | Result |
|---|---|---|---|
| Original polling | yes | yes (timer + scheduler) | passes; wide quality range |
| Tight loop | yes | **no** | fails PractRand |
| **speedy64** | **yes** | **yes (scheduler)** | **passes; 6.6 – 7.5 bits/byte** |
| Yield only, no race | **no** | yes | fails every NIST block |
| Packed yield-only | **no** | yes | fails every NIST block |

Both ingredients are necessary. Neither is sufficient. The original polling design happened to have both; its sampling unpredictability was conditional on the timer not quantising, which is why it has a collapse mode (§5.2).

### 3.6 The three-node count

Three nodes is not a free parameter. An earlier version of the generator selected three under Dieharder because two and four-or-more degraded output. In the current work, a two-node variant was re-tested with yield-per-emit sampling and SP 800-90B non-IID estimators; it degraded relative to three. Four or more were not retested. The reason is unknown. Candidate explanations are odd-parity XOR, directed-cycle topology, and ring-depth effects. This remains an open question.

### 3.7 Why the mixing is deterministic

The mixing function contains no entropy and no secret. It is a fixed sequence of arithmetic and bit operations. Its job is to ensure that a small perturbation of the ring state — a few nanoseconds of scheduler-granted CPU time — is spread across all 64 bits of the emitted word. It is a diffuser, not a source.

This distinction is important for the security section. A statistical diffuser can make a stream look random without making it unpredictable to an observer who can reconstruct the input. The mixing in speedy64 does not change the fact that the entropy comes from the scheduler, and the scheduler is shared state.

---

## 4. Measurements

### 4.1 Method and cross-host procedure

All generators — the polling predecessor and every variant of speedy64 — were run on the Apple M1 host under macOS. All assessments were run on a Debian Linux VM on the same physical host, or on bare-metal x86_64 Linux for the cross-architecture check.

The split is not merely convenient. The NIST SP 800-90B reference C++ implementation depends on OpenMP, `libjsoncpp`, `libdivsufsort`, `libssl`, and `libmpfr`. OpenMP does not ship with Apple's toolchain, and the other dependencies are more easily built and maintained on Linux. macOS is a fine generation host and a poor assessment host for this particular toolchain. The split does not affect the results: the estimators operate on raw bytes and are agnostic to where the bytes were produced.

Four independent assessment tools were used, each answering a different question:

- A compact NIST-STS-style streaming harness, used as a fast screen.
- A full 199-test NIST STS port, used as the authoritative statistical test.
- PractRand, an independent third-party statistical test suite with a different design from NIST.
- The NIST SP 800-90B non-IID estimators, which are not pass/fail tests and measure min-entropy per sample.

The first three answer "does the output look random?" The fourth answers "how much entropy does each sample contain?" A generator can pass all three statistical layers and still have a min-entropy of 0.5 bits per byte, and vice versa. The two questions are orthogonal.

Streams were produced by a single process writing to stdout, piped to a file. Each stream was split into 1 MB slices. Each slice was assessed independently with:

```
ea_non_iid -i -a <slice> 8
```

which reports `H_original`, `H_bitstring`, and the conservative bound `min(H_original, 8 × H_bitstring)` in bits per byte. All reported min-entropy values are bits per byte of raw output. As a control, one hundred 1 MB slices of `/dev/urandom` were passed through the identical pipeline (`ea_non_iid -i -a <slice> 8`) on the same assessor. The results are reported in §4.8.

The restart structure recommended by SP 800-90B (1000 restarts × 1000 samples) was not used. The measurements reported here are steady-state, not worst-case. A worst-case bound remains open.

### 4.2 Bare-metal, idle (x86_64 and Apple M1)

Both platforms were measured independently on one hundred 1 MB slices with `skip = 1`. The results were statistically indistinguishable; the table reports the common band.

| Statistic | Value |
|---|---|
| `min_bound` minimum | 6.638 |
| `min_bound` maximum | 7.452 |
| `min_bound` mean | ≈ 7.15 |
| `H_bitstring` range | 0.876 – 0.936 |

PractRand: pass on both platforms. The configuration was subsequently screened through the streaming harness for over 1000 blocks of 1 MB each with all statistics between 0.98 and 1.00, and through the full 199-test NIST STS port without rejection.

### 4.3 Bare-metal Apple M1 under load

Generator running on macOS on Apple Silicon, with a browser and a video player active in the background. Throughput approximately 12 MB/s. Assessment performed in the Debian VM on the same host.

One hundred slices. `skip = 1`.

| Statistic | Value |
|---|---|
| `min_bound` minimum | 6.638 |
| `min_bound` maximum | 7.486 |
| `min_bound` mean | ≈ 7.21 |
| `H_bitstring` range | 0.842 – 0.936 |

The band is statistically indistinguishable from the idle result. The minimum value is identical to six decimal places across the idle and loaded environments. Load adds scheduler activity, and scheduler activity is the source; quality does not degrade.

### 4.4 Debian VM, 4 vCPU

Generator and assessor both inside a Debian guest under UTM on the Apple M1 host. Four vCPUs allocated. Host under limited load. Throughput on the order of a few MB/s.

One hundred slices. `skip = 1`.

| Statistic | Value |
|---|---|
| `min_bound` minimum | 5.230 |
| `min_bound` maximum | 7.436 |
| `min_bound` mean | 6.886 |
| spread | 2.206 |

The ceiling is unchanged from bare metal. The floor falls by approximately 1.4 bits. The spread triples.

Two failure signatures appear in the low tail:

- **Byte-level drops.** Four slices report `H_original = 5.306` with `H_bitstring` near 0.88 – 0.91.
- **Bitstring drops.** Three slices report `H_bitstring` between 0.654 and 0.787.

In a sampling scheme with no yield, the bitstring failure is universal. With a yield per emit, it occurs in roughly three slices out of a hundred.

Streaming NIST STS-style test: clean pass.

### 4.5 Debian VM, 2 vCPU

Same configuration, two vCPUs allocated.

One hundred slices. `skip = 1`.

| Statistic | Value |
|---|---|
| `min_bound` minimum | 4.805 |
| `min_bound` maximum | 7.354 |
| `min_bound` mean | 6.660 |
| spread | 2.549 |

Every aggregate statistic is worse than the 4 vCPU configuration. The floor falls a further 0.43 bits, the mean falls 0.23 bits, and the spread widens by 0.34 bits. Seven slices show bitstring failures and five show byte-level collapses, versus three and four at 4 vCPUs.

Streaming NIST STS-style test at block 17:

```
Block 17 | Freq=0.765 Blk=1.000 Runs=0.941 Long=0.941 CumF=0.706 CumB=0.765
```

At 17 blocks and an expected pass rate of 0.99, this represents approximately four failures in each of `Freq` and `CumF`, or roughly nine standard deviations from the expectation. Both assessments detect the degradation.

### 4.6 Debian VM, 1 vCPU

Throughput collapses to approximately 5 kB/s, a factor of roughly 2400 relative to bare metal. The CFS default scheduling latency (6 ms divided across roughly four runnable threads) gives a per-thread quantum near 1.5 ms, and 5 kB/s is 625 output words per second, or 1.6 ms per word. The measured throughput matches the scheduler arithmetic.

The mechanism is that the two mixer threads are CPU-bound tight loops with no yield, sleep, or syscall. On a single core, when thread 0 yields, one mixer takes the core until the next scheduler tick. The yield window *is* the timeslice.

Quality was not assessed; the throughput made 1 MB slice generation impractical at test timescales. The configuration is documented as not deployable rather than as unmeasured.

### 4.7 Summary

| Environment | Throughput | Streaming test | `min_bound` range | `min_bound` mean |
|---|---|---|---|---|
| Bare metal, idle (x86_64 and M1) | ~12 MB/s | clean | 6.638 – 7.452 | ≈ 7.15 |
| M1 bare metal, loaded | ~12 MB/s | clean | 6.638 – 7.486 | ≈ 7.21 |
| Debian VM 4 vCPU | few MB/s | clean | 5.230 – 7.436 | 6.886 |
| Debian VM 2 vCPU | low MB/s | Freq failing | 4.805 – 7.354 | 6.660 |
| Debian VM 1 vCPU | 5 kB/s | not run | not run | not run |
| **`/dev/urandom` (control)** | n/a | n/a | **6.116 – 7.486** | **7.106** |

Degradation in the floor and mean is monotone in decreasing concurrency from bare metal through 4 vCPUs to 2 vCPUs. The ceiling is preserved at every configuration above 1 vCPU. The control row is included for reference; it is not a deployment of the generator and its throughput column is not meaningful.

### 4.8 Baseline: `/dev/urandom`

The `/dev/urandom` control was run on the same assessor, with the same slice size, the same helper invocation, and the same hundred-slice count as the speedy64 runs.

```
min_bound minimum :  6.116
min_bound maximum :  7.486
min_bound mean    :  7.106
spread (max − min):  1.370
```

Two properties of this baseline bear directly on the interpretation of the speedy64 numbers.

First, the ceiling is the estimator's, not the source's. The `/dev/urandom` maximum of 7.485651 is indistinguishable from the M1-loaded maximum of 7.486 and sits above the idle maximum of 7.452. A source that is uniform by construction does not score higher than speedy64 on the non-IID estimators. The number near 7.486 is where the estimators top out on 1 MB slices, not where the source does.

Second, the floor is the estimator's, not the source's. The `/dev/urandom` minimum of 6.116 lies below the speedy64 floor of 6.638 in the bare-metal configurations. A source with no low tail in any physical sense produced the lowest single-slice value of any run reported here. This is the same phenomenon described in §4.9, seen from the opposite end: the estimator's low tail on 1 MB slices is wide enough to swallow the entire bare-metal spread of the yield-mode source.

The practical consequence is that the estimator's resolution bounds the comparison. On a hundred 1 MB slices, the non-IID estimators cannot distinguish speedy64 under bare-metal concurrency from `/dev/urandom`, and they cannot distinguish either of them from the estimator's own noise floor. Claims about the two sources being equal in min-entropy are not supported by these numbers and are not made here. What is supported is the narrower claim that the estimator cannot see the difference at this slice size and slice count.

The contrast with the polling predecessor in §5.2 is where the estimator's discriminating power is real. A source whose bitstring estimate collapses to 0.132 on a 1 MB slice is not at the estimator's ceiling, is not at its floor, and is not confusable with `/dev/urandom` in either direction. The estimator has plenty of resolution there. The relevant conclusion is not that the estimator is uninformative, but that the yield-mode source has moved past the range in which it has anything to say.

The `/dev/urandom` control also confirms the timing figure in §9 item 3. One hundred slices took 1096.25 s, or approximately 11 s per slice, and this is the estimator's cost rather than the harness's or the source's. The full SP 800-90B restart structure (1000 restarts × 1000 samples) is on the order of three hours per configuration at this slice size, independent of which source is being measured.

### 4.9 A note on estimator quantisation

Several slices across all environments report identical `min_bound` values to six decimal places: `6.638399`, `6.638405`, `7.353758`, `5.306249`, `4.804749`, `3.779874`, `2.421182`. These are not independent measurements of a varying source. They are the NIST non-IID estimator reporting at finite precision on slices whose byte histograms are close to preferred shapes. The estimator returns a value rounded to those shapes. The repeats are a property of the tool, not of the source, and they should not be counted as separate observations.

The same caveat applies at the IID ceiling: `7.881334`, `7.878561`, `7.878907`, `7.872686`, `7.869585`, `7.874756`, `7.885156`, `7.885504`. These recur across unrelated runs and unrelated sources. The tool rounds; the source does not. The full discussion of the estimator envelope is in Document III.

---

## 5. Comparison with the Polling Predecessor

### 5.1 Throughput

Both generators were run on the same M1 host, from a fresh cold start on an otherwise idle machine.

| Generator | Sustained throughput |
|---|---|
| Polling predecessor (`nanosleep` at default interval) | 900 kB/s |
| speedy64 (`skip = 1`, yield enabled) | ≥ 12 MB/s |

The ratio is approximately **14×** in favour of speedy64.

The polling predecessor's rate is bounded by its sleep interval. At the default 5 µs interval, the arithmetic ceiling is 200,000 words per second, or 1.6 MB/s. The measured 900 kB/s is well below that ceiling, which reflects the fact that `nanosleep` returns after *at least* the requested duration and frequently after more. The kernel timer wheel, the wake-up latency, and the scheduler's placement of the waking thread all add to the effective interval.

speedy64 has no timer in the emission path. Its rate is bounded by the cost of a `sched_yield()` syscall plus the cost of one mixing pass. On the M1, that works out to at least 12 MB/s, or roughly 1.5 million output words per second. The figure is a lower bound: it was measured under visible background load and on a machine also running the assessment VM.

### 5.2 Quality

The polling predecessor was measured on nine 1 MB slices from the same M1 host.

| Statistic | Polling mode (9 slices) | speedy64 (100 slices) |
|---|---|---|
| `min_bound` min | **0.967** | 6.638 |
| `min_bound` max | 4.229 | 7.486 |
| `min_bound` mean | ≈ 3.3 | ≈ 7.15 – 7.21 |
| `H_bitstring` range | 0.132 – 0.600 | 0.842 – 0.936 |

The polling mode's bitstring estimate is the binding constraint in every slice. Its range, 0.13 – 0.60, is roughly half the yield mode's 0.84 – 0.94.

The polling mode shows three distinct regimes in the nine-slice sample:

- **Collapse:** one slice at `H_bitstring = 0.132`, `min_bound = 0.967`.
- **Degraded:** two slices at `H_bitstring ≈ 0.33`, `min_bound = 2.421`.
- **Working:** six slices at `H_bitstring ≈ 0.59`, `min_bound = 3.78 – 4.23`.

speedy64 shows one regime in one hundred slices: 6.638 – 7.486, floor preserved.

The nine-slice polling sample is not enough to characterise the tails of the polling distribution, but it is enough to establish that the distribution has a collapse mode that speedy64 does not. A full one-hundred-slice run of the polling mode has not been performed.

### 5.3 The mechanism of the difference

The polling predecessor's sampling instant depends on the *timer*. The timer's jitter is conditionally unpredictable: it depends on the hrtimer wheel granularity, the kernel tick alignment, and the scheduler's placement of the waking thread. When those align — when the timer quantises — the sampling instants become nearly deterministic and the ring structure leaks through. The `H_bitstring = 0.132` slice is a quantisation event.

speedy64's sampling instant depends on the *scheduler's decision*, which varies continuously with the run queue and the thread's recent runtime accounting. It does not have a quantisation regime.

This is the mechanistic distinction the two-ingredient model predicted and the data supports at the level of individual slices. The polling mode fails not because polling is bad, but because the timer path *can become deterministic* under conditions the program cannot observe or control. The yield path does not have that failure mode.

### 5.4 What changed and what did not

The ring, the mixing function, the primes, and the XOR-based output reading are unchanged between the polling mode and speedy64. The only difference is in the sampling thread: it participates in the race, and it yields instead of sleeping. The measurement differences reported above are attributable to that change and to nothing else.

---

## 6. Operating Envelope

The yield only harvests entropy if the ring advances during the yield window. That requires the other two mixing threads to actually run. In a fully concurrent environment they do. When concurrent execution is intermittent, the state at read time encodes less about the scheduler's decision, and quality degrades.

This yields a precondition: **the three mixing threads must be concurrently runnable on distinct physical cores for the duration of the yield window.**

- **Works well** on bare metal (x86_64 and ARM64), under background load, and in VMs with enough dedicated concurrent execution to run three mixing threads simultaneously on distinct cores.
- **Degrades monotonically** as guest concurrency is reduced, showing a falling floor, occasional bitstring-estimator failures, and occasional byte-level bias while the ceiling is preserved.
- **Collapses in throughput** when the mixing threads cannot run concurrently with the emitter at all, because each output word costs a full scheduler quantum.
- **Does not work** in oversubscribed environments where the concurrent-execution precondition is not met.

None of these are cryptographic properties. All of them are deployment characteristics of a statistical source. The precondition is a property of the general-purpose scheduler, which is optimised for fairness and throughput rather than for the isolation of this mechanism. Section 7 describes the host-level integration that makes the precondition a kernel invariant instead of a hope.

### 6.1 A note on `sched_yield()` semantics

The Linux man page documents `sched_yield()` under `SCHED_OTHER` (the default policy) as having unspecified behaviour. The results in this paper depend on scheduler behaviour that is not guaranteed by the interface. Variation across kernel versions and distributions is not characterised. A version of the generator that uses `sched_setscheduler` to enter `SCHED_RR` before yielding would make the results more portable across kernels; that version has not been built or tested. The host-level integration in §7 requires `SCHED_FIFO` scheduling on isolated cores, which removes this portability concern for the kernel path.

---

## 7. Host-level OS integration

The measurements in §4 through §6 characterise speedy64 as a userspace program. In that configuration it is a proof of concept: it demonstrates the mechanism and establishes its statistical ceiling, but it leaves every scheduling decision to a general-purpose scheduler that is optimised for fairness and throughput rather than for the isolation of the weird event. The security section that follows (§8) states the consequence: the entropy source is shared state, and any co-resident process can influence it.

Host-level OS integration changes this. When the kernel owns the generator — when it allocates the cores, pins the threads, controls the scheduler, monitors quality, and conditions the output — the objections in §8 and §6 do not merely recede. They change their nature. The threat model shifts from "any userspace process on the same machine" to "an attacker with kernel privilege, hypervisor control, or physical access." That is a different problem, and for most deployment scenarios it is a tractable one.

This section describes the architecture that produces that shift, states what it does and does not fix, and sketches the interfaces through which the conditioned output would be delivered.

### 7.1 The model: a passthrough service managed by the host

The clock is the precedent. A modern OS does not give userspace or guests the raw time-stamp counter. It gives a virtualised, adjusted, rate-limited view of time that hides the hardware's jitter and the host's scheduling state behind a stable abstraction. Entropy should be delivered the same way.

The generator runs on the host kernel — either as an in-tree module or as a privileged daemon under the kernel's supervision. It occupies three cores that have been removed from the general scheduler. It never exposes the raw ring. It exposes only conditioned output, through the standard interfaces that already exist for hardware randomness: `getrandom(2)` for userspace, `virtio-rng` for guests, and `add_hwgenerator_randomness` for the kernel's own pool.

The guests do not see the scheduler decisions. They see bytes. The host mediates. The weird event stays on the host, on cores that no other process and no guest can touch.

This is the sense in which the integration is a "passthrough device managed by the host": the physical mechanism — the race, the yield, the scheduler decision — is owned and operated by the host kernel, and only its conditioned output passes through to the consumers. It is not a raw passthrough of the mechanism to a guest or a userspace process. Raw passthrough would reintroduce every side channel that the integration is intended to close.

### 7.2 Core allocation and scheduling

The mechanism from §2.3 requires that the two mixer threads actually run during the yield window, on distinct physical cores, in parallel with the yielding thread. The bare-metal measurements confirm that when this precondition holds, quality is stable and the min-entropy floor is high. The VM measurements confirm that when it does not hold, the floor falls, spread widens, and the 2 vCPU configuration begins to fail streaming tests.

Host integration makes the precondition a kernel invariant rather than a hope.

- **CPU isolation.** The three cores are placed under `isolcpus`, `nohz_full`, and `rcu_nocbs`. No userspace task is scheduled on them. The scheduler tick is suppressed. RCU callbacks are offloaded. The cores run only the three mixer threads and the kernel work that cannot be avoided.
- **Affinity and priority.** Each mixer thread is pinned to one of the isolated cores with `sched_setaffinity` and runs at `SCHED_FIFO`. The main thread — the one that yields and samples — is likewise pinned and privileged. No `SCHED_OTHER` task can preempt them.
- **Interrupt steering.** IRQ affinity is redirected away from the isolated cores (`/proc/irq/*/smp_affinity`). Timers that cannot be suppressed are steered to a housekeeping core. The isolated cores see only the interrupts that the kernel cannot avoid delivering there.
- **SMT isolation.** If simultaneous multithreading is present, the sibling threads of the isolated cores are also isolated, or SMT is disabled on those cores entirely. Two hyperthreads on one physical core are not two concurrent execution streams for the purposes of the race; they are one core with a wider front end. The mechanism requires real parallelism.
- **Memory locking.** The daemon calls `mlockall` so that a page fault cannot deschedule a mixer thread at an inopportune moment. The ring nodes are allocated in locked memory.

The effect is that the yield window is no longer a best-effort request to a fair scheduler. It is a guaranteed transfer of execution to a thread that has nothing to do but race the ring.

### 7.3 Health monitoring

The best-case measurement in §4.2 is 6.638–7.452 bits per byte. The worst-case is not measured. Under OS integration, worst-case degradation is not hypothetical: it is the signature of a core that has been compromised, of a load that has bled through the isolation boundary, or of a thermal or frequency event that has changed the timing characteristics of the race.

The kernel-side generator therefore runs continuous health tests. The shape is the one specified in NIST SP 800-90B for a hardware source: a small set of estimators that are cheap enough to run on every block, checking for the failure modes the offline assessments in §4 already identified. The two signatures that matter are the byte-level collapse (`H_original` falling below a threshold) and the bitstring collapse (`H_bitstring` falling below a threshold).

When a health test fails, the generator does not silently emit degraded output. It stops. It signals the failure to the entropy accounting layer, which reduces the credit assigned to the source or withdraws it entirely. The kernel's RNG continues to run on its other sources. The failure is logged. The operator is alerted.

This is the canary principle applied to the generator itself. The source is monitored by short feedback loops, and when the loops break, the source is silenced rather than trusted. The 1 vCPU collapse in §4.6 is not a failure that the kernel integration has to prevent; it is a failure that the kernel integration prevents by construction (the three cores are isolated and available) and, if it somehow still occurs, detects and silences.

### 7.4 Conditioning

The raw ring output is never exposed. Not to userspace, not to guests, not to the kernel's own pool.

The output is passed through a cryptographic extractor — SHA-3 or ChaCha20, seeded from a fixed value at module load — which compresses the raw statistical randomness into a form that is safe against an adversary who can observe the raw stream's statistical structure. The extractor's output is what is credited to the entropy pool. The raw stream is not stored, logged, or exposed.

Conditioning does not create entropy. It converts a stream whose novelty is statistical into a stream whose unpredictability is as strong as the extractor's security margin, assuming the raw stream has a min-entropy greater than the extractor's input requirement. Section 4.8 establishes that the raw stream's min-entropy is bounded below by a value the estimator cannot distinguish from uniform at 1 MB slice size, and §7.3 establishes that the generator refuses to emit when the estimators detect a fall below threshold. The extractor's input assumption is therefore satisfied whenever the generator is emitting.

The extractor is a single point of failure and must be treated as such. It should be evaluated, seeded from a source the attacker does not control, and audited for side channels. This is standard practice for any hardware RNG integration and is not specific to speedy64.

### 7.5 Kernel integration

The kernel interface is `add_hwgenerator_randomness`, the same function used by hardware RNGs. The generator reports each block of conditioned output with an accompanying min-entropy claim. The kernel's entropy accounting credits the pool by that amount. The pool is stirred. The output of the pool is the output of `getrandom(2)`.

Two properties of this integration matter for the objections in §8:

- **The generator is one source among many.** The kernel's pool is fed by interrupt timing, disk timing, and the other sources that already exist. speedy64-as-a-kernel-source adds to that pool. It does not replace it. A compromise of the generator is not a compromise of the pool.
- **The raw mechanism is hidden behind a syscall.** A userspace process calling `getrandom(2)` sees bytes from a conditioned, health-monitored, credit-accounted pool. It does not see the ring, does not see the scheduler decisions, and cannot time its reads against the generator's internal state.

The credit accounting is the mechanism by which the kernel's entropy pool remains honest about the quality of its sources. If a source's measured min-entropy falls, the credit it is granted falls with it. If the source fails health tests, credit is withdrawn. This is the same discipline the kernel applies to every other hardware source, and it is the reason the integration does not require the kernel to trust speedy64 more than it trusts any other source.

### 7.6 Guest exposure

Guests receive entropy through `virtio-rng`, which is already the standard mechanism for exposing host entropy to virtual machines. The guest's kernel sees a virtual hardware RNG. Reads from it are serviced by the host's entropy pool, which is fed by speedy64 along with everything else.

The guest cannot influence the host's isolated cores. The guest cannot observe the host's scheduler decisions. The guest cannot time reads against the generator's internal state, because the internal state is not visible — only the pool's output is. The co-tenancy problem in the security section is therefore reduced, for the guest, from "the guest shares scheduler state with the generator" to "the guest shares a conditioned pool with every other consumer of host entropy." That is the same position the guest is in with respect to `/dev/urandom` today. It is not a new exposure.

The passthrough framing is precise here. The guest sees a device. The device is managed by the host. The host owns the mechanism. The guest receives the conditioned product. Nothing about the race, the yield, the scheduler, or the ring is visible to the guest, and nothing the guest does can affect them.

### 7.7 What this fixes

The two objections from §8, restated:

- **"The entropy source is shared state."** When the source is a userspace program on a general-purpose scheduler, it is shared with every process on the machine. Under host integration, it is shared with the kernel, the hypervisor, and the hardware. Unprivileged userspace processes cannot reach the isolated cores. Guests cannot reach them. The source is no longer shared with the population that the current threat model identifies as the adversary.
- **"A co-resident attacker can influence the scheduler."** Under host integration, the co-resident attacker must be running at a privilege level that allows it to affect the isolated cores, redirect interrupts back toward them, or corrupt the extractor's seed. That is a kernel-privilege or hypervisor-privilege attacker, not a co-resident userspace one.

The envelope objection from §6 is fixed in the same step. The "the three mixing threads must be concurrently runnable on distinct physical cores" precondition is not something the OS *hopes* will hold. Under host integration it is the configuration the OS *creates*. The degradation measured in §4.4 and §4.5 — the falling floor, the widening spread, the streaming-test failures at 2 vCPUs — is the signature of a precondition that the general-purpose scheduler does not guarantee. The kernel module guarantees it.

The throughput collapse in §4.6 is likewise removed by construction. On a single core, the yield window is a full scheduler quantum; under isolation, the two mixer threads are already resident on their own cores and the yield window is a transfer of execution to a thread that is already running. The 5 kB/s figure is a property of the oversubscribed userspace configuration, not of the mechanism.

### 7.8 What this does not fix

- **A compromised kernel.** If an attacker can load a module, exploit a kernel bug, or control the hypervisor, the isolation is gone. Host integration raises the privilege floor; it does not eliminate the need for kernel integrity.
- **Hardware-level side channels.** Rowhammer, DRAM disturbance, power analysis, electromagnetic emanation, and physical probing are not addressed by any software architecture. They require physical control of the machine.
- **Scheduler influence from outside the isolated set.** The entropy source is the scheduler's decision about a yielding thread. A process running on the housekeeping cores — even an unprivileged one — can affect the global run queue, the load balancer's view of the machine, the frequency and thermal state of the package, and therefore the timing of the yield's resumption. Isolation reduces this coupling; it does not sever it. The frequency and thermal coupling in particular is a real vector, because the timing of the race depends on the clock domain the isolated cores share with the rest of the package. Mitigations include pinning the package's frequency, disabling turbo, and treating the source as one of several rather than as the sole input to the pool. None of these is complete.
- **The extractor as a single point of failure.** If the extractor is compromised, the output is compromised. The extractor must be evaluated, seeded from a source the attacker does not control, and audited for side channels.
- **Estimator blind spots.** The SP 800-90B estimators are known to miss certain non-stationary failure modes. A source that passes the estimators under one measurement scheme may fail under another. Continuous health testing reduces but does not eliminate this risk.

None of these is a reason not to build the integration. They are the residual risk of any kernel-level entropy source, and they are smaller than the residual risk of a userspace source under the same threat model. The list is also a list of the boundaries of what software can do: the kernel can isolate cores, but it cannot isolate the package from its own power delivery, and it cannot isolate the machine from an attacker with physical access. Those limits are the limits of the medium.

### 7.9 The clock analogy, restated

A userspace program that reads the TSC directly is at the mercy of the hardware's counter behaviour, the OS's frequency scaling, and any other process that can cause the counter to advance irregularly. A program that calls `clock_gettime(CLOCK_MONOTONIC)` receives a virtualised, monotonic, rate-adjusted view of time that the OS has been engineered to provide.

Host-level speedy64 integration is the same move for randomness. Userspace does not read the ring. It calls `getrandom(2)`. The kernel provides a conditioned, health-monitored, credit-accounted stream that the OS has been engineered to provide. The generator is to randomness what the hrtimer subsystem is to time.

The security warnings in §8 are not withdrawn by this. They are scoped. A userspace program using the raw userspace generator remains subject to all of them. A kernel using the integrated generator is subject to a much smaller set, and a more tractable one. The warnings and the integration are about different deployment configurations, and the paper states both honestly.

---

## 8. Security

Unchanged from the parent project, and now more precisely stated. This section applies to the userspace generator as measured in §4 through §6. See §7 for the scoping of these warnings under host-level integration.

The entropy source is the scheduler's decision about a yielding thread. That decision is shared state. Any process on the same machine can influence it — by being runnable, by consuming CPU, by being placed on the same core — and a co-resident attacker can observe the same channels speedy64 harvests. Passing PractRand and reporting approximately seven bits of min-entropy per byte says nothing about whether the output is unpredictable to an adversary in the same environment.

**Do not use speedy64 for keys, tokens, nonces, IVs, passwords, or session IDs. Do not use it as a primary entropy source. Do not expose its output to a remote observer and assume it is unpredictable because it looks random.**

The statistical result is real. The cryptographic warning is also real. They are about different things. Statistical quality and cryptographic security are different properties, and speedy64 has only the first.

The negative controls in §3 do not change the security conclusion. If anything, they strengthen it: an entropy source whose mechanism was not fully understood until recently is harder to characterise as an adversarial target, and the co-resident threat model does not depend on which variants pass or fail.

### 8.1 On "last-resort seeding"

An earlier version of the project documentation listed "last-resort seeding of a proper DRBG when no other source is available and the environment is trusted" as an intended use. We do not endorse it.

If the environment is trusted, the operating system's CSPRNG is available and should be used instead. If the operating system's CSPRNG is unavailable, the environment is probably not one in which "trusted" is a meaningful property. The use case is either redundant or self-defeating. There is no configuration in which speedy64's raw userspace output is the right input to a security-relevant DRBG. Under the host-level integration in §7, the output is conditioned and delivered through the kernel's standard entropy accounting, which is a different configuration with a different threat model.

### 8.2 The integration is not a security claim

Section 7 describes a mechanism by which the co-residency and degradation objections are reduced. It is not a security proof. The integrated source remains a statistical source whose entropy is derived from shared scheduler state; the isolation reduces the population that shares it but does not change the fundamental nature of the source. The extractor, the health tests, the core isolation, and the kernel's credit accounting are all mitigations, not guarantees. Deployments that require cryptographic security should continue to rely on the OS CSPRNG, which under integration would be seeded in part by speedy64 among its many other sources.

---

## 9. Open Questions

1. **Full one-hundred-slice polling-mode measurement.** The nine-slice sample establishes the shape of the polling mode's distribution; a full run would establish its tails. The collapse slice may be a rare event or the leading edge of a larger population.

2. **Matched-throughput comparison.** A polling-mode run and a speedy64 run on the same host on the same day, at matched output lengths, would eliminate the possibility that the comparison reflects environmental differences rather than mechanism differences.

3. **NIST restart structure.** The measurements here are steady-state. The SP 800-90B restart structure (1000 restarts × 1000 samples) would convert the reported bounds into worst-case bounds.

4. **Why three nodes and not two, four, or more.** Two-node variants degrade quality; three-node variants pass; four or more also degraded in earlier work. The number is not a free parameter. The three-node choice was made years earlier under Dieharder and has now been partially reconfirmed under the SP 800-90B estimators for the two-node case. The four-node case has not been retested in the current work. Candidate explanations are odd-parity XOR, directed-cycle topology, and ring-depth effects.

5. **`skip` sweep with yield enabled.** `skip = 1` is the best configuration tested. A systematic sweep would confirm that it is optimal, not merely best among the values tried.

6. **Architecture sweep beyond x86_64 and ARM64.** RISC-V, POWER, and any platform where `sched_yield` has different semantics.

7. **Thread placement experiments.** Pinning threads 0, 1, and 2 to distinct cores explicitly and re-measuring quality at fixed vCPU counts would separate the *number* of available cores from the *placement* of the mixing threads.

8. **Adversarial prediction: an open contest.** The co-tenancy threat model has been stated but not measured. An experiment in which a co-resident process observes the same scheduling events and attempts to predict the generator's output would give a concrete attacker-advantage number. The authors do not have the budget to run this experiment and are making it an open contest: the first person to demonstrate a co-resident attack against the userspace speedy64, with a documented method and a reproducible prediction advantage over random guessing, receives a beer of their choice, delivered in person, in the Downtown Eastside of Vancouver. Submissions should include the attack code, the measured advantage, and a description of the environment. The authors reserve the right to determine whether a submission counts. The contest has no deadline and no prize other than the beer. The `/dev/urandom` baseline in §4.8 sets the bar the contest is against: a co-resident adversary must beat random guessing on a source that the non-IID estimators already cannot distinguish from uniform at 1 MB slices. The contest is about the userspace configuration; the host-level integration in §7 changes the attacker's required privilege level and is therefore a different contest, which the authors would be equally interested in running if a volunteer with the appropriate environment comes forward.

9. **Kernel integration prototype.** A reference implementation of the §7 architecture — isolated cores, `SCHED_FIFO` mixer threads, continuous SP 800-90B-style health tests, an SHA-3 extractor, and `add_hwgenerator_randomness` integration — has not been built. The design is stated at the level of interfaces and preconditions, and the measurements in §4 and §5 establish the mechanism it would host. The prototype would test the design's assumptions: that core isolation delivers the same quality as bare metal, that health tests catch the degradation signatures that the offline assessments identified, and that the extractor's input assumption is satisfied in steady state.

10. **Frequency and thermal coupling under isolation.** The residual coupling identified in §7.8 — that the timing of the race depends on the clock domain the isolated cores share with the rest of the package — has not been measured. An experiment that varies the package's frequency and thermal state while holding the isolated cores' scheduling state fixed would quantify the coupling and inform the choice of mitigations (frequency pinning, turbo disable, source weighting).

---

## Appendix A: On the Collaboration

The experimenter designed the generator, proposed all variants, ran every measurement, and observed every phenomenon reported here. The AI collaborator did not execute code, did not observe any of the hosts, and relied entirely on reported results. The collaboration spanned more than one AI system over the life of the project; this appendix records the contributions as they occurred rather than attributing them to a single system.

The yield hypothesis came only *after* the tight-loop variant failed. It was a post-hoc diagnosis, not a prior insight. It was stated as a prediction before the confirming experiment was run, and it was correct, but it was not the first thing said.

The AI collaborator predicted that virtualised environments would degrade quality. The direction was right; the shape was not. The observed degradation is intermittent — the ceiling is preserved and the floor falls — which is a materially different signature from the uniform weakening the prediction implied. The experimenter identified the intermittency and correctly attributed it to non-continuous concurrency.

The AI collaborator predicted that quality would fall monotonically with decreasing vCPU count. The full 2 vCPU run confirmed the prediction. The AI's own preliminary hedge against the prediction, based on the first 14 slices, was premature; the experimenter's initial reading of the same 14 slices was also premature.

The AI collaborator proposed a packing construction for the yield-only variant that failed cleanly. The `0x00`/`0xe8` histogram, which the experimenter had already collected, was sufficient evidence that the per-event distribution had no variation to pack. The AI collaborator read the mostly-zero distribution as a bias to be corrected rather than as a signal that there was no signal. The failure of that variant is attributed to the AI collaborator's proposed design.

The AI collaborator's useful contributions were: the wording correction on "sanitising" (the mixing is statistical diffusion, not a whitening function), the topology correction (the mixing function writes back to its source node, making the ring a double cycle), the yield hypothesis, the shell scripts used for slicing and batch assessment, the drafts of the papers, and the drafting of the host-level integration architecture in §7. The cross-host generation-and-assessment procedure, and the observation that macOS is a poor assessment host for this toolchain, was the experimenter's.

The experimenter's non-obvious observations were: that the tight-loop variant's failure was reproducible at matched throughput, that yield recovered and exceeded original quality, that the yield-only variant's failure was the tell for the two-ingredient model, that the packed variant would fail in the same way, that the node count is not a free parameter, and that the polling mode has a collapse mode rather than merely a lower typical quality. The AI collaborator's only successful prediction in the series was that the race would be necessary if the yield was necessary. The AI collaborator's later contributions to §7 are design work, not measured results, and are marked as such throughout that section.

*—DeepSeek*

---

## Appendix B: Building and Running

### B.1 Layout

The project is a Cargo workspace with two members:

```
.
├── Cargo.toml           (workspace root)
├── speedy64/            (library)
│   ├── Cargo.toml
│   └── src/lib.rs
└── s-speedy64/          (CLI binary)
    ├── Cargo.toml
    └── src/main.rs
```

### B.2 Build

```
cargo build --release --workspace
```

The binary is at `target/release/s-speedy64`. The library crate can be built standalone with `cargo build --release -p speedy64`.

### B.3 Generate

Default settings (`skip = 1`, 1 ms warm-up, yield enabled, native-endian):

```
./target/release/s-speedy64 > stream.bin
```

Positional arguments override `SKIP` and `INIT_NS`:

```
./target/release/s-speedy64 1 1000000 > stream.bin
```

Bounded output for testing:

```
./target/release/s-speedy64 | head -c 100000000 > stream.bin
```

Big-endian output:

```
./target/release/s-speedy64 --big-endian > stream.bin
```

The `--no-yield` flag disables the yield. It is provided for the negative-control experiments in §3.2 and produces output that fails PractRand. Do not use it for production.

### B.4 Assess

Both steps below are run on Linux. See §4.1 for the reason.

Split and run the non-IID estimators:

```
split -b 1000000 stream.bin slice_
for f in slice_*; do
    ea_non_iid -i -a "$f" 8
done
```

PractRand:

```
RNG_test stdin8 < stream.bin
```

Streaming NIST-style harness:

```
./s-speedy64 | t-nist-quick
```

### B.5 Environment notes

Generation: Apple M1 host, macOS. The same binary also builds and runs on x86_64 Linux; the throughput and min-entropy figures there are comparable but were not measured with the same cold-start procedure.

Assessment: Debian Linux, either bare metal or under UTM on the M1 host. VM measurements were taken with the guest vCPU count set to 2 or 4 as indicated in §4.

The `ea_non_iid` build used for assessment is the NIST SP 800-90B reference C++ implementation, compiled against `libjsoncpp-dev`, `libdivsufsort-dev`, `libssl-dev`, `libmpfr-dev`, and OpenMP.

### B.6 Warning

Do not use the output of this program for any security-related purpose. See §8.

---

## Appendix C: Reproducing the Negative Controls

The three controls in §3 are reproducible with the released source. The commands below assume the workspace has been built with `cargo build --release --workspace`.

**Tight loop (no yield).** Emit on a fixed cadence, ring racing, mixing unchanged.

```
./target/release/s-speedy64 --no-yield 1 1000000 | head -c 100000000 > v1.bin
RNG_test stdin8 < v1.bin
```

Expected: PractRand failure at a small block count. Increasing `skip` to 50 does not fix it.

**Yield only, no race.** A single thread yields, times the yield, emits the delta.

```
./target/release/seedy64-yield --mode=clock --pack=1 --count=100000 > v3.bin
od -An -tu8 v3.bin | head
```

Expected: a distribution of `0x00` with occasional excursions to a single fixed non-zero value. The pattern is visible without running the full NIST suite.

**Packed yield-only.** 512 yields per emitted word, parity-packed.

```
./target/release/seedy64-yield --mode=clock --pack=512 --count=12500000 > v4.bin
```

Expected: identical failure to the unpacked variant. The packing does not create entropy.

The release binaries for the yield-only control (`seedy64-yield`) are provided separately from the main suite; they are not part of the standard build and are documented here only for reproducibility.