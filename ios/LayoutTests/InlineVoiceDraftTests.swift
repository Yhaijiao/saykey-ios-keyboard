import XCTest

final class InlineVoiceDraftTests: XCTestCase {
    private let document = UUID()

    func testDraftIsRetypedAsItGrows() {
        var draft = InlineVoiceDraft()
        XCTAssertEqual(draft.update(draft: "今天", documentID: document, expectedDocument: document), .retype(from: "", to: "今天"))
        XCTAssertEqual(draft.update(draft: "今天", documentID: document, expectedDocument: document), .none)
        XCTAssertEqual(draft.update(draft: "今天天气", documentID: document, expectedDocument: document), .retype(from: "今天", to: "今天天气"))
        XCTAssertTrue(draft.isShown)
        // A line break in the draft never reaches the field.
        XCTAssertEqual(draft.update(draft: "今天\n天气", documentID: document, expectedDocument: document), .retype(from: "今天天气", to: "今天 天气"))
    }

    func testEmptyDraftDoesNotTouchTheField() {
        var draft = InlineVoiceDraft()
        XCTAssertEqual(draft.update(draft: "", documentID: document, expectedDocument: document), .none)
        XCTAssertEqual(draft.take(), "")
    }

    func testTakeHandsOverTheDraftOnce() {
        var draft = InlineVoiceDraft()
        _ = draft.update(draft: "你好", documentID: document, expectedDocument: document)
        XCTAssertEqual(draft.take(), "你好")
        XCTAssertEqual(draft.take(), "")
        XCTAssertFalse(draft.isShown)
        XCTAssertEqual(draft.update(draft: "你好", documentID: document, expectedDocument: document), .retype(from: "", to: "你好"))
    }

    func testNeverTypesInAnotherDocument() {
        var draft = InlineVoiceDraft()
        XCTAssertEqual(draft.update(draft: "你好", documentID: UUID(), expectedDocument: document), .none)
        XCTAssertEqual(draft.update(draft: "你好", documentID: document, expectedDocument: nil), .none)
        _ = draft.update(draft: "你好", documentID: document, expectedDocument: document)
        XCTAssertEqual(draft.update(draft: "你好吗", documentID: UUID(), expectedDocument: document), .forget)
        XCTAssertFalse(draft.isShown)
    }

    func testInPlaceMatchesTheTextBeforeTheCursor() {
        XCTAssertTrue(InlineVoiceDraft.isInPlace("草稿", before: "前文草稿"))
        XCTAssertTrue(InlineVoiceDraft.isInPlace("很长的草稿", before: "的草稿"))
        XCTAssertFalse(InlineVoiceDraft.isInPlace("草稿", before: "草稿后面"))
        XCTAssertFalse(InlineVoiceDraft.isInPlace("草稿", before: nil))
        XCTAssertFalse(InlineVoiceDraft.isInPlace("", before: "x"))
    }

    func testPlacementDefaultsToInlineAndToggles() {
        let defaults = UserDefaults(suiteName: "InlineVoiceDraftTests")!
        defaults.removePersistentDomain(forName: "InlineVoiceDraftTests")
        XCTAssertEqual(VoiceDraftPlacement.load(defaults), .inline)
        VoiceDraftPlacement.inline.next.save(defaults)
        XCTAssertEqual(VoiceDraftPlacement.load(defaults), .hint)
        XCTAssertEqual(VoiceDraftPlacement.hint.next, .inline)
    }
}
