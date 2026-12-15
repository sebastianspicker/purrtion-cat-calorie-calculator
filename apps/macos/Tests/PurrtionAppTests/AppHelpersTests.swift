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
    /// The cases of the website's `wholeKcal` test (apps/web/test/ui.test.mjs).
    func testTargetKcalIsTheNearestWholeKcalRaisedOnlyToStayAtOrAboveTheFloor() {
        XCTAssertEqual(targetKcal(from: 145.31, floor: 136.2), 145, "nearest, the figure printed next to it")
        XCTAssertEqual(targetKcal(from: 136.2, floor: 136.2), 137, "nearest would fall below the floor")
        XCTAssertEqual(targetKcal(from: 140.435, floor: 140.435), 141)
        XCTAssertEqual(targetKcal(from: 189.5, floor: nil), 190)
        XCTAssertEqual(targetKcal(from: 189.4, floor: nil), 189, "no floor: plain nearest")
        XCTAssertEqual(targetKcal(from: 0.2, floor: nil), EnergyModel.Limits.kcalMin)
        XCTAssertEqual(targetKcal(from: 1, floor: nil), EnergyModel.Limits.kcalMin)
        XCTAssertEqual(targetKcal(from: 5000, floor: 100), EnergyModel.Limits.kcalMax, "clamped to the limits")
    }
    func testANewFoodStartsWithoutAnEnergyValueAndTheValidatorAsksForIt() throws {
        var plan = try PlanCodec.sample()
        var food = Food.blank(id: "food-new"); food.name = "Test"
        XCTAssertNil(food.energyPerUnit)
        XCTAssertEqual(food.energySource, .estimate)
        plan.foods.append(food)
        XCTAssertThrowsError(try PlanValidator.validate(plan)) { error in
            XCTAssertEqual((error as? PlanError)?.code, "energyRequired")
            XCTAssertTrue(L10n.resolve("de").error(error).contains("Energiewert"))
        }
        plan.foods[plan.foods.count - 1].energyPerUnit = 90
        XCTAssertNoThrow(try PlanValidator.validate(plan))
    }
    func testTheTabPickerIsLockedOnThePlanTabWhileANumberFieldIsInvalid() {
        XCTAssertTrue(CatEditorView.tabIsLocked(.plan, invalidFields: ["meal-1"]))
        XCTAssertFalse(CatEditorView.tabIsLocked(.plan, invalidFields: []))
        XCTAssertFalse(CatEditorView.tabIsLocked(.weights, invalidFields: []))
    }
    func testTheWizardsAgeStepNeedsAnApproximateAgeFromZeroToThirty() {
        func complete(_ mode: AgeMode, birth: String? = nil, years: Double? = nil) -> Bool {
            AddCatWizard.ageStepComplete(mode, birthDate: birth, approxAgeYears: years)
        }
        XCTAssertTrue(complete(.approximate, years: 0)); XCTAssertTrue(complete(.approximate, years: 30))
        XCTAssertFalse(complete(.approximate, years: 31)); XCTAssertFalse(complete(.approximate, years: 100))
        XCTAssertFalse(complete(.approximate)); XCTAssertFalse(complete(.birthDate))
        XCTAssertTrue(complete(.birthDate, birth: "2020-01-01")); XCTAssertTrue(complete(.unknown))
    }
    func testNextWeighInMirrorsTheWebsite() {
        let today = "2026-12-15"
        func next(_ dates: [String], _ interval: Int = 14) -> NextWeighIn { NextWeighIn.of(entryDates: dates, intervalDays: interval, today: today) }
        XCTAssertEqual(next([]), .startLog)
        XCTAssertEqual(next(["2026-12-20"]), .startLog, "a weigh-in dated after today does not count")
        XCTAssertEqual(next(["2026-12-15"]), .on("2026-12-29"))
        XCTAssertEqual(next(["2026-12-02"]), .tomorrow)
        XCTAssertEqual(next(["2026-12-01"]), .dueNow)
        XCTAssertEqual(next(["2026-10-01", "2026-11-01"]), .dueNow, "the due date is past")
    }
    func testALitterOfOneHasASingularExplanation() throws {
        let l = L10n.resolve("en")
        var cat = try PlanCodec.sample().cats[0]
        cat.profile.sex = .female; cat.profile.neutered = .no
        cat.profile.reproduction = Reproduction(status: .lactation, litterSize: 1, lactationWeek: 3)
        let e = try Estimator.estimate(cat, asOf: "2026-10-09")
        let captions = Formulas.explain(cat, e, asOf: "2026-10-09", l: l).compactMap(\.caption)
        XCTAssertTrue(captions.contains("Nursing energy for 1 kitten in week 3."), "\(captions)")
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
    func testAnImportThatIsTooLargeIsTranslated() {
        let error = PlanError(path: "file", detail: "Maximum import size is 10 MiB", code: "tooLarge", params: ["mib": 10])
        XCTAssertEqual(L10n.resolve("en").error(error), "The maximum import size is 10 MiB.")
        XCTAssertEqual(L10n.resolve("de").error(error), "Eine Importdatei darf höchstens 10 MiB groß sein.")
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
