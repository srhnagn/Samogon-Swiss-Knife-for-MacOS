// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Unit conversion for the command bar: "100 km to mi", "20c to f",
/// "5 gb to mb". Foundation does the arithmetic and writes the result in the
/// person's own language; this file only decides what the words mean.
///
/// Deliberately strict. A conversion needs a number, a unit it knows, one of
/// the little words that mean "to", and another unit of the SAME family.
/// Anything else is left to the search, because a launcher that guesses at
/// conversions turns every sentence into a wrong answer.
enum CommandBarUnits {
    struct Result: Equatable {
        /// The answer, already written the way this Mac writes numbers.
        let formatted: String
        let value: Double
    }

    struct Prediction: Equatable {
        let id: String
        let formatted: String
        let detail: String
        let value: Double
    }

    /// The words that mean "convert into", across the languages the app
    /// speaks. Parser vocabulary, not visible text.
    ///
    /// "in" is on this list and is also the symbol for inches. That collision
    /// is the classic trap, and it is why the parser only accepts "in" as a
    /// keyword when a real unit follows it and a number with a unit precedes
    /// it: "5 in to cm" reads the first as inches and the second as the verb.
    static let conversionWords: Set<String> = [
        "to", "in", "into", "as", "em", "para", "pra", "en", "a", "nach", "zu",
        "à", "su", "->", ">", "→",
    ]

    /// Everything the bar can convert, grouped so two units only meet when
    /// they measure the same thing.
    private enum Family {
        case temperature, length, mass, data, duration, volume
        case fuelEfficiency, speed, area, pressure, power
    }

    private struct KnownUnit {
        let family: Family
        let unit: Dimension
    }

    /// The lexicon. Symbols are matched exactly after folding, never fuzzily:
    /// "mi" must be miles and nothing else, and a near miss has to fall
    /// through to the search rather than convert the wrong thing.
    private static let lexicon: [String: KnownUnit] = {
        var map: [String: KnownUnit] = [:]
        func add(_ names: [String], _ family: Family, _ unit: Dimension) {
            for name in names { map[name] = KnownUnit(family: family, unit: unit) }
        }
        // Temperature. Absolute readings, never increments: 20 °C is 68 °F.
        add(["c", "celsius", "°c", "centigrade"], .temperature, UnitTemperature.celsius)
        add(["f", "fahrenheit", "°f"], .temperature, UnitTemperature.fahrenheit)
        add(["k", "kelvin"], .temperature, UnitTemperature.kelvin)
        // Length
        add(["mm", "millimeter", "millimeters", "millimetre", "millimetres", "milimetro", "milimetros"],
            .length, UnitLength.millimeters)
        add(["cm", "centimeter", "centimeters", "centimetre", "centimetres", "centimetro", "centimetros"],
            .length, UnitLength.centimeters)
        add(["m", "meter", "meters", "metro", "metros", "metre", "metres"], .length, UnitLength.meters)
        add(["km", "kilometer", "kilometers", "kilometre", "kilometres", "quilometro", "quilometros"],
            .length, UnitLength.kilometers)
        add(["in", "inch", "inches", "polegada", "polegadas", "\""], .length, UnitLength.inches)
        add(["ft", "foot", "feet", "pe", "pes"], .length, UnitLength.feet)
        add(["yd", "yard", "yards", "jarda", "jardas"], .length, UnitLength.yards)
        add(["mi", "mile", "miles", "milha", "milhas"], .length, UnitLength.miles)
        // Mass
        add(["mg", "milligram", "milligrams"], .mass, UnitMass.milligrams)
        add(["g", "gram", "grams", "grama", "gramas"], .mass, UnitMass.grams)
        add(["kg", "kilogram", "kilograms", "quilo", "quilos"], .mass, UnitMass.kilograms)
        add(["t", "ton", "tons", "tonne", "tonelada", "toneladas"], .mass, UnitMass.metricTons)
        add(["oz", "ounce", "ounces", "onca", "oncas"], .mass, UnitMass.ounces)
        add(["lb", "lbs", "pound", "pounds", "libra", "libras"], .mass, UnitMass.pounds)
        // Data. Decimal and binary are separate units on purpose: the whole
        // reason someone asks is to settle which one they meant.
        add(["b", "byte", "bytes"], .data, UnitInformationStorage.bytes)
        add(["kb", "kilobyte", "kilobytes"], .data, UnitInformationStorage.kilobytes)
        add(["mb", "megabyte", "megabytes"], .data, UnitInformationStorage.megabytes)
        add(["gb", "gigabyte", "gigabytes"], .data, UnitInformationStorage.gigabytes)
        add(["tb", "terabyte", "terabytes"], .data, UnitInformationStorage.terabytes)
        add(["kib", "kibibyte", "kibibytes"], .data, UnitInformationStorage.kibibytes)
        add(["mib", "mebibyte", "mebibytes"], .data, UnitInformationStorage.mebibytes)
        add(["gib", "gibibyte", "gibibytes"], .data, UnitInformationStorage.gibibytes)
        add(["tib", "tebibyte", "tebibytes"], .data, UnitInformationStorage.tebibytes)
        add(["bit", "bits"], .data, UnitInformationStorage.bits)
        // Duration
        add(["ms", "millisecond", "milliseconds"], .duration, UnitDuration.milliseconds)
        add(["s", "sec", "secs", "second", "seconds", "segundo", "segundos"], .duration, UnitDuration.seconds)
        add(["min", "mins", "minute", "minutes", "minuto", "minutos"], .duration, UnitDuration.minutes)
        add(["h", "hr", "hrs", "hour", "hours", "hora", "horas"], .duration, UnitDuration.hours)
        add(["d", "day", "days", "dia", "dias"], .duration, UnitDuration.days)
        add(["wk", "wks", "week", "weeks", "semana", "semanas"], .duration, UnitDuration.weeks)
        add(["yr", "yrs", "year", "years", "ano", "anos"], .duration, UnitDuration.years)
        // Volume
        add(["ml", "milliliter", "milliliters", "millilitre", "millilitres", "mililitro", "mililitros"],
            .volume, UnitVolume.milliliters)
        add(["l", "liter", "liters", "litre", "litres", "litro", "litros"], .volume, UnitVolume.liters)
        add(["gal", "gallon", "gallons", "galao", "galoes"], .volume, UnitVolume.gallons)
        add(["qt", "quart", "quarts"], .volume, UnitVolume.quarts)
        add(["floz", "fluidounce", "fluidounces"], .volume, UnitVolume.fluidOunces)
        add(["cup", "cups", "xicara", "xicaras"], .volume, UnitVolume.cups)
        // Fuel efficiency (reciprocal units: guard > 0 in convert)
        add(["mpg", "usmpg"], .fuelEfficiency, UnitFuelEfficiency.milesPerGallon)
        add(["ukmpg", "mpguk", "impmpg"], .fuelEfficiency, UnitFuelEfficiency.milesPerImperialGallon)
        add(["l/100km", "l100km", "l/100", "lp100km", "litersper100km", "litresper100km"],
            .fuelEfficiency, UnitFuelEfficiency.litersPer100Kilometers)
        // Speed (omit "ms" — already millisecond in duration)
        add(["km/h", "kmh", "kph", "kmph"], .speed, UnitSpeed.kilometersPerHour)
        add(["mph", "mi/h"], .speed, UnitSpeed.milesPerHour)
        add(["m/s", "mps"], .speed, UnitSpeed.metersPerSecond)
        add(["kn", "kt", "kts", "knot", "knots"], .speed, UnitSpeed.knots)
        // Area
        add(["mm2", "mm²", "sqmm"], .area, UnitArea.squareMillimeters)
        add(["cm2", "cm²", "sqcm"], .area, UnitArea.squareCentimeters)
        add(["m2", "m²", "sqm"], .area, UnitArea.squareMeters)
        add(["km2", "km²", "sqkm"], .area, UnitArea.squareKilometers)
        add(["in2", "in²", "sqin"], .area, UnitArea.squareInches)
        add(["ft2", "ft²", "sqft"], .area, UnitArea.squareFeet)
        add(["yd2", "yd²", "sqyd"], .area, UnitArea.squareYards)
        add(["mi2", "mi²", "sqmi"], .area, UnitArea.squareMiles)
        add(["ha", "hectare", "hectares"], .area, UnitArea.hectares)
        add(["acre", "acres"], .area, UnitArea.acres)
        // Pressure
        add(["pa", "pascal", "pascals"], .pressure, UnitPressure.newtonsPerMetersSquared)
        add(["kpa", "kilopascal", "kilopascals"], .pressure, UnitPressure.kilopascals)
        add(["mpa", "megapascal", "megapascals"], .pressure, UnitPressure.megapascals)
        add(["hpa", "hectopascal", "hectopascals"], .pressure, UnitPressure.hectopascals)
        add(["mbar", "millibar", "millibars"], .pressure, UnitPressure.millibars)
        add(["bar", "bars"], .pressure, UnitPressure.bars)
        add(["psi"], .pressure, UnitPressure.poundsForcePerSquareInch)
        add(["atm", "atmosphere", "atmospheres"], .pressure, UnitPressure.atmospheres)
        add(["mmhg", "torr"], .pressure, UnitPressure.millimetersOfMercury)
        // Power
        add(["w", "watt", "watts"], .power, UnitPower.watts)
        add(["kw", "kilowatt", "kilowatts"], .power, UnitPower.kilowatts)
        add(["mw", "megawatt", "megawatts"], .power, UnitPower.megawatts)
        add(["hp", "horsepower"], .power, UnitPower.horsepower)
        return map
    }()

    /// Curated canonical unit keys matched in order when typing a partial source unit
    /// such as "30 mp" or "10 km/" without a full target.
    private static let canonicalPrefixKeys: [String] = [
        "km/h", "kmh", "mph", "m/s", "knots",
        "mpg", "l/100km",
        "sqft", "sqm", "sqkm", "sqmi", "hectare", "acre",
        "psi", "bar", "kpa", "atm", "mmhg",
        "hp", "kw",
        "lbs", "kg", "cm", "mm", "km", "mi", "ft", "yd", "oz",
        "gb", "mb", "tb", "gib", "mib",
        "gal", "floz", "cup",
        "min", "hr", "day", "wk", "yr",
        "celsius", "fahrenheit", "kelvin",
    ]

    private static let attachedSingleCharExclusions: Set<String> = [
        "d", "k", "b", "s", "h", "t", "w",
    ]

    /// The conversion for `input`, or nil when it is not one.
    static func convert(_ input: String,
                        decimalSeparator: String = Locale.current.decimalSeparator ?? ".",
                        groupingSeparator: String = Locale.current.groupingSeparator ?? ",",
                        locale: Locale = .current) -> Result? {
        let tokens = tokenize(input)
        guard tokens.count >= 3, tokens.count <= 8 else { return nil }

        // Try each candidate keyword from the right: in "5 in to cm" the last
        // one is the verb and the first is a unit.
        for position in stride(from: tokens.count - 2, through: 1, by: -1)
        where conversionWords.contains(tokens[position]) {
            let left = Array(tokens[0..<position])
            let right = Array(tokens[(position + 1)...])
            guard right.count == 1, let target = lexicon[right[0]] else { continue }
            guard let source = parseValue(left,
                                          decimalSeparator: decimalSeparator,
                                          groupingSeparator: groupingSeparator)
            else { continue }
            guard source.unit.family == target.family,
                  let out = convertedValue(amount: source.value,
                                           from: source.unit,
                                           to: target.unit,
                                           locale: locale)
            else { continue }
            return Result(formatted: out.formatted, value: out.value)
        }
        return nil
    }

    /// Predictive unit conversions for partial inputs such as "10 kmh", "10 kmh to m",
    /// "30 mp", or "7 l/". Returns at most 4 rows; never duplicates `convert`.
    static func predict(_ input: String,
                        decimalSeparator: String = Locale.current.decimalSeparator ?? ".",
                        groupingSeparator: String = Locale.current.groupingSeparator ?? ",",
                        locale: Locale = .current) -> [Prediction] {
        guard convert(input,
                      decimalSeparator: decimalSeparator,
                      groupingSeparator: groupingSeparator,
                      locale: locale) == nil
        else { return [] }

        let tokens = tokenize(input)
        guard tokens.count >= 2, tokens.count <= 8 else { return [] }

        // Case A: Source + conversion verb + partial target prefix ("10 kmh to m")
        for position in stride(from: tokens.count - 2, through: 1, by: -1)
        where conversionWords.contains(tokens[position]) {
            let left = Array(tokens[0..<position])
            let right = Array(tokens[(position + 1)...])
            guard right.count == 1, !right[0].isEmpty,
                  let source = parseValue(left,
                                          decimalSeparator: decimalSeparator,
                                          groupingSeparator: groupingSeparator)
            else { continue }
            if source.unit.family == .fuelEfficiency, source.value <= 0 { continue }

            let prefix = right[0]
            var candidates: [Dimension] = []
            var seenSymbols = Set<String>([source.unit.unit.symbol])

            func matchesPrefix(_ unit: Dimension) -> Bool {
                if unit.symbol.lowercased().hasPrefix(prefix) { return true }
                return lexicon.contains { key, known in
                    known.family == source.unit.family
                        && known.unit.symbol == unit.symbol
                        && key.hasPrefix(prefix)
                }
            }

            for preferred in defaultTargets(for: source.unit)
            where seenSymbols.insert(preferred.symbol).inserted && matchesPrefix(preferred) {
                candidates.append(preferred)
            }
            for (_, known) in lexicon
            where known.family == source.unit.family
                && !seenSymbols.contains(known.unit.symbol)
                && matchesPrefix(known.unit) {
                seenSymbols.insert(known.unit.symbol)
                candidates.append(known.unit)
            }

            let preds = buildPredictions(amount: source.value,
                                         source: source.unit,
                                         targets: Array(candidates.prefix(4)),
                                         locale: locale)
            if !preds.isEmpty { return preds }
        }

        // Case B: Number + unit (exact or partial prefix), no conversion verb ("10 kmh", "30 mp")
        guard tokens.count == 2,
              let amount = number(tokens[0],
                                  decimalSeparator: decimalSeparator,
                                  groupingSeparator: groupingSeparator)
        else { return [] }

        let unitToken = tokens[1]
        let hasSpace = input.trimmingCharacters(in: .whitespaces).contains(where: \.isWhitespace)

        // Subcase B1: Exact known source unit ("10 kmh", "100 km", "30 mpg")
        if let known = lexicon[unitToken] {
            if !hasSpace, unitToken.count == 1, attachedSingleCharExclusions.contains(unitToken) {
                return []
            }
            let targets = Array(defaultTargets(for: known).prefix(4))
            return buildPredictions(amount: amount, source: known, targets: targets, locale: locale)
        }

        // Subcase B2: Partial source unit prefix ("10 km/", "30 mp", "7 l/", "100 sqf")
        guard unitToken.count >= 2 else { return [] }
        var matchedSources: [KnownUnit] = []
        var seenSymbols = Set<String>()
        for key in canonicalPrefixKeys where key.hasPrefix(unitToken) {
            if let known = lexicon[key], seenSymbols.insert(known.unit.symbol).inserted {
                matchedSources.append(known)
                if matchedSources.count >= 2 { break }
            }
        }
        guard !matchedSources.isEmpty else { return [] }

        var allPredictions: [Prediction] = []
        let perSourceCap = matchedSources.count == 1 ? 4 : 2
        for known in matchedSources {
            let targets = Array(defaultTargets(for: known).prefix(perSourceCap))
            allPredictions.append(contentsOf: buildPredictions(amount: amount,
                                                               source: known,
                                                               targets: targets,
                                                               locale: locale))
            if allPredictions.count >= 4 { break }
        }
        return Array(allPredictions.prefix(4))
    }

    private static func idToken(for unit: Dimension) -> String {
        if unit == UnitFuelEfficiency.milesPerImperialGallon { return "ukmpg" }
        return unit.symbol
    }

    private static func buildPredictions(amount: Double,
                                         source: KnownUnit,
                                         targets: [Dimension],
                                         locale: Locale) -> [Prediction] {
        let sourceFormatted = format(Measurement<Dimension>(value: amount, unit: source.unit),
                                     locale: locale)
        var predictions: [Prediction] = []
        for target in targets where target != source.unit {
            guard let out = convertedValue(amount: amount,
                                           from: source,
                                           to: target,
                                           locale: locale)
            else { continue }
            let detailTarget = target == UnitFuelEfficiency.milesPerImperialGallon ? "UK mpg" : target.symbol
            predictions.append(Prediction(
                id: "units.predict.\(idToken(for: source.unit))->\(idToken(for: target))",
                formatted: out.formatted,
                detail: "\(sourceFormatted) → \(detailTarget)",
                value: out.value))
        }
        return predictions
    }

    private static func convertedValue(amount: Double,
                                       from source: KnownUnit,
                                       to targetUnit: Dimension,
                                       locale: Locale) -> (formatted: String, value: Double)? {
        if source.family == .fuelEfficiency, amount <= 0 { return nil }
        let measurement = Measurement(value: amount, unit: source.unit)
        let converted = measurement.converted(to: targetUnit)
        guard converted.value.isFinite else { return nil }
        let formatted = feetAndInches(converted, locale: locale) ?? format(converted, locale: locale)
        return (formatted, converted.value)
    }

    private static func defaultTargets(for source: KnownUnit) -> [Dimension] {
        let sym = source.unit.symbol
        let candidates: [Dimension]
        switch source.family {
        case .speed:
            candidates = [UnitSpeed.milesPerHour, UnitSpeed.kilometersPerHour,
                          UnitSpeed.metersPerSecond, UnitSpeed.knots]
        case .fuelEfficiency:
            candidates = [UnitFuelEfficiency.litersPer100Kilometers,
                          UnitFuelEfficiency.milesPerGallon,
                          UnitFuelEfficiency.milesPerImperialGallon]
        case .temperature:
            candidates = [UnitTemperature.fahrenheit, UnitTemperature.celsius, UnitTemperature.kelvin]
        case .pressure:
            candidates = [UnitPressure.bars, UnitPressure.poundsForcePerSquareInch,
                          UnitPressure.kilopascals, UnitPressure.atmospheres]
        case .power:
            candidates = [UnitPower.kilowatts, UnitPower.horsepower, UnitPower.watts]
        case .length:
            switch sym {
            case UnitLength.kilometers.symbol:
                candidates = [UnitLength.miles, UnitLength.meters, UnitLength.feet]
            case UnitLength.meters.symbol:
                candidates = [UnitLength.feet, UnitLength.yards, UnitLength.inches]
            case UnitLength.centimeters.symbol:
                candidates = [UnitLength.feet, UnitLength.inches, UnitLength.meters]
            case UnitLength.millimeters.symbol:
                candidates = [UnitLength.inches, UnitLength.centimeters, UnitLength.meters]
            case UnitLength.miles.symbol:
                candidates = [UnitLength.kilometers, UnitLength.meters, UnitLength.feet]
            case UnitLength.feet.symbol:
                candidates = [UnitLength.meters, UnitLength.centimeters, UnitLength.inches]
            case UnitLength.inches.symbol:
                candidates = [UnitLength.centimeters, UnitLength.millimeters, UnitLength.feet]
            default:
                candidates = [UnitLength.meters, UnitLength.feet, UnitLength.kilometers]
            }
        case .mass:
            switch sym {
            case UnitMass.kilograms.symbol:
                candidates = [UnitMass.pounds, UnitMass.ounces, UnitMass.grams]
            case UnitMass.grams.symbol:
                candidates = [UnitMass.ounces, UnitMass.pounds, UnitMass.kilograms]
            case UnitMass.milligrams.symbol:
                candidates = [UnitMass.grams, UnitMass.ounces]
            case UnitMass.metricTons.symbol:
                candidates = [UnitMass.kilograms, UnitMass.pounds]
            case UnitMass.pounds.symbol:
                candidates = [UnitMass.kilograms, UnitMass.grams, UnitMass.ounces]
            default:
                candidates = [UnitMass.grams, UnitMass.kilograms, UnitMass.pounds]
            }
        case .area:
            switch sym {
            case UnitArea.squareMeters.symbol:
                candidates = [UnitArea.squareFeet, UnitArea.hectares, UnitArea.acres]
            case UnitArea.squareKilometers.symbol:
                candidates = [UnitArea.squareMiles, UnitArea.hectares, UnitArea.acres]
            case UnitArea.hectares.symbol:
                candidates = [UnitArea.acres, UnitArea.squareMeters, UnitArea.squareKilometers]
            case UnitArea.squareCentimeters.symbol, UnitArea.squareMillimeters.symbol:
                candidates = [UnitArea.squareInches, UnitArea.squareMeters]
            case UnitArea.squareFeet.symbol:
                candidates = [UnitArea.squareMeters, UnitArea.acres, UnitArea.hectares]
            case UnitArea.squareMiles.symbol:
                candidates = [UnitArea.squareKilometers, UnitArea.hectares, UnitArea.acres]
            case UnitArea.acres.symbol:
                candidates = [UnitArea.squareMeters, UnitArea.hectares, UnitArea.squareFeet]
            default:
                candidates = [UnitArea.squareCentimeters, UnitArea.squareMeters]
            }
        case .volume:
            switch sym {
            case UnitVolume.liters.symbol:
                candidates = [UnitVolume.gallons, UnitVolume.fluidOunces, UnitVolume.cups, UnitVolume.milliliters]
            case UnitVolume.milliliters.symbol:
                candidates = [UnitVolume.fluidOunces, UnitVolume.cups, UnitVolume.liters]
            default:
                candidates = [UnitVolume.liters, UnitVolume.milliliters]
            }
        case .data:
            switch sym {
            case UnitInformationStorage.gigabytes.symbol:
                candidates = [UnitInformationStorage.megabytes, UnitInformationStorage.gibibytes, UnitInformationStorage.terabytes]
            case UnitInformationStorage.megabytes.symbol:
                candidates = [UnitInformationStorage.gigabytes, UnitInformationStorage.kilobytes, UnitInformationStorage.mebibytes]
            case UnitInformationStorage.terabytes.symbol:
                candidates = [UnitInformationStorage.gigabytes, UnitInformationStorage.tebibytes]
            case UnitInformationStorage.kilobytes.symbol:
                candidates = [UnitInformationStorage.megabytes, UnitInformationStorage.bytes]
            case UnitInformationStorage.gibibytes.symbol:
                candidates = [UnitInformationStorage.gigabytes, UnitInformationStorage.mebibytes]
            case UnitInformationStorage.mebibytes.symbol:
                candidates = [UnitInformationStorage.megabytes, UnitInformationStorage.gibibytes]
            case UnitInformationStorage.tebibytes.symbol:
                candidates = [UnitInformationStorage.terabytes, UnitInformationStorage.gibibytes]
            case UnitInformationStorage.kibibytes.symbol:
                candidates = [UnitInformationStorage.kilobytes, UnitInformationStorage.mebibytes]
            case UnitInformationStorage.bytes.symbol:
                candidates = [UnitInformationStorage.kilobytes, UnitInformationStorage.megabytes]
            default:
                candidates = [UnitInformationStorage.bytes, UnitInformationStorage.kilobytes]
            }
        case .duration:
            switch sym {
            case UnitDuration.seconds.symbol:
                candidates = [UnitDuration.minutes, UnitDuration.milliseconds]
            case UnitDuration.minutes.symbol:
                candidates = [UnitDuration.hours, UnitDuration.seconds]
            case UnitDuration.hours.symbol:
                candidates = [UnitDuration.minutes, UnitDuration.days, UnitDuration.seconds]
            case UnitDuration.days.symbol:
                candidates = [UnitDuration.hours, UnitDuration.weeks, UnitDuration.minutes]
            case UnitDuration.weeks.symbol:
                candidates = [UnitDuration.days, UnitDuration.hours]
            case UnitDuration.years.symbol:
                candidates = [UnitDuration.days, UnitDuration.weeks, UnitDuration.hours]
            default:
                candidates = [UnitDuration.seconds, UnitDuration.minutes]
            }
        }
        return candidates.filter { $0 != source.unit }
    }

    /// Multi-word phrases collapsed before splitting so compound units stay a single token.
    private static let phraseReplacements: [(String, String)] = [
        ("liters per 100 km", "l/100km"),
        ("litres per 100 km", "l/100km"),
        ("liters per 100km", "l/100km"),
        ("litres per 100km", "l/100km"),
        ("l / 100 km", "l/100km"),
        ("l / 100km", "l/100km"),
        ("l/100 km", "l/100km"),
        ("miles per gallon", "mpg"),
        ("miles per hour", "mph"),
        ("kilometers per hour", "km/h"),
        ("kilometres per hour", "km/h"),
        ("meters per second", "m/s"),
        ("metres per second", "m/s"),
    ]

    /// Splits the input into folded tokens, pulling "100km" apart into a
    /// number and a unit so both spellings work.
    static func tokenize(_ input: String) -> [String] {
        var folded = CommandBarSearch.normalized(input)
        for (phrase, replacement) in phraseReplacements {
            if folded.contains(phrase) {
                folded = folded.replacingOccurrences(of: phrase, with: replacement)
            }
        }
        var tokens: [String] = []
        for raw in folded.split(separator: " ").map(String.init) {
            guard let first = raw.first, first.isNumber || first == "-" || first == "." || first == "," else {
                tokens.append(raw)
                continue
            }
            let digits = raw.prefix { $0.isNumber || $0 == "." || $0 == "," || $0 == "-" }
            let rest = raw.dropFirst(digits.count)
            tokens.append(String(digits))
            if !rest.isEmpty { tokens.append(String(rest)) }
        }
        // The unit printed on a bottle is two words, "fl oz", and so is its
        // name; each reads as the single word the lexicon knows.
        var joined: [String] = []
        for token in tokens {
            if let last = joined.last, let unit = twoWordUnits[last + " " + token] {
                joined[joined.count - 1] = unit
            } else {
                joined.append(token)
            }
        }
        return joined
    }

    private static let twoWordUnits = [
        "fl oz": "floz", "fluid ounce": "fluidounce", "fluid ounces": "fluidounces",
        "sq mm": "sqmm", "sq cm": "sqcm", "sq m": "sqm", "sq km": "sqkm",
        "sq in": "sqin", "sq ft": "sqft", "sq yd": "sqyd", "sq mi": "sqmi",
        "square meter": "sqm", "square meters": "sqm", "square metre": "sqm", "square metres": "sqm",
        "square foot": "sqft", "square feet": "sqft",
        "square kilometer": "sqkm", "square kilometers": "sqkm",
        "square kilometre": "sqkm", "square kilometres": "sqkm",
        "square mile": "sqmi", "square miles": "sqmi",
        "square centimeter": "sqcm", "square centimeters": "sqcm",
        "square inch": "sqin", "square inches": "sqin",
    ]

    private static func parseValue(_ tokens: [String],
                                   decimalSeparator: String,
                                   groupingSeparator: String) -> (value: Double, unit: KnownUnit)? {
        guard tokens.count == 2,
              let unit = lexicon[tokens[1]],
              let value = number(tokens[0],
                                 decimalSeparator: decimalSeparator,
                                 groupingSeparator: groupingSeparator)
        else { return nil }
        return (value, unit)
    }

    /// Like the calculator, accepts an alternate decimal separator unless it
    /// forms grouped thousands. When both separators occur, the last is decimal.
    /// The tokenizer never keeps a space or an apostrophe inside a number, so
    /// where thousands are grouped with one of those the alternate is whichever
    /// of "." and "," is not the decimal, as in the calculator.
    static func number(_ token: String,
                       decimalSeparator: String,
                       groupingSeparator: String) -> Double? {
        let groupsWithPunctuation = (groupingSeparator == "." || groupingSeparator == ",")
            && groupingSeparator != decimalSeparator
        let alternate = groupsWithPunctuation ? groupingSeparator : (decimalSeparator == "," ? "." : ",")
        var normalized = token
        let hasDecimal = token.contains(decimalSeparator)
        let hasAlternate = token.contains(alternate)
        if hasDecimal, hasAlternate {
            let decimalRange = token.range(of: decimalSeparator, options: .backwards)
            let alternateRange = token.range(of: alternate, options: .backwards)
            if let decimalRange, let alternateRange, alternateRange.lowerBound > decimalRange.lowerBound {
                normalized = token.replacingOccurrences(of: decimalSeparator, with: "")
                    .replacingOccurrences(of: alternate, with: ".")
            } else {
                normalized = token.replacingOccurrences(of: alternate, with: "")
                    .replacingOccurrences(of: decimalSeparator, with: ".")
            }
        } else if hasAlternate {
            // No grouped number opens with a 0 group, so "0,250" is a decimal.
            let unsigned = token.hasPrefix("-") ? String(token.dropFirst()) : token
            let groups = unsigned.components(separatedBy: alternate)
            let isGrouping = groups.count >= 2 && (1...3).contains(groups[0].count)
                && !groups[0].hasPrefix("0")
                && groups.dropFirst().allSatisfy { $0.count == 3 }
            normalized = token.replacingOccurrences(of: alternate, with: isGrouping ? "" : ".")
        } else if hasDecimal {
            normalized = token.replacingOccurrences(of: decimalSeparator, with: ".")
        }
        guard !normalized.isEmpty, normalized.filter({ $0 == "." }).count <= 1,
              normalized.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" })
        else { return nil }
        return Double(normalized)
    }

    /// Mixed units are useful once there is a whole foot to show. Smaller and
    /// negative values stay in decimal feet so the conversion keeps its meaning.
    private static func feetAndInches(_ measurement: Measurement<Dimension>,
                                      locale: Locale) -> String? {
        guard measurement.unit.symbol == UnitLength.feet.symbol,
              measurement.value >= 1
        else { return nil }

        var wholeFeet = measurement.value.rounded(.down)
        let rawInches = (measurement.value - wholeFeet) * 12
        let scale = pow(10, Double(fractionDigits(for: rawInches)))
        var inches = (rawInches * scale).rounded() / scale
        if inches >= 12 {
            wholeFeet += 1
            inches = 0
        }

        let feet = format(Measurement<Dimension>(value: wholeFeet, unit: UnitLength.feet),
                          locale: locale)
        guard inches != 0 else { return feet }
        let remainder = format(Measurement<Dimension>(value: inches, unit: UnitLength.inches),
                               locale: locale)
        return "\(feet) \(remainder)"
    }

    private static func format(_ measurement: Measurement<Dimension>, locale: Locale) -> String {
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        // The unit asked for is the unit shown; nobody types "to mb" hoping
        // for gigabytes.
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .medium
        formatter.numberFormatter.locale = locale
        formatter.numberFormatter.maximumFractionDigits = fractionDigits(for: measurement.value)
        formatter.numberFormatter.minimumFractionDigits = 0
        // Four decimals would print a millionth as "0", which reads as a
        // wrong answer, so a tiny value keeps its significant digits instead.
        // Temperature offsets can leave a tiny rounding remainder at zero;
        // keep their existing decimal precision instead of exposing it.
        let magnitude = abs(measurement.value)
        if magnitude != 0, magnitude < 0.001, !(measurement.unit is UnitTemperature) {
            formatter.numberFormatter.usesSignificantDigits = true
            formatter.numberFormatter.maximumSignificantDigits = 4
        }
        return formatter.string(from: measurement)
    }

    /// Small numbers keep their decimals, big ones lose the noise.
    private static func fractionDigits(for value: Double) -> Int {
        let magnitude = abs(value)
        if magnitude == 0 { return 0 }
        if magnitude < 1 { return 4 }
        if magnitude < 100 { return 2 }
        return 1
    }
}

// ponytail: Foundation defines UnitDuration only up to .hours; larger spans
// are fixed multipliers of seconds (365 days for year).
private extension UnitDuration {
    static let days = UnitDuration(symbol: "d", converter: UnitConverterLinear(coefficient: 86_400))
    static let weeks = UnitDuration(symbol: "wk", converter: UnitConverterLinear(coefficient: 604_800))
    static let years = UnitDuration(symbol: "yr", converter: UnitConverterLinear(coefficient: 31_536_000))
}

private extension UnitPressure {
    static let atmospheres = UnitPressure(symbol: "atm", converter: UnitConverterLinear(coefficient: 101_325))
}
