import Foundation

/// 把剪贴板/粘贴进来的纯文本整理成「我方 / 对方」两栏的对话文本，
/// 让模型能分清谁在说话。识别不了就原样带过去。
enum ChatParser {
    static func normalize(_ raw: String, limit: Int = 24) -> String {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var out: [String] = []
        var lastMine = false

        for line in lines {
            if isNoise(line) { continue }
            if let text = stripMine(line) {
                lastMine = true
                out.append("我：" + text)
                continue
            }
            if let text = stripOther(line) {
                lastMine = false
                out.append("TA：" + text)
                continue
            }
            out.append((lastMine ? "我：" : "TA：") + line)
        }

        let tail = out.suffix(limit)
        return tail.isEmpty ? raw : tail.joined(separator: "\n")
    }

    private static let minePrefixes = ["我：", "我:", "me:", "Me:", "ME:"]

    private static func stripMine(_ s: String) -> String? {
        for prefix in minePrefixes where s.hasPrefix(prefix) {
            let rest = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty { return nil }
            return rest
        }
        return nil
    }

    private static func stripOther(_ s: String) -> String? {
        guard let colon = firstColon(in: s) else { return nil }
        let name = String(s[s.startIndex..<colon])
        guard !name.isEmpty, name.count <= 10, !name.contains(" ") else { return nil }
        let rest = String(s[s.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        if rest.isEmpty { return nil }
        return rest
    }

    private static func firstColon(in s: String) -> String.Index? {
        var index = s.startIndex
        var distance = 0
        while index < s.endIndex {
            let ch = s[index]
            if ch == "：" || ch == ":" { return index }
            distance += 1
            if distance > 10 { return nil }
            index = s.index(after: index)
        }
        return nil
    }

    private static let noisePrefixes = [
        "刚刚", "昨天", "前天", "今天", "星期", "上午", "下午", "凌晨", "晚上",
        "以上是", "对方正在输入", "加载更多", "查看更多"
    ]

    private static func isNoise(_ s: String) -> Bool {
        for prefix in noisePrefixes where s.hasPrefix(prefix) { return true }
        if s.count <= 5 {
            let a = s.split(separator: ":")
            if a.count == 2, a.allSatisfy({ Int($0) != nil }) { return true }
            let b = s.split(separator: "：")
            if b.count == 2, b.allSatisfy({ Int($0) != nil }) { return true }
        }
        return false
    }
}
