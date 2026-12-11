import SwiftUI
import PurrtionCore

/// A new plan-unique id such as `cat-1A2B…`.
func newId(_ prefix: String) -> String { "\(prefix)-\(UUID().uuidString)" }

/// Text as saved: surrounding spaces and line breaks removed, as the web app's `formText`.
extension String { var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }

/// Whole kcal for a target, inside the validator's kcal range.
/// Rounds up so a target taken from an estimate stays at or above the engine's floor (140.435 would otherwise become 140).
func targetKcal(from value: Double) -> Double { min(EnergyModel.Limits.kcalMax, max(EnergyModel.Limits.kcalMin, value.rounded(.up))) }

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
