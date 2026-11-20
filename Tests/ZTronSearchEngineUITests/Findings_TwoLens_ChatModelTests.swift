import SwiftUI
import XCTest
import ZTronSearchEngine
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

/// Regression tests for the chat-model entries of the two-lens verification
/// (`Verification/TWO_LENS_VERIFICATION_2026-11-20.md`): one method per D-id, adapted from the
/// finder probes of units A11, A13 and B6.
@MainActor
final class Findings_TwoLens_ChatModelTests: XCTestCase {
    private static let capable = ChatDeviceProfile(
        operatingSystem: OperatingSystemVersion(majorVersion: 18, minorVersion: 0, patchVersion: 0),
        physicalMemory: 8 * 1024 * 1024 * 1024, freeDiskBytes: 64 * 1024 * 1024 * 1024, buildFingerprint: "twolens-ui"
    )

    private static let memoryWarning = Notification.Name("UIApplicationDidReceiveMemoryWarningNotification")

    private func facade(available: Bool = true, model: FakeLanguageModel = FakeLanguageModel(), assets: FakeModelAssetProvider? = nil) async -> ZTronSearch<CatalogSchema> {
        ZTronSearch(
            search: await UIFixtures.service(), assets: assets ?? FakeModelAssetProvider(available: available), languageModel: model,
            chat: ChatConfiguration(availability: .on, device: Self.capable)
        )
    }

    struct Screen: View {
        @ObservedObject var toggle: Toggle
        let chat: ZTronChatModel<CatalogSchema>
        var body: some View {
            VStack {
                if toggle.isVisible { Text("chat").zTronChat(chat, prepare: .wifiOnly) }
            }
        }

        final class Toggle: ObservableObject { @Published var isVisible = true }
    }

    /// D37 (high; A13-01). Covered by C1-s05-chat-02 and -04. The chat screen is left and opened
    /// again while the model downloads (`.zTronChat(prepare:)` prepares on each appear), and the
    /// host calls `prepare` twice: the download is never cancelled and readiness reaches `.ready`.
    func test_D37_reappearingDuringADownloadKeepsTheDownload() async {
        for round in 0..<5 {
            let assets = FakeModelAssetProvider(available: false)
            await assets.setStepDelay(seconds: 0.1)
            let chat = ZTronChatModel(chat: await facade(assets: assets).chat)
            let toggle = Screen.Toggle()
            let host = HostedView(Screen(toggle: toggle, chat: chat))
            let downloading = await eventually { if case .downloading = chat.readiness { return true } else { return false } }
            XCTAssertTrue(downloading, "round \(round)")
            toggle.isVisible = false
            await settle(0.02)
            toggle.isVisible = true
            let ready = await eventually(timeout: 3) { chat.readiness == .ready }
            XCTAssertTrue(ready, "round \(round): readiness stuck at \(chat.readiness)")
            let cancelled = await assets.cancelledFetches
            let fetches = await assets.fetchCalls
            XCTAssertEqual(cancelled, 0, "round \(round)")
            XCTAssertEqual(fetches, 1, "round \(round)")
            host.close()
        }
        for round in 0..<5 {
            let assets = FakeModelAssetProvider(available: false)
            await assets.setStepDelay(seconds: 0.1)
            let chat = ZTronChatModel(chat: await facade(assets: assets).chat)
            chat.prepare(policy: .wifiOnly)
            let downloading = await eventually { if case .downloading = chat.readiness { return true } else { return false } }
            XCTAssertTrue(downloading, "round \(round)")
            chat.prepare(policy: .wifiOnly)
            let ready = await eventually(timeout: 3) { chat.readiness == .ready }
            XCTAssertTrue(ready, "round \(round): readiness stuck at \(chat.readiness)")
            let cancelled = await assets.cancelledFetches
            XCTAssertEqual(cancelled, 0, "round \(round)")
        }
    }

    /// D70 (low; A11-03). Specification section 14.5: the readiness card states the download size
    /// before the first fetch, from the model's published state. In the consent state the model
    /// carries the asset's total bytes.
    func test_D70_theDownloadSizeIsPublishedBeforeTheFirstFetch() async {
        let chat = ZTronChatModel(chat: await facade(available: false).chat)
        let consent = await eventually { chat.readiness == .unavailable(.downloadNotAllowed) }
        XCTAssertTrue(consent)
        XCTAssertEqual(chat.downloadSize, FakeModelAssetProvider.sampleAsset.totalBytes, "the consent card can state the size")
        XCTAssertEqual(chat.downloadSize, 1_000)
        let none = ZTronChatModel<CatalogSchema>(chat: ZTronSearch(search: await UIFixtures.service()).chat)
        XCTAssertNil(none.downloadSize, "no chat service, no download")
    }

    /// D241 (low; B6-12). A memory warning that cuts an answer short is reported: `isGenerating`
    /// ends, `lastError` is `.interrupted`, and the partial answer stays in the transcript.
    func test_D241_aMemoryWarningMidAnswerIsReportedAsInterrupted() async {
        let languageModel = FakeLanguageModel()
        await languageModel.setTokenDelay(seconds: 0.02)
        await languageModel.setReply((0..<200).map { "t\($0) " })
        let chat = ZTronChatModel(chat: await facade(model: languageModel).chat)
        chat.prepare(policy: .wifiOnly)
        let ready = await eventually { chat.readiness == .ready }
        XCTAssertTrue(ready)
        chat.send("where is the harbor")
        let streaming = await eventually { (chat.transcript.last?.text.count ?? 0) > 20 }
        XCTAssertTrue(streaming)
        NotificationCenter.default.post(name: Self.memoryWarning, object: nil)
        let stopped = await eventually { !chat.isGenerating }
        XCTAssertTrue(stopped)
        XCTAssertEqual(chat.lastError, .interrupted, "an answer cut by the system is distinguishable from a complete one")
        let words = chat.transcript.last?.text.split(separator: " ").count ?? 0
        XCTAssertGreaterThan(words, 0)
        XCTAssertLessThan(words, 200, "the answer was cut short")
    }

    /// D244 (low; B6-15). A released model ends its session in the service, and two first sends
    /// racing for the session leave one session behind, not two.
    func test_D244_aReleasedModelEndsItsSessionAndRacingFirstSendsLeaveOne() async {
        let facade = await facade()
        let chat = facade.chat!
        var sessions: [ChatSessionID] = []
        for screen in 0..<3 {
            var model: ZTronChatModel<CatalogSchema>? = ZTronChatModel(chat: chat)
            weak let weakModel = model
            model?.send("where is the harbor \(screen)")
            let done = await eventually { model?.isGenerating == false }
            XCTAssertTrue(done)
            if let id = model?.sessionID { sessions.append(id) }
            model = nil
            let released = await eventually(timeout: 1) { weakModel == nil }
            XCTAssertTrue(released, "screen \(screen)")
        }
        XCTAssertEqual(sessions.count, 3)
        let ended = await eventually {
            for id in sessions where await !chat.history(of: id).isEmpty { return false }
            return await chat.sessionCount == 0
        }
        let count = await chat.sessionCount
        XCTAssertTrue(ended, "a discarded model's session is ended; sessions still open: \(count)")

        // Two first sends at once: both race to create the session; one must be ended.
        let racing = ZTronChatModel(chat: chat)
        racing.send("harbor a")
        racing.send("harbor b")
        let finished = await eventually { !racing.isGenerating }
        XCTAssertTrue(finished)
        let open = await eventually { await chat.sessionCount == 1 }
        let openCount = await chat.sessionCount
        XCTAssertTrue(open, "racing first sends left \(openCount) sessions open")
    }
}
