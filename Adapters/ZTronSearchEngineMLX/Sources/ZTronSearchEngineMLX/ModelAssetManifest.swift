import CryptoKit
import Foundation
import ZTronSearchEngine

/// The files of one model repository at one pinned revision, with the checksums that are known.
///
/// A manifest is the JSON form of a `ModelAsset` before every checksum is known. Hugging Face
/// publishes the SHA-256 of files stored through Git LFS; for the small files kept in Git itself
/// it only publishes the Git blob id (a SHA-1). A manifest can therefore be *partial*: every file
/// has a name and a byte count, and each has a SHA-256, a Git blob id, or both.
///
/// `Scripts/pin-qwen3-asset.swift` turns a partial manifest into a complete one from a local copy
/// of the files, and ``asset()`` turns a complete manifest into the `ModelAsset` core works with.
///
/// ## What ties a SHA-256 to the pinned commit
///
/// A Git blob id is `sha1("blob <size>\0" + bytes)`; a SHA-256 is `sha256(bytes)`. The two are
/// independent digests of the same bytes, so a SHA-256 is *tied* to the pinned commit exactly
/// when the bytes whose blob id the commit lists for the file hash to it. Establishing the tie
/// needs the bytes: ``verify(contentsOf:)`` computes both digests from a local file and checks
/// them against the manifest. Without the bytes, ``validate(against:)`` can only check that the
/// manifest is consistent with what its reference knows; a blob id that merely accompanies a
/// SHA-256 proves nothing about it.
public struct ModelAssetManifest: Sendable, Hashable, Codable {
    /// One file of the repository.
    public struct File: Sendable, Hashable, Codable {
        /// Path of the file inside the repository.
        public let name: String
        /// Size in bytes.
        public let byteCount: Int64
        /// Lowercase hexadecimal SHA-256 of the file; `nil` when it has not been pinned yet.
        public let sha256: String?
        /// Lowercase hexadecimal Git blob id of the file (SHA-1 of `"blob <size>\0"` followed by
        /// the content); `nil` for files stored through Git LFS, whose blob is only a pointer.
        public let gitBlobSHA1: String?

        /// Creates a file entry.
        public init(name: String, byteCount: Int64, sha256: String? = nil, gitBlobSHA1: String? = nil) {
            self.name = name
            self.byteCount = byteCount
            self.sha256 = sha256
            self.gitBlobSHA1 = gitBlobSHA1
        }
    }

    /// Why a manifest cannot be used.
    public enum ManifestError: Error, Sendable, Hashable {
        /// The revision is a moving reference such as `"main"`, or is empty.
        case unpinnedRevision(String)
        /// The manifest lists no file.
        case noFiles
        /// A file is listed twice.
        case duplicateFile(String)
        /// A byte count is negative.
        case invalidByteCount(file: String)
        /// The byte counts add up past what the free-disk rule can double (specification
        /// section 14.4 asks for twice the total): their sum overflows `Int64` or exceeds
        /// `Int64.max / 2`.
        case invalidByteTotal
        /// A checksum is not lowercase hexadecimal of the right length.
        case malformedChecksum(file: String)
        /// These files have no SHA-256 yet.
        case missingChecksums([String])
        /// The manifest describes another asset or revision than the one expected.
        case identityMismatch(expected: String, found: String)
        /// The manifest does not list exactly the expected files.
        case fileSetMismatch(missing: [String], unexpected: [String])
        /// A file differs from what is known about the pinned revision.
        case fileMismatch(file: String, field: String)
        /// A file's SHA-256 is unknown to the reference and comes without the Git blob id the
        /// reference knows for the file.
        case unanchoredChecksum(file: String)
        /// ``verify(contentsOf:)`` found no such file in the directory.
        case localFileMissing(file: String)
        /// ``verify(contentsOf:)`` found a file whose size, SHA-256 or Git blob id is not the
        /// manifest's: the manifest does not describe these bytes.
        case localFileMismatch(file: String, field: String)
    }

    /// The asset identifier core uses, e.g. `"qwen3-1.7b-4bit"`.
    public let id: String
    /// The repository the files come from, e.g. `"mlx-community/Qwen3-1.7B-4bit"`.
    public let repository: String
    /// The pinned commit or tag. Never a branch name.
    public let revision: String
    /// The files, in a stable order.
    public let files: [File]

    /// Creates a manifest.
    public init(id: String, repository: String, revision: String, files: [File]) {
        self.id = id
        self.repository = repository
        self.revision = revision
        self.files = files
    }

    /// Decodes a manifest from JSON.
    public init(json data: Data) throws {
        self = try JSONDecoder().decode(ModelAssetManifest.self, from: data)
    }

    /// Reads a manifest from a JSON file.
    public init(contentsOf url: URL) throws {
        try self.init(json: Data(contentsOf: url))
    }

    /// The manifest as pretty-printed JSON with sorted keys, the form the pinning script writes.
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Sum of the byte counts. It saturates at `Int64.max` instead of trapping on counts that
    /// ``validate()`` would refuse, and counts a negative size as zero.
    public var totalBytes: Int64 {
        files.reduce(Int64(0)) { total, file in
            let (sum, overflow) = total.addingReportingOverflow(max(0, file.byteCount))
            return overflow ? Int64.max : sum
        }
    }

    /// Names of the files that have no SHA-256 yet.
    public var filesMissingSHA256: [String] {
        files.filter { $0.sha256 == nil }.map(\.name)
    }

    /// `true` when every file has a SHA-256.
    public var isComplete: Bool {
        filesMissingSHA256.isEmpty
    }

    /// Checks the manifest's own consistency: a pinned revision, at least one file, no duplicate,
    /// no negative size, a total the free-disk rule can double, well-formed checksums.
    public func validate() throws {
        let moving: Set<String> = ["", "main", "master", "head", "latest"]
        guard !moving.contains(revision.lowercased()) else {
            throw ManifestError.unpinnedRevision(revision)
        }
        guard !files.isEmpty else {
            throw ManifestError.noFiles
        }
        var seen = Set<String>()
        var total: Int64 = 0
        for file in files {
            guard seen.insert(file.name).inserted else {
                throw ManifestError.duplicateFile(file.name)
            }
            guard file.byteCount >= 0 else {
                throw ManifestError.invalidByteCount(file: file.name)
            }
            // Core checks for twice the total before a download; the total and its double must
            // both be representable.
            let (sum, overflow) = total.addingReportingOverflow(file.byteCount)
            guard !overflow, sum <= Int64.max / 2 else {
                throw ManifestError.invalidByteTotal
            }
            total = sum
            if let sha256 = file.sha256, !Self.isLowercaseHex(sha256, length: 64) {
                throw ManifestError.malformedChecksum(file: file.name)
            }
            if let gitBlobSHA1 = file.gitBlobSHA1, !Self.isLowercaseHex(gitBlobSHA1, length: 40) {
                throw ManifestError.malformedChecksum(file: file.name)
            }
        }
    }

    /// Checks this manifest for consistency with `reference`, what is known about the pinned
    /// revision.
    ///
    /// The checks, in order: ``validate()``; the same asset, repository and revision; the same
    /// files; the same size for each file; equality with every SHA-256 and every Git blob id
    /// `reference` knows; and, for a SHA-256 that `reference` does not know, the presence of the
    /// Git blob id `reference` knows for that file (``ManifestError/unanchoredChecksum(file:)``
    /// otherwise), the form in which the pinning script writes a newly computed value.
    ///
    /// That presence check is not the tie described in the type's documentation: without the
    /// bytes, nothing relates a SHA-256 to a blob id, and a manifest that copies the reference's
    /// blob id next to an invented SHA-256 passes here. A SHA-256 is tied to the commit by whoever
    /// computed it from the bytes whose blob id the commit lists: the pinning script, or
    /// ``verify(contentsOf:)`` on a local copy. A reference that knows the SHA-256 itself, like
    /// `Qwen3Asset.pinnedManifest`, makes the check complete.
    public func validate(against reference: ModelAssetManifest) throws {
        try validate()
        let identity = "\(id) \(repository)@\(revision)"
        let expectedIdentity = "\(reference.id) \(reference.repository)@\(reference.revision)"
        guard identity == expectedIdentity else {
            throw ManifestError.identityMismatch(expected: expectedIdentity, found: identity)
        }

        let ours = Dictionary(files.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let theirs = Dictionary(reference.files.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let missing = theirs.keys.filter { ours[$0] == nil }.sorted()
        let unexpected = ours.keys.filter { theirs[$0] == nil }.sorted()
        guard missing.isEmpty && unexpected.isEmpty else {
            throw ManifestError.fileSetMismatch(missing: missing, unexpected: unexpected)
        }

        for expected in reference.files {
            guard let file = ours[expected.name] else { continue }
            guard file.byteCount == expected.byteCount else {
                throw ManifestError.fileMismatch(file: file.name, field: "byteCount")
            }
            if let sha256 = expected.sha256, let found = file.sha256, found != sha256 {
                throw ManifestError.fileMismatch(file: file.name, field: "sha256")
            }
            if let gitBlobSHA1 = expected.gitBlobSHA1, let found = file.gitBlobSHA1, found != gitBlobSHA1 {
                throw ManifestError.fileMismatch(file: file.name, field: "gitBlobSHA1")
            }
            if file.sha256 != nil, expected.sha256 == nil, expected.gitBlobSHA1 != nil, file.gitBlobSHA1 == nil {
                throw ManifestError.unanchoredChecksum(file: file.name)
            }
        }
    }

    /// Checks the files in `directory` against this manifest: the tie, with the bytes present.
    ///
    /// Every file is read once and its size, SHA-256 and Git blob id are compared with the values
    /// the manifest carries. A manifest that lies about a SHA-256, or whose blob id belongs to
    /// other bytes than its SHA-256, fails here even though ``validate(against:)`` cannot see it.
    ///
    /// - Throws: ``ManifestError/localFileMissing(file:)``, ``ManifestError/localFileMismatch(file:field:)``
    ///   with the field (`byteCount`, `sha256` or `gitBlobSHA1`), the errors of ``validate()``, and
    ///   a reading error.
    public func verify(contentsOf directory: URL) throws {
        try validate()
        for file in files {
            let url = directory.appendingPathComponent(file.name)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ManifestError.localFileMissing(file: file.name)
            }
            let digest = try ModelFileDigest(contentsOf: url)
            guard digest.byteCount == file.byteCount else {
                throw ManifestError.localFileMismatch(file: file.name, field: "byteCount")
            }
            if let sha256 = file.sha256, sha256 != digest.sha256 {
                throw ManifestError.localFileMismatch(file: file.name, field: "sha256")
            }
            if let gitBlobSHA1 = file.gitBlobSHA1, gitBlobSHA1 != digest.gitBlobSHA1 {
                throw ManifestError.localFileMismatch(file: file.name, field: "gitBlobSHA1")
            }
        }
    }

    /// The `ModelAsset` this manifest describes.
    ///
    /// - Throws: ``ManifestError/missingChecksums(_:)`` while a file has no SHA-256, and the
    ///   errors of ``validate()``.
    public func asset() throws -> ModelAsset {
        try validate()
        let missing = filesMissingSHA256
        guard missing.isEmpty else {
            throw ManifestError.missingChecksums(missing)
        }
        return ModelAsset(
            id: id,
            revision: revision,
            files: files.map { ModelFile(name: $0.name, byteCount: $0.byteCount, sha256: $0.sha256 ?? "") }
        )
    }

    private static func isLowercaseHex(_ string: String, length: Int) -> Bool {
        string.utf8.count == length
            && string.utf8.allSatisfy { ($0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9")) || ($0 >= UInt8(ascii: "a") && $0 <= UInt8(ascii: "f")) }
    }
}

extension ModelAssetManifest.ManifestError: LocalizedError {
    /// The error as one sentence, for logs and diagnostics.
    public var errorDescription: String? {
        switch self {
        case .unpinnedRevision(let revision):
            return "The revision \"\(revision)\" is not pinned; use a commit or a tag."
        case .noFiles:
            return "The manifest lists no file."
        case .duplicateFile(let name):
            return "The manifest lists \(name) twice."
        case .invalidByteCount(let file):
            return "The byte count of \(file) is negative."
        case .invalidByteTotal:
            return "The byte counts add up past what can be represented twice over."
        case .malformedChecksum(let file):
            return "A checksum of \(file) is not lowercase hexadecimal of the right length."
        case .missingChecksums(let names):
            return "No SHA-256 is pinned for: \(names.joined(separator: ", "))"
        case .identityMismatch(let expected, let found):
            return "The manifest describes \(found), not \(expected)."
        case .fileSetMismatch(let missing, let unexpected):
            return "The manifest's files differ from the pinned revision (missing: \(missing), unexpected: \(unexpected))."
        case .fileMismatch(let file, let field):
            return "\(file) differs from the pinned revision in \(field)."
        case .unanchoredChecksum(let file):
            return "The SHA-256 of \(file) comes without the Git blob id the pinned revision lists for it."
        case .localFileMissing(let file):
            return "The directory has no \(file)."
        case .localFileMismatch(let file, let field):
            return "The local \(file) is not the file the manifest describes: \(field) differs."
        }
    }
}

/// The size and the two digests of a local file, read once in 8 MB pieces.
///
/// `sha256` is the checksum a `ModelAsset` carries; `gitBlobSHA1` is the Git blob id,
/// `sha1("blob <size>\0" + bytes)`, the one Hugging Face publishes for files Git stores itself.
/// Both come from the same read of the same bytes, which is what makes one vouch for the other.
public struct ModelFileDigest: Sendable, Hashable {
    /// Size in bytes.
    public let byteCount: Int64
    /// Lowercase hexadecimal SHA-256 of the bytes.
    public let sha256: String
    /// Lowercase hexadecimal Git blob id of the bytes.
    public let gitBlobSHA1: String

    /// Reads and digests the file at `url`.
    public init(contentsOf url: URL) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        try handle.seek(toOffset: 0)

        var sha256 = SHA256()
        var sha1 = Insecure.SHA1()
        sha1.update(data: Data("blob \(size)\u{0}".utf8))
        var read: UInt64 = 0
        while let chunk = try handle.read(upToCount: 8 * 1_024 * 1_024), !chunk.isEmpty {
            sha256.update(data: chunk)
            sha1.update(data: chunk)
            read += UInt64(chunk.count)
        }
        guard read == size else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: url, NSLocalizedDescriptionKey: "\(url.lastPathComponent) changed while it was being read."])
        }
        self.byteCount = Int64(size)
        self.sha256 = Self.hex(sha256.finalize())
        self.gitBlobSHA1 = Self.hex(sha1.finalize())
    }

    private static func hex(_ digest: some Sequence<UInt8>) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
