extension Cat {
    /// Adds a weigh-in (ENGINE.md "Current weight"): when its date is on or after the date of every other entry,
    /// it also sets the current weight and, if it has a BCS, the profile BCS. The engine uses `weightKg` as the current weight.
    /// An existing entry on the same date is replaced rather than duplicated.
    /// With `asOf`, entries dated after it (an imported typo) do not count, as in the engine.
    public mutating func addWeighIn(id: String, date: String, weightKg weight: Double, bcs: Int?, asOf: String? = nil) {
        weightLog.removeAll { $0.date == date }
        // The new entry itself only counts when it is not dated after asOf.
        let isNewest = asOf.map({ date <= $0 }) != false && weightLog.allSatisfy { e in e.date <= date || asOf.map { e.date > $0 } == true }
        weightLog.append(WeightEntry(id: id, date: date, weightKg: weight, bcs: bcs))
        if isNewest {
            weightKg = weight
            if let bcs { profile.bcs = bcs }
        }
    }
    /// Removes a weigh-in. If it was the newest, the newest remaining entry becomes the current weight (and BCS, if it has one);
    /// removing the last entry leaves the weight unchanged. `asOf` as in `addWeighIn`.
    public mutating func removeWeighIn(id: String, asOf: String? = nil) {
        guard let removed = weightLog.first(where: { $0.id == id }) else { return }
        weightLog.removeAll { $0.id == id }
        let current = asOf.map { limit in weightLog.filter { $0.date <= limit } } ?? weightLog
        // An entry after asOf never set the current weight, so removing it must not reset it.
        guard asOf.map({ removed.date <= $0 }) != false, current.allSatisfy({ $0.date <= removed.date }),
              let newest = current.max(by: { $0.date != $1.date ? $0.date < $1.date : $0.id < $1.id }) else { return }
        weightKg = newest.weightKg
        if let bcs = newest.bcs { profile.bcs = bcs }
    }
}
