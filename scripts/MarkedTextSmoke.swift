import Foundation

/// A text field that keeps plain text and marked text apart, like a host app.
/// `ignoresEmptyMark` models hosts where `setMarkedText("")` does nothing.
/// `latesUnmark` models hosts that apply unmarkText only after the next
/// edit (Jeremy's 保驾护航 -> "jiahuhanghuhang护航", 2026-12-04).
struct FakeHost {
    var text = ""
    var marked = ""
    let ignoresEmptyMark: Bool
    var latesUnmark = false
    /// One backspace removes the whole marked text, as some hosts do.
    var deleteClearsMark = false
    private var pendingUnmark = false

    init(ignoresEmptyMark: Bool, latesUnmark: Bool = false) {
        self.ignoresEmptyMark = ignoresEmptyMark; self.latesUnmark = latesUnmark
    }

    mutating func apply(_ edits: [HostMarkEdit]) { edits.forEach { apply($0) } }
    mutating func apply(_ edit: HostMarkEdit) {
        if latesUnmark {
            if edit == .unmark { pendingUnmark = true; return }
            applyNow(edit)
            if pendingUnmark { pendingUnmark = false; applyNow(.unmark) }
        } else { applyNow(edit) }
    }
    /// The host finishes whatever it still had queued.
    mutating func settle() { if pendingUnmark { pendingUnmark = false; applyNow(.unmark) } }
    private mutating func applyNow(_ edit: HostMarkEdit) {
        switch edit {
        case .setMarked(let value):
            if value.isEmpty && ignoresEmptyMark { return }
            marked = value
        case .unmark: text += marked; marked = ""
        case .insert(let value): text += marked + value; marked = ""
        case .deleteBackward(let count):
            for _ in 0..<count {
                if !marked.isEmpty && deleteClearsMark { marked = "" }
                else if !marked.isEmpty { marked.removeLast() } else if !text.isEmpty { text.removeLast() }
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

    /// Types `letters` as a spelling after `before`, then picks each
    /// (consumed letters, text) in turn, as the keyboard does: the spelling
    /// is plain letters in the field, retyped as it changes.
    static func type(_ before: String, _ letters: String, picks: [(Int, String)], host: inout FakeHost) {
        host.apply(HostMarkEdit.commit(before, replacing: ""))
        var spelling = "", shown = ""
        for letter in letters {
            spelling.append(letter)
            host.apply(HostMarkEdit.retype(from: shown, to: spelling)); shown = spelling
        }
        for (consumed, text) in picks {
            host.apply(HostMarkEdit.retype(from: shown, to: text)); shown = ""
            spelling = String(spelling.dropFirst(consumed))
            if !spelling.isEmpty { host.apply(HostMarkEdit.retype(from: shown, to: spelling)); shown = spelling }
        }
        host.settle()
    }

    /// The v0.4.40 way: the spelling marked, a pick committed as marked text.
    static func typeMarked(_ letters: String, picks: [(Int, String)], host: inout FakeHost) {
        var spelling = "", marked = ""
        for letter in letters { spelling.append(letter); host.apply(.setMarked(spelling)); marked = spelling }
        for (consumed, text) in picks {
            host.apply(HostMarkEdit.commit(text, replacing: marked)); marked = ""
            spelling = String(spelling.dropFirst(consumed))
            if !spelling.isEmpty { host.apply(.setMarked(spelling)); marked = spelling }
        }
        host.settle()
    }

    static func main() {
        // The host Jeremy hit on 2026-12-04 reproduces his screenshot with
        // marked spelling, and gives the right text with plain letters.
        var late = FakeHost(ignoresEmptyMark: false, latesUnmark: true)
        typeMarked("baojiahuhang", picks: [(3, "保"), (3, "驾"), (6, "护航")], host: &late)
        check(late.shown == "jiahuhanghuhang护航", "model reproduces the bug: \(late.shown)")
        for ignores in [false, true] {
            late = FakeHost(ignoresEmptyMark: ignores, latesUnmark: true)
            type("给这两个因素", "baojiahuhang", picks: [(3, "保"), (3, "驾"), (6, "护航")], host: &late)
            check(late.shown == "给这两个因素保驾护航" && late.marked.isEmpty, late.shown)
            late = FakeHost(ignoresEmptyMark: ignores, latesUnmark: true)
            type("", "xianshangping", picks: [(4, "先"), (5, "上"), (4, "屏")], host: &late)
            check(late.shown == "先上屏", late.shown)
        }

        // Retyping touches only what changed.
        check(HostMarkEdit.retype(from: "xian", to: "xia") == [.deleteBackward(count: 1)], "backspace")
        check(HostMarkEdit.retype(from: "xia", to: "xian") == [.insert("n")], "one letter")
        check(HostMarkEdit.retype(from: "nihao", to: "你好") == [.deleteBackward(count: 5), .insert("你好")], "pick")
        check(HostMarkEdit.retype(from: "nihao", to: "nihao") == [], "keep letters (Return)")
        check(HostMarkEdit.retype(from: "", to: "") == [], "nothing")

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
            host.apply(HostMarkEdit.retype(from: "x", to: ""))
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
        // Jeremy 2026-12-07: auto-newline on, second sentence ate the end of
        // the first. The old commit unmarked, deleted the draft by count,
        // then inserted; on a host with a late unmark where one backspace
        // clears the mark, the extra deletes hit the first sentence.
        let first = "关于刚刚出现的问题，我在这里看能不能复现。\u{2028}"
        var bad = FakeHost(ignoresEmptyMark: false, latesUnmark: true)
        bad.deleteClearsMark = true
        bad.apply(HostMarkEdit.commit(first, replacing: ""))
        bad.apply(.setMarked("另外刚才的安装"))
        bad.apply([.unmark, .deleteBackward(count: 7), .insert("另外，刚才的安装问题已经好了。\u{2028}")])
        bad.settle()
        check(!bad.shown.hasPrefix(first), "model reproduces the overwrite: \(bad.shown)")
        for late in [false, true] {
            for clears in [false, true] {
                for separator in ["\u{2028}", "\n", ""] {
                    var host = FakeHost(ignoresEmptyMark: true, latesUnmark: late)
                    host.deleteClearsMark = clears
                    let one = "第一句话说完了。" + separator, two = "第二句话也说完了。" + separator
                    host.apply(HostMarkEdit.commit(one, replacing: ""))
                    host.apply(.setMarked("第二句"))
                    host.apply(.setMarked("第二句话也说"))
                    let edits = HostMarkEdit.commit(two, replacing: "第二句话也说")
                    check(!edits.contains(where: { if case .deleteBackward = $0 { return true }; return false }),
                          "final result never deletes by count")
                    host.apply(edits); host.settle()
                    check(host.shown == one + two && host.marked.isEmpty, "late=\(late) clears=\(clears): \(host.shown)")
                }
            }
        }
        // v0.4.44: the live voice draft is plain text, retyped as it grows,
        // and the result (with its line break) replaces it the same way. Four
        // sentences stay in order on every host model.
        for late in [false, true] {
            for clears in [false, true] {
                var host = FakeHost(ignoresEmptyMark: true, latesUnmark: late)
                host.deleteClearsMark = clears
                var expected = ""
                for n in 1...4 {
                    var shown = ""
                    for draft in ["第\(n)", "第\(n)句话", "第\(n)句画说完"] {
                        host.apply(HostMarkEdit.retype(from: shown, to: draft)); shown = draft
                    }
                    let result = "第\(n)句话说完了。\u{2028}"
                    host.apply(HostMarkEdit.retype(from: shown, to: result))
                    expected += result
                }
                host.settle()
                check(host.shown == expected && host.marked.isEmpty, "order kept: \(host.shown)")
            }
        }
        check(HostMarkEdit.commit("a\nb\n", replacing: "x") == [.setMarked("a"), .unmark, .insert("\nb\n")], "split at first break")
        check(HostMarkEdit.commit("\nb", replacing: "x") == [.unmark, .deleteBackward(count: 1), .insert("\nb")], "leading break")
        check(HostMarkEdit.commit("", replacing: "") == [], "nothing to do")
        check(HostMarkEdit.remove("") == [], "nothing to remove")
        print("Marked text smoke passed \(count) checks")
    }
}
