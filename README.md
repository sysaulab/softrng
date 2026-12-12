
# Reader's Map

**Document 0 of IV — Orientation, Glossary, Bibliography**

**Version:** 0.1 (draft)  
**Audience:** Every reader. This document is the intended entry point to the four-document set.  

---

## 1. What this is

This document is the front matter for a four-document technical monograph on **SoftRNG**, a modular toolkit for generating, transforming, and assessing streams of random bytes. It does three things:

1. **Orientation** — states what each of the four documents is, who it is for, and how they relate.
2. **Reading paths** — provides a suggested order of reading for different audiences and different questions.
3. **Shared reference** — contains the authoritative glossary and bibliography for the set, and a map of the cross-references between documents.

The Reader's Map is not a summary of the documents. It does not re-derive the mechanism of speedy64, does not repeat the estimator methodology, and does not document the CLI surface of any tool. Those live in the documents that own them. What the Reader's Map provides is the connective tissue: the terminology, the citations, and the reading guide.

---

## 2. The four documents

The set consists of four documents, each with a distinct genre and a distinct audience. They are designed to be read in any order, but the reading paths in §4 reflect the way the material was developed.

| # | Title | Genre | Primary audience |
|---|---|---|---|
| [**I**](README.softrng.md) | *SoftRNG: A Modular Toolkit for Entropy, Pseudorandomness, and Assessment* | Manual / system description | Users, tool integrators, reviewers |
| [**II**](PAPER.speedy64.md) | *speedy64: A Userspace Entropy Source from Scheduler Jitter* | Research paper | RNG and systems researchers |
| [**III**](PAPER.min-entropy.md) | *The Estimator's Envelope: Practical Min-Entropy Assessment at Slice Scale* | Methodology paper | Testers, evaluators, researchers |
| [**IV**](PAPER.system.md) | *Boundaries: Timer Granularity, Seekable Random Filesystems, and Parallel Output* | Systems case studies | Systems programmers |

### 2.1 Document I — The toolkit manual

The practitioner's document. It answers *what does this suite do, how do I use it, and why was it designed this way?* It contains:

- The Unix composition model (`s-` / `f-` / `t-` role prefixes).
- Build and install instructions.
- Tool-by-tool reference for every source, filter, and terminator.
- Design and performance notes.
- The security posture of the suite.
- Instructions for extending the suite.
- Full CLI reference (Appendix A) and library API reference (Appendix B).

The manual is the only document that is intended to be *used*, not read cover to cover. A user who wants to run a pipeline today can start at Document I §2.

### 2.2 Document II — The speedy64 paper

The most publishable document in the set. It argues that a scheduler-yield sampling instant applied to a racing ring is a robust userspace entropy source, and that the mechanism is best understood as requiring **two independent ingredients**: a large state space and an unpredictable sampling instant. The negative controls — the tight-loop variant, the yield-only variant, and the packed yield-only variant — are the evidence for the model, not an appendix.

The paper is self-contained. A reader who is interested only in the mechanism can read Document II without reading any of the others, though Document III provides the methodology for interpreting the min-entropy numbers.

### 2.3 Document III — The estimator's envelope

The methodology paper. Its claim is that **the dominant uncertainty in practical min-entropy measurement at slice scale is the estimator, not the source**. It develops the argument from measured baselines: one hundred 1 MB slices of `/dev/urandom` through the same pipeline as every other source in the suite.

The paper is a contribution to the practice of min-entropy assessment, not just a manual for the `t-min-entropy` tool. A reader who runs `ea_non_iid` or `ea_iid` on real data — for any project, not just SoftRNG — will find the discipline it proposes applicable.

### 2.4 Document IV — Boundaries

Three systems case studies, tied together by a single theme: **the operating system is not a passive substrate for randomness work; it is an instrument with its own resolution, its own semantics, and its own failure modes.**

- The **timer profiler** quantifies the effective resolution of `thread::sleep` on macOS, motivating the yield-per-emit design in Document II.
- **`randfs`** serves infinite, deterministic, seekable pseudorandom files to tools that were never designed for them.
- The **parallel filters** (`f-pbiski64`, `f-pqxo64`) trade reproducibility for throughput by exploiting `O_APPEND` block atomicity.

Document IV is the least thesis-driven of the four. It is a collection of case studies that each stand on their own, sharing a concern rather than an argument.

---

## 3. How the documents relate

The four documents were developed from a single project, but they were not designed to be read as a sequence. They share:

- **A vocabulary.** Defined in §5 below.
- **A bibliography.** Given in §6 below.
- **A set of cross-references.** Listed in §7 below.
- **A single repository.** SoftRNG, with all source code, tool READMEs, and the four documents.

They differ in:

- **Genre.** Manual, research paper, methodology paper, case studies.
- **Audience.** Users, researchers, testers, systems programmers.
- **Level of formality.** Document I is deliberately informal. Document II is a formal paper. Documents III and IV sit between.
- **Relationship to the repository.** Document I documents the repository. Documents II–IV *use* the repository as a reference implementation for their claims.

A reader who is looking for a single claim to evaluate should read Document II or Document III. A reader who wants to use the toolkit should read Document I. A reader who wants to understand why the toolkit is designed the way it is should read Document I §3 and Document IV.

---

## 4. Reading paths

The set can be read in any order. The paths below are suggestions, not requirements.

### 4.1 By role

**User who wants to run pipelines today.**
Document I §2 (build), §3 (composition), §4–6 (tools), and Appendix A (CLI reference). Skip Documents II–IV unless a specific tool's mechanism or quality is of interest.

**RNG or systems researcher.**
Document II first. Then Document III for the methodology that makes the min-entropy numbers meaningful. Document IV §2 (timer granularity) for the motivation behind the yield-per-emit design.

**Tester or evaluator.**
Document III first. It is the document whose conclusions apply most broadly. Then Document I §6.3 for the `t-min-entropy` harness, and Document I §6.3 for the `t-bits` and NIST terminators.

**Systems programmer.**
Document IV first. Then Document I §3 (composition model) and §7 (performance notes). Document II §2.3 (the yield) for a concrete example of using scheduler behaviour as a primitive.

**Reviewer of the security posture.**
Document I §8 and Document II §7. These are the two places where the non-cryptographic nature of the suite is stated. The other documents assume these sections have been read.

### 4.2 By question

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
| What is the AI collaboration? | Document II Appendix A, §8 below |

### 4.3 A minimal path

A reader with thirty minutes and no specific question can read:

1. §1–2 of this document.
2. Document I §1 (introduction) and §3 (composition model).
3. Document II §1 (introduction) and §3.5 (the decomposition table).
4. Document III §1 (introduction) and §3.2 (the baseline).
5. Document IV §1 (introduction) and §5 (synthesis).

That is enough to understand what the four documents are, what each claims, and where the boundaries of the set lie.

---

## 5. Shared glossary

This glossary contains the terms that appear in more than one document, or that have a specific meaning in this body of work that differs from common usage. Tool-specific terms (a flag name, a library method) are documented in Document I's appendices.

### 5.1 The composition model

**Source (`s-`).** A tool that produces data without requiring stdin.

**Filter (`f-`).** A tool that reads stdin, transforms it, and writes stdout.

**Terminator (`t-`).** A tool that consumes stdin and produces no data on stdout, or produces a human-readable summary.

### 5.2 The Seedy64 family

**Seedy64.** The original polling-mode entropy source. Samples a three-thread racing ring from a fourth thread that sleeps between samples.

**speedy64.** The yield-per-emit design. The sampling thread participates in the race and calls `sched_yield()` immediately before each emission.

**Polling predecessor.** Seedy64 in its original form, before the yield-per-emit correction. Used in Document II to compare against speedy64.

**Racing ring.** The three-node shared-memory structure used by both Seedy64 and speedy64. Each node is an `AtomicU64`; each thread reads one node, mixes, and writes to another. The threads do not synchronise.

**Yield-per-emit.** The sampling discipline of speedy64: one `sched_yield()` before each emitted word. The scheduler's decision at that instant is the entropy source.

**Two-ingredient model.** The claim that the Seedy64 family requires both a large state space (the racing ring) and an unpredictable sampling instant (the yield). Neither alone is sufficient. Developed in Document II §3.

### 5.3 Min-entropy assessment

**Min-entropy bound.** The conservative estimate `min(H_original, 8 × H_bitstring)` reported by the SP 800-90B non-IID estimators, in bits per byte. It is a lower bound under the estimator's assumptions, not the true min-entropy of the source.

**Estimator envelope.** The ceiling and floor that belong to the estimator, not the source. On 1 MB slices, the non-IID estimator saturates around 7.47 and has a floor around 6.12; the IID estimator saturates around 7.88 with a floor around 7.86. Developed in Document III.

**Non-IID track.** The SP 800-90B estimator that makes no IID assumption and runs adversarial prediction estimators. The conservative instrument.

**IID track.** The SP 800-90B estimator that requires the source to pass a bank of ten IID-validation tests before reporting. The less conservative instrument, with more headroom.

**IID gate.** The bank of ten IID-validation tests run by the IID estimator. Passing the gate is necessary but not sufficient for IIDness. Failing it is conclusive evidence of non-IIDness.

**`H_original`.** The MCV estimate on byte symbols, in bits per byte.

**`H_bitstring`.** The MCV estimate on bit symbols, in bits per bit.

**`min_bound`.** The reported bound: `min(H_original, 8 × H_bitstring)`.

**Slice.** A contiguous chunk of a source's output, assessed independently by the estimator. Slice size and slice count are part of the measurement.

**Quantisation artefact.** A value that recurs across unrelated runs to several decimal places because the estimator reports at finite precision on preferred histogram shapes. Not a property of the source.

### 5.4 Systems boundaries

**Granularity threshold.** The smallest requested `sleep` duration for which `timer-profile` reports a fidelity score ≥ 0.1. On macOS on Apple Silicon, 7.6 µs. Defined in Document IV §2.

**Fidelity threshold.** The smallest requested `sleep` duration for which `timer-profile` reports a score ≥ 0.9. On macOS on Apple Silicon, ~5 ms.

**Ghost directory.** The directory of 32-byte seed files that `randfs` uses as key material. Each seed file becomes one virtual file at the mount point.

**Block atomicity.** The `O_APPEND` guarantee that a `write(2)` to a file opened with `O_APPEND` appends atomically with respect to other writers. Used by the parallel filters to ensure that concurrent writes do not interleave within a block. Defined in Document IV §4.2.

**Counter-space splitting.** The technique used by `f-pqxo64` to assign each worker thread a disjoint range of the 64-bit counter space, ensuring that the per-thread streams do not overlap.

### 5.5 Orthogonal properties

**Statistical quality.** A property measured by NIST SP 800-22, PractRand, `t-bits`, and the min-entropy estimators. It is orthogonal to cryptographic security.

**Cryptographic security.** Unpredictability against an adversary. Not measured by any tool in the suite. `s-entropy` is the only source suitable for cryptographic use.

The distinction between these two is stated in Document I §8.1, Document II §7, and Document III §8. It is the single most important distinction in the set.

---

## 6. Shared bibliography

This is the authoritative bibliography for the four documents. Individual documents cite entries by number.

### 6.1 Standards

1. NIST, *A Statistical Test Suite for Random and Pseudorandom Number Generators for Cryptographic Applications*, SP 800-22 Rev. 1a, 2010.
2. NIST, *Recommendation for the Entropy Sources Used for Random Bit Generation*, SP 800-90B, 2018.

### 6.2 Statistical test suites

3. NIST, *SP 800-90B Entropy Assessment* (reference C++ implementation), `usnistgov/SP800-90B_EntropyAssessment`. The `ea_non_iid`, `ea_iid`, and `ea_restart` tools.
4. PractRand, *Practically Random: A Statistical Test Suite*, `pracrand.sourceforge.net`.
5. TestU01, *A Library for Empirical Testing of Random Number Generators*, ACM TOMS, 2007.

### 6.3 Rust crates

6. `rand_core`, `rand_xoshiro`, `rand_pcg`, `biski64` — Rust crate documentation, `docs.rs`.
7. `fuser` — Rust FUSE bindings, `github.com/cberner/fuser`.
8. `chacha20` — Rust ChaCha20 implementation, `docs.rs/chacha20`.
9. `clap` — Rust command-line argument parser, `docs.rs/clap`.
10. `bytemuck` — Rust zero-copy casting, `docs.rs/bytemuck`.
11. `minus` — Rust terminal pager, `docs.rs/minus`.
12. `termimad` — Rust Markdown terminal renderer, `docs.rs/termimad`.
13. `anyhow` — Rust error handling, `docs.rs/anyhow`.
14. `faster-hex` — Rust hex encoding, `docs.rs/faster-hex`.
15. `getrandom` — Rust OS entropy wrapper, `docs.rs/getrandom`.

### 6.4 Systems references

16. Apple Developer Documentation: Mach absolute time and kernel timer resolution.
17. Linux manual pages: `sched_yield(2)`, `nanosleep(2)`, `write(2)`, `fcntl(2)`, `timerfd_create(2)`.
18. POSIX specification: `O_APPEND`, `PIPE_BUF`, `lseek(2)`.
19. FUSE protocol documentation, `libfuse.github.io`.

### 6.5 The four documents

20. SoftRNG Reader's Map (this document).
21. SoftRNG Document I, *SoftRNG: A Modular Toolkit for Entropy, Pseudorandomness, and Assessment*.
22. SoftRNG Document II, *speedy64: A Userspace Entropy Source from Scheduler Jitter*.
23. SoftRNG Document III, *The Estimator's Envelope: Practical Min-Entropy Assessment at Slice Scale*.
24. SoftRNG Document IV, *Boundaries: Timer Granularity, Seekable Random Filesystems, and Parallel Output*.

### 6.6 Repository-internal papers

25. `seedy64/PAPER.md` — the original Seedy64 paper, subsumed into Document II.
26. `speedy64/PAPER.md` — the yield-per-emit paper, subsumed into Document II.
27. `seedy64/PHILOSOPHY.md` — *Where does novelty come from?* A companion essay on determinism, indeterminacy, and the amplification question. Not part of the four documents; see §8.2 below.
28. `timer-profile/PAPER.md` — the timer granularity paper, subsumed into Document IV §2.

### 6.7 Repository-internal tool documentation

29. `qxo64/README.md` — the QXO64 library and PRNG.
30. `t-bits/README.md` — the occupancy/birthday bit-spectrum test.
31. `t-min-entropy/README.md` — the min-entropy assessment harness. Subsumed into Document III.
32. `randfs/README.md` — the seekable pseudorandom filesystem. Subsumed into Document IV §3.
33. `f-peek/README.md` — the throughput monitor.
34. `f-reduce/README.md` — the bit-width reduction filter.
35. `f-pqxo64/README.md` — the parallel QXO64 filter. Subsumed into Document IV §4.
36. `s-file-loop/README.md` — the looping file source.

### 6.8 Binary assets

The following files in the repository contain data that has not been extracted for the four documents. They are referenced as repository attachments.

- `t-bits/docs/Seedy.pdf`, `t-bits/docs/Seedy.ods`
- `softrng/docs/Benchmark.pdf`, `softrng/docs/Benchmark.ods`
- `timer-profile/docs/Macos-metal.ods`, `timer-profile/docs/Macos-metal.pdf`

---

## 7. Cross-reference map

The four documents reference each other. This map lists the substantive cross-references.

### 7.1 From Document I

| Reference | To | Topic |
|---|---|---|
| §4.5–4.7 | Document II §2–3 | Seedy64 and speedy64 mechanisms. |
| §5.3 | Document III §9 | QXO64 statistical assessment. |
| §6.2 | Document IV §4 | `f-pqxo64` and parallel output. |
| §6.3 | Document III §2, §5 | The `t-min-entropy` harness and its methodology. |
| §6.5 | Document IV §2, §3 | `timer-profile` and `randfs`. |
| §7.2 | Document IV §4.2 | The `O_APPEND` block-atomicity guarantee. |
| §8.2 | Document II §7 | The co-resident threat model. |

### 7.2 From Document II

| Reference | To | Topic |
|---|---|---|
| §1 | Document IV §2 | Timer granularity and the motivation for the yield. |
| §4.1 | Document III §2 | The estimators used for the measurements. |
| §4.9 | Document III §3 | The `/dev/urandom` baseline. |
| §4.10 | Document III §4.2 | Estimator quantisation artefacts. |
| §5.2 | Document III §7.1 | Collapse detection. |
| §7 | Document I §8 | The security posture of the toolkit. |

### 7.3 From Document III

| Reference | To | Topic |
|---|---|---|
| §1.4 | Document II §4.9 | The baseline from the speedy64 measurements. |
| §2.1–2.2 | Document I §6.3 | The `t-min-entropy` CLI. |
| §9 | Document I §5.3 | The QXO64 source. |
| §9.5 | Document I §6.3 | The `t-bits` structural test as a complementary instrument. |
| §8 | Document II §7 | The distinction between statistical and cryptographic properties. |

### 7.4 From Document IV

| Reference | To | Topic |
|---|---|---|
| §2.5 | Document II §2.3 | The yield-per-emit design. |
| §3.8 | Document I §3 | The composition model. |
| §4.6 | Document I §5.2, §5.4 | The single-threaded Biski64 and QXO64 filters. |
| §4.7 | Document III §1 | The orthogonality of statistical and cryptographic properties. |
| §5.3 | Document III §2 | The OS as an instrument in the measurement. |

---

## 8. Provenance

### 8.1 The AI collaboration

Documents II, III, and IV were drafted with the assistance of AI collaborators. Document I and this Reader's Map are syntheses assembled from the repository's existing tool documentation and the papers.

The collaboration is described in Document II Appendix A. The summary is: the experimenter designed the generator, proposed all variants, ran every measurement, and observed every phenomenon reported. The AI collaborators did not execute code, did not observe any of the hosts, and relied entirely on reported results. Several AI predictions were correct (the direction of virtualisation degradation, the monotonicity of quality with vCPU count); several were wrong (the shape of the degradation, the packing construction for the yield-only variant). The yield hypothesis itself came after the tight-loop variant failed, not before.

The AI collaboration is documented because the project's own philosophy values transparency about provenance. It is not a claim about the nature of the collaboration's contributions, and it does not change the empirical results. The measurements stand on their own.

### 8.2 The philosophy essay

The repository contains a document, `seedy64/PHILOSOPHY.md`, titled *Where does novelty come from?* It is a short essay on determinism, indeterminacy, and the amplification question, motivated by the observation that a system can produce epistemically unpredictable output without producing ontologically novel output.

The essay is not part of the four-document set. It is orthogonal to the toolkit, the mechanism, the methodology, and the case studies. It is best read as a companion piece, published separately or attached to the repository as a standalone document. Readers who are interested in the philosophical framing of the project should read it directly.

### 8.3 The repository

The SoftRNG repository is the reference implementation for every claim in the four documents. Where a document describes a mechanism, the repository contains the code. Where a document reports a measurement, the repository contains the pipeline and (where feasible) the data.

The repository is not itself a document. It is the artefact the documents describe. A reader who wants to reproduce a measurement should start with the repository's `README.md`, then follow the relevant document's reproduction appendix.

---

## 9. Conventions

### 9.1 Typography

- **`monospace`** is used for tool names, flags, file paths, identifiers, and code.
- *Italics* are used for emphasis and for the titles of documents and papers.
- **Bold** is used for the first introduction of a defined term.

### 9.2 Code blocks

Code blocks are POSIX shell unless otherwise marked. Rust code blocks are marked with `rust`. TOML and CSV fragments are marked accordingly. Commands intended to be run from the workspace root are written without a leading directory.

### 9.3 References

References to NIST standards, test suites, and external literature use the numbering in §6 above. References to the four documents use the form "Document II §4.9" or "Document III §3.2". References to the repository use paths relative to the workspace root.

### 9.4 Numbers

Min-entropy values are reported in bits per byte, to three decimal places unless the source reports more. Throughput figures are reported in MB/s (10⁶ bytes per second) unless otherwise stated. Timer measurements are reported in nanoseconds or microseconds as appropriate.

### 9.5 Naming

- **Seedy64** refers to the original polling design and to the parent project.
- **speedy64** refers to the yield-per-emit design.
- **SoftRNG** refers to the toolkit as a whole.
- **`seedier64`** is not used in the four documents. It was the informal name for the family of failed variants during development; those variants are documented as negative controls in Document II §3.

---

## 10. Status and roadmap

### 10.1 What is complete

- **Document I** — drafted. The CLI reference and library API appendices are complete. The design and security sections are syntheses of the existing tool documentation.
- **Document II** — drafted. Merged from `seedy64/PAPER.md` and `speedy64/PAPER.md`, with the mechanism and measurements consolidated.
- **Document III** — drafted. Developed from `t-min-entropy/README.md`, with the estimator-envelope thesis and the QXO64 worked example added.
- **Document IV** — drafted. Three case studies assembled from `timer-profile/PAPER.md`, `randfs/README.md`, and the parallel filter documentation.
- **Reader's Map** — this document.

### 10.2 What remains

1. **Quantitative benchmarks for the parallel filters.** Document IV §4 is qualitative. A measured comparison against the single-threaded variants on matched hardware would strengthen it.
2. **A Linux measurement for `timer-profile`.** Document IV §2 is macOS-only. A cross-platform comparison would be valuable.
3. **Extraction of the binary assets.** Several `.ods` and `.pdf` files in the repository contain data. If any of that data belongs in the documents, it must be extracted manually.
4. **A consistent build pipeline.** The documents are Markdown. A Pandoc or mdBook pipeline would produce a PDF or HTML version of the set. The repository's Markdown-heavy style makes this the natural choice.
5. **A reproducibility audit.** Each document's reproduction appendix should be run on a clean machine and any discrepancies documented.
6. **A submission decision.** Documents II and III are candidates for external venues. Documents I and IV are better suited to a project monograph or technical report series. The decision does not need to be made before the set is complete.

### 10.3 A note on versioning

The four documents are versioned together. A change to one that affects another requires a change to the cross-reference map in §7. The shared glossary in §5 and the shared bibliography in §6 are authoritative; individual documents should not redefine terms that appear there.

---

*End of the Reader's Map.*

*The four documents follow. Document I is the manual. Document II is the mechanism. Document III is the methodology. Document IV is the boundaries.*