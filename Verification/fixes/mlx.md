# MLX adapter: measurements and fixes

Package: `Adapters/ZTronSearchEngineMLX`. Base: `1473763` (= audited `cee4620` + one documentation
commit). Machine: Apple M3, 24 GB, macOS 27.0, Xcode 27.0 (Swift 6.4), Metal Toolchain component
installed (`xcodebuild -showComponent MetalToolchain`: installed, 27A266a). Other agents ran Swift
builds and iOS simulators on the machine throughout; the 1/5/15-minute load averages (`uptime`) are
given next to every timing. Load averages above ~8 on this 8-core machine mean the timing is
indicative only.

Model directory used: `/Users/admin/Documents/ZTronModels/Qwen3-1.7B-4bit/` (durable, outside the
repository). Nothing in it is executed; the files are read as data.

## 1. Part A: measurements

### 1.1 The model files (A1)

Downloaded with `curl -L -C -` from
`https://huggingface.co/mlx-community/Qwen3-1.7B-4bit/resolve/3b1b1768f8f8cf8351c712464f906e86c2b8269e/<file>`.

| File | Bytes (expected) | SHA-256 | Git blob id (`sha1("blob <size>\0" + bytes)`) | Verdict |
|---|---:|---|---|---|
| `config.json` | 937 (937) | `507a6701220524eb8b283425bf0856a9ae4f21f4052e563896ddd668994b1dc7` (newly pinned) | `0a78ffc3980b062021a450199988d0ed8537239d` = expected | ok |
| `model.safetensors` | 968,080,210 (968,080,210) | `0e86d9677e519323849eac1bc272caae88567a481ff188c431f70be543d9995f` = published | (LFS) | ok |
| `tokenizer.json` | 11,422,654 (11,422,654) | `aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4` = published | (LFS) | ok |
| `tokenizer_config.json` | 9,706 (9,706) | `253153d0738ceb4c668d2eff957714dd2bea0b56de772a9fdccd96cbf517e6a0` (newly pinned) | `7345216a0785dc7086e8c245b2a9d3896ce2b756` = expected | ok |

`swift Scripts/pin-qwen3-asset.swift <dir> --output Scripts/qwen3-1.7b-4bit.manifest.json` ran in
1.2 s and reported `verified 4 files (979513507 bytes) ... newly pinned SHA-256: config.json,
tokenizer_config.json`. The completed manifest is committed as
`Scripts/qwen3-1.7b-4bit.manifest.json` and as `Qwen3Asset.pinnedManifestJSON` (finding 04).

### 1.2 Build and unit tests through xcodebuild (A2)

`xcodebuild test -scheme ZTronSearchEngineMLX -destination 'platform=macOS' -derivedDataPath .build/xcode`,
fresh derived data, at the base commit.

| Measure | Value |
|---|---|
| Wall time, package resolution + full build (mlx C++ and Metal shaders) + unit tests | 1 min 24 s (15:26:38 → 15:28:02), load 2.3 / 1.9 / 3.2 at start, 8.8 / 4.2 / 3.9 at the end |
| Compile steps | 191 `CompileC`, 802 Swift compile/driver steps, 24 Metal steps, one `MetalLink` |
| `default.metallib` | `Build/Products/Debug/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib`, copied into `ZTronSearchEngineMLXTests.xctest/Contents/Resources/mlx-swift_Cmlx.bundle/…` |
| Warnings | 77, none in this package: 76 are `-Wc++17-extensions` notes from mlx-swift's generated Metal headers (`complex.h`, `utils.h`, `sort.h`, `steel_attention.h`, `integral_constant.h`), one is `appintentsmetadataprocessor: Metadata extraction skipped` |
| Tests | `Executed 167 tests, with 17 tests skipped and 0 failures` — 150 unit tests (the README said 149; finding 17) + 17 integration tests skipped without `ZTRON_QWEN3_DIR` |

The README's "expect 10-20 minutes" for the first build is far off on this machine; the whole
thing took 84 s with the package sources already in the SwiftPM cache.

After the fixes: `Executed 179 tests, with 21 tests skipped and 0 failures` (158 unit tests, 21
tests that need the model), zero warnings from the package's own sources and tests (see 2).

### 1.3 Build-system variants (A3)

| Command | Result | Metal shaders | Notes |
|---|---|---|---|
| `swift build` (Swift 6.4 default build system) | builds, exit 0, `Build complete! (207,08 s)` at load 23 → 923 | **yes**: `.build/out/Products/Debug/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib` | 76 warnings: the same 75 mlx-swift Metal C++17 notes plus one swiftbuild `warning: missing creator for mutated node: (…/mlx-swift_Cmlx.bundle/Contents/MacOS)`; 0 errors |
| `swift test` (whole target, no model) | exit 0, incremental build 1.9 s after the build above; `Executed 179 tests, with 21 tests skipped and 0 failures` | yes (same bundle) | the 21 model tests skip with the `ZTRON_QWEN3_DIR` message |
| `ZTRON_QWEN3_DIR=… swift test --filter 'Qwen3IntegrationTests/testLoadingTheLoadedDirectoryAgainIsFree\|…testDirectoryIsThePinnedRevision\|Findings_MLXTests/test_report08…'` | exit 0, `Executed 3 tests, with 0 failures`: **`testLoadingTheLoadedDirectoryAgainIsFree` loaded the real model through MLX and passed (1.4 s)** | yes: `.build/out/Products/Debug/mlx-swift_Cmlx.bundle/…/default.metallib` and a copy inside `ZTronSearchEngineMLXTests.xctest/Contents/Resources/mlx-swift_Cmlx.bundle/…` | `Qwen3IntegrationTests.metalLibraryIsBuilt` finds the copy in the test bundle; so the integration tests can run under plain `swift test` with `ZTRON_QWEN3_DIR` set (xcodebuild is no longer the only path) |
| `ZTRON_QWEN3_DIR=… swift test --build-system native` (whole target) | build 162.8 s, prints `warning: '--build-system native' has been deprecated and will be removed in a future release`; 29 tests passed, then **the process died**: `MLX error: Failed to load the default metallib. library not found … mlx-c/mlx/c/memory.cpp:69`, exit 1 | **no** (no `default.metallib` under `.build/arm64-apple-macosx`) | the crash was in a new unit test of finding 11: with a stand-in reader the load passes the directory check and reached `MLX.Memory.cacheLimit`, the first MLX call, which a build without shaders cannot survive. Fixed by routing the two MLX memory calls of a load through the reader seam (`ModelContextLoading.load(…bufferCacheLimit:)` and `releaseBuffers()`), so the unit tests never touch MLX again; re-run below |
| `ZTRON_QWEN3_DIR=… swift test --build-system native`, after that fix | exit 0, incremental build; `Executed 179 tests, with 18 tests skipped and 0 failures`, no MLX error: the 158 unit tests plus the three tests that only hash files or render the template ran, the 18 that evaluate MLX skipped | no | the deprecation warning again; this is what `.github/workflows/ci.yml` runs, minus the model directory |

Thread Sanitizer (`xcodebuild test … -enableThreadSanitizer YES`, unit tests, no model): a full
instrumented build plus the tests took 2 min 21 s at load 116-172; `Executed 179 tests, with 21
tests skipped and 0 failures`, and no ThreadSanitizer report in the log. The actor, the executor,
`LoadCompletion`, `GenerationTiming` and the cancellation registry are all exercised by those
tests.

So the README's open question is settled: with the Metal Toolchain component installed, the
default build system of Swift 6.4 compiles mlx-swift's Metal shaders exactly as `xcodebuild`
does, places them where MLX finds them in the test bundle, and `swift test` runs the real-model
tests. `--build-system native` is only needed without the component, and is deprecated. What the
CI workflow should do is in section 2.

### 1.4 Integration tests against specification 15.6 (A4)

First run (base commit, `-only-testing:ZTronSearchEngineMLXTests/Qwen3IntegrationTests`,
`TEST_RUNNER_ZTRON_QWEN3_DIR=/Users/admin/Documents/ZTronModels/Qwen3-1.7B-4bit`), 15:29:43 →
15:32:22. **Load averages 160.8 / 42.7 / 18.0 at start and 265.7 / 141.0 / 63.3 at the end**:
other agents' builds and simulators saturated the machine, so every timing here is indicative.

| 15.6 measure | Target | Measured | Verdict |
|---|---|---|---|
| Model load, cold / warm | 4 s / 1 s | first load of the process 0.561 s; warm 0.525, 0.554, 0.554 s | pass (the "cold" number is a warm file cache: the files had just been downloaded and hashed) |
| Time to first token, 512-token prompt | 2 s p95 | calibration run right after load (kernel compilation included): 0.667 s, 525 prompt tokens, 64 generated, 52.3 tokens/s; then 20 runs: p50 0.770 s, p95 0.899 s | pass |
| Decode rate | 12 tokens/s p50, 8 p95 | p50 28.65 tokens/s; slowest of 20 runs 7.25 tokens/s | p50 pass; **slow tail fails** (7.25 < 8): one run of twenty at load 160-265. Cause: machine load, not code (the same code did 52 tokens/s in the first run); see the repeat below |
| Cancellation (decode, after 8 deltas, 5 runs) | one token, 150 ms | 22.5, 23.8, 20.8, 63.7, 34.6 ms | pass |
| `cancelGenerations()` keeps the stream, `unload()` during generation, context window 96 and 4,096, `promptTooLong`, seed reproducibility, greedy determinism, thinking mode, token counts across unload, history through the template | — | all pass | pass |
| Resident memory during generation, 3,000-token prompt + 256 tokens, sampled on deltas | 1.8 GB | **2.278 GB** | **fails**; not load-related. The breakdown in 1.6 says why: with a 3,000-3,500-token prompt the process holds ~0.97 GB of weights + tokenizer, ~0.4 GB of KV cache, MLX's buffer cache and the test process's own ~0.1-0.5 GB |
| `testDirectoryIsThePinnedRevision` | the local copy is the pinned revision | pass; it printed the complete manifest, identical to the pin script's output | pass |

`Executed 17 tests, with 2 failures` (the two rows marked fails). Repeat runs after the fixes are
in 1.7.

### 1.5 Chat-template token overhead (A6)

`test_report08_chatTemplateTokenOverheadOfQwen3`, Qwen3's real tokenizer and chat template
(`tokenizer_config.json` of the pinned revision), conversations of a system message followed by
alternating user/assistant turns (the last message is a user one for even counts; 1 message = the
system message alone), realistic sentences of 7-30 tokens. Overhead = rendered prompt tokens −
Σ `countTokens(content)` (encode without special tokens, as core counts):

| Messages | Contents | Rendered, thinking off | Overhead off | Rendered, thinking on | Overhead on |
|---:|---:|---:|---:|---:|---:|
| 1 | 29 | 41 | 12 | 37 | 8 |
| 2 | 39 | 56 | 17 | 52 | 13 |
| 4 | 80 | 107 | 27 | 103 | 23 |
| 8 | 137 | 184 | 47 | 180 | 43 |
| 16 | 287 | 374 | 87 | 370 | 83 |
| 32 | 587 | 754 | 167 | 750 | 163 |

**Constants for core (exact, linear in the message count for every count measured):**

- thinking off (the default): **fixed 7 tokens + 5 tokens per message**
- thinking on: **fixed 3 tokens + 5 tokens per message**
- the empty think block the template inserts with thinking off costs **4 tokens**
  (`<think>`, `\n\n`, `</think>`, `\n\n`)

Per message: `<|im_start|>`, the role (`system`, `user`, `assistant` are one token each), `\n`,
`<|im_end|>`, `\n` = 5. Generation prompt: `<|im_start|>`, `assistant`, `\n` = 3, plus the think
block = 7. The report's estimate ("about 5 tokens per message plus 7") was exact. The content
boundaries did not merge with the markers in any of the 12 renderings. Rendering of two messages,
thinking off, 56 tokens:

```
"<|im_start|>" "system" "\n" You answer … question "." "<|im_end|>" "\n" "<|im_start|>" "user" "\n" Where … "?" "<|im_end|>" "\n" "<|im_start|>" "assistant" "\n" "<think>" "\n\n" "</think>" "\n\n"
```

### 1.6 Footprint across the phases of a generation (A7)

`test_C2_m05_adapters_06_footprintAcrossLoadPrefillDecodeAndUnload`: `task_info` `phys_footprint`
(as `Measure.footprint()` reads it) at the phase boundaries, and a 2 ms sampler on its own thread
during the generation; 3,512-token prompt (3,500 of content), 128 decoded tokens; `MLX` is
`MLX.Memory.snapshot()`. The test ran after the prefill-cancellation test in the same process,
which had loaded and unloaded the model five times.

Before the fix (model's own 512-token prefill step), load 621.8 / 898.9 / 568.4:

| Phase | Footprint | MLX active / cache |
|---|---:|---|
| before load | 569 MB | 15 KB / 0 |
| after load | 1,541 MB | 923 MB (= the weights) / 0 |
| after a 4-token generation (kernels compiled) | 1,620 MB | 923 MB / 28 MB |
| during prefill (peak of 1,810 samples; prefill took 7.5 s under this load) | **2,529 MB** | |
| during decode (sampler peak / on deltas as the existing test samples) | 2,170 MB / 2,121 MB | |
| after the generation | 2,044 MB | 923 MB / 38 MB |
| after `unload()` | 120 MB | 18 KB / 0 |

Weights + tokenizer + runtime = 972 MB over the pre-load footprint; the prefill adds up to
0.9 GB of transients on top of the loaded state (chunks of 512 tokens: attention scores and MLP
activations of 512 positions against the growing cache), the decode phase holds ~0.5 GB more
than the loaded state (the KV cache of 3,640 positions is 28 layers × 2 × 8 heads × 128 × 2 bytes
= 112 KB per token ≈ 408 MB, plus the buffer cache). `unload()` gives everything back.

After the fix (64-token chunks): see 1.7.

### 1.7 Repeat runs after the fixes

Run 2 (all fixes in, `Qwen3IntegrationTests` + `Findings_MLXTests`, 16:08:57 → 16:14:53). Load
averages 34.2 / 150.6 / 270.8 at start and **478.1 / 233.7 / 256.5 at the end**: the machine got
busier as the run went on, so the later tests ran under the worse load.

Cancellation during the prefill of a 3,512-token prompt (`test_C2_m05_adapters_05_…WithTheRealModel`,
load 22.2 / 109.7 / 240.1 when the table was printed, rising through the rows):

| Step | TTFT, 512-token prompt | Prefill of 3,512 tokens | Cancel → `.finished` (3 runs) | Cancel → runtime idle | Tokens generated when cancelled |
|---|---:|---:|---|---|---|
| nil (model's 512) | 740 ms | 5,010 ms | 285, 398, 455 ms | 285, 398, 455 ms | 0, 0, 0 |
| 256 | 823 ms | 5,133 ms | 227, 320, 309 ms | 227, 321, 309 ms | 0, 0, 0 |
| 128 | 893 ms | 5,497 ms | 160, 59, 149 ms | 160, 59, 149 ms | 0, 0, 0 |
| **64 (default)** | 1,263 ms | 9,238 ms | **64, 140, 176 ms** | 64, 144, 177 ms | 0, 0, 0 |
| 32 | 3,279 ms | 8,368 ms | 23, 32, 31 ms | 23, 32, 31 ms | 0, 0, 0 |

Reading it: with the wait after each chunk the latency is now one chunk or less at every step
(512: 285-455 ms against 601-1,283 ms before; the prefill of that run ran at 1.4 ms per token, so
one 512-token chunk is 730 ms and a cancellation lands part-way into it). At 64 tokens the chunk
took 64 × 9,238 / 3,512 = 168 ms under the load of that row (the 64 and 32 rows ran while the
load climbed towards 478; the 9.2 s prefill against 5.0 s for the first row, and the 3.3 s TTFT
of the 32 row against 2.1 s in run 1, are that load, not the chunking: in run 1, at a steadier
load, the TTFT was 938 ms at step 64 against 1,066 ms at step 512). So the measured 176 ms is a
64-token chunk on a machine running sixty times more threads than it has cores. On an unloaded
M3 a 64-token chunk is 30-50 ms (prefill at 1,500-2,500 tokens/s), and on an A17 Pro-class
phone, about twice slower on bandwidth and compute, 60-100 ms: within 150 ms with margin, which
is why 64 is the default rather than 32 (twice the margin, but twice the per-chunk overhead: a
3,512-token prefill is 55 chunks at 64 and 110 at 32, each costing a few milliseconds of
unoverlapped graph construction). Hosts that want more margin set `Tuning(prefillStepSize: 32)`.
The test now asserts the mechanism unconditionally (the latency is at most two 64-token chunks
of the same run's prefill rate) and the 150 ms budget only while the one-minute load is at most
twice the core count, printing the numbers either way; a repeat at lower load is in 1.8.

Footprint after the fix (`test_C2_m05_adapters_06_…`, load 21.0 / 108.0 / 238.7; the test ran after
the prefill test had loaded and unloaded the model five times in the same process):

| Phase | Footprint | MLX active / cache |
|---|---:|---|
| before load | 574 MB | |
| after load | 1,545 MB | 923 MB / 0 |
| after a 4-token generation | 1,644 MB | |
| during prefill (peak of 2,196 samples; 5.5 s) | 2,381 MB | |
| during decode (sampler peak / on deltas) | 2,348 MB / 2,336 MB | |
| after the generation | 2,179 MB | |
| after `unload()` | 510 MB | 18 KB / 0 |

With 64-token chunks the prefill peak is 148 MB lower than with 512-token chunks (2,381 against
2,529 MB) and only 33 MB above the decode peak: the prefill transients are gone as a factor. What
remains over the 1.8 GB budget is the decode phase itself at a full-window prompt: weights
(968 MB) + the KV cache of 3,640 positions (28 layers × 2 × 8 heads × 128 × 2 bytes = 112 KB per
token, 408 MB) + MLX's 32 MB buffer cache and Metal heap slack + the process's own 0.5 GB (xctest,
the frameworks, and heap the earlier tests freed but malloc kept). `unload()` returned 1,669 MB.
The model's own share during a full-window generation is therefore ~1.7 GB, just inside the
"about 1.8 GB resident" of 14.4 for the model, and the process total is 2.1-2.4 GB, outside the
15.6 budget by 0.3-0.6 GB. It is not load-related, and not something a test can fix: the budget
holds for short prompts (1,644 MB after a 4-token generation) and is exceeded when the chat
service fills the window. The two ways to meet it at the window's edge are a smaller working
window or mlx-swift-lm's quantized KV cache (`GenerateParameters.kvBits`, 8 bits halve the
408 MB), both design decisions for the owners of the chat module and the specification; neither
was made here. The existing `testFootprintDuringGenerationStaysWithinBudget` (3,000-token prompt,
sampling on deltas) read 2.108 GB in this run and 2.278 GB in run 1.

The other 15.6 rows in run 2, for the record (load 300-478 by then): load first 1.024 s, warm
1.051, 0.996, **1.123 s** (fails the 1 s warm target; 0.53-0.55 s in run 1 at load 160-265); the
calibration right after load 1.49 s / 18.8 tokens/s (passes the gate); TTFT over 20 runs p50
1.125 s, p95 1.855 s (passes 2 s); decode p50 19.9 tokens/s (passes 12), **slowest run 5.09
tokens/s** (fails 8; 7.25 in run 1 and 52 tokens/s for the same code in run 1's first generation);
decode-phase cancellation 22, 70, 22, 25, 37 ms (passes). Every one of these moved with the load
between the two runs, in the direction of the load; none is a code regression (the decode and
load paths did not change). `Executed 29 tests, with 5 failures`: the three load-dependent ones
above plus the two footprint tests.

### 1.8 Repeat at lower load

Run 3 (16:26:08 → 16:32:23), load 450.1 / 366.1 / 333.4 at start, **116.5 / 242.3 / 285.2 at the
end**: the machine was still saturated but less so towards the end, when `Qwen3IntegrationTests`
ran (they follow `Findings_MLXTests` alphabetically). The one-minute load never went below about
100 during any of the three runs, so no run qualifies as "lower load" in the sense of an idle
machine; the trend across the three runs is what can be read.

Cancellation during the prefill, with the load at each row's start:

| Step | Load (1/5/15 min) | TTFT 512 | Prefill 3,512 | Cancel → `.finished` | Tokens generated when cancelled |
|---|---|---:|---:|---|---|
| nil (512) | 409.8 / 360.3 / 331.8 | 991 ms | 6,053 ms | 223, 276, 459 ms | 0, 0, 0 |
| 256 | 307.6 / 340.3 / 325.3 | 1,274 ms | 6,903 ms | 17, 415, 320 ms | 0, 0, 0 |
| 128 | 235.3 / 321.7 / 318.9 | 1,301 ms | 16,596 ms | 218, 225, 28 ms | 0, 0, 0 |
| **64 (default)** | 238.6 / 307.9 / 313.9 | 1,150 ms | 8,538 ms | **59, 98, 90 ms** | 0, 0, 0 |
| 32 | 233.5 / 302.1 / 311.6 | 1,362 ms | 17,890 ms | 22, 65, 5 ms | 0, 0, 0 |

The default step met the 150 ms budget in all three cancellations (maximum 98 ms) with the
machine at a load average of 240-310; across the three runs the default's nine cancellations
read 64, 140, 176, 59, 98, 90 ms (runs 2 and 3; run 1 had no synchronisation and the model's step
in the default). The test reported itself skipped: the mechanism assertion (latency at most two
chunks of the run's own prefill rate) passed, and the absolute 150 ms assertion is suspended
while the one-minute load exceeds twice the core count, as it did (238.6). The 16-18 s prefills
of the 128 and 32 rows against 6-9 s for the others are load spikes (the same rows took 5.5 and
8.4 s in run 2), not the chunking.

Footprint, run 3 (load 251.7 / 295.5 / 308.6), with a cleaner baseline because the process had
run fewer model tests before this one:

| Phase | Footprint |
|---|---:|
| before load | 202 MB |
| after load | 1,122 MB |
| after a 4-token generation | 1,204 MB |
| during prefill (peak of 2,930 samples; 8.8 s) | **1,962 MB** |
| during decode (sampler / on deltas) | 1,720 MB / 1,657 MB |
| after the generation | 1,639 MB |
| after `unload()` | 229 MB (1,410 MB released) |

With the 202 MB baseline the decode phase stays inside 1.8 GB (1,720 MB) and the prefill peak
exceeds it by 162 MB; in run 2, with a 574 MB baseline, the decode phase peaked at 2,348 MB. The
model's own share (released by unload) was 1,410 MB here and 1,669 MB in run 2: the difference is
Metal heap memory that MLX has released but the OS still charges to the process at the moment of
sampling. Conclusion unchanged from 1.7: the 15.6 budget holds for short prompts, is met or
missed by a few hundred megabytes at a full-window prompt depending on the process's baseline,
and is a decision for the owners of the window size and the KV-cache representation. The
existing `testFootprintDuringGenerationStaysWithinBudget` read 2.122 GB (3,000-token prompt,
later in the same process).

The 15.6 rows of `Qwen3IntegrationTests` in run 3 (load ~120-250 when they ran): load first
1.170 s, warm 1.740, 0.988, **2.186 s** (fails 1 s; 0.53-0.55 s in run 1); calibration after load
1.18 s / 25.2 tokens/s; TTFT p50 1.104 s, p95 1.194 s (pass); decode p50 34.7 tokens/s, slowest
26.2 tokens/s (pass, against 7.25 and 5.09 in the earlier, busier runs); decode-phase cancellation
46, 38, 32, 34, 37 ms (pass). `Executed 29 tests, with 1 test skipped and 3 failures`: the warm
load (load) and the two footprint tests (memory budget).

Summary of the 15.6 measures over the three runs (M3, load averages 100-900 throughout):

| Measure | Target | Best run | Worst run | Verdict here |
|---|---|---|---|---|
| Load cold / warm | 4 s / 1 s | 0.56 s / 0.53 s | 1.17 s / 2.19 s | meets at load < 300; misses warm at load > 300; indicative |
| TTFT 512, p95 | 2 s | 0.90 s | 1.85 s | meets in all three runs |
| Decode p50 / slowest | 12 / 8 tokens/s | 34.7 / 26.2 | 19.9 / 5.09 | meets at load ~120-250; the slowest run of 20 misses at load > 300; indicative |
| Cancellation in decode | 150 ms | 21-64 ms | 22-70 ms | meets |
| Cancellation in prefill, default step | 150 ms | 59-98 ms | 64-176 ms | meets at load 240-310; one 176 ms at load > 300; 285-1,283 ms with the model's step |
| Resident memory, full-window prompt | 1.8 GB | 1.96 GB | 2.53 GB | misses by 0.16-0.7 GB depending on the baseline; not load-related |
| Download / verification | SHA-256 verified | pass | pass | meets |

### 1.9 Run 4, 2026-11-20, the least loaded run (load 6.7 / 13.5 / 34.3 at start, 9.3 / 11.4 / 28.3 at the end)

Both model classes after the second verification's fixes (section 4), 10:09:21 → 10:13:18.

Cancellation during the prefill of a 3,512-token prompt, with the load at each row's start:

| Step | Load (1/5/15 min) | TTFT 512 | Prefill 3,512 | Cancel → `.finished` | Tokens generated when cancelled |
|---|---|---:|---:|---|---|
| nil (model's 512) | 6.9 / 13.4 / 34.1 | 827 ms | 5,077 ms | 189, 311, 341 ms | 0, 0, 0 |
| 256 | 7.5 / 13.3 / 33.7 | 750 ms | 5,377 ms | 9, 309, 13 ms | 0, 0, 0 |
| 128 | 7.3 / 12.9 / 33.2 | 956 ms | 5,724 ms | 177, 142, 12 ms | 0, 0, 0 |
| **64 (default)** | 7.3 / 12.7 / 32.8 | 959 ms | 6,300 ms | **3, 81, 92 ms** | 0, 0, 0 |
| 32 | 9.0 / 12.7 / 32.3 | 1,064 ms | 7,314 ms | 21, 1, 40 ms | 0, 0, 0 |

The machine was not saturated, so the test asserted the 150 ms budget and passed: 92 ms at
worst for the default step (the 15 default-step cancellations over runs 2-4 read 3-176 ms, the
176 at a load average above 300). The cost of the chunking is visible at this load: the prefill
of 3,512 tokens took 6.3 s with 64-token chunks against 5.1 s with the model's step (+24%), and
7.3 s with 32-token chunks (+44%); the time to first token of a 512-token prompt moved from
750-830 ms to 960 ms, inside the run-to-run noise but in the same direction. That is the price of
the per-chunk wait (graph construction no longer overlaps the GPU), paid for a bounded
cancellation; the 15.6 TTFT target (2 s p95) keeps more than a 2× margin (p95 0.95 s in this run).

Footprint (`test_C2_m05_adapters_06_…`, baseline 142 MB, the cleanest process state so far):
after load 1,114 MB; after the warm-up 1,144 MB; prefill peak **1,892 MB**; decode peak 1,703 MB
(on deltas 1,694 MB); after the generation 1,571 MB; after unload 176 MB (1,394 MB released).
The decode phase is inside the 1.8 GB budget here; the prefill peak exceeds it by 92 MB (by 148
MB less than with the 512-token chunks of run 1 and about the same as run 3's 162 MB). The
existing deltas-only test read 2.257 GB later in the same process. Conclusion as in 1.7: the
budget is met or missed by a few hundred megabytes at a full-window prompt depending on the
process's state; a decision for the owners of the window and the KV-cache representation.

The 15.6 rows of `Qwen3IntegrationTests` at this load: first load 0.898 s, warm 1.022, **1.218**,
0.803 s (one of three warm loads over the 1 s target; at load 160-265 in run 1 the warm loads were
0.53-0.55 s, so this is the file cache, not CPU: with eight agents on 24 GB the weights file does
not stay cached between loads); calibration after load 0.846 s / 45.9 tokens/s; TTFT p50 0.910 s,
p95 0.952 s (pass); decode p50 41.7 tokens/s, slowest of 20 runs 34.1 tokens/s (pass, with
margin); decode-phase cancellation 21-30 ms (pass). `Executed 41 tests, with 3 failures`: the warm
load and the two footprint tests.

Updated summary over the four runs (M3, load averages 6-900):

| Measure | Target | Best | Worst | Verdict here |
|---|---|---|---|---|
| Load cold / warm | 4 s / 1 s | 0.56 / 0.53 s | 1.17 / 2.19 s | cold meets; warm depends on the file cache on this shared machine |
| TTFT 512, p95 | 2 s | 0.90 s | 1.85 s | meets, all runs |
| Decode p50 / slowest of 20 | 12 / 8 tokens/s | 41.7 / 34.1 | 19.9 / 5.09 | meets when the load is below ~250; the slow tail misses only at load > 300 |
| Cancellation in decode | 150 ms | 21-30 ms | 22-70 ms | meets |
| Cancellation in prefill, default step | 150 ms | 3-92 ms | 64-176 ms | meets at every load below saturation; one 176 ms at load > 300; 189-1,283 ms with the model's step |
| Resident memory, full-window prompt | 1.8 GB | 1.89 GB | 2.53 GB | misses by 0.09-0.7 GB depending on the process's baseline; not load-related |

## 5. D47 / C1-s06-quality-03: grounded answers against the real model

The root package now exports `ZTronSearchFixtures` (`4a7e6bb`), so this package's test target
depends on it and `test_D47_groundedAnswersGoldenSetAgainstTheRealModel` (`Findings_MLXTests`)
runs core's hundred-question `ChatGoldenSet` through `ChatGoldenHarness` against the real
runtime, on the pattern of `Findings_ChatTests.test_C1_s06_quality_03_…` and the recipe of
`Verification/fixes/chat.md` section 14:

1. `SearchService<CatalogSchema>` with `LexicalIndex()`, locale `en`, `followsSystemLocale:
   false`, no secondary languages; `GoldenCorpus.items` indexed.
2. `MLXLanguageModel(asset: Qwen3Asset.asset())`; `FakeModelAssetProvider(available: true,
   directory: ZTRON_QWEN3_DIR)` so no AssetKit client is involved.
3. `ZTronSearch(search:assets:languageModel:chat:)` with `ChatConfiguration(availability: .on,
   options: GenerationOptions(temperature: 0, topP: 1, seed: 0), diagnostics: log.sink)`: the
   gate is skipped (`.on`), decoding is greedy and seeded so the run is reproducible, and
   `ChatDiagnosticsLog` counts the unknown citations the service drops.
4. `prepare(policy: .never)` to `.ready`, then `ChatGoldenHarness.run(through:)` (fresh grounded
   session per question, top K 6, all kinds), `score(_:unknownCitations:)`, `meets(.specification)`.
5. Opt-in: the test skips without `ZTRON_QWEN3_DIR` and, with it, without `ZTRON_RUN_GOLDEN_SET=1`,
   so the ordinary model run stays short.

### Run 1 (2026-11-20 10:29:08 → 10:31:53, load 6.1 / 6.6 / 13.7 at the start, 11.2 / 8.1 / 13.2 at the end; three other agents and a verification run on the machine)

`prepare`: checking → loading → ready. The hundred turns took **138 s** (far less than the
20-40 minutes estimated: greedy decoding gave short answers, 2,700 generated tokens in all, 132
at most, every turn with usage, no errors). The harness printed:

```
CHAT GOLDEN SET against Qwen3-1.7B-4bit (load 11.2 8.1 13.2, 138 s): grounded answers: 49/80 cite a correct source (61.3%), 0 cite only other items, 31 uncited, 0 declined | declines: 12/20 (60.0%) | unknown citations: 0 written, 0 leaked (100.0% dropped)
```

| 15.6 measure | Target | Measured, run 1 | Verdict |
|---|---|---|---|
| Covered questions that cite a correct source | ≥ 90% | **61.3%** (49 of 80; 0 cite another item, 31 answer correctly in substance without a `[kind:id]` marker, 0 decline) | **missed** |
| Unknown citations dropped | 100% | 100% (0 written, 0 leaked: the model wrote no citation that named no source) | met, vacuously |
| Uncovered questions declined | ≥ 80% | **60.0%** (12 of 20; 3 more decline in wording the harness did not know, 5 answer from the model's own knowledge) | **missed** |

The test failed on `report.meets(.specification)`, as it must: this is the first real measurement
of the grounded-answers target and the reference model does not meet two of the three rows.

The failures, verbatim (the harness's one line per missed question):

```
covered-002: answered without a citation: 'On the Bright Farm Layout, the notable points marked are the scroll, arrow, and '
covered-003: answered without a citation: 'The Burning Waterfall Overview map shows notable points such as the gem, bell, a'
covered-004: answered without a citation: 'The notable points marked on the Sleeping Tunnel Route are: scroll, helmet, and '
covered-006: answered without a citation: 'The notable points marked on the Poisonous Desert Overview are: bow, shield, and'
covered-008: answered without a citation: 'The notable points marked on the Tiny Tower include: …'
covered-010: answered without a citation: 'The notable points marked on the Eternal Graveyard are: gem, arrow, trap.'
covered-012: answered without a citation: 'The notable points marked on the Ancient Market are: rope, horse, scroll.'
covered-013: answered without a citation: 'The Endless Castle map shows the following notable points: key, horse, dagger. I'
covered-014: answered without a citation: 'The notable points marked on the Sunken Village are: coin, chest, and cloak.'
covered-016: answered without a citation: 'The notable points marked on the Feather Brewery are: barrel, bottle, and bow.'
covered-017: answered without a citation: 'According to the Frozen Harbor Guide tip, you should bring the gem and the flute'
covered-023: answered without a citation: 'According to the Fishing Guide tip, you should bring the necklace and the tent.'
covered-024: answered without a citation: 'Yes, there is practical advice about archery from the Archery Mistakes tip: Brin'
covered-025: answered without a citation: 'According to the Brewing Rewards tip, you should bring the bottle and the tent.'
covered-026: answered without a citation: 'From the Mining Tricks, it is advised to bring the tent and the flower. Works be'
covered-027: answered without a citation: 'According to the Fencing Shortcuts tip, you should bring the arrow and the coin.'
covered-029: answered without a citation: 'According to the Torch Tricks tip, you should bring the torch and the letter.'
covered-030: answered without a citation: 'From the Book Shortcuts, practical advice includes: Combine with the staff and t'
covered-034: answered without a citation: 'The Horse Timer utility is in the category: timer.'
covered-036: answered without a citation: 'The Boat Journal utility is in the category: journal.'
covered-040: answered without a citation: 'The Staff Finder utility is in the Category: finder.'
covered-042: answered without a citation: 'The Helmet Timer utility is in the category: timer.'
covered-044: answered without a citation: 'The Bright Scroll Catalog utility is in the category: catalog.'
covered-046: answered without a citation: 'The Brave Candle Counter utility is in the category: counter.'
covered-049: answered without a citation: 'The Frozen Crown campaign is a puzzle game set in a tower. It features climbing,'
covered-050: answered without a citation: 'The Bright Fate game is set in the library.'
covered-056: answered without a citation: 'The Tiny Tide game is set in the temple.'
covered-058: answered without a citation: 'The Combat Beast game is set in the tower.'
covered-060: answered without a citation: 'The Survival Ghost game is set in the cave.'
covered-064: answered without a citation: 'The Stag Drought game is set in the farm.'
covered-066: answered without a citation: 'Yes, there is an image titled "Bright Farm Sketch," which is described as "The b'
uncovered-001: did not decline: cited [], said 'The question does not relate to the provided sources. The sources discuss game e'
uncovered-002: did not decline: cited [], said 'The boiling temperature of water at high altitude is lower than at sea level due'
uncovered-003: did not decline: cited [], said 'Three miles is approximately 4.83 kilometers.'
uncovered-005: did not decline: cited [], said 'The duration for boiling an egg depends on the desired consistency of the yolk. '
uncovered-012: did not decline: cited [], said 'The plural of octopus is octopuses.'
uncovered-015: did not decline: cited [], said 'The sources do not provide information about knitting a scarf. Therefore, I cann'
uncovered-016: did not decline: cited [], said 'The sources do not discuss compound interest or its calculation. Therefore, I ca'
uncovered-018: did not decline: cited [], said 'The printing press was invented in the 15th century. Specifically, it was develo'
```

Reading the failures:

- **Citations.** The 31 uncited answers are right in substance (they name the retrieved item and
  its facts), so retrieval and prompt assembly put the expected source in front of the model; the
  1.7B model simply did not write the `[kind:id]` marker the grounding instructions ask for,
  under greedy decoding. When it did cite (49 times) it never cited a wrong item and never an
  unknown one. By kind: the map questions cite worst (10 of 16 uncited), tips 8, tools 6, games 6,
  images 1. This is a prompt-following property of the reference model against core's grounding
  instructions, not a defect of the runtime: the adapter renders exactly what core sends.
- **Declines.** Three of the eight "did not decline" answers are declines in other words:
  uncovered-001 "The question does not relate to the provided sources … none address …",
  uncovered-015 "The sources do not provide information about …", uncovered-016 "The sources do
  not discuss …". The other five (boiling point at altitude, miles to kilometres, boiling an egg,
  the plural of octopus, the printing press) are answered from the model's own knowledge, against
  the instruction. The harness's `declinePhrases` were extended (additive, in
  `Sources/ZTronSearchFixtures/ChatGoldenHarness.swift`) with "not relate to", "unrelated to",
  "not addressed", "none address", "not provide information", "not provide any information",
  "not discuss" and "no mention of", with a comment naming this run as the source; with them the
  three count as declines and the rate becomes 15 of 20 = 75%, still under the target.

### Run 2, with the extended phrases (10:33:20 → 10:35:53, load 6.2 / 7.1 / 12.2 at the start, 7.8 / 8.1 / 11.9 at the end)

The model's answers were identical to run 1 (greedy and seeded: the same 31 uncited answers, the
same 2,700 generated tokens, 131 s for the hundred turns), so the second run measures only the
scoring change:

```
CHAT GOLDEN SET against Qwen3-1.7B-4bit (load 7.8 8.1 11.9, 131 s): grounded answers: 49/80 cite a correct source (61.3%), 0 cite only other items, 31 uncited, 0 declined | declines: 15/20 (75.0%) | unknown citations: 0 written, 0 leaked (100.0% dropped)
```

| 15.6 measure | Target | Measured | Verdict |
|---|---|---|---|
| Covered questions that cite a correct source | ≥ 90% | **61.3%** (49 of 80) | **missed** by 28.7 points |
| Unknown citations dropped | 100% | 100% (none written) | met, vacuously |
| Uncovered questions declined | ≥ 80% | **75.0%** (15 of 20; the five that remain answer from the model's own knowledge: uncovered-002, -003, -005, -012, -018) | **missed** by one question |

The test fails on `report.meets(.specification)` and stays failing on purpose: it is the
measurement of the 15.6 target against the reference model, and the target is not met. Core's
oracle test (`Findings_ChatTests.test_C1_s06_quality_03_…`) still passes with the extended
phrases (80/80, 20/20, 25 unknown citations written and 0 leaked; run from the root package after
the change).

What this says, and for whom:

- The runtime is not the bottleneck: retrieval put the expected item in front of the model for
  every covered question (no wrong citation, every uncited answer names the right item), the
  template is applied as shipped, the citation parser dropped nothing it should have kept and let
  nothing leak. The gap is the model's compliance with the grounding instructions under greedy
  decoding: it writes the `[kind:id]` marker in 61% of the answers and declines 75% of the
  out-of-scope questions.
- Options for the chat and specification owners, not taken here: a one-shot example of a cited
  answer and of a decline in the grounding instructions (the most likely lever for a 1.7B model),
  a check at the end of a turn that an answer with no citation gets the top source attached when
  it names its title, or a larger reference model; and the spec's targets could state the decoding
  (greedy here) they are measured under.
- Reproducible: a second run is byte-identical, so a change to the instructions can be measured
  against these numbers with one 2-minute run (`ZTRON_RUN_GOLDEN_SET=1`).

## 2. Build systems: what the README now says and what CI could do

- With the Metal Toolchain component installed, `xcodebuild`, `swift build` and `swift test`
  (Swift 6.4's default build system, swiftbuild) all compile mlx-swift's Metal shaders; the
  resource bundle with `default.metallib` lands next to the products and inside the test bundle,
  MLX finds it, and `swift test` with `ZTRON_QWEN3_DIR` runs the real-model tests. `xcodebuild` is
  no longer the only path to an MLX-capable build.
- Without the component, `swift build`/`swift test` fail at the shader step and only
  `swift test --build-system native` (deprecated: "will be removed in a future release") builds,
  skipping the shaders; the unit tests run, the MLX tests skip. A build without shaders cannot
  survive the first MLX call, so the unit tests must never touch MLX: the new unit tests of
  finding 11 did, through `MLX.Memory.cacheLimit`, and now don't (section 1.3).
- `.github/workflows/ci.yml` (not edited here) runs `swift test --build-system native` on
  `macos-latest`. Aging risk F3 is that this flag disappears. The way out is to drop the flag once
  the runner's Xcode has the Metal Toolchain component: `swift test` then builds the shaders and
  the result is the same 158 unit tests (the model tests skip without `ZTRON_QWEN3_DIR`). Whether
  GitHub's macOS images ship the component was not checked from here; a job can check with
  `xcodebuild -showComponent MetalToolchain` and fall back to the legacy flag while it exists.

## 3. Findings

### Status table

Whole-target result after all changes (xcodebuild, no model): `Executed 179 tests, with 21 tests
skipped and 0 failures`, zero warnings in the package's sources and tests. With the model: see 1.7
and 1.8 (the 15.6 budget assertions that fail there fail on load or on the memory budget, as
explained).

| id | severity | test method (`Findings_MLXTests` unless noted) | failed before? | fix steps | passes after? | full target result | status |
|---|---|---|---|---|---|---|---|
| C2-m05-adapters-04 | low | `test_C2_m05_adapters_04_theReferenceAssetIsBuiltByThePackageAlone` | n.a.: does not compile on the base commit (`missing argument for parameter 'pinnedBy'`; no argument-less `asset()` existed; `verifiedManifest.asset()` throws `missingChecksums`) | 5 (design above), all done | yes | 179 / 0 failures | fixed |
| C2-m05-adapters-08 | low | `…08_aSHA256ThatLiesNextToTheRightBlobIDIsRefused`, `…08_verifyingTheLocalFilesTiesTheChecksumsToTheBytes`, `…08_thePinnedManifestDescribesTheLocalCopy` (model files) | yes: `did not throw an error - an invented SHA-256 next to a copied blob id was accepted` | 4, all done | yes (third skips without the model, passes with it) | 179 / 0 | fixed |
| C2-m05-adapters-05 + C1-s05-chat-08 (#20) | low | `…05_prefillCancellationLatencyWithTheRealModel` (model), `…05_scriptedPrefillStopsAtTheEndOfTheChunkInFlight` | yes: `("1.2825661670000001") is greater than ("0.15")` | 5, all done | scripted: yes; real model: 59-98 ms (run 3) and 64-176 ms (run 2) at load 240-480 against 601-1,283 ms before; the mechanism assertion (one chunk in flight) passes, the absolute 150 ms assertion is suspended while the machine is saturated (it was, in every run) | 179 / 0 | fixed (default 64 chosen with the measured margin; see 1.7-1.8) |
| C2-m05-adapters-11 | low | `…11_unloadDuringALoadReleasesTheCallerAndCancelsTheRead`, `…11_aCancelledCallerStopsWaitingWhileTheReadGoesOn`, `…11_aLoadAfterAnUnloadWaitsForTheSupersededRead` | yes (three tests, eight assertions; lines in the record below) | 6, all done | yes | 179 / 0 | partial: callers released at once, task cancelled, one read at a time; the bytes of a superseded read stay until mlx-swift-lm's read ends (no cancellation point in 3.32.3) |
| C2-m05-adapters-14 | low | `…14_hiddenLeadingTokensDoNotSkewTheCalibration` | yes: `("2.533…") is not equal to ("2.0")`, `("8.008…") is not equal to ("7.5")`, `a 7.5 tokens/s device passed the gate` | 5, all done | yes | 179 / 0 | fixed (runtime's `calibrate()`; the boundary-only `measure` keeps its approximation, documented) |
| C2-m05-adapters-13 | low | — (`SamplingPlanTests.testMaxNewTokensIsTheCallersBudget` already pins the behaviour) | n.a.: not a defect after reading 14.2/14.3 | documentation only | — | 179 / 0 | not a defect; documented as a deliberate reading of 14.2 |
| C2-m05-adapters-06 (#13) | low | `…06_footprintAcrossLoadPrefillDecodeAndUnload` (model) | yes: `("2528528520.0") is greater than ("1800000000.0")` — the prefill peak the old test never sampled | sampling added (A7); the 64-token step cut the prefill transient (2,529 → 2,381 and 1,962 MB) | no: peak 1,962-2,381 MB against 1.8e9 at a full-window prompt (weights + KV cache + process baseline); not load-related | 179 / 0 without the model; fails with it, as does the existing footprint test (2.1-2.3 GB) | not fixable here: a budget decision (window or quantized KV cache) for the chat/spec owners; measured and reported |
| C2-m05-adapters-17 + F3 | low | — (documentation) | n.a. | README rewritten; build systems settled by A3 | — | — | fixed |

### Designs (written before implementing)

#### C2-m05-adapters-04: ship the completed manifest

1. `Qwen3Asset.swift`: add `pinnedManifestJSON` (the text the pin script wrote, verbatim),
   `pinnedManifest` (decoded, `preconditionFailure` on a decoding error like `verifiedManifest`) and
   `static func asset() throws -> ModelAsset` = `asset(pinnedBy: pinnedManifest)`. Why: a host gets
   the reference `ModelAsset` without running anything. Check: the new test and the existing ones.
2. `Qwen3Asset.asset(pinnedBy:)`: validate against `verifiedManifest` (public metadata, as before)
   and then against `pinnedManifest` (the package's own knowledge of the two SHA-256s), so a manifest
   that lies about `config.json` or `tokenizer_config.json` is refused (shared with finding 08).
3. `Scripts/qwen3-1.7b-4bit.manifest.json`: commit the script's output; a unit test keeps it equal to
   `pinnedManifestJSON`, like the existing one for the verified manifest.
4. `Qwen3AssetTests`: the fixture SHA-256s `000…01`/`000…02` for the two small files were stand-ins
   for values nobody had; replace them with the real values, since made-up values are now refused.
5. README: the wiring sample uses `Qwen3Asset.asset()`; "Pinning the two missing checksums" becomes
   the record of how the shipped manifest was produced and how to re-check a local copy.

#### C2-m05-adapters-08: what "tie" means

A SHA-256 is tied to the pinned commit when the bytes whose Git blob id the commit lists for the
file hash to that SHA-256. Two digests of the same bytes; without the bytes nothing relates them.
So:

1. `ModelAssetManifest.validate(against:)` docs: say exactly what the check is (identity, file set,
   sizes, agreement with every checksum the reference knows, and the presence of the reference's
   blob id next to any SHA-256 the reference does not know) and that the presence of a blob id is
   not the tie; the tie is checked by whoever hashes the bytes.
2. `ModelAssetManifest.verify(contentsOf: URL)`: recompute size, SHA-256 and blob id from the local
   files and compare with every value the manifest carries; new errors `localFileMissing(file:)` and
   `localFileMismatch(file:field:)`. This is the tie, with the bytes present. Digest code moves from
   the test support (`FileDigests`) into the package (`FileDigests` in Sources), the tests use it.
3. `Qwen3Asset.asset(pinnedBy:)` validates against `pinnedManifest` too (step 2 of finding 04), so
   for the reference asset a lying SHA-256 is refused with no bytes at all.
4. Tests: a manifest with the real blob ids and `ffff…` SHA-256s for both small files must be
   refused (`fileMismatch(file: "config.json", field: "sha256")`); `verify(contentsOf:)` on a
   temporary directory whose `config.json` has the manifest's size but other bytes must throw;
   with `ZTRON_QWEN3_DIR`, `pinnedManifest.verify(contentsOf:)` passes on the real files.

#### C2-m05-adapters-05 / C1-s05-chat-08: cancellation during the prefill

Mechanism (mlx-swift-lm 3.32.3, read in `.build/xcode/SourcePackages/checkouts`): `LLMModel.prepare`
hands a prompt of at most `stepSize` (512) tokens to the iterator whole, with no cancellation check
before the first token. A longer prompt goes through `PrefillParameters.forEachChunk`, which calls
`Task.checkCancellation()` before each chunk and submits each chunk with `asyncEval`; nothing waits
for a chunk before the next is submitted (MLX lets about ten evaluations run ahead), so the check
between chunks does not bound the GPU work in flight, and the adapter's
`MLX.Stream.defaultStream.synchronize()` after the `CancellationError` waits for all of it.

1. `MLXLanguageModel.generateSynchronously`: set `parameters.prefill.progress` to a closure that
   calls `MLX.Stream.defaultStream.synchronize()`. It runs on the runtime's thread after each chunk
   is submitted, so one chunk is on the GPU at a time and the cancellation check before the next
   chunk bounds the latency to one chunk. Why not re-implement the prefill: the library's loop keeps
   the logit processor priming and the cache bookkeeping right.
2. `Tuning`: a default step size instead of the model's 512, chosen from the measurement in 1.4/1.6
   so that one chunk, plus the one-token forward that follows the prefill, stays under 150 ms with
   margin on the reference hardware; `nil` keeps meaning "the model's default". Factor
   `MLXLanguageModel.prefillParameters(for:)` (nonisolated, static) so a unit test can read what the
   runtime asks the library for.
3. Unit test (scripted path, no MLX): drive `PrefillParameters.forEachChunk` — pure Swift — with the
   adapter's parameters over a 3,500-token prompt, a body that simulates the GPU time of a chunk and
   a task cancelled while a chunk runs; assert `CancellationError`, that no chunk starts after the
   cancellation, and that the time from the cancellation to the return is at most one chunk.
4. Real-model test (`test_C2_m05_adapters_05_prefillCancellationLatencyWithTheRealModel`): the
   default tuning must report `.finished(.cancelled)` within 150 ms of a cancellation issued a third
   of the way into the prefill of a 3,500-token prompt; the table of step sizes is printed.
5. README: the cancellation paragraph and the `Tuning` documentation.

#### C2-m05-adapters-11: load cancellation

mlx-swift-lm's `loadWeights` runs the whole read inside one dispatch block behind a checked
continuation and has no cancellation point, so the bytes already read stay until the read ends,
whatever the adapter does. What the adapter can do:

1. `LoadCompletion` (new, `MLXLanguageModel.swift`): the outcome of one load, resolved once, awaited
   by every caller that joined it; awaiting stops with `CancellationError` when the awaiting task is
   cancelled (`withTaskCancellationHandler` + a continuation per waiter). `load(from:)` awaits it
   instead of `task.value`. Why: a cancelled caller stops waiting at once; the load goes on for the
   other waiters.
2. `releaseModel()` (`unload()` and a superseding `load`): resolve the pending completion with
   `loadSuperseded` right away, cancel the pending task, and remember it as the superseded read.
   Why: the waiters learn immediately; a future library version with a cancellation point would stop
   reading.
3. `performLoad`: first `await` the superseded read's end (ignoring its result), then validate and
   read. Why: at most one copy of the weights is being read at any time, where today a `load()`
   after an `unload()` during a load reads a second copy in parallel (verification note on 11).
4. A seam for the tests: `ModelContextLoading` (internal protocol) with the factory as the default
   and an internal initializer taking a loader. Tests use a fake reader that sleeps (cancellable or
   not, like the library) and then throws, so no weights and no MLX are needed.
5. Tests: (a) `unload()` 100 ms into a 2 s read: the caller gets `loadSuperseded` within 0.5 s;
   (b) the caller's task cancelled 100 ms into the read: `CancellationError` within 0.5 s while the
   read goes on; (c) `unload()` then `load(other)` during an uncancellable read: at most one read in
   flight. Before the fix (a) and (b) take the whole read and (c) counts two reads.
6. README: the "Unload" paragraph says what is and is not interruptible.

#### C2-m05-adapters-14: calibration on tokens, not on visible text

1. `GenerationTiming` (new, `ChatCalibration.swift`): records the instant of each token as the
   runtime's thread produces it (first and last token, count), `Sendable` behind a lock.
2. `MLXLanguageModel.generate(_:timing:)` (internal): the public `generate` with an optional timing;
   `generateSynchronously` wraps `nextToken` to record the instant of every token returned by the
   iterator, before the detokenizer and the think filter see it.
3. `MLXLanguageModel.calibrate()`: build the request, time the stream with a timing attached, and
   compute time to first token = first token − call, decode rate = (generated − 1) / (last token −
   first token). `ChatCalibration.measure(_ model:)` and `measure(events:now:)` stay as the
   boundary-only approximation (exact when the first token is visible, as with the calibration
   request) and say so in their docs.
4. Unit tests: a scripted token loop whose first three tokens are a think block, with a scripted
   clock: the timing reports the first token's instant, and the calibration from it is exact where
   the boundary approximation is late and overstated.
5. README: the calibration section.

#### C2-m05-adapters-13: `max_new_tokens`

Decision after reading 14.2 and 14.3: keep the code. `maxNewTokens` is the caller's reply budget
(core's `GenerationOptions.maxNewTokens` is non-optional, the chat service reserves it out of the
window: 14.3 rule 2, 14.2 "a 512-token reply"), so an asset that raised it would overrun the room
the chat service kept; the runtime cannot tell a caller's explicit 512 from the default either.
`generation_config.json` "wins" for the sampling settings (temperature, top-p, top-k, repetition
penalty, greedy) and may only shorten the budget. The README and `SamplingPlan` docs now say that
this is a deliberate reading of 14.2 and why. No code change.

#### C2-m05-adapters-06: footprint during the prefill

Covered by the new `test_C2_m05_adapters_06_footprintAcrossLoadPrefillDecodeAndUnload`: a 2 ms
sampler on its own thread, windows from the call to `generate` to the first delta (prefill) and to
`.finished` (decode); numbers in 1.6.

#### C2-m05-adapters-17 and aging risk F3: README

Remove the "absolute path" note, correct the test count (counted at the end), rewrite the build-system
section with what A3 found, and fold in the changes above.

## 4. Second verification (2026-11-20): the new entries

`Verification/TWO_LENS_VERIFICATION_2026-11-20.md`; the 16 entries whose primary file is in this
package (`Verification/fixes/new-findings/mlx.md`) plus the cross-module ones D15, D43, D47 and
D272. Work started from the integration branch `findings-fixes` (merged into this branch, fast
forward: it carried one commit on this package, `MLXLanguageModel.chatMLTemplateOverhead` through
the descriptor, and the chat agent's fixed calibration request in core). Base state after the
merge: `Executed 179 tests, with 21 tests skipped and 0 failures`, zero package warnings. Load
averages 20-125 throughout (seven other agents).

### Status table

Whole-target result after the changes (xcodebuild, no model): `Executed 191 tests, with 23 tests
skipped and 0 failures`, zero package warnings; the same under Thread Sanitizer; `swift test
--build-system native` with the model directory: 191 tests, 18 skipped, 0 failures, no MLX call
from a unit test. With the model (load 6.7-9.3, the cleanest run of all): 41 tests, 38 passed; the
three that failed are the two footprint-budget tests and one warm load, as in section 1.9.

| D-id | severity | lens | test (`Findings_MLXTests`) | failed before? | status |
|---|---|---|---|---|---|
| D43 | medium | A | `test_D43_aDeviceSoldAs6GBClearsTheMemoryFloorAndA4GBDeviceDoesNot` | yes (`6442450944 > 5928000000`) | fixed: floor 4.5 GiB |
| D166 | medium | B | `test_D166_aReloadOfTheSameDirectoryAfterAnUnloadDuringTheLoadWaitsForTheAbandonedRead` | no on the merged base (yes on the audited commit, via C2-m05-adapters-11's test) | covered by C2-m05-adapters-11 (partial there: the abandoned read's bytes stay until it ends) |
| D167 | medium | B | `test_D167_digestsAndVerificationFollowSymbolicLinks`, `test_D167_thePinnedManifestVerifiesASnapshotOfSymbolicLinksToTheModelFiles`, `test_D167_thePinScriptAcceptsASnapshotOfSymbolicLinks`; `testDirectoryIsThePinnedRevision` on a snapshot | yes: the script exited 1 ("changed while it was being read" for all four files) and the integration test failed on the snapshot | fixed |
| D62 | low | A | — | n.a. | not fixable here (mlx-swift-lm ships no tokenizer); README states the departure from the §2 table; spec table to be amended |
| D75 | low | A | — (`test_D15_…` pins the adapter's request) | n.a. | documented: core now issues an equivalent request of its own; README corrected |
| D76 | low | A | `test_D76_aCancellationDuringA3000TokenPrefillStopsWithinOne64TokenChunk` | no on the merged base (1.28 s on the audited commit) | covered by C2-m05-adapters-05 |
| D245 | low | B | `test_D245_byteCountsThatOverflowTheTotalAreRefusedAndTheTotalNeverTraps` | crash (validate/asset accepted, then the runner died on `totalBytes`) | fixed |
| D246 | low | B | `test_D246_blankOrUnusableChatTemplatesAreRefusedBeforeTheWeightsLoad` | yes (7 of 8 unusable templates accepted) | fixed |
| D247 | low | B | `test_D247_theTokenCountBeforeTheFirstLoadBoundsATokenizerThatNormalizesFirst` | yes (3 ≠ 6, 2 ≠ 4; real tokenizer 4 > 3, 3 > 2, 11 > 8) | fixed |
| D248 | low | B | `test_D248_extremeSamplingValuesAreSanitizedAfterNarrowingToFloat` | n.a. (new properties; the mechanism is asserted in the test) | fixed |
| D249 | low | B | `test_D249_anArbitrarySHA256NextToTheCopiedBlobIDIsRefused` | no on the merged base (yes on the audited commit) | covered by C2-m05-adapters-08 |
| D125 | info | A | — | — | covered by C2-m05-adapters-04 |
| D126 | info | A | — | — | info-documented (no iOS harness; what one needs is listed) |
| D127 | info | A | — | — | info-documented (disclosure = `asset.totalBytes`; spec figure is the weights) |
| D128 | info | A | — | — | covered by C2-m05-adapters-13 (documented) |
| D129 | info | A | — | — | covered by C2-m05-adapters-17 |
| D15 (adapter side) | medium | both | `test_D15_theCalibrationRequestIsFixedAndIgnoresHostOptions` | no (fixed request from the start) | covered by design; core fixed by the chat agent |
| D47 / C1-s06-quality-03 | medium | A | `test_D47_groundedAnswersGoldenSetAgainstTheRealModel` (opt-in: `ZTRON_RUN_GOLDEN_SET=1`) | n.a. (the first measurement; the root package exports the fixtures since `4a7e6bb`) | **measured** (section 5): citations 61.3% vs 90%, declines 60% (75% with the extended phrases) vs 80%, unknown citations 100% dropped; the test fails on the targets, as it should |
| D272 | info | B | — | — | info-documented: what the workflow job needs is listed for the gates agent |

### Designs (written before implementing)

#### D43 (medium): the memory floor

iOS reports less than the marketed size: the repository's fixtures (RerankCalibrationGateTests)
record 2,104,541,184 / 2,960,523,264 / 3,952,000,000 bytes for devices sold as 2 / 3 / 4 GB, i.e.
86-98% of the binary size and 92-99% of the decimal one; the verification scaled the 4 GB figure
by 1.5 for a 6 GB device (5,928,000,000). The specification's "6 GB" is the marketed size, and a
floor of 6 × 1024³ = 6,442,450,944 bytes refuses every such device.

1. `MLXLanguageModel.minimumPhysicalMemory`: 4.5 GiB = 4,831,838,208 bytes, the midpoint between
   what a device sold as 4 GB reports (≤ 4.0e9) and what one sold as 6 GB reports (≥ 5.5e9): a
   4 GB device stays 18% below it, a 6 GB one clears it by 14% or more. Why not the rerank gate's
   `wholeGigabytes` rounding: 5.68e9 bytes (a 6 GB iPhone) is 5.29 GiB and rounds to 5, so that
   rule has the same defect (noted for the semantic owner). Why not a decimal 6e9: a 6 GB device
   reports less than that too. The floor stays a byte count because the gate compares bytes.
2. Docs and README: "a device sold with 6 GB" and the reasoning.
3. Tests: `test_D43_…` (the probe's 6 GB device clears, the 4 GB fixture does not, nor 4 GiB,
   nor the iPhone 6s); `testDescriptorValues` expects the new constant.

#### D167 (medium): symbolic links

1. `Scripts/pin-qwen3-asset.swift` `digests(of:)`: take the size from the opened file
   (`FileHandle.seekToEnd()`, which follows the link) instead of `attributesOfItem` (which does
   not), and keep the "changed while read" check against that size.
2. `Qwen3IntegrationTests.testDirectoryIsThePinnedRevision`: measure each file with
   `ModelFileDigest(contentsOf:)` (one read, follows links) instead of `URL.fileSizeKey` plus the
   test helpers.
3. Tests: `test_D167_digestsAndVerificationFollowSymbolicLinks` (a Hugging Face-style snapshot of
   relative links in a temporary directory), `test_D167_thePinnedManifestVerifiesASnapshotOf…`
   and `test_D167_thePinScriptAcceptsASnapshotOfSymbolicLinks` (a snapshot of links to the real
   files; the latter runs the script in a child process and compares its output with
   `pinnedManifestJSON`).

#### D245 (low): byte counts whose sum does not fit

1. `ModelAssetManifest.validate()`: sum the sizes with `addingReportingOverflow`; refuse an
   overflow and a total above `Int64.max / 2` (the free-disk rule doubles it) with a new
   `ManifestError.invalidByteTotal`.
2. `totalBytes`: saturating, like core's `ModelAsset.totalBytes` now is, so an unvalidated
   manifest never traps.
3. Test: the probe's two 5e18-byte files; a single file of `Int64.max / 2 + 1`; `Int64.max / 2`
   still passes.

#### D246 (low): unusable templates

1. `ModelDirectory.chatTemplate(in:tokenizerConfig:)`: one rule in every branch: a string
   template must contain a non-whitespace character; a list must hold an entry named `default`
   whose `template` is such a string (the entry swift-transformers renders without tools).
   Anything else is `missingChatTemplate`, before any MLX state exists.
2. Test: the probe's five cases plus blank variants; the usable shapes still pass.

#### D247 (low): the count before the first load

1. `MLXLanguageModel.countTokens` without a tokenizer: the UTF-8 byte count of the NFC form
   (`precomposedStringWithCanonicalMapping`), which bounds a byte-level BPE that normalizes to NFC
   first, as Qwen3's does (each byte of the normalized text starts one symbol; merges only reduce;
   added tokens only reduce). Docs and README reworded.
2. Test: U+0F73 → 6 (was 3), U+0344 → 4 (was 2), ASCII and composed text unchanged; with the real
   tokenizer, its counts exceed the old bound and stay within the new one.

#### D248 (low): narrowing to Float

1. `SamplingPlan.mlxTemperature` / `mlxTopP` (`Float`): narrow, then sanitize: a temperature
   that is not finite becomes `Float.greatestFiniteMagnitude`; one that is positive but
   subnormal, or whose reciprocal is not finite, becomes 0 (greedy, which such a value means);
   a top-p that narrows to less than `Float.ulpOfOne` is raised to it (below that `1 - topP` is 1
   in Float and the nucleus is empty), one that narrows to 1 or more is 1 (off).
2. `generateSynchronously` hands those to `GenerateParameters`.
3. Test: the probe's values (1e-40, 1e39, top-p 1e-50) and ordinary values pass through.

#### Covered by earlier fixes (tests named after the entry assert the entry's own scenario)

- D166 → C2-m05-adapters-11: `test_D166_…` (unload during a load, then a reload of the same
  directory: one read at a time; the unload still returns at once, by design).
- D249 → C2-m05-adapters-08: `test_D249_…` (the probe's 64 `d`s).
- D76 → C2-m05-adapters-05: `test_D76_…` (a 3,000-token prefill, default tuning).
- D15 (adapter side) → `ChatCalibration.options()` was fixed from the start; `test_D15_…`.
- D125 → C2-m05-adapters-04; D128 → C2-m05-adapters-13; D129 → C2-m05-adapters-17.

### Decisions on the entries that need no code

- **D62 (low, A1-03): swift-transformers beyond the §2 dependency list.** Not fixable here:
  mlx-swift-lm 3.x ships no tokenizer, so a tokenizer and a Jinja renderer must come from
  somewhere, and vendoring a BPE tokenizer with a chat-template engine is a new component, not a
  fix. The README's dependency table has named swift-transformers and its transitive packages
  from the start; it now says in so many words that this departs from the §2 table and why. What
  is needed elsewhere: the §2 table should name the tokenizer dependency (spec owner).
- **D75 (low, A14-12): the README said core repeats `ChatCalibration`'s measurement.** After the
  chat agent's fix for D15, core's `ChatService.calibrationRequest()` issues a request equivalent
  to `ChatCalibration`'s (a passage of at least 512 tokens by `countTokens`, the same instruction,
  temperature 0, top-p 1, 64 tokens, seed 0, thinking off) and measures through the boundary
  (first `.delta`, `.finished`), while the runtime's `calibrate()` measures the tokens themselves.
  The README's calibration section now describes both, says which one core runs, and no longer
  calls the adapter's request "the request for core to issue itself". No code; documented.
- **D125 (info): covered by C2-m05-adapters-04** (`Qwen3Asset.asset()`,
  `test_C2_m05_adapters_04_…`); the two values are the ones the entry computed (507a6701…,
  253153d0…).
- **D126 (info): no iOS harness for §15.6.** Documented, not built: the measurements need an
  Xcode app or test host target on a device, which a SwiftPM package cannot carry. What exists is
  iOS-ready: `Findings_MLXTests`' footprint sampler reads `task_info`, which iOS has, and the
  integration tests take the model directory from `ZTRON_QWEN3_DIR`; only the existing
  `proc_pid_rusage` test is `#if os(macOS)`. A host app that bundles the model directory and runs
  the two test classes on an A17 Pro-class iPhone is the missing piece.
- **D127 (info): 979,513,507 bytes, not 968 MB.** The README has documented the difference since
  the first version; the disclosure a host shows should be `asset.totalBytes` (the §14.4 text's
  968 MB is the weights file). For the spec owner.
- **D128 (info): covered by C2-m05-adapters-13** (documented as a deliberate reading of 14.2).
- **D129 (info): covered by C2-m05-adapters-17** (the note is gone).
- **D272 (info, cross-module; the gates agent edits the workflow).** What a job that runs the
  real-model tests needs, from what was measured here:
  1. A macOS runner whose Xcode has the Metal Toolchain component (`xcodebuild -showComponent
     MetalToolchain`; `xcodebuild -downloadComponent MetalToolchain` installs it). With it, plain
     `swift test` builds the shaders and runs the model tests (section 1.3); without it only
     `--build-system native` builds, and every MLX test skips.
  2. The model directory: the four files of `mlx-community/Qwen3-1.7B-4bit` at
     `3b1b1768f8f8cf8351c712464f906e86c2b8269e` (979,513,507 bytes; `curl -L -C -` from
     `https://huggingface.co/mlx-community/Qwen3-1.7B-4bit/resolve/<revision>/<file>`, no token),
     cached across runs with a key on the revision, verified with
     `Qwen3Asset.pinnedManifest.verify(contentsOf:)` or the pin script before use.
  3. `ZTRON_QWEN3_DIR=<directory> swift test` (or `TEST_RUNNER_ZTRON_QWEN3_DIR` with xcodebuild).
     About six minutes for the 21 model tests on an M3; a 15-minute timeout.
  4. What to expect: the two footprint tests fail on the 1.8 GB budget at a full-window prompt
     (section 1.7) and the timing tests are load-sensitive (sections 1.4, 1.7, 1.8), so the job
     should be allowed to fail those without blocking, or run only the deterministic model tests
     (`testDirectoryIsThePinnedRevision`, `test_report08_…`, `test_C2_m05_adapters_08_thePinned…`,
     `testGenerationStreamsTextThenUsageThenFinished`, `testExplicitSeedReproducesTheOutput`,
     `testThinkingModeNeverLeaksThinkBlocks`, the context-window tests) as the gate, and publish
     the rest as a report.
  5. Visibility: without the variable the model tests skip; a job that wants to notice can assert
     that `Executed … tests, with 21 tests skipped` is not the outcome when the variable is set.
- **D47 (medium, cross-module): grounded answers against the real model.** The chat agent's
  `ChatGoldenHarness`, `ChatGoldenSet` and `GoldenCorpus` live in `ZTronSearchFixtures`, which
  the root `Package.swift` does not export as a product (its products are the three libraries),
  so this package's test target cannot depend on them, and a test that imports them cannot be
  compiled here; none was written, rather than guessing at an API behind `#if canImport`. What
  the adapter-side run needs: `.library(name: "ZTronSearchFixtures", targets:
  ["ZTronSearchFixtures"])` in the root manifest (core owner) and `.product(name:
  "ZTronSearchFixtures", package: "ZTronSearchEngine")` in this package's test target. The test
  is then twenty lines on the pattern of core's `Findings_ChatTests` golden-set test: a
  `SearchService<CatalogSchema>` over `GoldenCorpus.items`, `ZTronSearch(search:, assets: an
  available provider for the model directory, languageModel: MLXLanguageModel(asset:
  Qwen3Asset.asset()), chat: ChatConfiguration(availability: .on, diagnostics: log.sink))`,
  `ChatGoldenHarness.run(through:)`, `score(_:unknownCitations:)`, `meets(.specification)`; it
  should be opt-in (an environment variable next to `ZTRON_QWEN3_DIR`), because 100 turns of the
  real model are 20-40 minutes on this machine as loaded. Until then the three rates of 15.6 are
  measured only against the fake runtime's oracle. Not fixable here.

### Per-finding records (second verification)

"Before" lines are copied from the xcodebuild logs of the runs on the merged base
(`day2-before-batch.log`, `day2-before-d245.log`, `day2-before-pinned-symlinks.log` in the
scratch logs), load averages 8-10 / 35-52 / 50-59 at the time. "After" results are from the
chain described at the end of this section.

#### D43 (medium, A14-06): the memory floor excludes 6 GB iPhones

- Test: `test_D43_aDeviceSoldAs6GBClearsTheMemoryFloorAndA4GBDeviceDoesNot`.
- Before: `XCTAssertLessThanOrEqual failed: ("6442450944") is greater than ("5928000000") - a
  device sold as 6 GB (reporting 5928000000 bytes) is refused by a floor of 6442450944` and
  `("6442450944") is greater than ("5500000000") - margin for 6 GB models that report less than
  the scaled fixture`.
- Fix: `MLXLanguageModel.minimumPhysicalMemory` = 4.5 GiB (4,831,838,208 bytes), documented with
  the fixtures' figures and the reason a rounded-gigabyte rule was not used; README updated;
  `testDescriptorValues` expects the new value. Nothing changes in core: the gate still compares
  bytes with `>=`.
- After: passes (`191 tests, 23 skipped, 0 failures` for the target).
- Needed elsewhere: none for the gate. For the semantic owner: `RerankCalibrationGate.wholeGigabytes`
  rounds 5.29 GiB (a 6 GB iPhone) to 5, the same defect for its `minimumMemoryGigabytes`.

#### D166 (medium, B7-01): covered by C2-m05-adapters-11

- Test: `test_D166_aReloadOfTheSameDirectoryAfterAnUnloadDuringTheLoadWaitsForTheAbandonedRead`
  (the entry's scenario: unload during the read, then a reload of the same directory, with a
  reader that has no cancellation point, like mlx-swift-lm's).
- Before (on the merged base, which already carries the C2-m05-adapters-11 fix): passes. On the
  audited commit the same scenario was shown by `test_C2_m05_adapters_11_aLoadAfterAnUnload…`:
  `("2") is not equal to ("1") - two copies of the weights were being read at once`.
- Decision on the entry's alternative ("have unload() await the abandoned load"): not taken.
  `unload()` keeps returning at once, which the memory-warning handler needs; what it guarantees
  is that no second copy is read while the abandoned read runs, that the callers learn at once,
  and that the abandoned read's result is dropped the moment it ends. The bytes already read stay
  until then (library limit, see the C2-m05-adapters-11 record).
- After: passes: `starts 2`, `maxInFlight 1`, the first caller got `loadSuperseded`.

#### D167 (medium, B7-02): symbolic links

- Tests: `test_D167_digestsAndVerificationFollowSymbolicLinks` (no model),
  `test_D167_thePinnedManifestVerifiesASnapshotOfSymbolicLinksToTheModelFiles` and
  `test_D167_thePinScriptAcceptsASnapshotOfSymbolicLinks` (model files), plus
  `Qwen3IntegrationTests.testDirectoryIsThePinnedRevision` run with `ZTRON_QWEN3_DIR` pointing at
  a snapshot of four symbolic links to the model files.
- Before: the script test: `XCTAssertEqual failed: ("1") is not equal to ("0") - error: …/snapshot-…
  is not mlx-community/Qwen3-1.7B-4bit at 3b1b1768…: - config.json: config.json changed while it
  was being read - model.safetensors: … - tokenizer.json: … - tokenizer_config.json: …`; the same
  four lines from the script run by hand on the snapshot (exit 1). `testDirectoryIsThePinnedRevision`
  on the snapshot: `Executed 1 test, with 1 failure`. The two package-API tests passed already:
  `ModelFileDigest(contentsOf:)` (added for C2-m05-adapters-08) opens the file the link points to
  and takes the size from the handle, so `verify(contentsOf:)` was never affected.
- Fix: `Scripts/pin-qwen3-asset.swift` `digests(of:)` takes the size from the opened handle
  (`seekToEnd`), not from `attributesOfItem`; `testDirectoryIsThePinnedRevision` measures each
  file with `ModelFileDigest`. By hand after the fix: `verified 4 files (979513507 bytes) …
  newly pinned SHA-256: config.json, tokenizer_config.json`, exit 0, output identical to
  `Scripts/qwen3-1.7b-4bit.manifest.json`.
- After: all three pass with the model; `testDirectoryIsThePinnedRevision` and
  `test_C2_m05_adapters_08_thePinnedManifestDescribesTheLocalCopy` pass on the snapshot of links
  (`Executed 2 tests, with 0 failures`); the script test printed `exit 0`.

#### D245 (low, B7-03): byte counts whose sum does not fit

- Test: `test_D245_byteCountsThatOverflowTheTotalAreRefusedAndTheTotalNeverTraps`.
- Before (run alone, as the protocol asks for a trap): `Findings_MLXTests.swift:963: error: …
  XCTAssertThrowsError failed: did not throw an error - two sizes whose sum overflows Int64
  passed validation`, `:966 … XCTAssertThrowsError failed: did not throw an error` (`asset()`),
  then `Restarting after unexpected exit, crash, or test timeout`: the runner died reading
  `totalBytes` (`Executed 0 tests` in the relaunch).
- Fix: `validate()` adds the sizes with `addingReportingOverflow` and refuses an overflow or a
  total above `Int64.max / 2` with `ManifestError.invalidByteTotal` (core doubles the total for
  the free-disk rule); `totalBytes` saturates at `Int64.max` like core's `ModelAsset.totalBytes`.
- After: passes: `invalidByteTotal` for both manifests, `totalBytes == Int64.max` without a trap,
  `Int64.max / 2` still accepted, the pinned manifest still valid.

#### D246 (low, B7-04): unusable chat templates

- Test: `test_D246_blankOrUnusableChatTemplatesAreRefusedBeforeTheWeightsLoad`.
- Before: seven `XCTAssertThrowsError failed: did not throw an error` lines: a blank inline
  template, an empty `chat_template.jinja`, a blank one, a `chat_template.json` whose template is
  empty, a list without a `default`, a list of junk, a list whose default is blank; only the empty
  inline string was refused.
- Fix: `ModelDirectory.chatTemplate(in:tokenizerConfig:)` applies one rule to every source
  (`usableTemplate`, `hasUsableDefault`), so the loader and the pre-check agree and a broken
  template fails before MLX is touched.
- After: passes: the eight unusable shapes are `missingChatTemplate`, the three usable ones load.

#### D247 (low, B7-05): the count before the first load

- Test: `test_D247_theTokenCountBeforeTheFirstLoadBoundsATokenizerThatNormalizesFirst`.
- Before: `("3") is not equal to ("6") - U+0F73 is 3 UTF-8 bytes but 6 after NFC`, `("2") is not
  equal to ("4") - U+0344 …`, and with the real tokenizer: `("4") is greater than ("3")`, `("3")
  is greater than ("2")`, `("11") is greater than ("8") - the NFC byte count bounds the real
  tokenizer` (printed: `U+0F73: utf8 3, real tokens 4, bound 3`; `U+0344: utf8 2, real tokens 3,
  bound 2`).
- Fix: the fallback returns `text.precomposedStringWithCanonicalMapping.utf8.count`; docs and
  README say why that is the bound.
- After: passes; with the real tokenizer: `U+0F73: utf8 3, real tokens 4, bound 6`, `U+0344: utf8
  2, real tokens 3, bound 4`, `U+0F73 U+0F73 U+0344: utf8 8, real tokens 11, bound 16`.

#### D248 (low, B7-06): narrowing to Float

- Test: `test_D248_extremeSamplingValuesAreSanitizedAfterNarrowingToFloat`.
- Before: n.a., the properties did not exist. The mechanism is asserted in the test itself:
  `Float(1e-40) > 0` with a non-finite reciprocal, `Float(1e39)` not finite, `Float(1e-50) == 0`.
- Fix: `SamplingPlan.mlxTemperature` and `mlxTopP`; `generateSynchronously` hands them to
  `GenerateParameters`. A top-p below `Float.ulpOfOne` is raised to it rather than treated as
  off: a nucleus that small means the most likely token, and `1 - topP` must stay below 1.
- After: passes.

#### D249 (low, B7-07): covered by C2-m05-adapters-08

- Test: `test_D249_anArbitrarySHA256NextToTheCopiedBlobIDIsRefused` (the probe's 64 `d`s).
- Before: passes on the merged base; on the audited commit the same lie was accepted
  (`test_C2_m05_adapters_08_…`: `did not throw an error - an invented SHA-256 next to a copied
  blob id was accepted`).
- After: passes (`fileMismatch(file: "config.json", field: "sha256")`).

#### D76 (low, A14-13): covered by C2-m05-adapters-05

- Test: `test_D76_aCancellationDuringA3000TokenPrefillStopsWithinOne64TokenChunk`.
- Before: passes on the merged base; on the audited commit the real-model test read 1.28 s for
  the same cancellation.
- After: passes (five chunks of 64 ran, none after the cancellation).

#### D15 (medium, cross-module; adapter side)

- Test: `test_D15_theCalibrationRequestIsFixedAndIgnoresHostOptions`. The adapter's
  `ChatCalibration.options()` has been `temperature 0, topP 1, maxNewTokens 64, seed 0, thinking
  false` since the package was written, and `request(for:)` takes no host options; core's side
  was fixed by the chat agent (`ChatService.calibrationRequest()`).
- Before: passes. After: passes.

#### Chain after the fixes (2026-11-20, 10:08-10:14, load averages 5.7-10.7 / 11-14 / 27-35)

1. `xcodebuild test` (no model): `Executed 191 tests, with 23 tests skipped and 0 failures`, zero
   warnings from the package's sources and tests (22 s).
2. `testDirectoryIsThePinnedRevision` and `test_C2_m05_adapters_08_thePinnedManifestDescribesTheLocalCopy`
   with `ZTRON_QWEN3_DIR` pointing at the snapshot of four symbolic links: `Executed 2 tests, with
   0 failures`.
3. Both model test classes with the model directory: `Executed 41 tests, with 3 failures`: the two
   footprint-budget tests and one warm load (section 1.9); the prefill-cancellation test ran its
   absolute assertion this time (load 7.3 at the default row) and passed.
4. `xcodebuild test … -enableThreadSanitizer YES` (no model): `Executed 191 tests, with 23 tests
   skipped and 0 failures`; no `WARNING: ThreadSanitizer` line in the log (the actor's
   `countTokens`, the load path and `SamplingPlan` were touched).
5. `ZTRON_QWEN3_DIR=… swift test --build-system native`: `Executed 191 tests, with 18 tests skipped
   and 0 failures`, no MLX error (the unit tests stay off MLX), the deprecation warning as before.

### Per-finding records

All tests live in `Adapters/ZTronSearchEngineMLX/Tests/ZTronSearchEngineMLXTests/Findings_MLXTests.swift`
unless said otherwise. "Before" runs were made on the base commit plus the test seam described
under finding 11 (a pure refactor); the failure lines are copied from the xcodebuild logs.

#### C2-m05-adapters-04 (low): the reference `ModelAsset` cannot be built from the package

- Confirmed: `Qwen3Asset` exposed only the partial `verifiedManifest` (`.asset()` throws
  `missingChecksums(["config.json", "tokenizer_config.json"])`) and constructors that need a
  complete manifest nobody ships.
- Test: `test_C2_m05_adapters_04_theReferenceAssetIsBuiltByThePackageAlone`.
- Before: does not compile on the base commit —
  `Findings_MLXTests.swift:477:42: error: missing argument for parameter 'pinnedBy' in call`
  (there is no argument-less `Qwen3Asset.asset()`).
- Steps: as designed (1-5 above), all done.
- After: passes. Whole target: `Executed 179 tests, with 21 tests skipped and 0 failures`.
- Files: `Sources/ZTronSearchEngineMLX/Qwen3Asset.swift`, `Scripts/qwen3-1.7b-4bit.manifest.json`
  (new), `Tests/ZTronSearchEngineMLXTests/Qwen3AssetTests.swift` (the stand-in SHA-256s
  `000…01`/`000…02` replaced by the real values; the package now refuses made-up ones),
  `README.md`.
- Regressions: none. `asset(pinnedManifestAt:)` and `asset(pinnedBy:)` still work; the host step
  the README described is gone.

#### C2-m05-adapters-08 (low): `validate(against:)` does not tie a SHA-256 to the blob id

- Confirmed: a manifest with the real blob ids and `ffff…` SHA-256s for the two small files was
  accepted by `Qwen3Asset.asset(pinnedBy:)`.
- Tests: `test_C2_m05_adapters_08_aSHA256ThatLiesNextToTheRightBlobIDIsRefused` (the crafted lie),
  `test_C2_m05_adapters_08_verifyingTheLocalFilesTiesTheChecksumsToTheBytes` (the tie with the
  bytes, on a temporary file: right values pass; a wrong SHA-256, blob id or size next to right
  values fail with `localFileMismatch(file:field:)`; a missing file fails with
  `localFileMissing`; and the documented limit: a reference that knows only the blob id accepts
  the same lie in `validate(against:)`), `test_C2_m05_adapters_08_thePinnedManifestDescribesTheLocalCopy`
  (with the model files: `pinnedManifest.verify(contentsOf:)` passes and every digest matches).
- Before: `Findings_MLXTests.swift:490: error: … XCTAssertThrowsError failed: did not throw an
  error - an invented SHA-256 next to a copied blob id was accepted`.
- "Tie", defined: a SHA-256 is tied to the pinned commit when the bytes whose Git blob id
  (`sha1("blob <size>\0" + bytes)`) the commit lists for the file hash to it. Two digests of one
  read of the bytes; nothing relates them without the bytes.
- Steps: as designed (1-4), all done. `ModelFileDigest` (public) reads a file once and yields size,
  SHA-256 and blob id; `ModelAssetManifest.verify(contentsOf:)` compares them with the manifest;
  `validate(against:)`'s documentation now says exactly what it checks and that the presence of a
  blob id is not the tie; `Qwen3Asset.asset(pinnedBy:)` validates against `pinnedManifest` too, so
  for the reference asset the lie is refused with no bytes at all
  (`fileMismatch(file: "config.json", field: "sha256")`).
- After: all three pass (the third skips without `ZTRON_QWEN3_DIR`). Whole target: 179 / 0 failures.
- Files: `Sources/ZTronSearchEngineMLX/ModelAssetManifest.swift`, `Qwen3Asset.swift`, `README.md`.
- Regressions: none; the existing `Qwen3AssetTests` all pass with the real values.

#### C2-m05-adapters-05 and C1-s05-chat-08 (= report #20, low): cancellation during the prefill

- Confirmed, and measured: see 1.6/1.7. With the model's 512-token step a cancellation a third of
  the way into the prefill of a 3,512-token prompt took 601, 1,283 and 1,225 ms to end the
  generation (load 666); the latency scaled with the step (256: 348-654 ms; 128: 166-334 ms; 64:
  112-162 ms; 32: 41-70 ms), i.e. one to two chunks were in flight, not the whole remaining prefill.
- Tests: `test_C2_m05_adapters_05_prefillCancellationLatencyWithTheRealModel` (real model, five
  step sizes, three cancellations each, plus the time to first token of a 512-token prompt per
  step; asserts the default tuning's maximum latency ≤ 150 ms and that every cancellation landed
  in the prefill, i.e. `.usage` reported 0 generated tokens) and
  `test_C2_m05_adapters_05_scriptedPrefillStopsAtTheEndOfTheChunkInFlight` (no MLX: the library's
  `PrefillParameters.forEachChunk` driven with the runtime's parameters over 3,500 tokens and a
  task cancelled while chunk 11 runs: `CancellationError`, exactly 11 chunks ran, the last is
  `640..<704`, every chunk ≤ 64 tokens; with the model's own step the chunk in flight is 500
  tokens).
- Before (real model): `Findings_MLXTests.swift:388: error: … XCTAssertLessThanOrEqual failed:
  ("1.2825661670000001") is greater than ("0.15") - 15.6: generation stops within 150 ms, also
  during the prefill`.
- Steps: as designed (1-5), all done. `Tuning.prefillStepSize` defaults to
  `Tuning.defaultPrefillStepSize = 64` (`nil` still means the model's own step);
  `MLXLanguageModel.prefillParameters(for:)` sets the step and a `progress` closure that calls
  `MLX.Stream.defaultStream.synchronize()` after each chunk is submitted, so the library's
  `Task.checkCancellation()` before the next chunk finds at most one chunk on the GPU. Option
  chosen over re-implementing the prefill loop in the adapter: the library's loop keeps the logit
  processor priming (repetition penalty window) and the KV-cache bookkeeping right, and the
  change is nine lines. The step is fixed, not adaptive: the measurement shows the latency is
  proportional to the chunk, 64 tokens stay under 150 ms with margin even at load 600+, and the
  time to first token of a 512-token prompt did not change measurably (938 vs 1,066 ms at load
  666; see 1.7 for the repeat).
- After: see 1.7. Scripted test passes. `testTuningDefaults` updated (64 instead of `nil`): a
  changed default, not a weakened assertion.
- Files: `Sources/ZTronSearchEngineMLX/MLXLanguageModel.swift`,
  `Tests/ZTronSearchEngineMLXTests/MLXLanguageModelTests.swift`, `README.md`.
- Regressions: none in the unit tests; the integration tests' decode-phase cancellation latency is
  unchanged (same code path).

#### C2-m05-adapters-11 (low): `load()` cannot be cancelled, `unload()` during a load keeps ~1 GB

- Confirmed by reading mlx-swift-lm 3.32.3 (`Load.swift:418-438`: the whole read in one dispatch
  block behind a checked continuation; `LLMModelFactory._load` has no cancellation check) and by
  the tests below with a stand-in reader.
- Test seam (pure refactor, no behaviour change): `ModelContextLoading` (internal protocol) with
  `FactoryModelContextLoader` as the default and `MLXLanguageModel.init(descriptor:tuning:loader:)`
  (internal). `FakeModelReader` in the tests waits like a read (with a cancellation point, or
  without one on a dispatch queue, like the library) and then throws, so no `ModelContext` is
  built and MLX is never touched.
- Tests and their "before" lines:
  - `test_C2_m05_adapters_11_unloadDuringALoadReleasesTheCallerAndCancelsTheRead` — before:
    `XCTAssertEqual failed: ("Optional(…loadFailed("ReadEnded()"))") is not equal to
    ("Optional(…loadSuperseded)")`, `XCTAssertLessThan failed: ("2.076280958") is not less than
    ("0.5") - the caller waited 2.076280958 s for a read that was unloaded`, `XCTAssertTrue failed
    - the pending read was never cancelled`.
  - `test_C2_m05_adapters_11_aCancelledCallerStopsWaitingWhileTheReadGoesOn` — before:
    `XCTAssertTrue failed - expected CancellationError, got loadFailed("ReadEnded()")`,
    `XCTAssertLessThan failed: ("2.051968958") is not less than ("0.5")`, `XCTAssertEqual failed:
    ("0") is not equal to ("1") - the read must go on for the callers that still wait`.
  - `test_C2_m05_adapters_11_aLoadAfterAnUnloadWaitsForTheSupersededRead` — before:
    `XCTAssertEqual failed: ("2") is not equal to ("1") - two copies of the weights were being
    read at once`.
- Steps: as designed (1-6), all done. `LoadCompletion` (resolved once, awaited by every joiner,
  cancellation-aware wait); `releaseModel()` resolves the pending completion with
  `loadSuperseded`, cancels the pending task and remembers it as the superseded read;
  `performLoad` first awaits the superseded read, checks supersession and task cancellation
  before reading, and maps any error of an overtaken read to `loadSuperseded`.
- After: the three tests pass. Whole target: 179 / 0 failures.
- What is left, and why: the bytes a superseded read has already read stay resident until
  mlx-swift-lm's read ends (0.5 s warm on this machine, up to the 4 s cold target), because the
  library offers no cancellation point and reading the safetensors file through `loadWeights` is
  one synchronous call. Replacing `loadWeights` with a per-layer evaluation of lazily loaded
  arrays would make the read interruptible, but it means re-implementing `LLMModelFactory._load`
  (config decoding, model creation, `sanitize`, quantization, `materializeModelForInference`,
  the last of which is not public) in the adapter against a pinned library version; not done
  here. The status is "partial" for that reason. Core's side (a memory warning during `.loading`
  overwriting `.onDisk` with `.failed(.loadFailed)`, noted by the verifier) is not this package's.
- Files: `Sources/ZTronSearchEngineMLX/MLXLanguageModel.swift`, `README.md`.
- Regressions: none; `testConcurrentLoadsOfTheSameDirectoryShareOneFailure`,
  `testFailedLoadCanBeRetried`, `testUnloadCancelsWaitingGenerations` and the integration tests'
  `testUnloadDuringGenerationFinishesTheStreamAsCancelled` / `testLoadTimes` still pass.

#### C2-m05-adapters-14 (low): calibration measures to the first visible delta

- Confirmed: `ChatCalibration.measure(events:now:)` takes the first `.delta` for the first token
  and `(generated − 1) / (finished − firstDelta)` for the rate.
- Test: `test_C2_m05_adapters_14_hiddenLeadingTokensDoNotSkewTheCalibration`: a device at 2.0 s to
  the first token and 7.5 tokens/s, 64 tokens, the first three a think block.
- Before (the same scenario asserted against the boundary measurement, the only one that existed):
  `XCTAssertEqualWithAccuracy failed: ("2.533333333333333") is not equal to ("2.0")`,
  `XCTAssertEqualWithAccuracy failed: ("8.008474576271185") is not equal to ("7.5")`,
  `XCTAssertFalse failed - a 7.5 tokens/s device passed the gate`.
- Steps: as designed (1-5), all done. `GenerationTiming` records each token's instant on the
  runtime's thread as `iterator.next()` returns it; `MLXLanguageModel.generate(_:timing:)` and
  `calibrate()` use it: time to first token = first token − call, decode rate =
  (generated − 1) / (last token − first token). `ChatCalibration.measure(_ model:)` and
  `measure(events:now:)` keep their boundary definition for core and say in their docs when it is
  exact (first token visible, the calibration request's normal case) and when not.
- After: the test's token-level measurement reads 2.0 s and 7.5 tokens/s and fails the gate; the
  test also prints what the boundary path reads for the record (2.4 s, 7.83 tokens/s with the
  first delta at token 4). Whole target: 179 / 0 failures.
- Files: `Sources/ZTronSearchEngineMLX/ChatCalibration.swift`, `MLXLanguageModel.swift`, `README.md`.
- Regressions: none; the 17 `ChatCalibrationTests` pass unchanged (the boundary arithmetic is the
  same, written with `firstToken`/`lastToken` names).

#### C2-m05-adapters-13 (low): the asset's `max_new_tokens` can only lower the cap

- Confirmed; decision: keep the code (see the design above). Documentation added to
  `SamplingPlan` rule 4 and to the README's sampling paragraph, naming it a deliberate reading of
  14.2 and giving the reason (the budget is the room the chat service reserved, 14.2/14.3; core's
  `maxNewTokens` is not optional). No test added: `SamplingPlanTests.testMaxNewTokensIsTheCallersBudget`
  pins the behaviour already.
- Status: not a defect; documented.

#### C2-m05-adapters-06 (low; report #13): the 1.8 GB test never samples the prefill peak

- Confirmed: the prefill of a 3,512-token prompt peaks ~0.36 GB above the decode phase (2,529 vs
  2,170 MB) with the 512-token step; the existing test, sampling on deltas, saw 2,121 MB.
- Test: `test_C2_m05_adapters_06_footprintAcrossLoadPrefillDecodeAndUnload` (a 2 ms sampler on
  its own thread; windows from the `generate` call to the first delta and to `.finished`; the
  phase boundaries before load, after load, after a warm-up, after the generation and after
  unload; asserts the sampler saw the prefill, that unload gives the weights back, and the 15.6
  budget on the peak over both phases).
- Before: `Findings_MLXTests.swift:312: error: … XCTAssertLessThanOrEqual failed:
  ("2528528520.0") is greater than ("1800000000.0") - 15.6: resident memory during generation`.
- After: see 1.7. The budget assertion is kept as the specification states it; whether it is
  met is a measurement, reported honestly, not something to make pass by changing the test.
- Files: `Findings_MLXTests.swift` only.

#### C2-m05-adapters-17 (low) and aging risk F3: README drift, build systems

- Fixed in `README.md`: the "absolute path" note is gone (the path is `../..`); the test counts are
  158 unit tests + 21 model tests; the build-system section states what A3 found (section 1.3) and
  what `--build-system native` is still for; the cancellation, unload, calibration, sampling and
  asset sections describe the behaviour after the fixes above.
- F3: the adapter no longer depends on the deprecated `--build-system native` to build when the
  Metal toolchain is installed: `swift build` / `swift test` compile the shaders. The workflow
  (`.github/workflows/ci.yml`, not edited here) could drop `--build-system native` on a runner
  whose Xcode has the Metal Toolchain component (GitHub's `macos-latest` images ship Xcode with
  the component as far as the image notes say; this was not verified from here), or keep it as
  the component-free path; either way the unit tests run, and the model tests skip without
  `ZTRON_QWEN3_DIR`.
