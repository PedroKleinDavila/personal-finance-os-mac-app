import Foundation

struct ParsedImportTransaction: Hashable {
    var accountId: String
    var description: String
    var amountInCents: Int
    var bookedAt: Date
}

struct ImportResult {
    var inserted: [TransactionEntity]
    var duplicates: [TransactionEntity]
    var errors: [String]
}

enum ImportEngine {
    static func parseOFX(content: String, accountId: String) -> [ParsedImportTransaction] {
        let blocks = content.components(separatedBy: "<STMTTRN>").dropFirst()
        return blocks.compactMap { block in
            guard
                let amount = tagValue(tag: "TRNAMT", in: block).flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }),
                let dateRaw = tagValue(tag: "DTPOSTED", in: block)
            else {
                return nil
            }

            let memo = tagValue(tag: "MEMO", in: block) ?? "OFX Transaction"
            let year = String(dateRaw.prefix(4))
            let month = String(dateRaw.dropFirst(4).prefix(2))
            let day = String(dateRaw.dropFirst(6).prefix(2))
            let iso = "\(year)-\(month)-\(day)T00:00:00Z"
            let bookedAt = ISO8601DateFormatter().date(from: iso) ?? Date()

            return ParsedImportTransaction(
                accountId: accountId,
                description: memo,
                amountInCents: Int((amount * 100.0).rounded()),
                bookedAt: bookedAt
            )
        }
    }

    static func parseCSV(
        content: String,
        accountId: String,
        delimiter: String,
        dateColumn: Int,
        descriptionColumn: Int,
        amountColumn: Int,
        dateFormat: String
    ) -> [ParsedImportTransaction] {
        let lines = content.split(separator: "\n").map(String.init)
        let formatter = DateFormatter()
        formatter.dateFormat = dateFormat
        let delimiterCharacter = delimiter.first ?? ","

        return lines.dropFirst().compactMap { line in
            let parts = splitCSVLine(line, delimiter: delimiterCharacter)
            guard
                parts.indices.contains(dateColumn),
                parts.indices.contains(descriptionColumn),
                parts.indices.contains(amountColumn),
                let date = formatter.date(from: parts[dateColumn].trimmingCharacters(in: .whitespaces)),
                let amount = parseAmount(parts[amountColumn])
            else {
                return nil
            }

            return ParsedImportTransaction(
                accountId: accountId,
                description: parts[descriptionColumn].trimmingCharacters(in: .whitespaces),
                amountInCents: Int((amount * 100.0).rounded()),
                bookedAt: date
            )
        }
    }

    static func fingerprint(accountId: String, description: String, amountInCents: Int, bookedAt: Date) -> String {
        let day = ISO8601DateFormatter().string(from: bookedAt).prefix(10)
        let normalized = "\(accountId.lowercased())|\(description.lowercased().trimmingCharacters(in: .whitespaces))|\(amountInCents)|\(day)"
        return Data(normalized.utf8).base64EncodedString()
    }

    static func merge(
        current: [TransactionEntity],
        parsed: [ParsedImportTransaction],
        sourceFileId: String,
        sourceSessionId: String
    ) -> ImportResult {
        var existing = Set(current.map(\.fingerprint))
        var inserted: [TransactionEntity] = []
        var duplicates: [TransactionEntity] = []

        for parsedTx in parsed {
            let fp = fingerprint(
                accountId: parsedTx.accountId,
                description: parsedTx.description,
                amountInCents: parsedTx.amountInCents,
                bookedAt: parsedTx.bookedAt
            )
            let tx = TransactionEntity(
                id: UUID().uuidString,
                accountId: parsedTx.accountId,
                description: parsedTx.description,
                amountInCents: parsedTx.amountInCents,
                bookedAt: parsedTx.bookedAt,
                category: nil,
                fingerprint: fp,
                sourceFileId: sourceFileId,
                sourceSessionId: sourceSessionId
            )

            if existing.contains(fp) {
                duplicates.append(tx)
            } else {
                existing.insert(fp)
                inserted.append(tx)
            }
        }

        return ImportResult(inserted: inserted, duplicates: duplicates, errors: [])
    }

    private static func tagValue(tag: String, in block: String) -> String? {
        guard let start = block.range(of: "<\(tag)>") else { return nil }
        let tail = block[start.upperBound...]
        let line = String(tail.split(whereSeparator: \.isNewline).first ?? "")
        let withoutClosingTag = line.components(separatedBy: "</\(tag)>").first ?? line
        let withoutNextTag = withoutClosingTag.split(separator: "<").first.map(String.init) ?? withoutClosingTag
        return withoutNextTag.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func splitCSVLine(_ line: String, delimiter: Character) -> [String] {
        var fields: [String] = []
        var current = ""
        var isQuoted = false
        var iterator = line.makeIterator()

        while let character = iterator.next() {
            if character == "\"" {
                if isQuoted, let next = iterator.next() {
                    if next == "\"" {
                        current.append(next)
                    } else {
                        isQuoted = false
                        if next == delimiter {
                            fields.append(current)
                            current = ""
                        } else {
                            current.append(next)
                        }
                    }
                } else {
                    isQuoted.toggle()
                }
            } else if character == delimiter && !isQuoted {
                fields.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }

        fields.append(current)
        return fields
    }

    private static func parseAmount(_ raw: String) -> Double? {
        var cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "R$", with: "")
            .replacingOccurrences(of: "BRL", with: "")
            .replacingOccurrences(of: " ", with: "")

        if cleaned.contains("."), cleaned.contains(",") {
            let lastComma = cleaned.lastIndex(of: ",")
            let lastDot = cleaned.lastIndex(of: ".")
            if let lastComma, let lastDot, lastComma > lastDot {
                cleaned = cleaned.replacingOccurrences(of: ".", with: "")
                cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
            } else {
                cleaned = cleaned.replacingOccurrences(of: ",", with: "")
            }
        } else if cleaned.contains(",") {
            cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
        }

        return Double(cleaned)
    }
}
