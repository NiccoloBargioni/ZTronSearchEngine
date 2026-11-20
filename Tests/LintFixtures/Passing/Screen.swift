// Lint fixture (section 13.1 rule 3): the screen that owns the models attaches them to the
// views that read them. Not compiled; read as text by `SourceLint.unattachedEnvironmentObjects`.
import SwiftUI
import ZTronSearchEngineUI

struct SearchScreen: View {
    @State private var text = ""
    @State private var tokens: [ZTronSearchToken<CatalogSchema>] = []
    @StateObject private var results: ZTronSearchResultsModel<CatalogSchema>
    @StateObject private var chat: ZTronChatModel<CatalogSchema>
    @StateObject private var settings = AppSettings()

    var body: some View {
        VStack(spacing: 0) {
            ZTronSearchField(text: $text, tokens: $tokens)
            SearchContent()
        }
        .zTronSearch(results, text: $text, tokens: $tokens)
        .zTronChat(chat)
        .environmentObject(settings)
    }
}

/// Shows the readers; the models reach them through the attachments of `SearchScreen`.
struct SearchContent: View {
    var body: some View {
        VStack {
            HostResultsList()
            Transcript()
        }
    }
}
