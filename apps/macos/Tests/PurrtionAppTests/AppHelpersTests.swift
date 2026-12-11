import XCTest
import SwiftUI
import PurrtionCore
@testable import Purrtion

/// The Mac app's own parsing, rounding and display helpers (the website twin is tested in apps/web/test/ui.test.mjs).
final class AppHelpersTests: XCTestCase {
    func testParseDecimalAcceptsPointOrCommaWithinTheFieldLimit() {
        for (text, value) in [("5", 5.0), ("4.5", 4.5), ("4,5", 4.5), (".5", 0.5), (",5", 0.5), ("5.", 5), (" 6 ", 6), ("4,125", 4.125)] {
            XCTAssertEqual(parseDecimal(text, maxDecimals: 3), value, text)
        }
    }
    func testParseDecimalRejectsGroupingSignsAndExtraDecimals() {
        for text in ["", " ", ".", ",", "1.000,5", "1,000.5", "1 000", "-1", "+1", "1e3", "Infinity", "NaN", "5..", "0x10", "4\n5", "5\nx"] {
            XCTAssertNil(parseDecimal(text, maxDecimals: 3), text)
        }
        // "1,200" in a kcal field must not become 1.2.
        XCTAssertNil(parseDecimal("1,200", maxDecimals: 2)); XCTAssertNil(parseDecimal("2,555", maxDecimals: 2))
        XCTAssertEqual(parseDecimal("1200,5", maxDecimals: 2), 1200.5)
    }
    func testTargetKcalRoundsUpAndStaysInTheValidatorRange() {
        XCTAssertEqual(targetKcal(from: 140.435), 141, "rounds up so the target is not below the floor")
        XCTAssertEqual(targetKcal(from: 190), 190)
        XCTAssertEqual(targetKcal(from: 1), EnergyModel.Limits.kcalMin)
        XCTAssertEqual(targetKcal(from: 99_999), EnergyModel.Limits.kcalMax)
    }
    func testElementBindingIgnoresARemovedRow() {
        struct Row: Identifiable, Equatable, Sendable { let id: String; var value: Int }
        var rows = [Row(id: "a", value: 1), Row(id: "b", value: 2)]
        let list = Binding(get: { rows }, set: { rows = $0 })
        let b = elementBinding(list, id: "b", fallback: Row(id: "b", value: 0))
        b.wrappedValue.value = 3
        XCTAssertEqual(rows[1].value, 3)
        rows.removeLast()
        XCTAssertEqual(b.wrappedValue.value, 0, "the fallback, no crash")
        b.wrappedValue.value = 9
        XCTAssertEqual(rows, [Row(id: "a", value: 1)], "nothing written back")
    }
    func testRulerScaleUsesTheWebsitesNiceSteps() throws {
        // Same arithmetic as apps/web/src/ruler.ts: step from span ÷ 5 rounded to 1/2/5/10, margin 0.4 steps, never below 0.
        let wide = try XCTUnwrap(RulerScale(RulerData(lowKcal: 150, highKcal: 230, startKcal: 190)))
        XCTAssertEqual([wide.min, wide.max, wide.step], [140, 240, 20])
        XCTAssertEqual(wide.ticks, [140, 160, 180, 200, 220, 240])
        let single = try XCTUnwrap(RulerScale(RulerData(targetKcal: 100)))
        XCTAssertEqual([single.min, single.max, single.step], [85, 115, 5])
        XCTAssertNil(RulerScale(RulerData(startKcal: .nan)))
    }
    /// "Why this number" re-derives each start value from the estimator's equations. If the two drift apart, the start line
    /// differs from the estimate and an "adjusted to the bounds" line appears although nothing was clamped.
    func testWhyThisNumberMatchesTheEstimator() throws {
        let asOf = "2026-10-09", l = L10n.resolve("en")
        var cats = try PlanCodec.sample().cats
        let adult = cats[0]
        func variant(_ edit: (inout Cat) -> Void) -> Cat { var cat = adult; edit(&cat); return cat }
        cats += [
            variant { $0.goal = .gain; $0.profile.bcs = 4 },
            variant { $0.goal = .loss; $0.profile.bcs = 7; $0.profile.verifiedIntakeKcal = 230 },
            variant { $0.goal = .loss; $0.profile.bcs = 8 },
            variant { $0.weightKg = 2; $0.profile.birthDate = "2026-06-01"; $0.profile.approxAgeYears = nil; $0.profile.expectedAdultWeightKg = nil },
            variant { $0.weightKg = 3.5; $0.profile.birthDate = "2025-12-01"; $0.profile.approxAgeYears = nil; $0.profile.expectedAdultWeightKg = 4 },
        ]
        var checked = 0
        for cat in cats {
            let e = try Estimator.estimate(cat, asOf: asOf)
            guard let start = e.startKcal else { continue }
            let adjusted = Formulas.explain(cat, e, asOf: asOf, l: l).contains { $0.caption == l.t("why.clamped") }
            let clamped = e.notes.contains(.clampedHigh) || e.floorKcal.map { abs(start - $0) < 0.05 } == true
            XCTAssertEqual(adjusted, clamped, "\(cat.name) \(String(describing: e.equation)): formulas and estimator disagree")
            checked += 1
        }
        XCTAssertGreaterThanOrEqual(checked, 8)
    }
    func testValidationErrorsShowAFieldLabelAndATranslatedDetail() throws {
        var plan = try PlanCodec.sample(); plan.cats[0].targetKcal = 5000
        do { try PlanValidator.validate(plan); XCTFail("should throw") } catch {
            let de = L10n.resolve("de").error(error)
            XCTAssertFalse(de.contains("cats["), de)
            XCTAssertTrue(de.hasPrefix("Täglicher Kalorienzielwert"), de)
            XCTAssertTrue(de.contains("3.000") || de.contains("3000"), de)
            XCTAssertFalse(L10n.resolve("en").error(error).contains("cats["))
        }
    }
    func testEnglishAndGermanStringTablesHaveTheSameKeysAndPlaceholders() throws {
        XCTAssertEqual(Set(L10nStrings.de.keys).symmetricDifference(L10nStrings.en.keys), [])
        let placeholder = try Regex(#"\{\w+\}"#)
        func names(_ text: String) -> [String] { text.matches(of: placeholder).map { String(text[$0.range]) }.sorted() }
        XCTAssertEqual(names(L10nStrings.en["confirm.removeCat.title"] ?? ""), ["{name}"], "the pattern finds placeholders")
        for (key, text) in L10nStrings.en {
            let german = L10nStrings.de[key] ?? ""
            XCTAssertFalse(text.trimmingCharacters(in: .whitespaces).isEmpty || german.trimmingCharacters(in: .whitespaces).isEmpty, key)
            XCTAssertEqual(names(german), names(text), "placeholders of \(key)")
        }
    }
}
