# The Estimator's Envelope: Practical Min-Entropy Assessment at Slice Scale

**Document III of IV — Methodology Paper**

**Version:** 0.1 (draft)  
**Author:** Sylvain Saucier  
**Companion documents:**  

- [**Reader's Map**](README.md) — orientation, glossary, bibliography.
- [**Document I**](README.softrng.md) — *SoftRNG: A Modular Toolkit* (the toolkit manual, including the `t-min-entropy` CLI).
- [**Document II**](PAPER.speedy64.md) — *speedy64: A Userspace Entropy Source from Scheduler Jitter* (the measurement context that motivated this paper).
- [**Document IV**](PAPER.min-entropy.md) — *Boundaries* (timer granularity, `randfs`, parallel output).

---

## Abstract

Min-entropy is not a pass/fail property. It is an estimate produced by an instrument — in practice, the NIST SP 800-90B non-IID or IID estimators — and the instrument has a ceiling and a floor that belong to the instrument, not to the source being measured. This paper argues that in practical work at slice scale (1–10 MB slices, tens to hundreds of slices), the dominant uncertainty in the reported number is the estimator's envelope rather than any property of the source. The argument is developed from measured baselines: one hundred 1 MB slices of `/dev/urandom` through the same pipeline as every other source in this suite. The non-IID estimators saturate at ~7.47 and have a floor at ~6.12; the IID estimators saturate at ~7.88 with a floor at ~7.86. A source whose numbers overlap the baseline on both tracks cannot be distinguished from uniform at the measured resolution. A source whose numbers fall below the baseline floor on either track is genuinely outside the instrument's noise band and merits investigation. The paper provides a reporting template, a slice-size and slice-count selection guide, and a worked example (the QXO64 filter). It does not propose new estimators; it proposes a discipline for using the existing ones honestly.

---

## 1. Introduction

### 1.1 The problem

A team builds a random number generator. They run it through the NIST SP 800-90B non-IID estimators on one hundred 1 MB slices and get a mean of, say, 7.12 bits per byte, with a minimum of 6.64 and a maximum of 7.45. They write in their paper: "Our generator achieves a min-entropy of 7.12 bits per byte."

The number is meaningless. It is not a property of the generator. It is a property of the generator *as measured by that estimator on that slice size with that slice count on that assessor*. Change the slice size to 10 MB and the number moves. Change the estimator to `ea_iid` and the number moves a lot. Change the assessor's compiler flags and, in principle, the number can move.

The same numbers can be produced by a generator that is uniform by construction. This paper is about how to tell the difference — and, more importantly, about how to report the numbers so that the reader can tell the difference.

### 1.2 The thesis

**The dominant uncertainty in practical min-entropy measurement at slice scale is the estimator, not the source.**

This is not a criticism of the estimators. The NIST SP 800-90B estimators are well-designed and conservative for their intended purpose, which is to bound the min-entropy of a physical entropy source under adversarial interpretation at the sample sizes an entropy source actually produces. That purpose is not the same as "report a number for a stream of arbitrary length."

The thesis has direct consequences:

1. **A baseline is mandatory.** No min-entropy number should be reported without the same pipeline applied to `/dev/urandom` on the same assessor.
2. **The envelope must be reported, not a single number.** Typical, maximum, minimum, and spread on both tracks.
3. **The slice size and slice count are part of the measurement.** They must be stated, and their effect on the envelope must be understood.
4. **"At the ceiling" is a different conclusion from "7.88 bits per byte."** The first is a statement about the measurement. The second is a statement that the measurement cannot support.

### 1.3 Scope and non-scope

**In scope:** how to run the SP 800-90B non-IID and IID estimators on short slices of a candidate source; how to choose the baseline; how to choose the slice size and slice count; how to read the output; how to report the results; when the IID track is the right instrument and when it is not.

**Out of scope:** proposing new estimators; proving anything about the true min-entropy of a source; assessing cryptographic security; replacing structural tests (PractRand, TestU01); replacing pass/fail tests (NIST SP 800-22). These are orthogonal instruments and are mentioned only where they interact with the min-entropy assessment.

### 1.4 Relationship to Document II

Document II reports min-entropy numbers for the speedy64 family. Those numbers are meaningful only in the context of the estimator envelope. Section 4.9 of that document gives the `/dev/urandom` baseline for the non-IID track; the present document develops the argument that makes that baseline load-bearing. The reader is encouraged to read Document II §4 in parallel with the present §3–4.

---

## 2. The Instruments

### 2.1 `ea_non_iid`

The non-IID estimator is the conservative instrument. It makes no assumption about the source's structure and runs a set of adversarial prediction estimators (MultiMCW, LZ78Y, Lag, MultiMMC) that attempt to exploit any structure present in the data. The reported number is the minimum over the predictors of the entropy bound.

The bound is reported as:

```
min(H_original, 8 × H_bitstring)
```

in bits per byte, where `H_original` is the MCV estimate on byte symbols and `H_bitstring` is the MCV estimate on bit symbols. The binding constraint is whichever term is smaller.

The estimator is adversarial in the sense that it will find *any* exploitable structure, including finite-sample structure that is not present in the source. This is what makes it excellent at detecting a source that is genuinely broken and poor at distinguishing between two sources that are both good.

### 2.2 `ea_iid`

The IID estimator is less conservative. It requires the source to pass a bank of ten IID-validation tests before it will report a number. If any test fails, the tool refuses to report rather than reporting a misleading value.

The IID estimator has more headroom than the non-IID estimator because the MCV bias on 1 MB slices is smaller when the IID assumption holds: the estimator's variance is lower, so the ceiling is higher. On 1 MB slices the IID ceiling is around 7.88; on 100 MB slices it approaches 8.0.

The IID estimator is the correct instrument when:
- The non-IID track has saturated and you need a number that can discriminate between two good sources.
- The source is expected to be IID and the gate passes on every slice.

The IID estimator is the wrong instrument when:
- The source is expected to be non-IID (a hardware entropy source, a chaotic source).
- The gate refuses to run.
- You need a bound that holds under adversarial interpretation. The non-IID bound is the one that holds; the IID number is the one that tells you the source is well-behaved at the measured resolution.

### 2.3 The IID gate is a filter, not a proof

The ten IID-validation tests run by `ea_iid` are a statistical gate at finite sample size. Passing the gate is necessary but not sufficient for IIDness: a source with structure below the gate's detection threshold will pass and still have structure. Failing the gate is conclusive evidence of non-IIDness; passing it is a strong but not absolute statement that the source is statistically indistinguishable from IID at the resolution measured.

This caveat applies to any single-slice `ea_iid` result. A gate pass on 100 slices of 1 MB each is 100 gate passes at 1 MB resolution, not a proof of IIDness at all resolutions.

---

## 3. The Baseline: `/dev/urandom`

### 3.1 Why a baseline is mandatory

`/dev/urandom` is the operating system's CSPRNG. It is uniform by construction: whatever structure the kernel's entropy pool and ChaCha20-based PRNG might have, the output is designed to be indistinguishable from a true uniform random stream at any statistical resolution an observer can apply.

If you run `/dev/urandom` through the same pipeline as your source and get the same envelope, the correct conclusion is **"the estimator cannot distinguish this source from uniform at this slice size and slice count."** If you run your source and get numbers *below* the `/dev/urandom` envelope, the correct conclusion is **"the source is outside the estimator's noise band on this track"** — which may indicate a genuine defect or a genuine difference, and which merits investigation.

Without a baseline, neither conclusion is available. A number like 7.12 looks meaningful in isolation. It is not: 7.12 is inside the `/dev/urandom` envelope on 1 MB slices, and it is therefore not distinguishable from uniform by the instrument that produced it.

### 3.2 Measured baseline, `ea_non_iid`

One hundred 1 MB slices, same assessor and helper invocation as every other source in this suite:

| Statistic | Value |
|---|---|
| `min_bound` typical | ~7.10 |
| `min_bound` maximum | 7.486 |
| `min_bound` minimum | 6.116 |
| spread (max − min) | 1.370 |

The distribution is not tightly concentrated around the typical. The maximum and minimum differ by 1.37 bits on 1 MB slices. This spread belongs to the estimator, not to `/dev/urandom`.

### 3.3 Measured baseline, `ea_iid`

Same assessor, same slice size, same count:

| Statistic | Value |
|---|---|
| `min_bound` typical | ~7.88 |
| `min_bound` maximum | ~7.89 |
| `min_bound` minimum | ~7.86 |
| spread (max − min) | ~0.03 |

The IID envelope is two orders of magnitude narrower than the non-IID envelope. The IID ceiling is higher (7.88 vs 7.47 typical) because the IID assumption buys headroom in the MCV estimator. The IID floor is also higher (7.86 vs 6.12) because the estimator's low tail is much shorter when the IID assumption holds.

### 3.4 The baseline on 10 MB and 100 MB slices

The envelope is slice-size-dependent. On 10 MB slices:
- Non-IID typical: ~7.47 (up from ~7.10)
- Non-IID maximum: ~7.54
- IID typical: ~7.98

On 100 MB slices:
- IID typical: ~7.998

The non-IID ceiling rises more slowly than the IID ceiling because the non-IID estimator's own quantisation floor dominates at short slices. The IID ceiling rises as `O(1/√n)` toward 8.0, which is the theoretical maximum for byte symbols.

The practical consequence: **the envelope must be reported for the slice size actually used.** A "min-entropy of 7.47" means different things at 1 MB and 10 MB slices, because at 1 MB the number may just be the estimator's ceiling while at 10 MB it may reflect the source.

### 3.5 What the baseline rules out

The baseline rules out two failure modes of min-entropy reporting:

1. **Reporting the estimator's ceiling as if it were the source's min-entropy.** A source whose typical is at the non-IID ceiling has not been measured; it has been saturated. The number reported is the tool's, not the source's.
2. **Treating a small difference from the ceiling as a defect.** A source whose typical is 7.4 on the non-IID track while the ceiling is 7.47 is not distinguishable from uniform by this instrument. The 0.07-bit gap is inside the estimator's noise on 1 MB slices.

What the baseline does **not** rule out is a genuine defect. A source whose minimum is below the baseline floor on either track is outside the noise band, and the deficit is a real signal that warrants investigation.

---

## 4. Reading the Output

### 4.1 The three numbers

```
H_orig = 7.893880
H_bit  = 0.997632
min    = 7.893880
```

- `H_orig` — MCV estimate on byte symbols, in bits per byte.
- `H_bit` — MCV estimate on bit symbols, in bits per bit.
- `min` — `min(H_orig, 8 × H_bit)`. This is the reported bound.

On short slices with a high-quality source, `H_orig` is almost always the binding constraint, because `8 × H_bit` sits near 7.98 and byte-level MCV sits near 7.88. When `H_bit` drops and becomes binding, that is the signature of a bit-level structure the predictor estimators or the bit-level MCV found. It is worth investigating.

### 4.2 Quantisation artefacts

Several values recur across unrelated runs and unrelated sources, to six decimal places:

**Non-IID track:** `6.638399`, `6.638405`, `7.353758`, `5.306249`, `4.804749`, `3.779874`, `2.421182`.

**IID track:** `7.881334`, `7.878561`, `7.878907`, `7.872686`, `7.869585`, `7.874756`, `7.885156`, `7.885504`.

These are the estimator reporting at finite precision on slices whose histograms are close to preferred shapes. The estimator returns a value rounded to those shapes. The repeats are a property of the tool, not of the source. They should not be counted as separate observations, and a difference of a few units in the sixth decimal should not be interpreted as a real difference in the source.

The tool rounds; the source does not.

### 4.3 What the spread means

The spread (maximum minus minimum over the 100 slices) is the width of the estimator's distribution on slices of that size. A narrow spread means the estimator is concentrated; a wide spread means it has a long tail on one side or the other.

On 1 MB slices:
- Non-IID spread: ~1.37 for `/dev/urandom`, ~0.85 for a well-behaved source, ~3.3 for the polling predecessor.
- IID spread: ~0.03 for `/dev/urandom`, comparable for a well-behaved source.

The spread is informative. A source whose spread is *wider* than `/dev/urandom`'s on the same track is showing slice-to-slice variation that uniform data does not show. The polling predecessor's 3.3-bit spread on 9 slices is the signature of a source that is sometimes good and sometimes collapsing.

### 4.4 Which number to report

Report the typical value, the maximum, the minimum, and the spread, on both tracks if both were run. A single number is not a measurement; the shape of the 100-slice distribution is.

If forced to choose one number, report the minimum. The minimum is the bound that a conservative reader should use, and its relation to the baseline floor is what determines whether the source is distinguishable from uniform.

---

## 5. Slice Size and Slice Count

### 5.1 How slice size affects the envelope

The envelope is a function of slice size because the estimators' finite-sample biases are functions of the number of samples. On larger slices, the bias shrinks and the envelope narrows.

| Slice size | Non-IID typical | Non-IID max | IID typical | IID max |
|---|---|---|---|---|
| 1 MB | ~7.10 | 7.486 | ~7.88 | ~7.89 |
| 10 MB | ~7.47 | ~7.54 | ~7.98 | ~7.99 |
| 100 MB | ~7.49 | ~7.55 | ~7.998 | ~7.999 |

The non-IID ceiling rises slowly because the estimator's own quantisation floor dominates at short slices. The IID ceiling rises as `O(1/√n)` toward 8.0.

The consequence for reporting: **the slice size must be stated with the number.** A "typical min-entropy of 7.47" means one thing at 1 MB slices (the estimator's ceiling, so no information about the source) and another thing at 10 MB slices (a real measurement).

### 5.2 How slice count affects the envelope

The slice count determines the precision of the reported *shape*. With 10 slices, the maximum and minimum are unreliable estimates of the tail. With 100 slices, they are usable. With 1000 slices, they are precise but expensive.

The typical value converges quickly: 30 slices are enough to estimate it to within a few hundredths of a bit. The maximum and minimum converge more slowly, and their relation to the baseline requires a comparable count on the baseline.

The practical recommendation: **100 slices is the minimum for a usable maximum and a rough shape.** Fewer slices cannot characterise the tail. More slices mostly repeat the same envelope.

### 5.3 Choosing slice size and count

The choice depends on what the measurement is for.

**Detecting collapse.** 1 MB slices, 100 count. The non-IID envelope is widest here, so a collapsing source is easiest to distinguish from uniform. A source whose minimum is below 5.0 on this track is collapsing.

**Discriminating between good sources.** 100 MB slices, 100 count. The IID envelope is narrow enough here that a defect of a few hundredths of a bit becomes visible. This is where the estimator has the most discriminating power, and where the cost (hours per configuration) is highest.

**Routine screening.** 1 MB slices, 30 count. The typical converges quickly; the shape is rough but usable. This is the right choice for a quick check.

**Publishing a result.** 1 MB slices, 100 count, on both tracks, with a matched `/dev/urandom` baseline. This is the minimum disclosure for a claim about a source's min-entropy.

### 5.4 The cost

The non-IID estimator on 1 MB slices takes about 11 seconds per slice on a single core. On 100 slices, that is roughly 18 minutes single-threaded, or 3 minutes with 6 parallel jobs. The `t-min-entropy` harness parallelises across slices and pins each child to one OpenMP thread, so wall-clock time scales with the number of jobs.

The full SP 800-90B restart structure (1000 restarts × 1000 samples) is on the order of three hours per configuration on a single machine, independent of the source. It is the only path to a worst-case bound rather than a steady-state bound, and it is not run by default.

---

## 6. When to Switch Tracks

### 6.1 Start with non-IID

The non-IID estimator is the conservative bound. It is the one that holds under adversarial interpretation. It is the right instrument to start with, and for many purposes it is the only one needed.

A source whose non-IID envelope is clearly above the baseline floor on all slices is not collapsing. That is often enough.

### 6.2 Switch to IID when the non-IID track saturates

The non-IID track saturates at ~7.47 on 1 MB slices. A source whose typical is at that value has not been measured; the estimator has been. To get a number that can discriminate between two good sources, switch to the IID track.

The IID track requires the source to pass the IID gate. If the gate refuses on any slice, the source is not IID at the measured resolution and the IID number is not meaningful. In that case, either increase slice length (the gate is more permissive on longer slices) or accept that the non-IID bound is the only bound available.

### 6.3 What the IID track can and cannot say

The IID track can say: "At the measured resolution, this source's byte-level output is statistically indistinguishable from IID." It cannot say: "This source is IID." It cannot say: "This source is cryptographically secure." It cannot say: "This source has a true min-entropy of 7.88 bits per byte."

The last is the most common misreading. The number 7.88 is the estimator's ceiling on 1 MB slices; a source at the ceiling has been saturated, not measured. The correct reading is "the tool cannot resolve a difference between this source and uniform at this resolution."

### 6.4 The IID gate on a chaotic source

A chaotic source (a hardware entropy source, a scheduler-jitter source like speedy64) will not pass the IID gate. The gate is not meant for such sources. Running `ea_iid` on a chaotic source produces a refusal, not a number, and the refusal is informative: it confirms that the source is not IID and that the IID assumption does not hold.

For chaotic sources, the non-IID track is the only track. Its saturation is the limit of what the instrument can say.

---

## 7. Interpreting a Source

### 7.1 Collapsing

A source is collapsing if any of the following hold:

- **Bitstring drop.** Any slice reports `H_bitstring` below ~0.5 with `H_orig` high. This is bit-level structure the predictor estimators found and byte-level MCV did not. The signature is a source whose byte histogram looks fine but whose bit-to-bit dependencies are not.
- **Low non-IID minimum.** The minimum `min_bound` over 100 slices is below ~5.0. This is outside the `/dev/urandom` envelope and is a real signal.
- **Gate refusal on a source expected to be IID.** If the IID gate refuses on a source that was expected to pass, the source has structure the gate caught. If the source was not expected to be IID, the refusal is expected and not a defect.
- **Streaming statistical rejection.** The streaming tests (PractRand, NIST STS) reject the same stream. Min-entropy and statistical pass/fail are orthogonal, but a source that fails both is not a source.

### 7.2 At the tool's ceiling

A source is at the tool's ceiling if:

- The typical non-IID `min_bound` is above ~7.4 and the maximum is at ~7.5.
- The typical IID `min_bound` is above ~7.85 and the maximum is at ~7.89.
- The spread is narrow on both tracks (max − min < 1.0 non-IID, < 0.05 IID).
- The IID gate passes on every slice.

At the ceiling, the tool has no more to say at that slice size. The correct conclusion is not "this source has a min-entropy of 7.88" but "the tool cannot distinguish this source from uniform at this resolution." Further work at this slice size will not produce a better number. The options are:

- **Increase slice length.** At 100 MB slices, the IID ceiling rises to ~7.998, and a defect of a few hundredths becomes visible.
- **Switch to a pooled bias bound.** Pool all slices, compute the maximum byte-histogram deviation `ε`, and report `−log₂(1/256 + ε)`. This converges toward 8.0 on uniform data and gives a real number for a high-quality source, which neither estimator can do at saturation. It is a different measurement with different guarantees, and its results are not directly comparable to the SP 800-90B numbers.
- **Switch to structural tests.** PractRand and TestU01 Crush detect linearity, lattice structure, and correlation that min-entropy estimation is not designed to catch.
- **Run the full restart structure.** The SP 800-90B restart structure (1000 × 1000) converts the reported bounds from steady-state to worst-case. This is the only path to a bound that holds under restart.

### 7.3 Indistinguishable from uniform

A source is indistinguishable from uniform at the measured resolution if:

- Its envelope overlaps `/dev/urandom`'s on the typical and the maximum, on both tracks.
- Its minimum is above the `/dev/urandom` floor on both tracks.
- The IID gate passes on every slice.

This is the strongest claim the tool can support. It is **not** a claim that the source is cryptographically secure. It is **not** a claim about unpredictability to an adversary. It is a claim that the estimators cannot see a difference between this source and uniform on the slices measured, at the resolution measured.

The claim is narrow, and it is exactly the claim that the measurements support. Broader claims require broader instruments.

---

## 8. What the Tool Cannot Do

- **It cannot distinguish two good sources.** A source at the ceiling and a source above the ceiling produce the same number. To distinguish them, increase slice length or switch to a different instrument.
- **It cannot give a true min-entropy.** It gives a conservative lower bound under the estimator's assumptions. The true min-entropy of a real source is not known; the estimate is what we have.
- **It cannot prove IIDness.** The IID gate is a filter. Passing it is necessary but not sufficient.
- **It cannot replace statistical tests.** A source can pass min-entropy and fail PractRand; a source can pass PractRand and have a low non-IID bound. Run both.
- **It cannot assess cryptographic security.** Min-entropy is a statistical property. Unpredictability against a co-resident adversary is a different property, measured by different means. See Document II §7.
- **It cannot give a worst-case bound from steady-state runs.** The restart structure is the only path to a worst-case number, and it is not run by default.
- **It cannot tell you whether your source is "good."** It can tell you whether the estimators see a difference between your source and uniform at the measured resolution. That is a different question.

---

## 9. Worked Example: QXO64

### 9.1 The source

`qxo64` is a table-based deterministic PRNG documented in Document I §5.3. It reads a 2 MiB seed and produces a stream of 64-bit words. It is not cryptographic. It passes most standard statistical tests but exhibits a detectable bias in the NIST *Longest Run of Ones* test.

The question for this section is not whether `qxo64` is a good generator. The question is what the SP 800-90B estimators can say about it.

### 9.2 The measurement

One hundred 1 MB slices, seed from a trusted chaotic source, both tracks, with `/dev/urandom` controls on the same pipeline.

| Track | qxo64 typical | qxo64 range | urandom typical | urandom range |
|---|---|---|---|---|
| `ea_non_iid` | ~7.1 | 6.638 – 7.28 | ~7.10 | 6.116 – 7.486 |
| `ea_iid` | ~7.88 | 7.855 – 7.894 | ~7.88 | 7.864 – 7.887 |

### 9.3 Reading the non-IID result

The non-IID track saturates at ~7.47 on 1 MB slices. `qxo64`'s typical of ~7.1 sits inside the `/dev/urandom` envelope; the apparent deficit is the estimator's low tail, not a property of the filter. The non-IID track cannot distinguish `qxo64` from uniform at this slice size and slice count.

The one thing the non-IID track *can* say is that `qxo64` is not collapsing: its minimum is above the `/dev/urandom` floor (6.638 > 6.116) and its spread is narrower than `/dev/urandom`'s (0.64 < 1.37). A collapsing source would show a low tail extending well below the baseline floor.

### 9.4 Reading the IID result

The IID track has headroom to ~7.88 on 1 MB slices, and `qxo64` sits at its ceiling. The `qxo64` and `/dev/urandom` distributions are statistically identical: mean difference 0.002 bits, ranges overlapping, shared quantised values across the two datasets. The IID gate passed on every slice.

`qxo64`'s byte-level output is indistinguishable from uniform at 1 MB resolution by the SP 800-90B IID estimators.

### 9.5 What this does and does not support

**Does support:** `qxo64` is at the tool's ceiling on both tracks at 1 MB resolution. The estimators see no exploitable structure in `qxo64`'s output at this slice size and slice count.

**Does not support:** that `qxo64` is cryptographically secure. That `qxo64` is better than `/dev/urandom`. That `qxo64` is IID; the tool's non-rejection is not proof.

**Where a real defect would show:** a source bias of a few hundredths of a bit would be invisible on 1 MB slices but visible on 100 MB slices, where the IID ceiling rises to ~7.998. If `qxo64` stays within ~0.005 of `/dev/urandom` at 100 MB, the filter is as good as this instrument can resolve. If it does not, the gap is the first measurable defect the filter has shown.

Note that the known *Longest Run of Ones* bias in `qxo64` does not show up here. That is because the bias is a structural property detected by a specific statistical test, not a min-entropy defect. The two instruments measure different things. A source can have a structural bias and still be at the min-entropy ceiling; the converse is also true. This is the orthogonality of statistical quality and min-entropy, made concrete.

---

## 10. Practical Recipe

### 10.1 The six steps

```bash
# 1. Generate a stream long enough for the slice size you intend to use.
./your-generator | head -c 100000000 > stream.bin

# 2. Slice it.
split -b 1000000 stream.bin slice_

# 3. Run the non-IID estimators on each slice.
for f in slice_*; do ea_non_iid -i -a "$f" 8; done

# 4. If the typical is at the non-IID ceiling, re-run with ea_iid.
for f in slice_*; do ea_iid -i -a "$f" 8; done

# 5. Run the same pipeline on /dev/urandom as a control, on whichever
#    track you used for the source.
head -c 100000000 /dev/urandom > urandom.bin
split -b 1000000 urandom.bin uslice_
for f in uslice_*; do ea_non_iid -i -a "$f" 8; done
# (and ea_iid if applicable)

# 6. Compare envelopes. If your source's minimum is below the urandom
#    floor on either track, increase slice length before drawing
#    conclusions. If your source's typical is at the urandom ceiling on
#    both tracks, the tool cannot distinguish it from uniform at this
#    resolution; switch to a pooled bias bound or to structural tests.
```

### 10.2 The `t-min-entropy` harness

The `t-min-entropy` tool (Document I §6.3) automates steps 3–5. It reads slices from stdin, writes them to disk, invokes the helper (or `ea_iid` via `--tool`), parses the output, and reports min/max/mean/spread. It parallelises across slices via rayon, with each child pinned to one OpenMP thread.

```bash
# 100 slices of 1 MB, non-IID, 8 parallel jobs
./your-generator | t-min-entropy -n 100 -s 1048576 -b 8 -j 8 --tool ea_non_iid

# Same, with the IID estimator
./your-generator | t-min-entropy -n 100 -s 1048576 -b 8 -j 8 --tool ea_iid
```

The harness writes a `results.csv` with one row per slice and a `run.log` with the raw helper output. The summary printed to stdout is the envelope.

### 10.3 Reporting template

For a source assessed with 100 slices of 1 MB, on both tracks, with a matched `/dev/urandom` baseline:

```
Source: <name>
Slice size: 1 MB
Slice count: 100
Assessor: <machine, OS, compiler flags for ea_non_iid>

Non-IID track:
  typical:   7.12
  maximum:   7.45
  minimum:   6.64
  spread:    0.81
  /dev/urandom baseline (same assessor, same slice size, same count):
    typical:   7.10
    maximum:   7.49
    minimum:   6.12
    spread:    1.37

IID track:
  typical:   7.88
  maximum:   7.89
  minimum:   7.86
  spread:    0.03
  /dev/urandom baseline:
    typical:   7.88
    maximum:   7.89
    minimum:   7.86
    spread:    0.03
  IID gate: passed on all 100 slices

Conclusion: <source> is indistinguishable from uniform at 1 MB resolution
on both tracks by the SP 800-90B estimators. The non-IID minimum is above
the baseline floor; the IID gate passes on all slices. The estimators cannot
resolve a difference between this source and /dev/urandom at this slice
size and slice count.
```

A single number is not a measurement. The shape of the 100-slice distribution, on both tracks, relative to the baseline, is the measurement.

---

## 11. Conclusion

The claim of this paper is that the dominant uncertainty in practical min-entropy measurement at slice scale is the estimator, not the source. The argument is developed from measured baselines: `/dev/urandom` through the same pipeline as every other source in this suite, on the same assessor, at the same slice size and slice count. The non-IID envelope is wide (typical ~7.10, max 7.486, min 6.116 on 1 MB slices); the IID envelope is narrow (typical ~7.88, spread ~0.03 on 1 MB slices).

The practical consequences are:

- A baseline is mandatory. No number should be reported without one.
- The envelope must be reported, not a single number.
- Slice size and count are part of the measurement.
- "At the ceiling" and "7.88 bits per byte" are different conclusions.
- The tool's discriminating power is real where the source is genuinely broken, and its resolution is limited where the source is good.

The paper does not propose new estimators. It proposes a discipline for using the existing ones. The discipline is not a substitute for statistical tests, structural tests, or cryptographic analysis. It is what makes the min-entropy number honest.

---

## Appendix A: The `ea_non_iid` Build

The NIST SP 800-90B reference C++ implementation is the authoritative source of the estimators used in this paper. It is built against:

- `libjsoncpp-dev`
- `libdivsufsort-dev`
- `libssl-dev`
- `libmpfr-dev`
- OpenMP

On Debian or Ubuntu:

```bash
sudo apt install libjsoncpp-dev libdivsufsort-dev libssl-dev libmpfr-dev
git clone https://github.com/usnistgov/SP800-90B_EntropyAssessment.git
cd SP800-90B_EntropyAssessment/cpp
make
```

The binaries `ea_non_iid`, `ea_iid`, and `ea_restart` are produced in the `cpp/` directory. They are the helpers invoked by `t-min-entropy`.

## Appendix B: Helper Invocation

```
ea_non_iid -i -a <slice> 8
```

- `-i` — non-IID track (the alternative is `-c` for the conditioned sequential dataset).
- `-a` — use all read bits for the bitstring estimate (the alternative is `-t` to truncate to 1,000,000 bits).
- `<slice>` — the file to assess.
- `8` — bits per symbol (byte symbols).

The output includes `H_original`, `H_bitstring`, and `min(H_original, 8 × H_bitstring)`, each in bits per symbol. The `t-min-entropy` harness parses these three values from the helper's stdout.

## Appendix C: Relationship to Document II

Document II §4.9 gives the `/dev/urandom` baseline for the non-IID track and discusses its implications for the speedy64 numbers. The present document develops the argument in full. The reader who is interested in the measurement methodology should read the present document; the reader who is interested in the speedy64 results should read Document II §4 and refer back to the present document for the interpretation of the envelope.

The two documents are complementary. Document II reports numbers for a specific source; Document III reports the discipline for reading any source's numbers.
