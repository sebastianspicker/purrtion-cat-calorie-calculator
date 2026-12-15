import SwiftUI
import PurrtionCore

/// A new plan-unique id such as `cat-1A2B…`.
func newId(_ prefix: String) -> String { "\(prefix)-\(UUID().uuidString)" }

/// Text as saved: surrounding spaces and line breaks removed, as the web app's `formText`.
extension String { var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }

/// Whole kcal for a target, inside the validator's kcal range: the nearest whole number (the figure printed for the estimate),
/// raised to the next whole number above `floor` only when the nearest one falls below it, so a target taken from an estimate is
/// never under the engine's floor (140.435 with that floor becomes 141, 145.31 with floor 136.2 stays 145). The website's `wholeKcal`.
func targetKcal(from value: Double, floor: Double?) -> Double {
    let nearest = value.rounded()
    let raised = floor.map { max(nearest, $0.rounded(.up)) } ?? nearest
    return min(EnergyModel.Limits.kcalMax, max(EnergyModel.Limits.kcalMin, raised))
}

extension EnergyEstimate {
    /// ENGINE.md D3: adopting a weight-loss estimate that rests on an ideal weight estimated from the body condition score
    /// stores that ideal weight too (as "my estimate"), so it stays fixed while the cat loses weight. Nil for any other estimate.
    var idealWeightToStore: Double? {
        guard equation == .weightLossAaha, let ideal = idealWeight, ideal.source == .bcsEstimate else { return nil }
        return (ideal.kg * 100).rounded() / 100
    }
}

/// What "Next weigh-in" shows, as on the website (apps/web/src/pages/cat.ts): no weigh-in dated today or earlier means the log
/// has not started; a date that is today or past is due now; one day ahead is "tomorrow"; otherwise the date.
enum NextWeighIn: Equatable {
    case startLog, dueNow, tomorrow, on(String)

    static func of(entryDates: [String], intervalDays: Int, today: String) -> NextWeighIn {
        guard let latest = entryDates.filter({ $0 <= today }).max(), let from = Dates.dayNumber(latest), let now = Dates.dayNumber(today) else { return .startLog }
        let daysLeft = intervalDays - (now - from)
        if daysLeft <= 0 { return .dueNow }
        if daysLeft == 1 { return .tomorrow }
        return ISODate.adding(days: intervalDays, to: latest).map { .on($0) } ?? .dueNow
    }
}

/// A binding to the element with `id`, looked up on every access so a row that has just been removed neither crashes nor writes back.
func elementBinding<Element: Identifiable & Sendable>(_ list: Binding<[Element]>, id: Element.ID, fallback: Element) -> Binding<Element>
    where Element.ID: Equatable & Sendable {
    let source = list
    return Binding(get: { source.wrappedValue.first { $0.id == id } ?? fallback },
                   set: { new in if let index = source.wrappedValue.firstIndex(where: { $0.id == id }) { source.wrappedValue[index] = new } })
}

extension Plan {
    func food(_ id: String) -> Food? { foods.first { $0.id == id } }
    func foodName(_ id: String) -> String { food(id)?.name ?? id }
    func cat(_ id: String) -> Cat? { cats.first { $0.id == id } }
    /// Replaces the cat with the same id, or appends it.
    func with(_ cat: Cat) -> Plan {
        var plan = self
        if let index = plan.cats.firstIndex(where: { $0.id == cat.id }) { plan.cats[index] = cat } else { plan.cats.append(cat) }
        return plan
    }
}

extension Food {
    /// The starting point of "Add food": no energy value and the source "estimate", as on the website, so nothing is saved
    /// that nobody entered; the validator asks for the value (`energyRequired`).
    static func blank(id: String) -> Food {
        Food(id: id, name: "", type: .wet, energyPerUnit: nil, energyUnit: .kcalPer100g, energySource: .estimate, completeness: .unknown)
    }
    /// Effective energy in the food's own unit; nil when the food cannot be evaluated (e.g. an incomplete analysis).
    var displayEnergy: Double? {
        guard let value = try? CalorieCalculator.energyInUnit(self, unit: energyUnit), value.isFinite, value > 0 else { return nil }
        return value
    }
}

/// Access to `Profile.idealWeightSource` (veterinarian | estimate | nil, ENGINE.md §1 D3).
/// A stored ideal weight without a source counts as the veterinarian's, as in the decoder.
enum ProfileAdapter {
    static func idealWeightSource(_ profile: Profile) -> ProfileIdealWeightSource? {
        profile.idealWeightKg == nil ? nil : profile.idealWeightSource ?? .veterinarian
    }
}
