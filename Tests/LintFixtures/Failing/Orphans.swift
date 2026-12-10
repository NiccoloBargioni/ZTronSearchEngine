// Lint fixture (section 13.1 rule 3): readers that nothing attaches. The results reader is
// shown by a screen that injects something else; the chat reader is shown by nobody.
// Not compiled; read as text by `SourceLint.unattachedEnvironmentObjects`.
import SwiftUI
import ZTronSearchEngineUI

struct OrphanResultsList: View {
    @EnvironmentObject private var results: ZTronSearchResultsModel<CatalogSchema>

    var body: some View { List(results.hits) { Text($0.id.rawValue) } }
}

struct OrphanTranscript: View {
    @EnvironmentObject private var chat: ZTronChatModel<CatalogSchema>

    var body: some View { Text(chat.transcript.last?.text ?? "") }
}
