/// Monitoring and adjustment (ENGINE.md §6).
public enum TrendAnalysis {
    private typealias T = EnergyModel.Trend
    /// Weights of 6.0 and 5.7 kg differ by exactly 5 %, but the division gives 4.9999999999999964; a loss of exactly 2 %/week
    /// computes as -1.9999999999999927 from 5.1 kg and as -2.0000000000000018 from 3.06 kg. Every limit on the 28-day change
    /// and on the weekly rate therefore allows for that rounding, so the same percentage gives the same result at every
    /// weight (ENGINE.md §6). `x < limit` is written `!atLeast(x, limit)` and `x > limit` is `!atMost(x, limit)`.
    private static let changeTolerance = 1e-9
    private static func atLeast(_ change: Double, _ limit: Double) -> Bool { change >= limit - changeTolerance }
    private static func atMost(_ change: Double, _ limit: Double) -> Bool { change <= limit + changeTolerance }
    public struct WeightSeries: Sendable {
        public let entries: [WeightEntry]
        public let latest: WeightEntry?
        public let spanDays: Double
        public let ratePercentPerWeek: Double?
        public let change28dPercent: Double?
    }
    /// Window, least-squares rate and 28-day change from the entries dated on or before `asOf`.
    public static func weightSeries(_ cat: Cat, asOf: String) throws -> WeightSeries {
        let entries = try Estimator.weightEntries(cat, asOf: asOf)
        guard let latest = entries.last else {
            return WeightSeries(entries: entries, latest: nil, spanDays: 0, ratePercentPerWeek: nil, change28dPercent: nil)
        }
        let window = try entries.filter { try Dates.daysBetween($0.date, latest.date) <= T.windowDays }
        let first = window[0], spanDays = try Dates.daysBetween(first.date, latest.date)
        var rate: Double?, change: Double?
        if window.count >= 2 && spanDays >= T.rateMinSpanDays {
            // Weights are taken relative to the first entry: a flat series then has a slope of exactly 0
            // (the mean of 3.7, 3.7, 3.7 is 3.7000000000000006, which would leave a slope of 7e-31 and hide "not gaining").
            let xs = try window.map { try Dates.daysBetween(first.date, $0.date) }, ys = window.map { $0.weightKg - first.weightKg }
            func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(values.count) }
            let mx = mean(xs), my = mean(ys)
            var sxy = 0.0, sxx = 0.0
            for (i, x) in xs.enumerated() { sxy += (x - mx) * (ys[i] - my); sxx += (x - mx) * (x - mx) }
            rate = sxy / sxx * 7 / (first.weightKg + my) * 100
        }
        if window.count >= 2 && spanDays >= T.changeMinSpanDays { change = (latest.weightKg - first.weightKg) / first.weightKg * 100 }
        return WeightSeries(entries: entries, latest: latest, spanDays: spanDays, ratePercentPerWeek: rate, change28dPercent: change)
    }
    /// Trend stops that feed into `estimate.reasons`.
    public static func stops(_ cat: Cat, series: WeightSeries, stage: Stage?) throws -> [ReferCode] {
        var stops: [ReferCode] = []
        let rate = series.ratePercentPerWeek, change = series.change28dPercent
        // Growth, pregnancy and lactation change weight by design; the rapid-change stop is for unintended change only.
        let growing = stage == .kitten || stage == .gestation || stage == .lactation
        let rapid: Bool
        // On a weight-loss plan, loss itself is intended; only a gain or a loss that is too fast stops the plan (D5).
        if cat.goal == .loss {
            rapid = (change.map { atLeast($0, T.rapidChangePercent) || atMost($0, T.lossRapidChangePercent) } ?? false) || (rate.map { !atLeast($0, T.lossRapidRatePercent) } ?? false)
        }
        else { rapid = (change.map { atLeast(abs($0), T.rapidChangePercent) } ?? false) || (rate.map { !atLeast($0, T.rapidLossRatePercent) } ?? false) }
        if !growing && rapid { stops.append(.rapidWeightChange) }
        if stage == .kitten, let latest = series.latest {
            let earlier = try series.entries.last {
                let days = try Dates.daysBetween($0.date, latest.date)
                return days >= T.kittenLookbackMinDays && days <= T.kittenLookbackMaxDays
            }
            if let earlier, latest.weightKg <= earlier.weightKg { stops.append(.kittenNotGrowing) }
        }
        return stops
    }
    private static func suggest(_ cat: Cat, asOf: String, estimate: EnergyEstimate, series: WeightSeries) throws -> Suggestion? {
        let floor = estimate.floorKcal ?? 0, target = cat.targetKcal
        // Suggestions are defined for adult and senior plans only; kittens grow and queens are reference-only.
        guard estimate.status == .ok, let rate = series.ratePercentPerWeek, estimate.stage == .adult || estimate.stage == .senior else { return nil }
        let increase = max(target * T.increaseFactor, floor), decrease = target * T.decreaseFactor
        // A floor must never turn a requested reduction into an increase (or an unchanged target).
        func reduce(_ reason: SuggestionReason) -> Suggestion {
            decrease < floor ? Suggestion(action: .refer, reason: .atFloor, suggestedKcal: nil)
                : Suggestion(action: .decrease, reason: reason, suggestedKcal: decrease)
        }
        switch cat.goal {
        case .loss:
            let ibw = estimate.idealWeight?.kg ?? cat.weightKg // unreachable fallback: an adult or senior with status ok always has an ideal weight
            if let latest = series.latest, latest.weightKg <= ibw {
                return Suggestion(action: .switchToMaintenance, reason: .idealWeightReached,
                                  suggestedKcal: try Estimator.maintainStartKcal(cat, weightKg: ibw, floorKcal: floor).kcal)
            }
            if !atLeast(rate, T.lossTooFastRate) { return Suggestion(action: .increase, reason: .lossTooFast, suggestedKcal: increase) }
            if atMost(rate, T.lossOnTrackSlowestRate) { return Suggestion(action: .none, reason: .onTrack, suggestedKcal: nil) }
            if atMost(rate, T.lossSlowRate) || series.spanDays < T.plateauMinSpanDays {
                return Suggestion(action: .hold, reason: .slowRecheckTwoWeeks, suggestedKcal: nil)
            }
            return reduce(.plateau)
        case .maintain:
            guard let change = series.change28dPercent else { return nil }
            if atLeast(change, T.maintainChangePercent) { return reduce(.gaining) }
            if atMost(change, -T.maintainChangePercent) { return Suggestion(action: .increase, reason: .losing, suggestedKcal: increase) }
            return Suggestion(action: .none, reason: .stable, suggestedKcal: nil)
        case .gain:
            if let bcs = try Estimator.effectiveBcs(cat, asOf: asOf), Double(bcs) >= EnergyModel.Bcs.ideal {
                return Suggestion(action: .switchToMaintenance, reason: .idealConditionReached, suggestedKcal: nil)
            }
            if !atMost(rate, T.gainTooFastRate) { return reduce(.gainTooFast) }
            // A series that rises and falls back has a slope of exactly 0 on paper and of 1e-15 in floating point.
            if atMost(rate, T.gainStalledRate) && series.spanDays >= T.gainStalledMinSpanDays {
                return Suggestion(action: .increase, reason: .notGaining, suggestedKcal: increase)
            }
            return Suggestion(action: .none, reason: .onTrack, suggestedKcal: nil)
        }
    }
    /// The latest weigh-in's date when it is older than the weigh-in cadence: the trend (and a trend referral) then rests on old data.
    public static func staleTrendDate(_ cat: Cat, asOf: String, trend: Trend) throws -> String? {
        guard let latest = try Estimator.weightEntries(cat, asOf: asOf).last else { return nil }
        return try Dates.daysBetween(latest.date, asOf) > Double(trend.nextWeighInDays) ? latest.date : nil
    }
    public static func trend(_ cat: Cat, asOf: String, estimate: EnergyEstimate, series: WeightSeries) throws -> Trend {
        let weighIn: Double
        if estimate.stage == .kitten { weighIn = T.weighInKittenDays }
        else if cat.goal == .loss { weighIn = T.weighInLossDays }
        else if cat.goal == .gain { weighIn = T.weighInGainDays }
        // The default cadence (every 4 weeks) must fit inside the inclusive 28-day window (D8), or a maintenance cat never gets a trend.
        else { weighIn = try Estimator.isRecentlyNeutered(cat.profile, asOf: asOf) ? T.weighInRecentlyNeuteredDays : T.weighInOtherDays }
        return Trend(entries: series.entries.count, latestKg: series.latest?.weightKg, ratePercentPerWeek: series.ratePercentPerWeek,
                     change28dPercent: series.change28dPercent, suggestion: try suggest(cat, asOf: asOf, estimate: estimate, series: series),
                     nextWeighInDays: Int(weighIn))
    }
}
