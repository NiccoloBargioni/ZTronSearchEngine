import SwiftUI
import XCTest
import ZTronSearchEngine
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

/// Regression tests for the chat-model findings of the verification (`Verification/REPORT.md`):
/// one method per finding, named after its id.
@MainActor
final class Findings_ChatModelTests: XCTestCase {
    private static let capable = ChatDeviceProfile(
        operatingSystem: OperatingSystemVersion(majorVersion: 18, minorVersion: 0, patchVersion: 0),
        physicalMemory: 8 * 1024 * 1024 * 1024, freeDiskBytes: 64 * 1024 * 1024 * 1024, buildFingerprint: "findings-ui"
    )

    private func chatModel(
        available: Bool = true,
        transcriptLimit: Int = ZTronChatModel<CatalogSchema>.defaultTranscriptLimit
    ) async -> (ZTronChatModel<CatalogSchema>, FakeLanguageModel, FakeModelAssetProvider) {
        let model = FakeLanguageModel()
        let assets = FakeModelAssetProvider(available: available)
        let facade = ZTronSearch(
            search: await UIFixtures.service(), assets: assets, languageModel: model,
            chat: ChatConfiguration(availability: .on, device: Self.capable)
        )
        return (ZTronChatModel(chat: facade.chat, transcriptLimit: transcriptLimit), model, assets)
    }

    /// Keeps the main actor busy, as the rest of a SwiftUI update does after `onAppear`.
    private func spin(milliseconds: Double) {
        let end = Date().addingTimeInterval(milliseconds / 1_000)
        while Date() < end {}
    }

    /// C1-s05-chat-02 (high). Specification sections 14.1 (`.downloading` attaches to the running
    /// fetch), 14.4 (the engine only observes) and 14.5 (`.zTronChat` prepares on appear): a second
    /// `prepare`, as a re-appearing screen makes, joins the running download. It neither restarts
    /// it nor leaves readiness stuck.
    func test_C1_s05_chat_02_aSecondPrepareJoinsTheRunningDownload() async {
        let (chat, model, assets) = await chatModel(available: false)
        await assets.setStepDelay(seconds: 0.08)
        chat.prepare(policy: .allowCellular)
        let downloading = await eventually { await assets.downloadedBytes() >= 250 }
        XCTAssertTrue(downloading)
        // The modified view re-appears while the download runs.
        chat.prepare(policy: .allowCellular)
        spin(milliseconds: 5)
        let ready = await eventually { chat.readiness == .ready }
        XCTAssertTrue(ready, "readiness stuck at \(chat.readiness)")
        let fetches = await assets.fetchCalls
        let cancelled = await assets.cancelledFetches
        let loads = await model.loadCalls
        XCTAssertEqual(fetches, 1, "the second prepare joined the running download instead of restarting it")
        XCTAssertEqual(cancelled, 0, "the download was never cancelled")
        XCTAssertEqual(loads, 1)
    }

    /// C1-s05-chat-10 (low). Specification section 14.5: the model owns its preparation. After a
    /// second `prepare` it still refers to the preparation it observes, so `deinit` and a later
    /// `prepare` can act on it; the reference is cleared when the preparation ends.
    func test_C1_s05_chat_10_theModelKeepsItsReferenceToTheRunningPreparation() async {
        let (chat, _, assets) = await chatModel(available: false)
        await assets.setStepDelay(seconds: 0.08)
        chat.prepare(policy: .allowCellular)
        XCTAssertTrue(chat.isPreparing)
        let downloading = await eventually { await assets.downloadedBytes() >= 250 }
        XCTAssertTrue(downloading)
        chat.prepare(policy: .allowCellular)
        await settle(0.05)
        XCTAssertTrue(chat.isPreparing, "after a second prepare the model lost its reference to the preparation it observes")
        let ready = await eventually { chat.readiness == .ready }
        XCTAssertTrue(ready)
        let released = await eventually { !chat.isPreparing }
        XCTAssertTrue(released, "the reference is cleared once the preparation ends")
    }

    /// C1-s05-chat-05 (report #8, aging risk B8). The transcript keeps what a prompt can ever carry
    /// plus a margin, not every exchange of the session: whole exchanges are dropped, oldest first.
    func test_C1_s05_chat_05_theTranscriptIsBounded() async {
        let (chat, model, _) = await chatModel(transcriptLimit: 6)
        await model.setReply(["ok"])
        for round in 0..<7 {
            chat.send("question \(round)")
            let done = await eventually { !chat.isGenerating }
            XCTAssertTrue(done, "round \(round)")
        }
        XCTAssertLessThanOrEqual(chat.transcript.count, 6, "the transcript keeps at most transcriptLimit entries")
        XCTAssertEqual(chat.transcript.map(\.role), [.user, .assistant, .user, .assistant, .user, .assistant], "whole exchanges, oldest first")
        XCTAssertEqual(chat.transcript.first?.text, "question 4")
        XCTAssertEqual(chat.transcript.last?.text, "ok")
        XCTAssertEqual(ZTronChatModel<CatalogSchema>.defaultTranscriptLimit, 300)
    }
}
