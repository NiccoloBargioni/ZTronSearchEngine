import Foundation
import ZTronSearchEngine

/// The reference model of specification section 14.2: `mlx-community/Qwen3-1.7B-4bit`.
///
/// The asset is pinned to one commit of the repository and lists the four files the runtime
/// reads. Two manifests describe them:
///
/// - ``verifiedManifest``: what the public Hugging Face metadata of the commit verifies. It
///   publishes a SHA-256 only for files stored through Git LFS; for the two small files kept in
///   Git itself it publishes the Git blob id (a SHA-1), so their SHA-256 is left out.
/// - ``pinnedManifest``: the complete manifest. `Scripts/pin-qwen3-asset.swift` wrote it from a
///   local copy of the files on 2026-11-19 after checking the copy byte for byte against
///   ``verifiedManifest`` (size, published SHA-256, Git blob id): the two missing SHA-256 values
///   are the digests of the very bytes whose blob ids the commit lists.
///
/// | File | Bytes | SHA-256 | Git blob id |
/// |---|---|---|---|
/// | `config.json` | 937 | pinned from the file | `0a78ffc3…239d` |
/// | `model.safetensors` | 968,080,210 | published (Git LFS) | — |
/// | `tokenizer.json` | 11,422,654 | published (Git LFS) | — |
/// | `tokenizer_config.json` | 9,706 | pinned from the file | `7345216a…b756` |
///
/// ``asset()`` is the `ModelAsset` a host hands to core; nothing has to be downloaded or run
/// first. The repository's other files (`vocab.json`, `merges.txt`, `added_tokens.json`,
/// `special_tokens_map.json`, `model.safetensors.index.json`, `README.md`, `.gitattributes`)
/// repeat what `tokenizer.json` holds or are not read at all, so they are not part of the asset.
/// The repository has no `generation_config.json`: the sampling defaults of the specification
/// apply to this model unchanged.
public enum Qwen3Asset {
    /// The identifier core knows the asset by.
    public static let id = "qwen3-1.7b-4bit"

    /// The Hugging Face repository.
    public static let repository = "mlx-community/Qwen3-1.7B-4bit"

    /// The pinned commit of ``repository``: the repository's only revision of the weights,
    /// last modified on 2025-04-28 and still the head of `main` when it was pinned on 2026-11-14.
    public static let revision = "3b1b1768f8f8cf8351c712464f906e86c2b8269e"

    /// The manifest of the pinned revision as far as public metadata verifies it, as JSON.
    ///
    /// `Scripts/qwen3-1.7b-4bit.verified.json` holds the same text for the pinning script; a unit
    /// test keeps the two equal.
    public static let verifiedManifestJSON = """
        {
          "files" : [
            {
              "byteCount" : 937,
              "gitBlobSHA1" : "0a78ffc3980b062021a450199988d0ed8537239d",
              "name" : "config.json"
            },
            {
              "byteCount" : 968080210,
              "name" : "model.safetensors",
              "sha256" : "0e86d9677e519323849eac1bc272caae88567a481ff188c431f70be543d9995f"
            },
            {
              "byteCount" : 11422654,
              "name" : "tokenizer.json",
              "sha256" : "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"
            },
            {
              "byteCount" : 9706,
              "gitBlobSHA1" : "7345216a0785dc7086e8c245b2a9d3896ce2b756",
              "name" : "tokenizer_config.json"
            }
          ],
          "id" : "qwen3-1.7b-4bit",
          "repository" : "mlx-community/Qwen3-1.7B-4bit",
          "revision" : "3b1b1768f8f8cf8351c712464f906e86c2b8269e"
        }
        """

    /// The complete manifest of the pinned revision, as `Scripts/pin-qwen3-asset.swift` wrote it
    /// from the files: ``verifiedManifestJSON`` plus the SHA-256 of `config.json` and of
    /// `tokenizer_config.json`, computed from the bytes whose Git blob ids the commit lists.
    ///
    /// `Scripts/qwen3-1.7b-4bit.manifest.json` holds the same text; a unit test keeps the two equal.
    public static let pinnedManifestJSON = """
        {
          "files" : [
            {
              "byteCount" : 937,
              "gitBlobSHA1" : "0a78ffc3980b062021a450199988d0ed8537239d",
              "name" : "config.json",
              "sha256" : "507a6701220524eb8b283425bf0856a9ae4f21f4052e563896ddd668994b1dc7"
            },
            {
              "byteCount" : 968080210,
              "name" : "model.safetensors",
              "sha256" : "0e86d9677e519323849eac1bc272caae88567a481ff188c431f70be543d9995f"
            },
            {
              "byteCount" : 11422654,
              "name" : "tokenizer.json",
              "sha256" : "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"
            },
            {
              "byteCount" : 9706,
              "gitBlobSHA1" : "7345216a0785dc7086e8c245b2a9d3896ce2b756",
              "name" : "tokenizer_config.json",
              "sha256" : "253153d0738ceb4c668d2eff957714dd2bea0b56de772a9fdccd96cbf517e6a0"
            }
          ],
          "id" : "qwen3-1.7b-4bit",
          "repository" : "mlx-community/Qwen3-1.7B-4bit",
          "revision" : "3b1b1768f8f8cf8351c712464f906e86c2b8269e"
        }
        """

    /// ``verifiedManifestJSON``, decoded.
    ///
    /// It is partial: `config.json` and `tokenizer_config.json` have no SHA-256, so
    /// `verifiedManifest.asset()` throws. ``asset()`` builds the asset from ``pinnedManifest``.
    public static let verifiedManifest: ModelAssetManifest = {
        do {
            return try ModelAssetManifest(json: Data(verifiedManifestJSON.utf8))
        } catch {
            preconditionFailure("Qwen3Asset.verifiedManifestJSON does not decode: \(error)")
        }
    }()

    /// ``pinnedManifestJSON``, decoded. Complete: every file has its SHA-256.
    public static let pinnedManifest: ModelAssetManifest = {
        do {
            return try ModelAssetManifest(json: Data(pinnedManifestJSON.utf8))
        } catch {
            preconditionFailure("Qwen3Asset.pinnedManifestJSON does not decode: \(error)")
        }
    }()

    /// The size of the download in bytes: 979,513,507, of which the weights are 968,080,210.
    public static var totalBytes: Int64 {
        verifiedManifest.totalBytes
    }

    /// The `ModelAsset` of the pinned revision, from ``pinnedManifest``.
    ///
    /// This is what a host hands to core. It is validated against ``verifiedManifest`` like any
    /// other manifest, so a change to either constant that contradicts the public metadata is
    /// caught here and by the unit tests.
    public static func asset() throws -> ModelAsset {
        try asset(pinnedBy: pinnedManifest)
    }

    /// The `ModelAsset` for the pinned revision, from a complete manifest of the caller's.
    ///
    /// `manifest` must describe the same asset and revision as ``verifiedManifest``, list the same
    /// files with the same sizes, agree with every checksum that is verified or pinned, and carry
    /// a SHA-256 for every file. The two SHA-256 values public metadata cannot confirm must equal
    /// the ones ``pinnedManifest`` carries, which were computed from the files at the pinned
    /// revision, and come with the matching Git blob ids. See
    /// ``ModelAssetManifest/validate(against:)`` for what the checks are, and
    /// ``ModelAssetManifest/verify(contentsOf:)`` to check a local copy of the files themselves.
    public static func asset(pinnedBy manifest: ModelAssetManifest) throws -> ModelAsset {
        try manifest.validate(against: verifiedManifest)
        try manifest.validate(against: pinnedManifest)
        return try manifest.asset()
    }

    /// The `ModelAsset` for the pinned revision, from a JSON file in the form
    /// `Scripts/pin-qwen3-asset.swift` writes; ``asset()`` needs no file.
    public static func asset(pinnedManifestAt url: URL) throws -> ModelAsset {
        try asset(pinnedBy: ModelAssetManifest(contentsOf: url))
    }
}
