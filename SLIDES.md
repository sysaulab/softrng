```
                    SOFTRNG







                   (\/)
                    \/
            (\/)   .-.  .-.
             \/   ((`-)(-`))
                   \\    //   (\/)
                    \\  //     \/
             .="""=._))((_.="""=.
            /  .,   .'  '.   ,.  \
           /__(,_.-'      '-._,)__\
          `    /|             |\   `
              /_|__         __|_\
                | `))     ((` |
                |             |
__________jgs_ -"== _______ =="- ____________________________________________________________________________________________________________________________________
```

# SoftRNG: A Modular Toolkit for Entropy, Pseudorandomness, and Assessment

## Presentation Overview

A four-document monograph on generating, transforming, and assessing streams of random bytes.

---

# Part 1 — Introduction

## The Four-Document Set

### The documents

- **Document I** — *SoftRNG: A Modular Toolkit* (manual)
- **Document II** — *speedy64: A Userspace Entropy Source from Scheduler Jitter* (research paper)
- **Document III** — *The Estimator's Envelope* (methodology paper)
- **Document IV** — *Boundaries* (systems case studies)
- Standalone companion essay: *Where does novelty come from?*

### How they relate

- Can be read in any order
- Reader's Map provides orientation, glossary, bibliography
- Documents II and III are the research core
- Documents I and IV provide the toolkit and the systems context

### A single repository

- One Cargo workspace, all source code, all tool READMEs
- The documents *use* the repository as a reference implementation
- Reproduction appendices in each document

---

# Part 2 — The Toolkit (Document I)

## The Composition Model

### Unix philosophy, restated

- Every tool reads stdin, writes stdout, composes through pipes
- Diagnostics and progress go to stderr — the data stream is never contaminated
- EOF on read and `EPIPE` on write are normal shutdown signals

### Three role prefixes

- **`s-`** — sources: produce data, require no stdin
- **`f-`** — filters: read stdin, transform, write stdout
- **`t-`** — terminators: consume stdin, produce summary or nothing

### The contract

- A source may be used anywhere a file may be used
- A filter may be inserted anywhere without changing the surrounding contract
- A terminator may end any pipeline
- This is what makes the suite a laboratory rather than a collection of unrelated programs

## Sources and Deterministic PRNGs

### Three classes of tool

- **Cryptographically suitable:** `s-entropy` (kernel `getrandom`) — the only one
- **Statistically clean, not cryptographically secure:** `s-speedy64` (and conditionally `s-seedy64`)
- **Explicitly non-cryptographic PRNGs:** `f-biski64`, `f-qxo64`, `f-xoshiro`, `f-pcg`, `f-sirius64`

### Why the distinction matters

- Statistical quality and cryptographic security are orthogonal properties
- Passing PractRand or reporting high min-entropy says nothing about unpredictability to an adversary
- The distinction is stated in Document I §8, Document II §7, and Document III §8

## Filters and Terminators

### Filters

- `f-limit` — byte-count limiter with decimal and binary suffixes
- `f-hex` — binary to hexadecimal
- `f-peek` — transparent throughput monitor
- `f-reduce` — bit-width reduction (destructive; can introduce biases)

### Terminators

- `t-bits` — occupancy/birthday bit-spectrum test
- `t-nist-quick`, `t-nist-all` — NIST SP 800-22 suites
- `t-min-entropy` — SP 800-90B harness (non-IID and IID estimators)

### The assessment stack

- `t-min-entropy` automates slice generation, helper invocation, and envelope reporting
- Parallel across slices; each child pinned to one OpenMP thread
- Writes `results.csv` and `run.log` for reproducibility

---

# Part 3 — speedy64: Mechanism and Measurements (Document II)

## The Two-Ingredient Mechanism

### The claim

- The Seedy64 family requires **two independent ingredients**, and neither alone is sufficient:
  - **A large state space** — three threads racing on a ring of shared `AtomicU64` nodes
  - **An unpredictable sampling instant** — `sched_yield()` immediately before each read
- Output quality tracks `min(S, T)` where `S` is ring-state entropy and `T` is sampling-instant entropy

### The ring

- Three nodes in a directed cycle, each also feeding back to itself (a *double cycle*)
- All loads and stores use `Ordering::Relaxed`; no locks, no barriers
- Mixing: rotate, multiply by table prime, XOR into sink — 64 iterations
- The three loads that compose output are separate relaxed loads; the read itself races the writers

### The yield

- Thread 0 mixes, yields, then reads the ring
- The scheduler's decision between yield and resumption is the entropy source
- The ring advances by an amount determined by the scheduler's grant
- The mixing is a diffuser, not a source — it spreads the perturbation across all 64 bits

## Negative Controls

### What the controls show

- **Tight loop (no yield):** ring races but fails PractRand — deterministic sampling phase
- **Yield-only (no race):** fails every NIST block — no state space to sample
- **Packed yield-only:** still fails — packing cannot create variation that is not there
- Both ingredients are necessary and neither is sufficient

### The decomposition

| Variant | Race (state space) | Unpredictable sampling | Result |
|---|---|---|---|
| Original polling | yes | yes (timer + scheduler) | passes; wide quality range |
| Tight loop | yes | **no** | fails PractRand |
| **speedy64** | **yes** | **yes (scheduler)** | **6.6–7.5 bits/byte** |
| Yield only | **no** | yes | fails every NIST block |
| Packed yield-only | **no** | yes | fails every NIST block |

## Measurements Across Four Environments

### The data

| Environment | Throughput | `min_bound` range | Mean |
|---|---|---|---|
| Bare metal x86_64, idle | ~12 MB/s | 6.638–7.452 | ≈7.15 |
| M1 bare metal, loaded | ~12 MB/s | 6.638–7.486 | ≈7.21 |
| Debian VM 4 vCPU | few MB/s | 5.230–7.436 | 6.886 |
| Debian VM 2 vCPU | low MB/s | 4.805–7.354 | 6.660 |
| Debian VM 1 vCPU | 5 kB/s | not run | not run |

### The pattern

- Ceiling preserved above 1 vCPU; only the floor falls
- Degradation is monotone in decreasing concurrency
- Two failure signatures in the VM low tail: byte-level drops and bitstring drops
- In a no-yield scheme the bitstring failure is universal; with a yield per emit it occurs in roughly three slices out of a hundred

## Comparison with the Polling Predecessor

### Throughput

- Polling predecessor: 900 kB/s
- speedy64: ≥12 MB/s
- Ratio: **~14×**
- Polling rate bounded by `nanosleep` returning *after at least* the requested duration

### Quality

- Polling: 9 slices, min 0.967, max 4.229, mean ~3.3
- speedy64: 100 slices, min 6.638, max 7.486, mean ~7.15
- Polling shows three regimes: collapse, degraded, working
- speedy64 shows one regime

### The mechanism of the difference

- Polling depends on the **timer**, which can quantise when the hrtimer wheel aligns with the kernel tick
- speedy64 depends on the **scheduler's decision**, which varies continuously with run queue and runtime accounting
- This is a change in kind, not merely a change in degree

## The Operating Envelope

### What works

- Bare metal (x86_64 and ARM64), under background load
- VMs with enough dedicated concurrent execution for three mixing threads on distinct cores

### What degrades

- Reduced guest concurrency: falling floor, occasional bitstring failures, wider spread
- Ceiling preserved; floor falls monotonically

### What collapses

- 1 vCPU: throughput falls to 5 kB/s (yield window = full scheduler quantum)
- Oversubscribed environments where the concurrent-execution precondition is not met

### The precondition

- Three mixing threads must be concurrently runnable on distinct physical cores during the yield window

---

# Part 4 — Min-Entropy Assessment (Document III)

## The Estimator's Envelope

### The thesis

- Min-entropy is not a pass/fail property; it is an estimate produced by an instrument
- The instrument has a ceiling and a floor that belong to the instrument, not the source
- At slice scale (1–10 MB slices, tens to hundreds of slices), the dominant uncertainty is the estimator

### Four consequences

1. A baseline is mandatory — `/dev/urandom` through the same pipeline
2. The envelope must be reported, not a single number
3. Slice size and count are part of the measurement
4. "At the ceiling" is a different conclusion from "7.88 bits per byte"

### The instruments

- `ea_non_iid` — conservative; makes no IID assumption; runs adversarial prediction estimators
- `ea_iid` — less conservative; requires the source to pass a bank of ten IID-validation tests
- The IID gate is a filter, not a proof: passing is necessary but not sufficient

## The Baseline

### Measured `/dev/urandom` envelope

| Track | Typical | Maximum | Minimum | Spread |
|---|---|---|---|---|
| Non-IID | ~7.10 | 7.486 | 6.116 | 1.370 |
| IID | ~7.88 | ~7.89 | ~7.86 | ~0.03 |

### What the baseline rules out

- Reporting the estimator's ceiling as if it were the source's min-entropy
- Treating a small difference from the ceiling as a defect

### What it does not rule out

- A genuine defect: a source whose minimum falls below the baseline floor on either track
- The baseline's low tail on 1 MB slices is wide enough to swallow the entire bare-metal spread of the yield-mode source

## Reading the Output

### The three numbers

- `H_original` — MCV estimate on byte symbols (bits per byte)
- `H_bitstring` — MCV estimate on bit symbols (bits per bit)
- `min_bound` — `min(H_original, 8 × H_bitstring)`

### Quantisation artefacts

- Values like `6.638399`, `7.353758`, `7.881334` recur across unrelated runs and sources
- These are the estimator reporting at finite precision on preferred histogram shapes
- Not a property of the source; should not be counted as separate observations
- The tool rounds; the source does not

### What to report

- Typical, maximum, minimum, spread — on both tracks if both were run
- If forced to one number: the minimum (conservative bound)
- The shape of the 100-slice distribution is the measurement, not any single value

## Slice Size and Slice Count

### How slice size affects the envelope

| Slice size | Non-IID typical | IID typical |
|---|---|---|
| 1 MB | ~7.10 | ~7.88 |
| 10 MB | ~7.47 | ~7.98 |
| 100 MB | ~7.49 | ~7.998 |

- Non-IID ceiling rises slowly (quantisation floor dominates at short slices)
- IID ceiling rises as `O(1/√n)` toward 8.0
- The slice size must be stated with the number

### How slice count affects precision

- 30 slices: enough for typical to within a few hundredths of a bit
- 100 slices: minimum for a usable maximum and a rough shape
- 1000 slices: precise but expensive

### Recommendations

- **Detecting collapse:** 1 MB, 100 count (non-IID widest)
- **Discriminating good sources:** 100 MB, 100 count (IID narrowest)
- **Routine screening:** 1 MB, 30 count
- **Publishing:** 1 MB, 100 count, both tracks, matched baseline

---

# Part 5 — Systems Boundaries (Document IV)

## Timer Granularity

### The measurement

- `timer-profile` runs decreasing `thread::sleep` requests, computes RMSE-based fidelity score
- **Granularity threshold** (score ≥ 0.1): **7.6 µs** on macOS Apple Silicon
- **Fidelity threshold** (score ≥ 0.9): **~5 ms**

### Why it matters

- The cliff is sharp: from usable (12.9 µs, S=0.554) to dead (6.9 µs, S=0.000) over a factor <2
- Below ~7.6 µs, sleep is dominated by fixed scheduling overhead
- Polling predecessor sampled at 5 µs — inside the degraded regime, close to the cliff

### Relation to speedy64

- Timer path is conditionally unpredictable; scheduler path is not
- Explains why polling has a collapse mode and speedy64 does not
- `sched_yield()` semantics are unspecified under `SCHED_OTHER`; host integration uses `SCHED_FIFO` on isolated cores

## randfs: A Seekable Pseudorandom Filesystem

### What it is

- FUSE filesystem serving infinite, deterministic, seekable pseudorandom files
- Each 32-byte seed file becomes one virtual file of size `i64::MAX`
- Content derived from ChaCha20 keyed on the seed

### How seekability works

- 64-bit address space split into 2³²-byte chunks
- Chunk `N` uses nonce derived from `N`; in-chunk offset fits 32-bit counter
- `read(offset, size)` is `O(size)`, not `O(offset)`
- Reads straddling chunk boundaries are split and stitched transparently

### Edge cases handled

- Reads near `i64::MAX` (capped to remaining bytes)
- Pathological kernel size requests (capped at 1 MiB per call)
- Live metadata changes (TTL = 0, kernel re-asks on every lookup)
- Read-only enforcement (`EACCES` on write opens)
- Seed file deleted after mount (attrs fall back; reads still work)

## Parallel Filters

### The `O_APPEND` guarantee

- POSIX: writes to a file opened with `O_APPEND` are appended atomically
- Each worker writes a complete block (1 MiB for QXO64, 16 MiB for Biski64) in one `write(2)`
- The kernel interleaves *blocks*, not *bytes within blocks*

### The trade-off

| Property | Single-threaded | Parallel |
|---|---|---|
| Throughput | Generator-limited | Storage-limited |
| Reproducibility | Yes | **No** |
| Seed size | 32 B / 2 MiB | Same, cloned per thread |
| Memory | <20 MiB | N × block size |
| Portability | Cross-platform | Unix-only |

### What they demonstrate

- The boundary between *statistical* randomness and *compositional* randomness
- A single run cannot be assessed against a reference vector; only the ensemble can
- `O_APPEND` atomicity is what makes the ensemble well-defined
- Treating a single `f-pqxo64` output as "the output of QXO64" is a category error

---

# Part 6 — Security and Integration

## Statistical vs Cryptographic Quality

### The distinction

- Statistical tests (NIST STS, PractRand, `t-bits`, min-entropy estimators) measure **statistical properties**
- They do not measure **unpredictability against an adversary**
- A stream can pass every test and still be trivially predictable to a co-resident attacker

### The co-resident threat model

- The entropy source for speedy64 is the scheduler's decision about a yielding thread
- That decision is shared state — any process can influence it and observe the same channels
- A co-resident adversary can, in principle, reconstruct enough scheduler state to predict output

### What not to use

- `s-speedy64`, `s-seedy64`, deterministic PRNGs — **not for keys, tokens, nonces, IVs, passwords, session IDs**
- Only `s-entropy` (kernel CSPRNG) is cryptographically suitable
- The "last-resort seeding" use case is redundant or self-defeating; it is not endorsed

## Host-Level OS Integration

### The architecture

- Generator runs on the host kernel as a module or privileged daemon
- **Three isolated cores** (`isolcpus`, `nohz_full`, `rcu_nocbs`, `SCHED_FIFO`)
- Interrupt steering away from isolated cores; SMT siblings isolated or SMT disabled
- Memory locking (`mlockall`) so page faults cannot deschedule a mixer
- **Continuous health tests** (SP 800-90B-style) — stop on failure, signal to entropy accounting
- **Cryptographic conditioning** (SHA-3 or ChaCha20) — raw ring never exposed
- **`add_hwgenerator_randomness`** — same interface as hardware RNGs
- **`virtio-rng`** for guests — conditioned pool only

### The clock analogy

- Userspace does not read the TSC directly; it calls `clock_gettime(CLOCK_MONOTONIC)`
- Userspace does not read the ring; it calls `getrandom(2)`
- The OS provides a conditioned, health-monitored, credit-accounted stream

### The effect

- Concurrency precondition becomes a kernel invariant, not a hope
- Threat model shifts from unprivileged co-tenants to kernel-privilege, hypervisor-privilege, or physical attackers

## What Integration Fixes and What It Does Not

### Fixes

- **Co-residency:** unprivileged processes cannot reach isolated cores
- **Concurrency precondition:** the kernel creates the configuration
- **Throughput collapse:** mixer threads already resident on their own cores
- **Guest exposure:** guests see the conditioned pool, not the raw mechanism

### Does not fix

- **Compromised kernel** — attacker with module loading or kernel exploit
- **Hardware side channels** — Rowhammer, power analysis, EM emanation, physical probing
- **Scheduler influence from outside the isolated set** — housekeeping cores affect the global run queue, frequency, and thermal state
- **The extractor as a single point of failure** — must be evaluated and audited
- **Estimator blind spots** — SP 800-90B estimators miss certain non-stationary failure modes

### The residual risk

- Smaller than userspace under the same threat model, but not zero
- The limits of what software can do: the kernel can isolate cores, but it cannot isolate the package from its own power delivery, nor the machine from physical access

---

# Part 7 — Philosophy and Conclusion

## Where Does Novelty Come From?

### Two kinds of unpredictability

- **Epistemic** — unpredictable from a particular point of view (weather, PRNG seeded from unknown state)
- **Ontic** — unpredictable in principle (quantum decay)
- speedy64 is epistemically unpredictable; whether the underlying physics is deterministic is not a question the generator can answer

### The DNA analogy

- DNA alone does not determine an organism; environment alone does not either
- The organism is what happens when both are present and interacting
- Program alone is deterministic; hardware alone is deterministic; the output is what happens when both race

### Amplification

- Chaotic systems: exponential divergence of nearby trajectories
- speedy64: combinatorial explosion of a discrete feedback loop
- A single store-buffer decision, over 64 iterations, spreads across the entire output word
- Microscopic indeterminacy becomes macroscopic novelty

### The caveat

- Statistical novelty is not cryptographic security
- A generator can be novel in every philosophical sense and still be trivially predictable to a co-resident adversary

## Conclusion

### The four documents as a whole

- **I** — the toolkit and its composition model
- **II** — the mechanism and measurements of speedy64
- **III** — the discipline for honest min-entropy reporting
- **IV** — the OS boundaries that shape all of it

### Key takeaways

- Honest measurement requires baselines and envelopes, not single numbers
- Statistical quality and cryptographic security are orthogonal properties
- The OS is an instrument, not a passive substrate — its resolution and semantics shape the design
- The two-ingredient model (state space + unpredictable sampling) is the explanatory core

### The project's stance

- The statistical results are real
- The cryptographic warnings are also real
- They are about different things
- The toolkit is a laboratory, not a security product

---

# Appendix: Reading Paths

## By Role

| Role | Start here |
|---|---|
| User running pipelines today | Document I §2–6, Appendix A |
| RNG or systems researcher | Document II, then Document III, then Document IV §2 |
| Tester or evaluator | Document III, then Document I §6.3 |
| Systems programmer | Document IV, then Document I §3, §7 |
| Reviewer of security posture | Document I §8, Document II §7 |

## By Question

| Question | Start here |
|---|---|
| What tools exist? | Document I §4–6, Appendix A |
| How do I build a pipeline? | Document I §3 |
| How does speedy64 work? | Document II §2–3 |
| How good is speedy64? | Document II §4 |
| How do I assess a source's min-entropy? | Document III §2–5 |
| How do I read a min-entropy result? | Document III §4, §7 |
| Why is the yield the mechanism? | Document II §3, Document IV §2 |
| Why is parallel output non-reproducible? | Document IV §4 |
| Can I use this for cryptographic randomness? | Document I §8, Document II §7 |

## A Minimal Path

For a reader with thirty minutes and no specific question:

1. Reader's Map §1–2
2. Document I §1 and §3
3. Document II §1 and §3.5
4. Document III §1 and §3.2
5. Document IV §1 and §5