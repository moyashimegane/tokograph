import Foundation

public enum LineParser {
    static let knownTokenKeys = ["input_tokens", "output_tokens",
                                 "cache_creation_input_tokens", "cache_read_input_tokens"]

    /// Classify one jsonl line into exactly one LineClass.
    /// `unknownTokenField` is set when a recognized usage object carries an unknown `*_tokens` key.
    public static func classify(_ line: Data, project: String,
                                unknownTokenField: inout Bool) -> LineClass {
        if isBraced(line) && !mentionsUsage(line) { return .nonUsage }
        guard let obj = try? JSONSerialization.jsonObject(with: line, options: [.fragmentsAllowed]) else {
            return .malformed
        }
        guard let dict = obj as? [String: Any] else { return .nonUsage }
        let message = dict["message"] as? [String: Any]
        let usageValue = message?["usage"]
        let hasUsageKey = (message?.keys.contains("usage")) ?? false

        if hasUsageKey {
            guard let usage = usageValue as? [String: Any] else { return .anomalous } // null/string/array/number
            let knownPresent = knownTokenKeys.contains { usage[$0] != nil }
            if !knownPresent {
                // usage object but zero recognized fields → format-drift signal, never a silent 0
                return .unrecognizedUsageLike
            }
            if usage.keys.contains(where: { $0.hasSuffix("_tokens") && !knownTokenKeys.contains($0) }) {
                unknownTokenField = true
            }
            guard dict["type"] as? String == "assistant" else { return .anomalous }
            guard let ts = dict["timestamp"] as? String, let date = parseISO8601(ts) else { return .anomalous }
            guard let mid = message?["id"] as? String else { return .anomalous }
            var counts = TokenCounts()
            for key in knownTokenKeys {
                guard let raw = usage[key] else { continue } // absent = 0, normal
                guard let v = validTokenValue(raw) else { return .anomalous }
                switch key {
                case "input_tokens": counts.input = v
                case "output_tokens": counts.output = v
                case "cache_creation_input_tokens": counts.cacheCreation = v
                default: counts.cacheRead = v
                }
            }
            return .usage(UsageRecord(
                timestamp: date, tokens: counts,
                model: message?["model"] as? String, project: project,
                sessionId: dict["sessionId"] as? String, messageId: mid,
                requestId: dict["requestId"] as? String))
        }

        // No message.usage key: top-level usage-shaped object? (format-drift signal)
        if let topUsage = dict["usage"] as? [String: Any],
           topUsage.keys.contains(where: { $0.hasSuffix("_tokens") }) {
            return .unrecognizedUsageLike
        }
        return .nonUsage
    }

    // ログの量の9割は`"usage"`を含まない行で、JSONとして解析しても結果は`.nonUsage`になる。
    // 途中で切れた行は`}`で終わらないため、ここを通らずに解析され、`.malformed`として数えられる。
    // `{`で始まり`}`で終わる壊れた行は、`"usage"`を含まなければ`.malformed`として数えない。
    private static func isBraced(_ line: Data) -> Bool {
        line.first == UInt8(ascii: "{") && line.last == UInt8(ascii: "}")
    }
    private static let usageKey = Array("\"usage\"".utf8)
    private static func mentionsUsage(_ line: Data) -> Bool {
        line.withUnsafeBytes { memmem($0.baseAddress!, $0.count, usageKey, usageKey.count) != nil }
    }

    /// Valid iff integer-typed NSNumber (not bool, not float-parsed), 0...Int64.max.
    private static func validTokenValue(_ raw: Any) -> Int64? {
        guard let n = raw as? NSNumber else { return nil }
        if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
        if CFNumberIsFloatType(n) { return nil } // decimals & exponent forms
        let v = n.int64Value
        // Out-of-Int64-range positives parse as float-typed or clamp; guard negatives explicitly.
        guard v >= 0, NSNumber(value: v) == n else { return nil }
        return v
    }

    // Thread-local, not shared static instances: Apple documents Formatter subclasses (DateFormatter,
    // NumberFormatter, ISO8601DateFormatter) as not thread-safe — concurrent `.date(from:)` calls on
    // one shared instance from multiple threads is a data race over their internal mutable state,
    // which is live now that ClaudeCodeSource parses files concurrently. Cached per-thread via
    // Thread.threadDictionary to keep the reuse benefit (avoid re-constructing the formatter on every
    // call) without cross-thread sharing.
    private static func threadLocalFormatters() -> (fractional: ISO8601DateFormatter, plain: ISO8601DateFormatter) {
        let key = "TokographCore.LineParser.isoFormatters"
        let dict = Thread.current.threadDictionary
        if let existing = dict[key] as? (ISO8601DateFormatter, ISO8601DateFormatter) {
            return existing
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        dict[key] = (fractional, plain)
        return (fractional, plain)
    }
    static func parseISO8601(_ s: String) -> Date? {
        if let date = parseUTCTimestamp(s) { return date }
        let f = threadLocalFormatters()
        return f.fractional.date(from: s) ?? f.plain.date(from: s)
    }

    /// Claude Codeが書く`2026-07-18T03:00:00.000Z`と、小数の無い`2026-07-18T03:00:00Z`だけを読む。
    /// ほかの形と、暦に無い日時はnilを返し、formatterに任せる。
    /// ISO8601DateFormatterは、スレッドごとに分けてもICUの中でプロセス全体のロックを待つため、
    /// 全部の行で使うと並列に読む効果が無くなる。
    static func parseUTCTimestamp(_ s: String) -> Date? {
        var s = s
        return s.withUTF8 { b -> Date? in
            guard b.count == 20 || b.count == 24,
                  b[4] == UInt8(ascii: "-"), b[7] == UInt8(ascii: "-"), b[10] == UInt8(ascii: "T"),
                  b[13] == UInt8(ascii: ":"), b[16] == UInt8(ascii: ":"),
                  b.count == 20 || b[19] == UInt8(ascii: "."),
                  b[b.count - 1] == UInt8(ascii: "Z") else { return nil }
            func number(_ range: Range<Int>) -> Int? {
                var value = 0
                for i in range {
                    guard (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(b[i]) else { return nil }
                    value = value * 10 + Int(b[i] - UInt8(ascii: "0"))
                }
                return value
            }
            guard let year = number(0..<4), let month = number(5..<7), let day = number(8..<10),
                  let hour = number(11..<13), let minute = number(14..<16), let second = number(17..<19),
                  let millisecond = b.count == 24 ? number(20..<23) : 0,
                  year >= 1970, (1...12).contains(month), hour < 24, minute < 60, second < 60
            else { return nil }
            let isLeap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
            let daysInMonth = [31, isLeap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
            guard (1...daysInMonth[month - 1]).contains(day) else { return nil }
            let y = year - 1
            let days = y * 365 + y / 4 - y / 100 + y / 400 - 719_162 // 1970-01-01までの日数を引く
                + daysInMonth[..<(month - 1)].reduce(0, +) + day - 1
            let seconds = ((days * 24 + hour) * 60 + minute) * 60 + second
            return Date(timeIntervalSince1970: Double(seconds * 1000 + millisecond) / 1000)
        }
    }
}
