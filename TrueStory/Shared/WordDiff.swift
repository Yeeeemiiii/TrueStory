import Foundation

/// Compares two lists of words and finds which ones changed.
/// Used to find the words the AI corrected, so only those get rewritten.
enum WordDiff {
    /// A stretch of words that differs between the old and the new text.
    /// `old` is empty for pure insertions, `new` is empty for deletions.
    struct Change: Equatable {
        var old: Range<Int>
        var new: Range<Int>
    }

    static func words(in text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// Longest-common-subsequence diff, grouped into changes.
    static func changes(from old: [String], to new: [String]) -> [Change] {
        let n = old.count, m = new.count
        if n == 0 && m == 0 { return [] }
        // lcs[i][j] = length of the LCS of old[i...] and new[j...]
        var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    lcs[i][j] = old[i] == new[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
                }
            }
        }

        var result: [Change] = []
        var i = 0, j = 0
        var pendingOldStart: Int?
        var pendingNewStart: Int?

        func flush() {
            if let os = pendingOldStart, let ns = pendingNewStart, os < i || ns < j {
                result.append(Change(old: os..<i, new: ns..<j))
            }
            pendingOldStart = nil
            pendingNewStart = nil
        }

        while i < n || j < m {
            if i < n && j < m && old[i] == new[j] {
                flush()
                i += 1
                j += 1
                continue
            }
            if pendingOldStart == nil {
                pendingOldStart = i
                pendingNewStart = j
            }
            if j < m && (i == n || lcs[i][j + 1] >= lcs[i + 1][j]) {
                j += 1
            } else {
                i += 1
            }
        }
        flush()
        return result
    }

    /// Indexes of old words that are changed or removed.
    static func changedOldIndexes(_ changes: [Change]) -> Set<Int> {
        Set(changes.flatMap { Array($0.old) })
    }

    /// Indexes of new words that are changed or added.
    static func changedNewIndexes(_ changes: [Change]) -> Set<Int> {
        Set(changes.flatMap { Array($0.new) })
    }
}
