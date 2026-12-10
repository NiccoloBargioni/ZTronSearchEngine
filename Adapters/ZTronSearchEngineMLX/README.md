# ZTronSearchEngineMLX

The reference local-LLM runtime of ZTronSearchEngine (specification section 14). It implements
core's `LocalLanguageModel` boundary on top of MLX, so the chat service in core can generate text
on the device without core ever linking MLX.

The package provides:

- `MLXLanguageModel`: the runtime. It loads a model from a local directory, applies the chat
  template that ships with the model, and streams `GenerationEvent`s.
- `Qwen3Asset`: the pinned description of the reference model, `mlx-community/Qwen3-1.7B-4bit`.
- `ChatCalibration`: the measurement behind the device gate (time to first token, decode rate).
- `ThinkBlockFilter`, `SamplingPlan`, `ModelAssetManifest`: the small pure pieces the runtime is
  built from. They are public because their rules are part of the runtime's behaviour.

## Why a separate package

mlx-swift declares `.iOS(.v17)` and `.macOS("14.0")`. Core's floor is iOS 15, and a package
cannot depend on one with a higher floor. Keeping the runtime here leaves core untouched: core
only declares the boundary, and the host injects this runtime through the `ZTronSearch` facade.

mlx-swift also needs its Metal shaders compiled into a `default.metallib`, which needs the Metal
Toolchain component of Xcode (`xcodebuild -showComponent MetalToolchain`). Xcode, `xcodebuild`
and, since Swift 6.4 uses the same build engine, plain `swift build` and `swift test` all compile
it once the component is installed; see "Build systems" below.

## Dependencies

Every remote dependency is pinned to an exact version. These are the versions the package was
built and tested with:

| Package | Version | Revision | Used for |
|---|---|---|---|
| [mlx-swift](https://github.com/ml-explore/mlx-swift) | 0.32.3 | `19601207e9a0de51e03ee6ec0c3c5f3784275075` | arrays, Metal backend (`MLX`) |
| [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) | 3.32.3 | `3b339ad6e3b3f44c8121ecff5131c7fd55e075e6` | model loading and token generation (`MLXLLM`, `MLXLMCommon`) |
| [swift-transformers](https://github.com/huggingface/swift-transformers) | 1.4.0 | `402a8a1105f52038b0949d9596981fc9e32bed17` | tokenizer and Jinja chat templates (`Tokenizers`, `Hub`) |
| ZTronSearchEngine (core) | by path | | the `LocalLanguageModel` boundary |

Notes:

- The LLM layer the specification calls "mlx-swift-lm" lives at `ml-explore/mlx-swift-lm`. It
  used to be the `Libraries/` directory of `ml-explore/mlx-swift-examples`.
- mlx-swift-lm 3.32.3 requires mlx-swift `0.32.3 ..< 0.33.0`. mlx-swift 0.33.0 exists and does
  not resolve with it.
- mlx-swift-lm 3.x no longer ships a tokenizer; the client brings one. This package uses the
  tokenizer of swift-transformers and adapts it in `LocalTokenizer.swift`. That is one more
  remote package than the specification's section 2 table lists for this package (core,
  mlx-swift, mlx-swift-lm): a tokenizer and a Jinja renderer have to come from somewhere, and
  vendoring them would be a new component rather than a dependency; the table should name it.
  swift-transformers brings these
  transitive packages: swift-jinja 3.1.0, swift-huggingface 1.0.0, swift-collections 1.7.6,
  swift-crypto 4.5.2, swift-asn1 1.7.4, yyjson 0.13.0, EventSource 1.6.0. swift-numerics 1.1.1
  comes with mlx-swift. swift-syntax 603.0.2 is resolved for a macro target of mlx-swift-lm that
  this package does not build. `Package.resolved` records all of them.
- swift-huggingface is a Hub client and is linked, but this package never creates it. Tokenizer
  files are read with Foundation, so loading a model opens no session and sends nothing.
- mlx-swift 0.32.3 needs Swift tools 6.3 and mlx-swift-lm 3.32.3 needs 6.2. This package's own
  manifest stays at tools version 6.0 and Swift 6 language mode.
- `Package.swift` points at core by path, `../..`: this package lives at
  `Adapters/ZTronSearchEngineMLX` in the ZTronSearchEngine repository.

## Link MLX once

Two copies of MLX in one process misbehave. The app must link MLX exactly once. If the app
already depends on mlx-swift for something else, it has to resolve to the same mlx-swift version
as this package (0.32.3), not add a second copy. Do not embed this package in two dynamic
frameworks that each bring their own MLX.

mlx-swift-lm's `MLXFoundationModels` product has a type that is also called `MLXLanguageModel`.
A file that imports both modules has to write `ZTronSearchEngineMLX.MLXLanguageModel`.

## Wiring it into a host

```swift
import ZTronSearchEngine
import ZTronSearchEngineMLX

// The pinned asset: every file with its SHA-256; see "The asset" below.
let asset = try Qwen3Asset.asset()

let runtime = MLXLanguageModel(asset: asset)

let engine = ZTronSearch(
    search: searchService,
    assets: assetKitAdapter,     // the host's ModelAssetProviding over ZTronAssetKit
    languageModel: runtime
)
```

`runtime.descriptor` is what the device gate reads: the asset, a 4,096-token working window,
the physical memory of a device sold with 6 GB, the OS floor, and the chat template's token
overhead (`MLXLanguageModel.chatMLTemplateOverhead`: 5 tokens per message and 7 per prompt,
measured with Qwen3's tokenizer and template), which core's prompt budget adds to the message
contents. The memory floor is a byte count the gate compares with `ProcessInfo.physicalMemory`,
and iOS reports less than the marketed size (the repository's fixtures record 3,952,000,000
bytes for a device sold as 4 GB; a 6 GB one reports about 5.5-5.9 × 10⁹), so the floor is
4.5 GiB (`MLXLanguageModel.minimumPhysicalMemory`, 4,831,838,208 bytes): the midpoint between
what 4 GB and 6 GB devices report, which admits every 6 GB device and no 4 GB one. The OS floor
is iOS 17.0 in an iOS build and macOS 14.0 in a macOS build, because the gate compares it with
the version the process runs on and a Mac reports its macOS version. Core then drives the
runtime through the boundary alone: `load(from:)` with the directory the asset provider reports
as available, `countTokens(_:)`, `generate(_:)`, `unload()`.

## How the runtime behaves

**Local files only.** `load(from:)` reads `config.json`, `tokenizer.json`,
`tokenizer_config.json` and the `.safetensors` weights from the directory. It first checks, with
plain file inspection, that these exist and that the directory ships a chat template; a directory
that cannot work fails with an `MLXLanguageModelError` before MLX is touched. The tokenizer files
are parsed with Foundation while mlx-swift-lm reads the weights (about 0.27 s for a tokenizer of
Qwen3's size on an M3, measured on a synthetic `tokenizer.json`).

**Its own thread.** `MLXLanguageModel` is an actor with a custom executor backed by one dedicated
thread. Applying the chat template, the prompt prefill and every decode step run on that thread,
never on Swift's cooperative pool. A generation is one uninterrupted job on it; other calls to
the same instance wait behind it. mlx-swift-lm reads the weight files on a global dispatch queue.

**Chat template.** Messages are rendered with the template of the asset (the `chat_template` of
`tokenizer_config.json`, or `chat_template.jinja` / `chat_template.json` when the asset has one).
No template is written by hand anywhere. A directory without a usable template does not load,
and that is decided before the weights are read: a template string must hold a character that is
not whitespace, a list of named templates must hold a `default` entry with such a string (the
one the tokenizer library renders when no tools are passed), and a template file that is present
is the template, so a blank one is a broken asset rather than a reason to fall back.

**Thinking.** The template receives `enable_thinking`, `false` unless `options.thinking` is set.
With `false`, Qwen3's template closes an empty think block in the prompt and the model answers
directly. Whatever the model does, `ThinkBlockFilter` removes every `<think>…</think>` block
before `.delta`, also when a tag is split across tokens. Tokens inside a block still count in
`.usage`.

**Events.** `.delta` for each decoded piece of visible text, then one `.usage(prompt:generated:)`,
then one `.finished`. `.endOfTurn` when the model emits an end-of-sequence token, `.maxTokens`
when the token budget is spent, `.cancelled` when the generation was stopped. Errors found before
the first token (no model loaded, an empty request, a prompt that does not fit) end the stream by
throwing.

**Sampling.** Defaults are temperature 0.7, top-p 0.8 and at most 512 new tokens. The asset's
`generation_config.json` wins over those defaults when it is present, and an explicit request
option wins over both: `temperature` and `topP` are optional in `GenerationOptions`, and `nil`
means the request leaves the choice to the asset and the defaults. MLX samples with `Float`
values, so the plan narrows them and then makes them safe (`SamplingPlan.mlxTemperature`,
`mlxTopP`): a temperature `Float` cannot invert is greedy, one it cannot hold is the largest
finite one, and a top-p below `Float.ulpOfOne` is raised to it. `top_k` and `repetition_penalty` come
from the asset alone. `maxNewTokens` is the caller's budget: the asset can lower the default but
never raise it. That is a deliberate reading of section 14.2's "the asset's
`generation_config.json` wins when present": the budget is the room the chat service reserved
for the reply inside the context window (14.2 "a 512-token reply", 14.3 rule 2), an asset that
raised it would overrun that room, and core's `maxNewTokens` is not optional, so an explicit 512
cannot be told from the default. The asset wins for the sampling settings proper. `options.seed`
seeds the sampler; `nil` uses system entropy. The full rule is on `SamplingPlan`. The Qwen3
repository has no `generation_config.json`, so the defaults apply to the reference model as they
are.

**Context window.** The prompt plus the reply never exceed `descriptor.contextWindow`. A prompt
that leaves no room throws `promptTooLong`; a reply that reaches the edge of the window ends with
`.maxTokens`.

**Cancellation.** A generation stops when the consumer of its stream goes away (its task is
cancelled or it stops iterating), when `cancelGenerations()` is called and when `unload()` is
called. The flag is checked before every token: after it is set, no token is requested and no
text is emitted; at most the token that was being computed completes. During the prompt prefill,
cancellation takes effect between two prefill chunks of `Tuning.prefillStepSize` tokens, 64 by
default. The runtime waits for each chunk to be evaluated before the next is submitted, so one
chunk is in flight when the cancellation is seen; mlx-swift-lm would otherwise run several
chunks ahead and a cancellation would wait for all of them. Measured on an M3 with the machine
heavily loaded (see `Verification/fixes/mlx.md`): with the model's own 512-token step a
cancellation a third of the way into a 3,500-token prefill took 0.6 to 1.3 s to end the
generation; with 64-token chunks it took 59 to 98 ms (one run at a load average above 300 reached
176 ms), against the 150 ms of specification section 15.6. `nil` keeps the model's own step (512
for Qwen3); `Tuning(prefillStepSize: 32)` halves the latency again for a few per cent of prefill
throughput.

A consumer whose task was cancelled cannot receive anything more: `AsyncThrowingStream` ends for
it at that moment. So `.usage` and `.finished(.cancelled)` reach only consumers that keep reading
after the generation was stopped by `cancelGenerations()` or `unload()`. `cancelGenerations()` is
not part of core's protocol; it is the way to stop a generation and still learn how many tokens it
produced.

Cancel generation before the app goes to the background: iOS does not let a backgrounded app
submit GPU work.

**Unload.** `unload()` cancels running and waiting generations, frees the weights, the tokenizer
and the template, and clears MLX's buffer cache. The files stay on disk. A `load` under way is
abandoned: its callers get `loadSuperseded` at once, but mlx-swift-lm 3.32.3 reads the weights
without a cancellation point, so the bytes already read stay until the read ends (within the
load time, 0.5 to 4 s) and are dropped then. A `load` issued meanwhile waits for that read to end
before it starts its own, so one copy of the weights is being read at any time. A caller of
`load` whose task is cancelled stops waiting with `CancellationError`; the load goes on for the
other callers.

**Token counts.** `countTokens(_:)` uses the model's tokenizer. After `unload()` the tokenizer
alone is loaded again from the last directory on first use, so counts stay exact between an idle
unload and the next load. Before the first successful load there is no tokenizer; the result is
then the number of UTF-8 bytes of the text's NFC form, an upper bound for a byte-level BPE
tokenizer that normalizes to NFC first, as Qwen3's does (NFC expands some code points, so the
text's own byte count would not be one), not a count.

**MLX buffer cache.** `load` sets MLX's process-wide buffer cache limit to 32 MB
(`Tuning.bufferCacheLimit`; `nil` leaves MLX's setting alone). MLX's default lets the cache grow
to gigabytes.

## Calibration

Core owns the device gate and stores its verdict (specification section 14.4). This package
provides the measurement, and it uses nothing beyond `countTokens` and `generate`:

```swift
let calibration = try await runtime.calibrate()          // after the first load
let enabled = calibration.passes()                       // <= 3 s to first token, >= 8 tokens/s
```

`runtime.calibrate()` times the tokens themselves, as the runtime's thread produces them, so a
token that shows no text (a think block the model opens anyway, a held-back `<`, an incomplete
character) counts where it belongs. `ChatCalibration.measure(_:)` does the same for any
`LocalLanguageModel` through the boundary alone, where the first `.delta` stands for the first
token and `.finished` for the last: exact when the first token is visible, which the request
below makes the normal case. Core cannot import this package: its device gate issues a request
of its own (`ChatService.calibrationRequest()`: a repeated sentence of at least 512 tokens by
`countTokens`, the same instruction and the same options as below) and measures through the
boundary, so the two measurements agree on the request and differ only in the instant a token
is observed. The request, for either side to issue:

- One `user` message whose text has at least 512 tokens by `countTokens` (grow a passage word by
  word until the count reaches 512) and ends with an instruction that asks for a long answer.
  The chat template adds 12 tokens (Qwen3, thinking off), so slightly more than 512 tokens are
  prefilled; `.usage` reports the exact number.
- `GenerationOptions(temperature: 0, topP: 1, maxNewTokens: 64, seed: 0, thinking: false)`.
- Time to first token: from the call to `generate` to the first token (the first `.delta`
  through the boundary).
- Decode rate: `(generated - 1) / (time of the last token - time of the first token)`, with
  `generated` from `.usage` (`.finished` and the first `.delta` through the boundary).

The first generation after a load also compiles MLX's GPU kernels, so the calibration run is the
slowest generation the device will see.

## The asset

`mlx-community/Qwen3-1.7B-4bit`, pinned to commit `3b1b1768f8f8cf8351c712464f906e86c2b8269e`
(2025-04-28, the head of `main` when it was pinned on 2026-11-14). The asset lists the four files
the runtime reads; `Qwen3Asset.asset()` is the `ModelAsset` a host hands to core.

| File | Bytes | SHA-256 | Git blob id |
|---|---:|---|---|
| `config.json` | 937 | `507a6701220524eb8b283425bf0856a9ae4f21f4052e563896ddd668994b1dc7` (pinned from the file) | `0a78ffc3980b062021a450199988d0ed8537239d` |
| `model.safetensors` | 968,080,210 | `0e86d9677e519323849eac1bc272caae88567a481ff188c431f70be543d9995f` (published) | (LFS) |
| `tokenizer.json` | 11,422,654 | `aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4` (published) | (LFS) |
| `tokenizer_config.json` | 9,706 | `253153d0738ceb4c668d2eff957714dd2bea0b56de772a9fdccd96cbf517e6a0` (pinned from the file) | `7345216a0785dc7086e8c245b2a9d3896ce2b756` |

Total: 979,513,507 bytes. The specification's "968 MB" is the weights file alone
(968,080,210 bytes); the whole repository is 984,015,687 bytes.

Two manifests describe the files. `Qwen3Asset.verifiedManifest` is what the public Hugging Face
metadata of the commit verifies: it publishes a SHA-256 only for files stored through Git LFS,
and for `config.json` and `tokenizer_config.json`, kept in Git itself, only the Git blob id (the
SHA-1 of `"blob <size>\0"` followed by the bytes). The two LFS checksums were cross-checked: the
Git LFS pointer rebuilt from each SHA-256 and size hashes to the blob id the commit's tree lists
for that file. `Qwen3Asset.pinnedManifest` is the complete manifest: the verified one plus the
two SHA-256 values, which `Scripts/pin-qwen3-asset.swift` computed on 2026-11-19 from a local
copy of the files after checking the copy byte for byte against the verified manifest (sizes,
the published SHA-256s, the two blob ids). `Scripts/qwen3-1.7b-4bit.manifest.json` is the same
text; unit tests keep the files and the constants equal.

What ties a SHA-256 to the pinned commit is the bytes: the SHA-256 and the Git blob id are two
digests of the same bytes, so the SHA-256 of `config.json` is tied to the commit because it was
computed from the bytes whose blob id the commit lists. Without the bytes nothing relates the
two, which is why `ModelAssetManifest.validate(against:)` only checks a manifest for consistency
with what its reference knows (identity, file set, sizes, agreement with every known checksum,
and a blob id next to any SHA-256 the reference does not know), and why
`ModelAssetManifest.verify(contentsOf:)` exists: it reads the local files once, computes both
digests (`ModelFileDigest`) and checks them against the manifest.

The repository's other files are not part of the asset: `vocab.json` (2,776,833 bytes),
`merges.txt` (1,671,853), `model.safetensors.index.json` (49,731), `added_tokens.json` (707),
`special_tokens_map.json` (613), `README.md` (873), `.gitattributes` (1,570). The tokenizer is
built from `tokenizer.json`, and the weights are found by name. The repository has no
`generation_config.json` and no separate chat template file: the template is inside
`tokenizer_config.json`.

### How the two checksums were pinned, and how to check a copy

`Scripts/pin-qwen3-asset.swift` reads `Scripts/qwen3-1.7b-4bit.verified.json` (the same content
as `Qwen3Asset.verifiedManifestJSON`), checks every local file against it (size, SHA-256 where
published, Git blob id otherwise) and writes a manifest in which every file has a SHA-256. A copy
that is not byte for byte the pinned commit is rejected with the list of differences. Nothing is
downloaded:

```sh
swift Scripts/pin-qwen3-asset.swift /path/to/Qwen3-1.7B-4bit --output Scripts/qwen3-1.7b-4bit.manifest.json
```

The output is `Qwen3Asset.pinnedManifestJSON`; running the script again on a copy of the pinned
revision reproduces it. A host that keeps a manifest of its own can still build the asset from a
file, `Qwen3Asset.asset(pinnedManifestAt:)`, or from a value, `asset(pinnedBy:)`: the manifest is
validated against `verifiedManifest` and against `pinnedManifest`, so it must name the same
asset, revision, files and sizes, agree with every published and pinned checksum, and carry the
blob ids next to the two pinned SHA-256s. To check a local copy of the files themselves:

```swift
try Qwen3Asset.pinnedManifest.verify(contentsOf: directory)   // sizes, SHA-256s and blob ids of the bytes
```

Sizes and digests follow symbolic links (`ModelFileDigest` reads the file a link points to and
takes its size from the opened file), so a Hugging Face cache snapshot and the directory the
asset provider produces, which hold one link per file, verify like copies; the pin script does
the same. The integration test `testDirectoryIsThePinnedRevision` hashes the copy the same way
and prints the complete manifest. A manifest's sizes must also add up to a total the free-disk
rule can double: `validate()` refuses a sum that overflows or exceeds half of `Int64.max`, and
`totalBytes` saturates instead of trapping on a manifest that was not validated.

## Tests

### Unit tests

158 tests. They need no weights and never evaluate MLX: the think filter, sampling precedence and
`generation_config.json` parsing, the token loop (stop reasons, usage, cancellation), the asset
manifests and the digests of local files, the descriptor, load failures, a load abandoned by
`unload()` or by a cancelled caller (with a stand-in weight reader), the prefill chunk loop over
scripted chunks, the tokenizer bridge and chat template on a tiny tokenizer written to a
temporary directory, the dedicated thread, and the calibration arithmetic on scripted tokens and
event streams. `Findings_MLXTests` holds the tests written for the verification findings
(`Verification/REPORT.md`, ids `C2-m05-adapters-*`), one method per finding.

```sh
xcodebuild test -scheme ZTronSearchEngineMLX -destination 'platform=macOS' -derivedDataPath .build/xcode
```

### Integration tests

`Qwen3IntegrationTests` runs the real model against specification section 15.6: load time, time
to first token and decode rate over 20 runs, cancellation latency, footprint during generation,
seed reproducibility, thinking mode, the context window, and the verification of the local files
against the pinned revision. `Findings_MLXTests` adds the chat template's token overhead, the
footprint across load, prefill, decode and unload, the cancellation latency during the prefill
for several step sizes, and the check of the local copy against `pinnedManifest`. They need MLX's
Metal shaders and the model directory; 21 tests in all, skipped with a message that says so when
`ZTRON_QWEN3_DIR` is not set:

```sh
TEST_RUNNER_ZTRON_QWEN3_DIR=/path/to/Qwen3-1.7B-4bit \
  xcodebuild test -scheme ZTronSearchEngineMLX -destination 'platform=macOS' -derivedDataPath .build/xcode
```

`xcodebuild` passes variables prefixed with `TEST_RUNNER_` to the test process without the
prefix. In a build without the Metal shaders the tests that evaluate MLX are skipped as well; the
ones that only hash files or render the chat template (`testDirectoryIsThePinnedRevision`,
`test_C2_m05_adapters_08_thePinnedManifestDescribesTheLocalCopy`,
`test_report08_chatTemplateTokenOverheadOfQwen3`) run anywhere.

The grounded-answers target of section 15.6 (100-question golden set: at least 90% cite a correct
source, 100% of unknown citations dropped, at least 80% decline when the sources do not cover the
question) is measured against the real model by
`test_D47_groundedAnswersGoldenSetAgainstTheRealModel`, which runs core's `ChatGoldenSet` through
`ChatGoldenHarness` (both in the `ZTronSearchFixtures` product of the core package, a dependency
of this test target) over `GoldenCorpus`, with the chat service's own retrieval, prompt and
citation parsing, greedily and seeded. A hundred turns of the model take 20-40 minutes, so it
runs only when `ZTRON_RUN_GOLDEN_SET=1` is set next to `ZTRON_QWEN3_DIR`:

```sh
TEST_RUNNER_ZTRON_QWEN3_DIR=/path/to/Qwen3-1.7B-4bit TEST_RUNNER_ZTRON_RUN_GOLDEN_SET=1 \
  xcodebuild test -scheme ZTronSearchEngineMLX -destination 'platform=macOS' -derivedDataPath .build/xcode \
  -only-testing:ZTronSearchEngineMLXTests/Findings_MLXTests/test_D47_groundedAnswersGoldenSetAgainstTheRealModel
```

It prints the report, every question that missed its target and the answers to the uncovered
questions; the measured rates are in `Verification/fixes/mlx.md`.

The measurements taken on 2026-11-19 (Apple M3, 24 GB, macOS 27.0, Xcode 27.0, machine heavily
loaded by other builds) are in `Verification/fixes/mlx.md`.

### Build systems

Checked on 2026-11-19 with Xcode 27.0 (Swift 6.4) and the Metal Toolchain component installed:

- `xcodebuild test` (above) compiles mlx-swift's Metal shaders into
  `Build/Products/Debug/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib` and copies the
  bundle into the test bundle. First build and the unit tests: 1.5 minutes on the M3.
- `swift build` and `swift test` (Swift 6.4's default build system, the same engine as Xcode)
  compile the shaders too, into `.build/out/Products/Debug/mlx-swift_Cmlx.bundle` (3.5 minutes
  for the first build on a loaded machine), and `swift test` with `ZTRON_QWEN3_DIR` set runs the
  integration tests against the real model: see `Verification/fixes/mlx.md` section 1.3 for what
  was run. Without the Metal Toolchain component these builds fail at the shader step.
- `swift test --build-system native` (SwiftPM's legacy build system, deprecated in Swift 6.4 with
  a warning to that effect) skips the shaders, so the unit tests run but every test that evaluates
  MLX is skipped. It is the only way to build without the component. `.github/workflows/ci.yml`
  still uses it.

## Layout

```
Package.swift
Sources/ZTronSearchEngineMLX/
  MLXLanguageModel.swift          the actor: load, unload, countTokens, generate
  DedicatedThreadExecutor.swift   the serial executor on the runtime's own thread
  GenerationLoop.swift            the token loop, free of MLX types
  GenerationCancellation.swift    cancellation flags of running and waiting generations
  ThinkBlockFilter.swift          streaming removal of <think> blocks
  SamplingPlan.swift              generation_config.json and option precedence
  LocalTokenizer.swift            directory checks, tokenizer bridge, local tokenizer loader, JSON conversion
  ChatCalibration.swift           the calibration request and measurement, token timing
  ModelAssetManifest.swift        manifest of a pinned repository revision, digests of local files
  Qwen3Asset.swift                the reference model's verified and pinned manifests, the asset
  MLXLanguageModelError.swift     errors
Scripts/
  pin-qwen3-asset.swift           completes the manifest from a local copy of the files
  qwen3-1.7b-4bit.verified.json   the verified manifest the script completes
  qwen3-1.7b-4bit.manifest.json   the complete manifest the script wrote (= Qwen3Asset.pinnedManifestJSON)
Tests/ZTronSearchEngineMLXTests/  unit tests, Qwen3IntegrationTests, Findings_MLXTests
```
