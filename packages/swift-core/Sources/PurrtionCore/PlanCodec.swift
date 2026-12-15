import Foundation

public enum PlanCodec {
    public static let maximumImportBytes = 10 * 1_048_576
    /// The day the example household (default-plan.json) was written for: its ages and weigh-ins are right on that date.
    public static let sampleAsOf = "2026-10-09"
    /// Decodes a v1 or v2 document (v1 is migrated, ENGINE.md §9) and validates it.
    public static func decode(_ data: Data, maximumBytes: Int = maximumImportBytes) throws -> Plan {
        guard data.count <= maximumBytes else { throw PlanError("file: maximum size is \(maximumBytes / 1_048_576) MiB") }
        let plan: Plan
        do { plan = try JSONDecoder().decode(Plan.self, from: data) }
        catch let error as PlanError { throw error }
        catch let error as DecodingError {
            let codingPath: [any CodingKey]
            switch error {
            case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c): codingPath = c.codingPath
            case .keyNotFound(let key, let c): codingPath = c.codingPath + [key] // the context's path ends at the parent
            @unknown default: throw PlanError("file: invalid plan document")
            }
            let path = codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
            throw PlanError("\(path.isEmpty ? "file" : String(path.drop { $0 == "." })): invalid or missing value")
        }
        let repaired = plan.repairingLegacyText()
        try PlanValidator.validate(repaired)
        return repaired
    }
    public static func encode(_ plan: Plan) throws -> Data {
        try PlanValidator.validate(plan)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(plan); data.append(0x0A)
        return data
    }
    /// The example household as it should look on `today`: its dates sit relative to `today` as the file's sit relative to
    /// `sampleAsOf`, so the kitten is still four months old and the last weigh-in is from today. Without this the first thing
    /// a new user sees is a stale-trend warning. Once saved, the plan ages like any other. TypeScript: `sampleAsOf`.
    public static func sample(asOf today: String) throws -> Plan {
        try sample().shiftingDates(by: Int(Dates.daysBetween(sampleAsOf, today)))
    }
    /// The example household exactly as shipped.
    public static func sample() throws -> Plan {
        // The staged app keeps this bundle in Contents/Resources. `Bundle.module` alone would not find it there: SwiftPM's
        // generated lookup tries the app's root folder and then the build folder of the Mac that built it, so the app would
        // run on that Mac and crash on a tester's. Any further resource must be looked up the same way as here.
        #if os(macOS)
        let packagedURL = Bundle.main.resourceURL?.appendingPathComponent("Purrtion_PurrtionCore.bundle")
        let resourceBundle = packagedURL.flatMap { Bundle(url: $0) } ?? Bundle.module
        #else
        let resourceBundle = Bundle.module
        #endif
        guard let url = resourceBundle.url(forResource: "default-plan", withExtension: "json") else {
            throw PlanError("The bundled sample plan is missing. Run script/sync_shared.sh and rebuild.")
        }
        return try decode(Data(contentsOf: url))
    }
    /// JavaScript `String(number)` for the values that appear in the CSV: whole numbers without a trailing ".0".
    private static func number(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : String(value)
    }
    /// C `printf`, which formats the exact binary value. Foundation's `String(format:)` does not (0.015 → "0.02", C gives "0.01").
    private static func cFormat(_ format: String, _ value: Double) -> String {
        var buffer = [CChar](repeating: 0, count: 512)
        _ = withVaList([value]) { vsnprintf(&buffer, buffer.count, format, $0) }
        let text = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return text.replacingOccurrences(of: ",", with: ".")
    }
    /// JavaScript `toFixed`: rounds the exact binary value, and an exact half away from zero, where C rounds it to even
    /// (101.125 → "101.13", not "101.12"; 10.545, stored as 10.54499…, stays "10.54"). Matched toFixed on a 400,000-value grid.
    static func fixed(_ value: Double, _ digits: Int) -> String {
        let exact = cFormat("%.60f", value) // the exact expansion at plan magnitudes
        let rest = exact[exact.index(after: exact.firstIndex(of: ".")!)...].dropFirst(digits)
        let tie = rest.first == "5" && rest.dropFirst().allSatisfy { $0 == "0" }
        return cFormat("%.\(digits)f", tie ? (value < 0 ? value.nextDown : value.nextUp) : value)
    }
    /// Same columns as the TypeScript `planToCSV`.
    public static func csv(_ plan: Plan, asOf: String) throws -> String {
        let result = try CalorieCalculator.calculate(plan, asOf: asOf)
        var rows = [["Cat", "Weight (kg)", "Goal", "Target (kcal/day)", "Fixed meals (g/day)", "Fixed meals (kcal/day)", "Extras (kcal/day)",
                     "Balance food", "Balance food calculated (g/day)", "Balance food rounded (g/day)", "Calories after rounding",
                     "Estimate status", "Estimate start (kcal/day)", "Estimate range (kcal/day)", "Warnings"]]
        for cat in plan.cats {
            let r = result.cats.first { $0.id == cat.id }!, e = r.estimate
            rows.append([cat.name, number(cat.weightKg), cat.goal.rawValue, number(cat.targetKcal), fixed(r.fixedGrams, 2), fixed(r.fixedKcal, 2),
                number(cat.extraKcal), plan.foods.first { $0.id == cat.balanceFoodId }!.name, fixed(r.balanceGramsExact, 4),
                String(r.balanceGramsRounded), fixed(r.roundedDailyKcal, 2), e.status.rawValue,
                // As both apps print it: the nearest whole kcal, raised to the next whole number when that falls below the floor.
                // (The apps also cap the printed start at the 3000 kcal a target may have; the file keeps the estimate's own figure.)
                e.startKcal.map { fixed(max($0.rounded(), (e.floorKcal ?? -.infinity).rounded(.up)), 0) } ?? "",
                e.lowKcal.flatMap { low in e.highKcal.map { "\(fixed(low, 0))–\(fixed($0, 0))" } } ?? "",
                r.warnings.map(\.rawValue).joined(separator: "; ")])
        }
        // A UTF-8 byte-order mark, so Excel on Windows reads names with umlauts and the en dash as UTF-8.
        return "\u{FEFF}" + rows.map { $0.map(csvCell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
    static func csvCell(_ value: String) -> String {
        var text = value
        if let first = text.unicodeScalars.first, "=+@-\t\r\n".unicodeScalars.contains(first) { text = "'" + text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

extension Plan {
    /// Repairs text that builds before 2026-12-15 accepted and saved, and that `PlanValidator` now rejects, so that such a plan
    /// still opens instead of landing in recovery mode: a line or paragraph separator (U+2028, U+2029) becomes a line feed in a
    /// note and a space in a name or label, and C1 control characters (U+0080–U+009F) are dropped. A name or label that would be
    /// left blank becomes U+FFFD, so that it still validates. Applied to every decoded document (v1 documents are migrated
    /// first); text typed into an editor is rejected with a message instead. TypeScript: `repairLegacyText` (ENGINE.md §9).
    func repairingLegacyText() -> Plan {
        func repair(_ text: String, note: Bool = false) -> String {
            guard text.unicodeScalars.contains(where: { (0x80...0x9F).contains($0.value) || $0.value == 0x2028 || $0.value == 0x2029 }) else { return text }
            var scalars = String.UnicodeScalarView()
            for scalar in text.unicodeScalars {
                switch scalar.value {
                case 0x2028, 0x2029: scalars.append(note ? "\n" : " ")
                case 0x80...0x9F: continue
                default: scalars.append(scalar)
                }
            }
            // As JavaScript `trim()`: it leaves C1 controls in place, so the old validator did not call such a name blank.
            func blank(_ view: String.UnicodeScalarView) -> Bool { view.allSatisfy(PlanValidator.isJSWhitespace) }
            return !note && blank(scalars) && !blank(text.unicodeScalars) ? "\u{FFFD}" : String(scalars)
        }
        var plan = self
        plan.name = repair(plan.name)
        for f in plan.foods.indices { plan.foods[f].name = repair(plan.foods[f].name); plan.foods[f].note = repair(plan.foods[f].note, note: true) }
        for c in plan.cats.indices {
            plan.cats[c].name = repair(plan.cats[c].name)
            for m in plan.cats[c].meals.indices { plan.cats[c].meals[m].label = repair(plan.cats[c].meals[m].label) }
        }
        for a in plan.activities.indices { plan.activities[a].label = repair(plan.activities[a].label) }
        return plan
    }
    /// The plan with every birth, neutering and weigh-in date moved by `days`. TypeScript: `shiftPlanDates`.
    public func shiftingDates(by days: Int) -> Plan {
        func move(_ date: String) -> String { Dates.adding(days, to: date) ?? date } // a validated plan holds valid dates only
        var plan = self
        for c in plan.cats.indices {
            plan.cats[c].profile.birthDate = plan.cats[c].profile.birthDate.map(move)
            plan.cats[c].profile.neuteredDate = plan.cats[c].profile.neuteredDate.map(move)
            for e in plan.cats[c].weightLog.indices { plan.cats[c].weightLog[e].date = move(plan.cats[c].weightLog[e].date) }
        }
        return plan
    }
    /// Each value rounded (like JavaScript `toFixed`) to what the editors accept: weights 3 decimals, kcal, grams and percentages 2,
    /// food energy 4. Applied when a plan is loaded or imported (`PlanFileStore.readPlan`), so a file value such as 12.345 kcal cannot
    /// leave a field that is invalid until retyped; the engine itself calculates with exact values. TypeScript: `roundToEditorPrecision`.
    /// Activity shares are re-split in hundredths by largest remainder, so they still add up to 100 %. If rounding shares or
    /// analysis percentages would make the plan invalid (constituents over 100 %, moisture at 100 %), those keep their exact values.
    /// Reproduction data is reduced to what the editors save (`savedReproduction`): a file may mark a male or neutered cat as
    /// pregnant, the editors hide that field for such a cat, and the engine would still calculate for a queen.
    public func roundedToEditorPrecision() -> Plan {
        func r(_ value: Double, _ digits: Int) -> Double { (Double(PlanCodec.fixed(value, digits)) ?? value) + 0 } // + 0: no -0 in the file
        func r(_ value: Double?, _ digits: Int) -> Double? { value.map { r($0, digits) } }
        var plan = self
        for f in plan.foods.indices { plan.foods[f].energyPerUnit = r(plan.foods[f].energyPerUnit, 4) }
        for c in plan.cats.indices {
            var cat = plan.cats[c]
            cat.weightKg = r(cat.weightKg, 3); cat.targetKcal = r(cat.targetKcal, 2); cat.extraKcal = r(cat.extraKcal, 2)
            for m in cat.meals.indices { cat.meals[m].grams = r(cat.meals[m].grams, 2) }
            for e in cat.weightLog.indices { cat.weightLog[e].weightKg = r(cat.weightLog[e].weightKg, 3) }
            cat.profile.approxAgeYears = r(cat.profile.approxAgeYears, 2); cat.profile.idealWeightKg = r(cat.profile.idealWeightKg, 3)
            cat.profile.expectedAdultWeightKg = r(cat.profile.expectedAdultWeightKg, 3)
            cat.profile.verifiedIntakeKcal = r(cat.profile.verifiedIntakeKcal, 2)
            cat.profile.reproduction.preBreedingWeightKg = r(cat.profile.reproduction.preBreedingWeightKg, 3)
            cat.profile.reproduction = cat.profile.savedReproduction
            plan.cats[c] = cat
        }
        var percentages = plan
        for f in percentages.foods.indices {
            guard var a = percentages.foods[f].analysis else { continue }
            a.protein = r(a.protein, 2); a.fat = r(a.fat, 2); a.fibre = r(a.fibre, 2); a.ash = r(a.ash, 2); a.moisture = r(a.moisture, 2)
            percentages.foods[f].analysis = a
        }
        if percentages.activities.contains(where: { r($0.sharePercent, 2) != $0.sharePercent }),
           let hundredths = try? CalorieCalculator.allocateRounded(10_000, activities: percentages.activities) {
            for i in percentages.activities.indices { percentages.activities[i].sharePercent = Double(hundredths[i]) / 100 }
        }
        return (try? PlanValidator.validate(percentages)) != nil ? percentages : plan
    }
}
