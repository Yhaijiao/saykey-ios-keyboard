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
        // (a voice result may end with one); insert such text as usual.
        if text.contains(where: \.isNewline) { return remove(marked) + [.insert(text)] }
        return [.setMarked(text), .unmark]
    }

    /// Removes `marked` from the field without putting anything in its place.
    static func remove(_ marked: String) -> [HostMarkEdit] {
        guard !marked.isEmpty else { return [] }
        return [.unmark, .deleteBackward(count: marked.count)]
    }
}
