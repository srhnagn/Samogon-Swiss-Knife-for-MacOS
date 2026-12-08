// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Samogon

import Foundation

/// Zero-network, zero-timer currency converter for the command bar.
/// Reads only the local JSON cache written externally to
/// `~/Library/Application Support/Samogon/exchange-rates.json`, preserving
/// Samogon's strict 4-layer Zero-Trust Air-Gap architecture.
enum CommandBarCurrency {
    struct Result: Equatable {
        let formatted: String
        let detail: String
        let value: Double
    }

    struct Prediction: Equatable {
        let id: String
        let formatted: String
        let detail: String
        let value: Double
    }

    private struct RateSnapshot {
        let base: String
        let rates: [String: Double]
        let dateLabel: String?
        let modifiedAt: Date
    }

    private static let lock = NSLock()
    private static var cachedURL: URL?
    private static var cachedSnapshot: RateSnapshot?
    private static let maxFileBytes = 65_536

    private static let majorCurrencies: [String] = [
        "USD", "EUR", "GBP", "JPY", "CHF", "CAD", "AUD", "TRY", "CNY",
        "AED", "SAR", "PLN", "SEK", "NOK", "DKK", "INR", "BRL", "KRW",
        "MXN", "RUB", "SGD", "HKD", "NZD",
    ]

    static var ratesFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Samogon", isDirectory: true)
            .appendingPathComponent("exchange-rates.json")
    }

    static var hasRates: Bool {
        loadRates() != nil
    }

    static func convert(_ input: String,
                        ratesURL: URL = ratesFileURL,
                        decimalSeparator: String = Locale.current.decimalSeparator ?? ".",
                        groupingSeparator: String = Locale.current.groupingSeparator ?? ",",
                        locale: Locale = .current) -> Result? {
        guard let snapshot = loadRates(from: ratesURL) else { return nil }
        let tokens = tokenize(input)
        guard tokens.count >= 3, tokens.count <= 8 else { return nil }

        for position in stride(from: tokens.count - 2, through: 1, by: -1)
        where CommandBarUnits.conversionWords.contains(tokens[position]) {
            let left = Array(tokens[0..<position])
            let right = Array(tokens[(position + 1)...])
            guard let targetCode = parseCurrencyCode(right, availableRates: snapshot.rates),
                  let source = parseAmountAndCurrency(left,
                                                      availableRates: snapshot.rates,
                                                      decimalSeparator: decimalSeparator,
                                                      groupingSeparator: groupingSeparator),
                  let converted = computeConversion(amount: source.amount,
                                                    from: source.code,
                                                    to: targetCode,
                                                    snapshot: snapshot,
                                                    locale: locale,
                                                    includeSourcePrefix: false)
            else { continue }
            return Result(formatted: converted.formatted, detail: converted.detail, value: converted.value)
        }
        return nil
    }

    /// Predictive currency conversions for partial inputs such as "30 usd",
    /// "30 u", "$30", or "30 usd to t". Returns at most 4 rows; never duplicates `convert`.
    static func predict(_ input: String,
                        ratesURL: URL = ratesFileURL,
                        decimalSeparator: String = Locale.current.decimalSeparator ?? ".",
                        groupingSeparator: String = Locale.current.groupingSeparator ?? ",",
                        locale: Locale = .current) -> [Prediction] {
        guard convert(input,
                      ratesURL: ratesURL,
                      decimalSeparator: decimalSeparator,
                      groupingSeparator: groupingSeparator,
                      locale: locale) == nil,
              let snapshot = loadRates(from: ratesURL)
        else { return [] }

        let tokens = tokenize(input)
        guard tokens.count >= 2, tokens.count <= 8 else { return [] }

        // Case A: Source + conversion verb + partial target prefix ("30 usd to t", "$30 in e")
        for position in stride(from: tokens.count - 2, through: 1, by: -1)
        where CommandBarUnits.conversionWords.contains(tokens[position]) {
            let left = Array(tokens[0..<position])
            let right = Array(tokens[(position + 1)...])
            guard right.count == 1 else { continue }
            let rawTarget = right[0]
            guard (1...2).contains(rawTarget.count),
                  rawTarget.allSatisfy({ $0.isASCII && $0.isLetter }),
                  let source = parseAmountAndCurrency(left,
                                                      availableRates: snapshot.rates,
                                                      decimalSeparator: decimalSeparator,
                                                      groupingSeparator: groupingSeparator)
            else { continue }

            let prefix = rawTarget.uppercased()
            let targets = matchingTargetCodes(prefix: prefix,
                                              excluding: source.code,
                                              availableRates: snapshot.rates,
                                              locale: locale)
            let preds = buildPredictions(amount: source.amount,
                                         sourceCode: source.code,
                                         targets: targets,
                                         snapshot: snapshot,
                                         locale: locale)
            if !preds.isEmpty { return preds }
        }

        // Case B: Exact source currency with no target ("30 usd", "$30", "30usd", "50 eur")
        if let source = parseAmountAndCurrency(tokens,
                                               availableRates: snapshot.rates,
                                               decimalSeparator: decimalSeparator,
                                               groupingSeparator: groupingSeparator) {
            let targets = preferredTargets(excluding: source.code,
                                           availableRates: snapshot.rates,
                                           locale: locale)
            return buildPredictions(amount: source.amount,
                                    sourceCode: source.code,
                                    targets: targets,
                                    snapshot: snapshot,
                                    locale: locale)
        }

        // Case C: Number + partial currency code prefix ("30 u", "30 us", "50 eu")
        guard tokens.count == 2,
              let amount = CommandBarUnits.number(tokens[0],
                                                  decimalSeparator: decimalSeparator,
                                                  groupingSeparator: groupingSeparator)
        else { return [] }

        let rawPrefix = tokens[1]
        guard (1...2).contains(rawPrefix.count),
              rawPrefix.allSatisfy({ $0.isASCII && $0.isLetter })
        else { return [] }

        let hasSpace = input.trimmingCharacters(in: .whitespaces).contains(where: \.isWhitespace)
        if rawPrefix.count == 1, !hasSpace { return [] }

        let upperPrefix = rawPrefix.uppercased()
        var orderedPool: [String] = []
        if let local = locale.currency?.identifier.uppercased(),
           snapshot.rates[local] != nil {
            orderedPool.append(local)
        }
        for code in majorCurrencies where snapshot.rates[code] != nil && !orderedPool.contains(code) {
            orderedPool.append(code)
        }
        guard let sourceCode = orderedPool.first(where: { $0.hasPrefix(upperPrefix) }) else {
            return []
        }

        let targets = preferredTargets(excluding: sourceCode,
                                       availableRates: snapshot.rates,
                                       locale: locale)
        return buildPredictions(amount: amount,
                                sourceCode: sourceCode,
                                targets: targets,
                                snapshot: snapshot,
                                locale: locale)
    }

    // MARK: - Helpers

    private static func preferredTargets(excluding sourceCode: String,
                                         availableRates: [String: Double],
                                         locale: Locale) -> [String] {
        var targets: [String] = []
        if let local = locale.currency?.identifier.uppercased(),
           local != sourceCode,
           availableRates[local] != nil {
            targets.append(local)
        }
        for code in ["USD", "EUR", "GBP", "JPY", "CHF", "CAD", "AUD", "TRY", "CNY"] {
            if code != sourceCode, availableRates[code] != nil, !targets.contains(code) {
                targets.append(code)
                if targets.count >= 4 { break }
            }
        }
        return targets
    }

    private static func matchingTargetCodes(prefix: String,
                                            excluding sourceCode: String,
                                            availableRates: [String: Double],
                                            locale: Locale) -> [String] {
        var ordered: [String] = []
        if let local = locale.currency?.identifier.uppercased(),
           local != sourceCode,
           local.hasPrefix(prefix),
           availableRates[local] != nil {
            ordered.append(local)
        }
        for code in majorCurrencies where code != sourceCode && code.hasPrefix(prefix) && availableRates[code] != nil {
            if !ordered.contains(code) { ordered.append(code) }
        }
        for code in availableRates.keys.sorted() where code != sourceCode && code.hasPrefix(prefix) {
            if !ordered.contains(code) { ordered.append(code) }
            if ordered.count >= 4 { break }
        }
        return Array(ordered.prefix(4))
    }

    private static func buildPredictions(amount: Double,
                                         sourceCode: String,
                                         targets: [String],
                                         snapshot: RateSnapshot,
                                         locale: Locale) -> [Prediction] {
        targets.compactMap { targetCode in
            computeConversion(amount: amount,
                              from: sourceCode,
                              to: targetCode,
                              snapshot: snapshot,
                              locale: locale,
                              includeSourcePrefix: true)
        }
    }

    private static func computeConversion(amount: Double,
                                          from sourceCode: String,
                                          to targetCode: String,
                                          snapshot: RateSnapshot,
                                          locale: Locale,
                                          includeSourcePrefix: Bool) -> Prediction? {
        guard sourceCode != targetCode,
              let sourceRate = snapshot.rates[sourceCode],
              let targetRate = snapshot.rates[targetCode],
              sourceRate > 0, targetRate > 0
        else { return nil }

        let converted = amount / sourceRate * targetRate
        let unitRate = targetRate / sourceRate
        guard converted.isFinite, unitRate.isFinite else { return nil }

        let formattedNumber = formatAmount(converted, locale: locale)
        let formattedRate = formatRate(unitRate, locale: locale)
        let formatted = "\(formattedNumber) \(targetCode)"

        var detailParts: [String] = []
        if includeSourcePrefix {
            let sourceAmt = formatSourceAmount(amount, locale: locale)
            detailParts.append("\(sourceAmt) \(sourceCode) → \(targetCode)")
        }
        detailParts.append("1 \(sourceCode) = \(formattedRate) \(targetCode)")
        if let dateLabel = snapshot.dateLabel {
            detailParts.append(dateLabel)
        }
        return Prediction(
            id: "currency.predict.\(sourceCode).\(targetCode)",
            formatted: formatted,
            detail: detailParts.joined(separator: " · "),
            value: converted)
    }

    // MARK: - Tokenizing & Parsing

    private static let symbolAliases: [Character: String] = [
        "$": "USD",
        "€": "EUR",
        "£": "GBP",
        "₺": "TRY",
        "¥": "JPY",
    ]

    private static let wordAliases: [String: String] = [
        "$": "USD", "dollar": "USD", "dollars": "USD", "usdollar": "USD", "usdollars": "USD",
        "€": "EUR", "euro": "EUR", "euros": "EUR",
        "₺": "TRY", "lira": "TRY", "try": "TRY",
        "£": "GBP", "pound": "GBP", "pounds": "GBP", "gbp": "GBP",
        "¥": "JPY", "yen": "JPY",
        "franc": "CHF", "francs": "CHF",
        "ruble": "RUB", "rubles": "RUB",
        "dirham": "AED",
        "manat": "AZN",
        "lari": "GEL",
        "riyal": "SAR", "riyals": "SAR",
        "yuan": "CNY", "rmb": "CNY",
    ]

    private static let twoWordAliases: [String: String] = [
        "us dollar": "USD", "us dollars": "USD",
        "turkish lira": "TRY",
        "british pound": "GBP", "british pounds": "GBP",
        "swiss franc": "CHF", "swiss francs": "CHF",
    ]

    private static func tokenize(_ input: String) -> [String] {
        let folded = CommandBarSearch.normalized(input)
        var rawTokens: [String] = []
        for piece in folded.split(separator: " ").map(String.init) {
            expandPiece(piece, into: &rawTokens)
        }
        var joined: [String] = []
        for token in rawTokens {
            if let last = joined.last, let alias = twoWordAliases[last + " " + token] {
                joined[joined.count - 1] = alias
            } else {
                joined.append(token)
            }
        }
        return joined
    }

    private static func expandPiece(_ piece: String, into tokens: inout [String]) {
        var remaining = piece
        var trailing: [String] = []
        while let first = remaining.first, let code = symbolAliases[first] {
            tokens.append(code)
            remaining.removeFirst()
        }
        while let last = remaining.last, let code = symbolAliases[last] {
            trailing.append(code)
            remaining.removeLast()
        }
        if !remaining.isEmpty {
            if let first = remaining.first, first.isNumber || first == "-" || first == "." || first == "," {
                let digits = remaining.prefix { $0.isNumber || $0 == "." || $0 == "," || $0 == "-" }
                let rest = remaining.dropFirst(digits.count)
                tokens.append(String(digits))
                if !rest.isEmpty { tokens.append(String(rest)) }
            } else {
                tokens.append(remaining)
            }
        }
        tokens.append(contentsOf: trailing.reversed())
    }

    private static func parseCurrencyCode(_ tokens: [String], availableRates: [String: Double]) -> String? {
        guard tokens.count == 1 else { return nil }
        return resolveCode(tokens[0], availableRates: availableRates)
    }

    private static func parseAmountAndCurrency(_ tokens: [String],
                                               availableRates: [String: Double],
                                               decimalSeparator: String,
                                               groupingSeparator: String) -> (amount: Double, code: String)? {
        guard tokens.count == 2 else { return nil }
        // Support both "100 usd" (and "100$") and "usd 100" (from "$100").
        if let amount = CommandBarUnits.number(tokens[0],
                                               decimalSeparator: decimalSeparator,
                                               groupingSeparator: groupingSeparator),
           let code = resolveCode(tokens[1], availableRates: availableRates) {
            return (amount, code)
        }
        if let code = resolveCode(tokens[0], availableRates: availableRates),
           let amount = CommandBarUnits.number(tokens[1],
                                               decimalSeparator: decimalSeparator,
                                               groupingSeparator: groupingSeparator) {
            return (amount, code)
        }
        return nil
    }

    private static func resolveCode(_ token: String, availableRates: [String: Double]) -> String? {
        let lower = token.lowercased()
        if let mapped = wordAliases[lower], availableRates[mapped] != nil {
            return mapped
        }
        let upper = token.uppercased()
        if upper.count == 3, upper.allSatisfy(\.isASCII), availableRates[upper] != nil {
            return upper
        }
        return nil
    }

    // MARK: - Formatting

    private static func formatAmount(_ value: Double, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        let magnitude = abs(value)
        if magnitude != 0, magnitude < 1 {
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 4
        } else {
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 2
        }
        let clean = value == 0 ? 0 : value
        return formatter.string(from: NSNumber(value: clean)) ?? String(format: "%.2f", clean)
    }

    private static func formatSourceAmount(_ value: Double, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        let clean = value == 0 ? 0 : value
        return formatter.string(from: NSNumber(value: clean)) ?? String(clean)
    }

    private static func formatRate(_ value: Double, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        let magnitude = abs(value)
        if magnitude < 0.1 {
            formatter.minimumFractionDigits = 4
            formatter.maximumFractionDigits = 4
        } else {
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 4
        }
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.4f", value)
    }

    // MARK: - Local Cache Reader

    private static func loadRates(from url: URL = ratesFileURL) -> RateSnapshot? {
        guard let values = try? url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey
        ]),
              values.isSymbolicLink != true,
              values.isRegularFile == true,
              let fileSize = values.fileSize, fileSize > 0, fileSize <= maxFileBytes,
              let modifiedAt = values.contentModificationDate
        else { return nil }

        lock.lock()
        if cachedURL == url, let cached = cachedSnapshot, cached.modifiedAt == modifiedAt {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawRates = raw["rates"] as? [String: Any]
        else { return nil }

        let base = ((raw["base"] as? String) ?? (raw["base_code"] as? String) ?? "USD").uppercased()
        var rates: [String: Double] = [:]
        rates.reserveCapacity(rawRates.count + 1)
        for (key, value) in rawRates {
            let code = key.uppercased()
            guard code.count == 3,
                  let number = (value as? NSNumber)?.doubleValue,
                  number.isFinite, number > 0 else { continue }
            rates[code] = number
        }
        if rates[base] == nil { rates[base] = 1.0 }
        guard rates.count >= 2 else { return nil }

        let dateLabel = parsedDateLabel(from: raw)
        let snapshot = RateSnapshot(base: base, rates: rates, dateLabel: dateLabel, modifiedAt: modifiedAt)

        lock.lock()
        cachedURL = url
        cachedSnapshot = snapshot
        lock.unlock()
        return snapshot
    }

    private static func parsedDateLabel(from raw: [String: Any]) -> String? {
        let date: Date?
        if let unix = (raw["updatedAt"] as? NSNumber)?.doubleValue
            ?? (raw["time_last_update_unix"] as? NSNumber)?.doubleValue {
            date = Date(timeIntervalSince1970: unix)
        } else if let dateString = raw["date"] as? String {
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.dateFormat = "yyyy-MM-dd"
            date = parser.date(from: dateString)
        } else {
            date = nil
        }
        guard let date else { return nil }
        let out = DateFormatter()
        out.setLocalizedDateFormatFromTemplate("d MMM")
        return out.string(from: date)
    }
}
