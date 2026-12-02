import Foundation

/// A text field that keeps plain text and marked text apart, like a host app.
/// `ignoresEmptyMark` models hosts where `setMarkedText("")` does nothing.
struct FakeHost {
    var text = ""
    var marked = ""
    let ignoresEmptyMark: Bool

    mutating func apply(_ edits: [HostMarkEdit]) { edits.forEach { apply($0) } }
    mutating func apply(_ edit: HostMarkEdit) {
        switch edit {
        case .setMarked(let value):
            if value.isEmpty && ignoresEmptyMark { return }
            marked = value
        case .unmark: text += marked; marked = ""
        case .insert(let value): text += marked + value; marked = ""
        case .deleteBackward(let count):
            for _ in 0..<count {
                if !marked.isEmpty { marked.removeLast() } else if !text.isEmpty { text.removeLast() }
            }
        }
    }
    var shown: String { text + marked }
}

@main
struct MarkedTextSmoke {
    static var count = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String, line: UInt = #line) {
        count += 1
        if !condition() { fatalError("Marked text check failed at line \(line): \(message)") }
    }

    /// Types `letters` as a marked spelling after `before`, then picks each
    /// (consumed letters, text) in turn, as the keyboard does.
    static func type(_ before: String, _ letters: String, picks: [(Int, String)], host: inout FakeHost) {
        host.apply(HostMarkEdit.commit(before, replacing: ""))
        var spelling = "", marked = ""
        for letter in letters {
            spelling.append(letter)
            host.apply(.setMarked(spelling)); marked = spelling
        }
        for (consumed, text) in picks {
            host.apply(HostMarkEdit.commit(text, replacing: marked)); marked = ""
            spelling = String(spelling.dropFirst(consumed))
            if !spelling.isEmpty { host.apply(.setMarked(spelling)); marked = spelling }
        }
    }

    static func main() {
        for ignores in [false, true] {
            // Jeremy's examples (2026-11-30): picking the first syllable used to
            // leave the remaining spelling behind as letters.
            var host = FakeHost(ignoresEmptyMark: ignores)
            type("", "xianshangping", picks: [(4, "先"), (5, "上"), (4, "屏")], host: &host)
            check(host.shown == "先上屏" && host.marked.isEmpty, host.shown)

            host = FakeHost(ignoresEmptyMark: ignores)
            type("否则就进入", "xiongshi", picks: [(5, "熊"), (3, "市")], host: &host)
            check(host.shown == "否则就进入熊市", host.shown)

            host = FakeHost(ignoresEmptyMark: ignores)
            type("给这两个因素", "baojiahuhang", picks: [(3, "保"), (9, "驾护航")], host: &host)
            check(host.shown == "给这两个因素保驾护航", host.shown)

            // One pick for the whole spelling.
            host = FakeHost(ignoresEmptyMark: ignores)
            type("a", "nihao", picks: [(5, "你好")], host: &host)
            check(host.shown == "a你好", host.shown)

            // Deleting the last letter of a spelling removes it, nothing else.
            host = FakeHost(ignoresEmptyMark: ignores)
            type("你好", "x", picks: [], host: &host)
            host.apply(HostMarkEdit.remove("x"))
            check(host.shown == "你好" && host.marked.isEmpty, host.shown)

            // A voice draft replaced by the final result.
            host = FakeHost(ignoresEmptyMark: ignores)
            host.apply(HostMarkEdit.commit("前文", replacing: ""))
            host.apply(.setMarked("今天天汽"))
            host.apply(HostMarkEdit.commit("今天天气不错。", replacing: "今天天汽"))
            check(host.shown == "前文今天天气不错。", host.shown)

            // A result with a line break (auto-newline) is inserted, not marked.
            host = FakeHost(ignoresEmptyMark: ignores)
            host.apply(.setMarked("草稿"))
            let edits = HostMarkEdit.commit("结果。\n", replacing: "草稿")
            check(!edits.contains(.setMarked("结果。\n")), "newline is never marked")
            host.apply(edits)
            check(host.shown == "结果。\n", host.shown)

            // A cancelled voice draft disappears.
            host = FakeHost(ignoresEmptyMark: ignores)
            host.apply(HostMarkEdit.commit("前文", replacing: ""))
            host.apply(.setMarked("草稿"))
            host.apply(HostMarkEdit.remove("草稿"))
            check(host.shown == "前文", host.shown)
        }
        check(HostMarkEdit.commit("", replacing: "") == [], "nothing to do")
        check(HostMarkEdit.remove("") == [], "nothing to remove")
        print("Marked text smoke passed \(count) checks")
    }
}
