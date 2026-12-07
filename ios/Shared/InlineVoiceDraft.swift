import Foundation

/// Where the live voice draft is shown while recording.
enum VoiceDraftPlacement: String {
    /// In the text field itself as iOS marked text (underlined, like pinyin
    /// composition), replaced by the accurate result after stop.
    case inline
    /// Only in the keyboard's hint line; the text field stays untouched.
    case hint

    static let defaultsKey = "voice.draftPlacement"
    static func load(_ defaults: UserDefaults = .standard) -> VoiceDraftPlacement {
        defaults.string(forKey: defaultsKey).flatMap(VoiceDraftPlacement.init(rawValue:)) ?? .inline
    }
    func save(_ defaults: UserDefaults = .standard) { defaults.set(rawValue, forKey: Self.defaultsKey) }
    var next: VoiceDraftPlacement { self == .inline ? .hint : .inline }
    var hint: String {
        self == .inline ? "实时草稿显示在输入框（点此行切换）" : "实时草稿只显示在这一行（点此行切换）"
    }
}

/// Tracks the draft currently placed in the host as plain text, so it is
/// always taken out before anything else touches the text field and is never
/// edited in a different document.
///
/// It used to be marked text. With auto-newline on, the final result was
/// committed as marked text followed by the line break, and some iOS 27
/// hosts left the cursor before the committed sentence: the break showed up
/// in front of the next sentence and later sentences landed in front of
/// earlier ones (Jeremy, 2026-12-07: four sentences came out 4321 / 4231).
/// Plain insert and delete behave the same in every host, as for pinyin.
struct InlineVoiceDraft {
    enum Action: Equatable {
        case none
        /// Turn the draft text before the cursor from one string into another.
        case retype(from: String, to: String)
        /// The draft is in another field; stop tracking it, edit nothing.
        case forget
    }

    private(set) var shown = ""
    private var documentID: UUID?

    var isShown: Bool { !shown.isEmpty }

    /// The draft as typed into the field: one line, so no line break ever
    /// reaches a chat app that sends on Return.
    static func displayed(_ draft: String) -> String {
        String(draft.map { $0.isNewline ? " " : $0 })
    }

    /// A new draft arrived. `expectedDocument` is the document the recording
    /// started in; a draft never goes into any other one.
    mutating func update(draft: String, documentID current: UUID, expectedDocument: UUID?) -> Action {
        guard let expected = expectedDocument, expected == current else { return forget() }
        if let documentID, documentID != current { return forget() }
        let text = Self.displayed(draft)
        guard !text.isEmpty, text != shown else { return .none }
        let old = shown
        shown = text; documentID = current
        return .retype(from: old, to: text)
    }

    /// Stops tracking the draft without editing the field.
    mutating func forget() -> Action {
        let had = isShown
        shown = ""; documentID = nil
        return had ? .forget : .none
    }

    /// Takes the draft over for a final result, a key press, a cancel or
    /// leaving the keyboard. Returns what was shown; the caller removes or
    /// replaces it only if it is still right before the cursor.
    mutating func take() -> String {
        let old = shown
        shown = ""; documentID = nil
        return old
    }

    /// Whether `draft` is still the text right before the cursor. Hosts may
    /// report only a window of text, so a long draft is matched by its tail.
    static func isInPlace(_ draft: String, before: String?) -> Bool {
        guard !draft.isEmpty, let before, !before.isEmpty else { return false }
        return before.count >= draft.count ? before.hasSuffix(draft) : draft.hasSuffix(before)
    }
}
