import SwiftUI
import PurrtionCore

/// Guided "Add a cat": one question per step with Professor Purr. Nothing is saved until Create.
/// The target is set only by an explicit choice on the summary step (docs/ENGINE.md).
@MainActor
struct AddCatWizard: View {
    enum Step: Hashable, CaseIterable { case name, icon, age, weight, neutered, lifestyle, bcs, details, health, goal, foods, summary }
    enum TargetChoice: Hashable { case estimate, manual }

    let store: PlanStore
    let onCreated: (String) -> Void
    @State private var draft: Cat
    @State private var step: Step = .name
    @State private var ageMode: AgeMode = .unknown
    @State private var weight: Double?
    @State private var invalidFields = Set<String>()
    @State private var choice: TargetChoice = .estimate
    /// The summary chose "own target" because no estimate could be offered; not the user's choice, so it is undone when one can
    /// (the website's `ownWasForced`).
    @State private var forcedManual = false
    @State private var manualTarget: Double?
    @State private var manualSource: TargetSource = .owner
    @State private var error = ""
    /// As on the web: once the user answered anything, Cancel and Esc ask before the answers are thrown away.
    @State private var touched = false
    @State private var confirmCancel = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.l10n) private var l
    /// Quit and window close ask before the answers are lost (see `UnsavedChanges.registerCreationSheet`).
    private static let owner = "sheet.wizard"

    /// Placeholder target for the preview only; the estimate does not depend on it.
    private static let placeholderTarget: Double = 200

    init(store: PlanStore, onCreated: @escaping (String) -> Void) {
        self.store = store; self.onCreated = onCreated
        let balance = store.plan.foods.first { $0.type == .dry }?.id ?? store.plan.foods.first?.id ?? ""
        _draft = State(initialValue: Cat(id: newId("cat"), name: "", weightKg: 0, goal: .maintain, targetKcal: Self.placeholderTarget,
                                         targetSource: .provisional, extraKcal: 0, balanceFoodId: balance, meals: []))
    }

    private var asOf: String { store.asOf }
    /// The validator's limit, counted as it counts; checked on this step, so the summary is not the first place to say so.
    private var nameTooLong: Bool { draft.name.trimmed.utf16.count > 120 }
    private var manualTargetInRange: Bool { manualTarget.map { (EnergyModel.Limits.kcalMin...EnergyModel.Limits.kcalMax).contains($0) } ?? true }
    private var weightValid: Bool { weight.map(Self.inWeightRange) ?? false }
    private static func inWeightRange(_ kg: Double) -> Bool { (EnergyModel.Limits.weightKgMin...EnergyModel.Limits.weightKgMax).contains(kg) }
    private static func gramsInRange(_ grams: Double) -> Bool { (0...EnergyModel.Limits.mealGramsMax).contains(grams) }
    /// As the web wizard: a value out of range stops the step it was entered on, with the range shown under the field.
    private var detailsInRange: Bool {
        (stage != .kitten || draft.profile.expectedAdultWeightKg.map(Self.inWeightRange) != false)
            && (!reproductionRelevant || draft.profile.reproduction.status != .gestation
                || draft.profile.reproduction.preBreedingWeightKg.map(Self.inWeightRange) != false)
    }
    private func cat(target: Double, source: TargetSource) -> Cat {
        var cat = draft
        cat.name = cat.name.trimmed; cat.weightKg = weight ?? 0; cat.targetKcal = target; cat.targetSource = source
        cat.profile.reproduction = cat.profile.savedReproduction
        // An approximate age is stored as an estimated birth date, so the cat keeps ageing.
        cat.profile = cat.profile.approximateAgeAsBirthDate(asOf: asOf)
        // As the web wizard: an expected adult weight entered for a kitten is dropped once the age says adult (or unknown).
        let months = ((try? Estimator.ageInDays(cat.profile, asOf: asOf)) ?? nil).map { $0 / EnergyModel.Units.daysPerMonth }
        if !(months.map { $0 < EnergyModel.Age.kittenMaxMonths } ?? false) { cat.profile.expectedAdultWeightKg = nil }
        // The same for muscle condition, which is asked from 12 years only: an answer given before the age was corrected
        // must not refer a young cat for "severe muscle loss" that is no longer on screen.
        if !Self.asksMuscle(ageYears: ageYears) { cat.profile.mcs = nil }
        return cat
    }
    /// The engine needs a muscle-condition score from this age (completed years); the step asks for it only then.
    nonisolated static func asksMuscle(ageYears: Double?) -> Bool { ageYears.map { $0 >= EnergyModel.Age.mcsRequiredMinYears } ?? false }
    /// Why the goal step offers what it offers, as the website's wizard explains it (an L10n key).
    nonisolated static func goalReasonKey(isKitten: Bool, reproduction: ReproductionStatus, bcs: Int?) -> String {
        if isKitten { return "wizard.goal.kitten" }
        if reproduction != .none { return "wizard.goal.repro" }
        guard let bcs else { return "wizard.goal.noBcs" }
        let score = Double(bcs)
        if score <= EnergyModel.Bcs.referMax { return "wizard.goal.low" }
        if score >= EnergyModel.Bcs.overweightMin { return "wizard.goal.over" }
        return score == EnergyModel.Bcs.gainOnly ? "wizard.goal.under" : "wizard.goal.ideal"
    }
    private func result(for cat: Cat) -> CatResult? {
        // The estimate does not depend on the target: text in the target field that is not a number yet must not take the
        // summary (and with it that very field) off the screen. Create stays disabled while any field is invalid.
        guard weightValid, invalidFields.subtracting(["manual-target"]).isEmpty else { return nil }
        return store.calculate(store.plan.with(cat))?.cats.first { $0.id == cat.id }
    }
    private var validationError: String? {
        do { try PlanValidator.validate(store.plan.with(cat(target: Self.placeholderTarget, source: .provisional))); return nil } catch { return l.error(error) }
    }
    /// The estimate, computed with a placeholder target.
    private var estimateResult: CatResult? { result(for: cat(target: Self.placeholderTarget, source: .provisional)) }
    private var stage: Stage? { (try? Estimator.stageOf(cat(target: Self.placeholderTarget, source: .provisional), asOf: asOf)) ?? nil }
    private var ageYears: Double? {
        ((try? Estimator.ageInDays(draft.profile, asOf: asOf)) ?? nil).map { floor($0 / EnergyModel.Units.daysPerYear) }
    }
    private var reproductionRelevant: Bool { draft.profile.reproductionRelevant }
    /// As the web wizard (`KITTEN_NEUTER_SKIP_MONTHS` in wizard.ts): a kitten under 6 months with an unknown status is not asked.
    private static let kittenNeuterSkipMonths = 6.0
    private var skipsNeutered: Bool {
        let months = ((try? Estimator.ageInDays(draft.profile, asOf: asOf)) ?? nil).map { $0 / EnergyModel.Units.daysPerMonth }
        // Never while on that step: choosing "unknown" there must not make the current step vanish.
        return step != .neutered && draft.profile.neutered == .unknown && months.map { $0 < Self.kittenNeuterSkipMonths } == true
    }
    private var steps: [Step] {
        Step.allCases.filter { ($0 != .details || stage == .kitten || reproductionRelevant) && ($0 != .neutered || !skipsNeutered) }
    }
    private var index: Int { steps.firstIndex(of: step) ?? 0 }
    /// As the web wizard: a kitten or a pregnant or nursing cat is fed to maintain (the engine ignores the goal there).
    private var isKittenAge: Bool {
        let months = ((try? Estimator.ageInDays(draft.profile, asOf: asOf)) ?? nil).map { $0 / EnergyModel.Units.daysPerMonth }
        return months.map { $0 < EnergyModel.Age.kittenMaxMonths } ?? false
    }
    private var availableGoals: [Goal] {
        if isKittenAge { return [.maintain] }
        if reproductionRelevant, draft.profile.reproduction.status != .none { return [.maintain] }
        let bcs = draft.profile.bcs ?? 0
        return Goal.allCases.filter { $0 == .maintain || ($0 == .loss && Double(bcs) >= EnergyModel.Bcs.overweightMin)
            || ($0 == .gain && Double(bcs) == EnergyModel.Bcs.gainOnly) }
    }
    private var isRefer: Bool { step == .summary && estimateResult?.estimate.status == .refer }
    private var canUseEstimate: Bool {
        guard let e = estimateResult?.estimate else { return false }
        return e.status == .ok && e.startKcal != nil
    }
    private var finalCat: Cat? {
        if choice == .estimate, canUseEstimate, let estimate = estimateResult?.estimate, let start = estimate.startKcal {
            var adopted = cat(target: targetKcal(from: start, floor: estimate.floorKcal), source: .provisional)
            // As "Use estimate" in the editor (ENGINE.md D3): the BCS-estimated ideal weight is stored with the target.
            if let ibw = estimate.idealWeightToStore { adopted.profile.idealWeightKg = ibw; adopted.profile.idealWeightSource = .estimate }
            return adopted
        }
        guard let target = manualTarget, (EnergyModel.Limits.kcalMin...EnergyModel.Limits.kcalMax).contains(target) else { return nil }
        return cat(target: target, source: manualSource)
    }
    /// "Meal n" with the first number not in use: counting the meals would repeat a label after one was removed.
    nonisolated static func nextMealLabel(existing: [String], label: (Int) -> String) -> String {
        (1...(existing.count + 1)).map(label).first { !existing.contains($0) } ?? label(existing.count + 1)
    }
    /// Whether the age step may be left: a picked birth date, an approximate age within the validator's 0...30 years, or "not sure".
    nonisolated static func ageStepComplete(_ mode: AgeMode, birthDate: String?, approxAgeYears: Double?) -> Bool {
        switch mode {
        case .birthDate: birthDate != nil
        case .approximate: approxAgeYears.map { (0...30).contains($0) } ?? false
        case .unknown: true
        }
    }
    private var canAdvance: Bool {
        guard invalidFields.isEmpty else { return false }
        switch step {
        case .name: return !draft.name.trimmed.isEmpty && !nameTooLong
        // Like the web wizard, a date of birth must be picked explicitly; nothing is pre-filled.
        // As the web wizard, "approximate" needs an age from 0 to 30 years.
        case .age: return Self.ageStepComplete(ageMode, birthDate: draft.profile.birthDate, approxAgeYears: draft.profile.approxAgeYears)
        case .weight: return weightValid
        case .details: return detailsInRange
        case .foods: return store.plan.food(draft.balanceFoodId) != nil && draft.meals.allSatisfy { Self.gramsInRange($0.grams) }
        default: return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !isRefer { ProfessorPurr(text: guideText, expression: guideExpression) }
                    content
                }
                .padding(22)
            }
            Divider()
            footer
        }
        .frame(width: 780, height: 660)
        .background(Theme.paper)
        .onChange(of: draft) { touched = true }
        .onChange(of: weight) { touched = true }
        .onChange(of: step) { touched = true }
        .onChange(of: touched, initial: true) { _, changed in store.unsaved.registerCreationSheet(owner: Self.owner, hasChanges: changed) }
        .onDisappear { store.unsaved.release(Self.owner) }
        .confirmationDialog(l.t("wizard.cancelConfirm"), isPresented: $confirmCancel, titleVisibility: .visible) {
            Button(l.t("wizard.stop"), role: .destructive) { dismiss() }
            Button(l.t("common.cancel"), role: .cancel) { }
        }
        .onChange(of: availableGoals) { _, goals in
            if !goals.contains(draft.goal) { draft.goal = .maintain }
        }
    }

    // MARK: Chrome

    private var header: some View {
        HStack {
            Text(l.t("wizard.title")).roundedHeading(.title2)
            Spacer()
            Text(l.t("wizard.stepOf", ["n": String(index + 1), "total": String(steps.count)])).monospacedDigit().foregroundStyle(Theme.muted)
        }
        .padding(18)
    }

    private var footer: some View {
        HStack {
            Button(l.t("common.cancel")) { if touched { confirmCancel = true } else { dismiss() } }.keyboardShortcut(.cancelAction)
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(Theme.alert).lineLimit(2) }
            Spacer()
            Button(l.t("wizard.back")) { if index > 0 { step = steps[index - 1] } }.disabled(index == 0)
            if step == .summary {
                Button(l.t("wizard.create")) { create() }
                    .buttonStyle(.borderedProminent).tint(Theme.accentFill)
                    .keyboardShortcut(.defaultAction)
                    .disabled(finalCat == nil || !invalidFields.isEmpty)
            } else {
                Button(l.t("wizard.next")) { if index + 1 < steps.count { step = steps[index + 1] } }
                    .buttonStyle(.borderedProminent).tint(Theme.accentFill)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdvance)
            }
        }
        .padding(16)
    }

    private var guideExpression: MascotExpression {
        switch step {
        case .summary: .happy
        case .bcs, .health, .goal: .thinking
        default: .curious
        }
    }
    private var guideText: String {
        switch step {
        case .name: l.t("wizard.say.name")
        case .icon: l.t("wizard.say.icon")
        case .age: l.t("wizard.say.age")
        case .weight: l.t("wizard.say.weight")
        case .neutered: l.t("wizard.say.neutered")
        case .lifestyle: l.t("wizard.say.lifestyle")
        case .bcs: l.t("wizard.say.bcs")
        case .details: l.t("wizard.say.details")
        case .health: l.t("wizard.say.health")
        case .goal: l.t("wizard.say.goal")
        case .foods: l.t("wizard.say.foods")
        case .summary: l.t("wizard.say.summary", ["name": draft.name])
        }
    }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch step {
        case .name: nameStep
        case .icon: iconStep
        case .age: ageStep
        case .weight: weightStep
        case .neutered: neuteredStep
        case .lifestyle: lifestyleStep
        case .bcs: bcsStep
        case .details: detailsStep
        case .health: healthStep
        case .goal: goalStep
        case .foods: foodsStep
        case .summary: summaryStep
        }
    }

    private var nameStep: some View {
        // As the website: sex is asked here, because the neutered step is skipped for a young kitten of unknown status.
        Form {
            TextField(l.t("field.name"), text: $draft.name)
            if nameTooLong { Text(l.t("wizard.nameLong")).font(.caption).foregroundStyle(Theme.alert) }
            Picker(l.t("field.sex"), selection: $draft.profile.sex) { ForEach(Sex.allCases, id: \.self) { Text(l.sex($0)).tag($0) } }
                .pickerStyle(.radioGroup)
        }
        .formStyle(.grouped).scrollDisabled(true)
    }

    private var iconStep: some View {
        Form {
            Section { CatIconPicker(selection: $draft.icon) } footer: { Text(l.t("wizard.iconHelp")) }
        }
        .formStyle(.grouped).scrollDisabled(true)
    }

    private var ageStep: some View {
        Form {
            Picker(l.t("field.ageKnownAs"), selection: $ageMode) {
                Text(l.t("age.birthDate")).tag(AgeMode.birthDate)
                Text(l.t("age.approximate")).tag(AgeMode.approximate)
                Text(l.t("age.notSure")).tag(AgeMode.unknown)
            }
            .pickerStyle(.radioGroup)
            .onChange(of: ageMode) { _, mode in
                if mode == .birthDate { draft.profile.approxAgeYears = nil }
                if mode == .approximate { draft.profile.birthDate = nil }
                if mode == .unknown { draft.profile.birthDate = nil; draft.profile.approxAgeYears = nil }
            }
            if ageMode == .birthDate {
                DatePicker(l.t("field.birthDate"), selection: Binding(
                    get: { draft.profile.birthDate.flatMap(ISODate.date) ?? ISODate.today() },
                    set: { draft.profile.birthDate = ISODate.string($0) }), in: ...Date(), displayedComponents: .date)
                if draft.profile.birthDate == nil { Text(l.t("age.pickDate")).font(.caption).foregroundStyle(Theme.muted) }
            } else if ageMode == .approximate {
                OptionalNumberEntry(label: l.t("field.approxAge"), key: "approx-age", value: $draft.profile.approxAgeYears, invalidFields: $invalidFields)
                if draft.profile.approxAgeYears == nil { Text(l.t("wizard.age.approxMissing")).font(.caption).foregroundStyle(Theme.muted) }
                else if !Self.ageStepComplete(.approximate, birthDate: nil, approxAgeYears: draft.profile.approxAgeYears) {
                    Text(l.t("wizard.age.approxRange")).font(.caption).foregroundStyle(Theme.alert)
                }
            }
        }
        .formStyle(.grouped).scrollDisabled(true)
    }

    @ViewBuilder private func weightRangeNote(_ kg: Double?) -> some View {
        if let kg, !Self.inWeightRange(kg) {
            Text(l.t("wizard.weightRange", ["kg": "\(l.num(kg, digits: 3)) kg", "min": l.num(EnergyModel.Limits.weightKgMin), "max": l.num(EnergyModel.Limits.weightKgMax)]))
                .font(.caption).foregroundStyle(Theme.alert)
        }
    }

    private var weightStep: some View {
        Form {
            OptionalNumberEntry(label: l.t("field.weightKg"), key: "weight", value: $weight, invalidFields: $invalidFields, maxDecimals: 3)
            weightRangeNote(weight)
            Label(l.t("wizard.weightTip"), systemImage: "lightbulb").font(.callout).foregroundStyle(Theme.muted)
        }
        .formStyle(.grouped).scrollDisabled(true)
    }

    private var neuteredStep: some View {
        Form {
            Picker(l.t("field.neutered"), selection: $draft.profile.neutered) {
                ForEach(Neutered.allCases, id: \.self) { Text(l.neutered($0)).tag($0) }
            }
            .pickerStyle(.radioGroup)
        }
        .formStyle(.grouped).scrollDisabled(true)
    }

    private var lifestyleStep: some View {
        Form {
            Picker(l.t("field.lifestyle"), selection: $draft.profile.lifestyle) {
                Text(l.t("lifestyle.default")).tag(Lifestyle?.none)
                ForEach(Lifestyle.allCases, id: \.self) { Text(l.lifestyle($0)).tag(Lifestyle?.some($0)) }
            }
            .pickerStyle(.radioGroup)
            Text(draft.profile.lifestyle.map { l.lifestyleDescription($0) } ?? l.t("lifestyle.default.description"))
                .font(.callout).foregroundStyle(Theme.muted)
        }
        .formStyle(.grouped).scrollDisabled(true)
    }

    private var bcsStep: some View {
        Form {
            Picker(l.t("field.bcs"), selection: $draft.profile.bcs) {
                Text(l.t("bcs.notSure")).tag(Int?.none)
                ForEach(1...9, id: \.self) { score in Text("\(score): \(l.bcsDescription(score))").tag(Int?.some(score)) }
            }
            .pickerStyle(.radioGroup)
            if Self.asksMuscle(ageYears: ageYears) {
                Picker(l.t("field.mcs"), selection: $draft.profile.mcs) {
                    Text(l.t("mcs.none")).tag(MuscleCondition?.none)
                    ForEach(MuscleCondition.allCases, id: \.self) { Text(l.mcs($0)).tag(MuscleCondition?.some($0)) }
                }
                Text(l.t("mcs.help")).font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .formStyle(.grouped)
    }

    private var detailsStep: some View {
        Form {
            if stage == .kitten {
                OptionalNumberEntry(label: l.t("field.expectedAdult"), key: "adult", value: $draft.profile.expectedAdultWeightKg,
                                    invalidFields: $invalidFields, maxDecimals: 3)
                weightRangeNote(draft.profile.expectedAdultWeightKg)
                Text(l.t("wizard.expectedAdultHelp")).font(.caption).foregroundStyle(Theme.muted)
            }
            if reproductionRelevant {
                Picker(l.t("field.reproduction"), selection: $draft.profile.reproduction.status) {
                    ForEach(ReproductionStatus.allCases, id: \.self) { Text(l.reproduction($0)).tag($0) }
                }
                if draft.profile.reproduction.status == .gestation {
                    OptionalNumberEntry(label: l.t("field.preBreeding"), key: "pre-breeding",
                                        value: $draft.profile.reproduction.preBreedingWeightKg, invalidFields: $invalidFields, maxDecimals: 3)
                    weightRangeNote(draft.profile.reproduction.preBreedingWeightKg)
                }
                if draft.profile.reproduction.status == .lactation {
                    OptionalIntPicker(label: l.t("field.litterSize"), range: 1...12, value: $draft.profile.reproduction.litterSize)
                    OptionalIntPicker(label: l.t("field.lactationWeek"), range: 1...12, value: $draft.profile.reproduction.lactationWeek)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var healthStep: some View {
        Form {
            Section(l.t("health.acute")) {
                ForEach(MedicalFlag.allCases.filter(\.isAcute), id: \.self) { flag in Toggle(l.medical(flag), isOn: medical(flag)) }
            }
            Section(l.t("health.chronic")) {
                ForEach(MedicalFlag.allCases.filter { !$0.isAcute }, id: \.self) { flag in Toggle(l.medical(flag), isOn: medical(flag)) }
            }
            Section { Toggle(l.t("field.endOfLife"), isOn: $draft.profile.endOfLife) }
        }
        .formStyle(.grouped)
    }

    private var goalStep: some View {
        Form {
            Picker(l.t("field.goal"), selection: $draft.goal) {
                ForEach(availableGoals, id: \.self) { Text(l.goal($0)).tag($0) }
            }
            .pickerStyle(.radioGroup)
            Text(l.t(Self.goalReasonKey(isKitten: isKittenAge, reproduction: draft.profile.savedReproduction.status, bcs: draft.profile.bcs)))
                .font(.callout).foregroundStyle(Theme.muted)
        }
        .formStyle(.grouped).scrollDisabled(true)
    }

    private var foodsStep: some View {
        Form {
            Section(l.t("editor.section.balance")) {
                Picker(l.t("field.balanceFood"), selection: $draft.balanceFoodId) {
                    ForEach(store.plan.foods) { food in Text(food.name).tag(food.id) }
                }
                Text(l.t("editor.balanceHelp")).font(.caption).foregroundStyle(Theme.muted)
            }
            Section(l.t("editor.section.meals")) {
                ForEach(draft.meals) { row in
                    let meal = elementBinding($draft.meals, id: row.id, fallback: row)
                    HStack(alignment: .top) {
                        Picker(l.t("field.food"), selection: meal.foodId) {
                            ForEach(store.plan.foods) { food in Text(food.name).tag(food.id) }
                        }
                        NumberEntry(label: l.t("field.gramsEaten"), key: "meal-\(row.id)", value: meal.grams, invalidFields: $invalidFields)
                            .frame(width: 140)
                        Button(l.t("common.remove"), role: .destructive) { draft.meals.removeAll { $0.id == row.id } }
                            .buttonStyle(.borderless).accessibilityLabel("\(l.t("common.remove")) \(row.label)")
                    }
                    if !Self.gramsInRange(row.grams) {
                        Text(l.t("wizard.gramsRange", ["max": l.plain(EnergyModel.Limits.mealGramsMax)])).font(.caption).foregroundStyle(Theme.alert)
                    }
                }
                Button(l.t("editor.addMeal"), systemImage: "plus") {
                    guard let food = store.plan.foods.first else { return }
                    let label = Self.nextMealLabel(existing: draft.meals.map(\.label)) { l.t("wizard.mealLabel", ["n": String($0)]) }
                    draft.meals.append(Meal(id: newId("meal"), label: label,
                                            foodId: food.id, grams: 0))
                }
                .disabled(draft.meals.count >= EnergyModel.Limits.mealsPerCat)
                Text(l.t("editor.mealsHelp")).font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var summaryStep: some View {
        HStack(spacing: 10) {
            CatAvatar(id: draft.id, icon: draft.icon, size: 48)
            Text(draft.name).roundedHeading(.title3).lineLimit(1)
        }
        if let result = estimateResult {
            let e = result.estimate
            if e.status == .refer {
                ReferralPanel(reasons: e.reasons)
                Text(l.t("wizard.referManual")).font(.callout)
                manualTargetFields
            } else {
                let shown = choice == .manual ? (finalCat.flatMap { self.result(for: $0) } ?? result) : result
                EstimateSection(cat: finalCat ?? cat(target: Self.placeholderTarget, source: .provisional), result: shown, asOf: asOf,
                                showsComparison: choice == .manual && finalCat != nil)
                    .stickerCard()
                VStack(alignment: .leading, spacing: 10) {
                    Text(l.t("wizard.targetTitle")).roundedHeading(.headline)
                    Picker(l.t("wizard.targetTitle"), selection: Binding(get: { choice }, set: { choice = $0; forcedManual = false })) {
                        if canUseEstimate, let start = e.startKcal {
                            Text(l.t("wizard.useEstimate", ["kcal": l.int(targetKcal(from: start, floor: e.floorKcal))])).tag(TargetChoice.estimate)
                        }
                        Text(l.t("wizard.ownTarget")).tag(TargetChoice.manual)
                    }
                    .pickerStyle(.radioGroup).labelsHidden()
                    if choice == .estimate, canUseEstimate, let ibw = e.idealWeightToStore {
                        Text(l.t("wizard.storesIdeal", ["kg": l.kg(ibw)])).font(.caption).foregroundStyle(Theme.muted)
                    }
                    if choice == .manual || !canUseEstimate { manualTargetFields }
                }
                .stickerCard()
                .onAppear {
                    if !canUseEstimate { if choice != .manual { forcedManual = true }; choice = .manual }
                    else if forcedManual, manualTarget == nil { choice = .estimate; forcedManual = false }
                }
            }
        } else {
            Text(l.t("editor.invalidPreview")).foregroundStyle(Theme.muted)
            // Name the value that blocks the preview (as the cat editor does), so nobody has to guess which step to revisit.
            if weightValid, invalidFields.isEmpty, let message = validationError { Text(message).font(.caption).foregroundStyle(Theme.alert) }
        }
    }

    private var manualTargetFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            OptionalNumberEntry(label: l.t("field.target"), key: "manual-target", value: $manualTarget, invalidFields: $invalidFields)
                .frame(maxWidth: 260)
            Picker(l.t("field.targetSource"), selection: $manualSource) {
                Text(l.targetSource(.owner)).tag(TargetSource.owner)
                Text(l.targetSource(.veterinarian)).tag(TargetSource.veterinarian)
            }
            .frame(maxWidth: 360)
            // Say why Create is disabled, as the website does.
            if !manualTargetInRange {
                Text(l.t("wizard.targetRange", ["min": l.plain(EnergyModel.Limits.kcalMin), "max": l.plain(EnergyModel.Limits.kcalMax)]))
                    .font(.caption).foregroundStyle(Theme.alert)
            }
        }
        .onAppear { if isRefer { if choice != .manual { forcedManual = true }; choice = .manual } }
    }

    // MARK: Actions

    private func medical(_ flag: MedicalFlag) -> Binding<Bool> {
        Binding(get: { draft.profile.medical.contains(flag) }, set: { on in
            var flags = Set(draft.profile.medical)
            if on { flags.insert(flag) } else { flags.remove(flag) }
            draft.profile.medical = MedicalFlag.allCases.filter { flags.contains($0) }
        })
    }

    private func create() {
        // On a referral only a manually entered target is allowed.
        if isRefer { choice = .manual }
        guard let cat = finalCat else { return }
        do {
            try store.save(store.plan.with(cat))
            store.unsaved.release(Self.owner) // the answers are in the plan now; the sheet's own disappearance may come after the sidebar's check
            onCreated(cat.id)
            dismiss()
        } catch { self.error = l.error(error) }
    }
}

/// Quick add: name, weight, an explicit target and the balance food.
@MainActor
struct QuickAddCatView: View {
    let store: PlanStore
    let onCreated: (String) -> Void
    @State private var name = ""
    @State private var weight: Double?
    @State private var target: Double?
    @State private var source: TargetSource = .owner
    @State private var balanceFoodId: String
    @State private var invalidFields = Set<String>()
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.l10n) private var l
    private static let owner = "sheet.quickAdd"
    /// Anything typed (also text that is not a number yet); the food and source pickers alone do not count.
    private var hasInput: Bool { !name.trimmed.isEmpty || weight != nil || target != nil || !invalidFields.isEmpty }

    init(store: PlanStore, onCreated: @escaping (String) -> Void) {
        self.store = store; self.onCreated = onCreated
        _balanceFoodId = State(initialValue: store.plan.foods.first { $0.type == .dry }?.id ?? store.plan.foods.first?.id ?? "")
    }

    var body: some View {
        Form {
            Section(l.t("quick.title")) {
                Text(l.t("quick.help")).font(.caption).foregroundStyle(Theme.muted)
                TextField(l.t("field.name"), text: $name)
                OptionalNumberEntry(label: l.t("field.weightKg"), key: "weight", value: $weight, invalidFields: $invalidFields, maxDecimals: 3)
                OptionalNumberEntry(label: l.t("field.target"), key: "target", value: $target, invalidFields: $invalidFields)
                // A typed target is the owner's or the veterinarian's, as in the guided setup; "provisional" marks an adopted estimate.
                Picker(l.t("field.targetSource"), selection: $source) {
                    Text(l.targetSource(.owner)).tag(TargetSource.owner)
                    Text(l.targetSource(.veterinarian)).tag(TargetSource.veterinarian)
                }
                Picker(l.t("field.balanceFood"), selection: $balanceFoodId) {
                    ForEach(store.plan.foods) { food in Text(food.name).tag(food.id) }
                }
            }
            Section {
                if !error.isEmpty { Text(error).font(.caption).foregroundStyle(Theme.alert) }
                HStack {
                    Button(l.t("wizard.create")) { create() }
                        .buttonStyle(.borderedProminent).tint(Theme.accentFill).keyboardShortcut(.defaultAction)
                        .disabled(!invalidFields.isEmpty || weight == nil || target == nil || name.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button(l.t("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 460)
        // A failed Create's message must not outlive the edit that fixes it (as in the editors).
        .onChange(of: name) { error = "" }
        .onChange(of: weight) { error = "" }
        .onChange(of: target) { error = "" }
        .onChange(of: source) { error = "" }
        .onChange(of: balanceFoodId) { error = "" }
        .onChange(of: hasInput, initial: true) { _, changed in store.unsaved.registerCreationSheet(owner: Self.owner, hasChanges: changed) }
        .onDisappear { store.unsaved.release(Self.owner) }
    }

    private func create() {
        guard let weight, let target else { return }
        let cat = Cat(id: newId("cat"), name: name.trimmed, weightKg: weight, goal: .maintain, targetKcal: target, targetSource: source,
                      extraKcal: 0, balanceFoodId: balanceFoodId, meals: [])
        do { try store.save(store.plan.with(cat)); store.unsaved.release(Self.owner); onCreated(cat.id); dismiss() }
        catch { self.error = l.error(error) }
    }
}
