import Foundation

// D233: the text-index branch gives `ScanEngine.init` a `vectorDimensions:` parameter that validates
// the width of the item vectors. Until that branch is merged, this shim gives the service the same
// call shape; it validates nothing itself, since the service drops wrong-width vectors before they
// get here (`SearchService.project(_:languages:reporter:vectorDimensions:)`).
//
// DELETE THIS FILE when merging with the text-index branch: its initializer has the same signature,
// and the compiler reports the redeclaration.
extension ScanEngine {
    init(documents: [SearchDocument], embeddings: [SearchableID: [Float]] = [:], vectorDimensions: Int?, session: TokenizerSession = .threadLocal) {
        self.init(documents: documents, embeddings: embeddings, session: session)
    }
}
