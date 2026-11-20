// Lint fixture (section 13.1 rule 3): a screen that shows a reader under an injection of an
// unrelated object only. Not compiled; read as text by `SourceLint.unattachedEnvironmentObjects`.
import SwiftUI
import ZTronSearchEngineUI

struct BrokenScreen: View {
    @StateObject private var settings = AppSettings()

    var body: some View {
        OrphanResultsList().environmentObject(settings)
    }
}
