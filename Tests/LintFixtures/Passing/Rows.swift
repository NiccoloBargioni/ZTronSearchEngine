// Lint fixture (section 13.1 rule 3): screens that read package models through
// `@EnvironmentObject`. Not compiled; read as text by `SourceLint.unattachedEnvironmentObjects`.
import SwiftUI
import ZTronSearchEngineUI

struct HostResultsList: View {
    @EnvironmentObject private var results: ZTronSearchResultsModel<CatalogSchema>
    @Environment(\.isZTronSearching) private var isSearching

    var body: some View {
        List {
            ForEach(results.hits) { hit in Text(hit.id.rawValue) }
            if results.hasMore { ProgressView().zTronLoadsNextPage(of: results) }
        }
    }
}

struct Transcript: View {
    @EnvironmentObject private var chat: ZTronChatModel<CatalogSchema>

    var body: some View { Text(chat.transcript.last?.text ?? "") }
}
