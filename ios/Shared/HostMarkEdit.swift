import Foundation

/// The steps that replace or remove marked text (the pinyin spelling or the
/// live voice draft) in the host's text field.
///
/// Some hosts ignore `setMarkedText("")`, so "clear the mark, then insert"
/// left the spelling behind as plain letters: picking 先 for "xianshangping"
/// gave "xianshangping先". Text is therefore committed by marking it in place
/// of the spelling and then unmarking, and a mark that must go away without
/// a replacement is unmarked and deleted, which every host handles the same.
enum HostMarkEdit: Equatable {
    case setMarked(String)
    case unmark
    case insert(String)
    case deleteBackward(count: Int)

    /// Puts `text` into the field in place of `marked` (empty if nothing is
    /// marked).
    static func commit(_ text: String, replacing marked: String) -> [HostMarkEdit] {
        if marked.isEmpty { return text.isEmpty ? [] : [.insert(text)] }
        if text.isEmpty { return remove(marked) }
        // A line break inside marked text is not handled alike by every host
        // (a voice result ends with one when auto-newline is on). Mark only
        // the text before the first line break, then insert the rest as
        // usual. Never delete the draft by count: with auto-newline on, the
        // second sentence's deletes ate the end of the first sentence on
        // iOS 27 hosts (Jeremy, 2026-12-07).
        guard let firstBreak = text.firstIndex(where: \.isNewline) else {
            return [.setMarked(text), .unmark]
        }
        let head = String(text[..<firstBreak]), rest = String(text[firstBreak...])
        if head.isEmpty { return remove(marked) + [.insert(text)] }
        return [.setMarked(head), .unmark, .insert(rest)]
    }

    /// Turns `old` (plain text right before the cursor) into `new`, keeping
    /// their common start and touching only what differs.
    ///
    /// The pinyin spelling is shown in the field as plain letters edited
    /// this way, not as marked text: on iOS 27 some hosts apply unmarkText
    /// after the next setMarkedText, so a picked word and the rest of the
    /// spelling swapped places ("baojiahuhang" picked as 保, 驾, 护航 gave
    /// "jiahuhanghuhang护航"). Insert and delete behave the same everywhere.
    static func retype(from old: String, to new: String) -> [HostMarkEdit] {
        let shared = zip(old, new).prefix(while: { $0 == $1 }).count
        var edits: [HostMarkEdit] = []
        if old.count > shared { edits.append(.deleteBackward(count: old.count - shared)) }
        if new.count > shared { edits.append(.insert(String(new.dropFirst(shared)))) }
        return edits
    }

    /// Removes `marked` from the field without putting anything in its place.
    static func remove(_ marked: String) -> [HostMarkEdit] {
        guard !marked.isEmpty else { return [] }
        return [.unmark, .deleteBackward(count: marked.count)]
    }
}
