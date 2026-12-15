import SwiftUI
import PurrtionCore

enum AgeMode: Hashable { case birthDate, approximate, unknown }

/// One cat: profile and plan form, weight log, and the live side panel. All edits change a draft; Save writes it.
/// Target changes from the estimator or the trend are explicit, confirmed actions (docs/ENGINE.md).
@MainActor
struct CatEditorView: View {
    enum Tab: Hashable { case plan, weights }
    /// Each tab's number fields exist only while it is shown, and a field forgets its error when it goes away: leaving the Plan tab
    /// with unparsed text would let Save store the last parsed value (a "3S" in a meal's grams as 3), and leaving the weight log
    /// would drop a pasted weigh-in that never parsed without a word. So no switch while a number is marked, from either tab.
    nonisolated static func tabIsLocked(_ tab: Tab, invalidFields: Set<String>) -> Bool { !invalidFields.isEmpty }
    let store: PlanStore
    let onRemoved: () -> Void
    @State private var draft: Cat
    @State private var tab: Tab = .plan
    @State private var ageMode: AgeMode
    @State private var invalidFields = Set<String>()
    /// Changes on Discard, so every field is rebuilt from the saved cat (also text that never parsed).
    @State private var formToken = 0
    @State private var error = ""
    @State private var confirmDelete = false
    @State private var confirmDiscard = false
    @State private var pendingEstimate: EnergyEstimate?
    @State private var pendingSuggestion: Suggestion?
    /// A weigh-in weight typed on the weights tab but not added yet; Save must not drop it silently.
    @State private var pendingWeighIn: Double?
    @Environment(\.l10n) private var l

    init(store: PlanStore, initial: Cat, onRemoved: @escaping () -> Void) {
        self.store = store; self.onRemoved = onRemoved
        _draft = State(initialValue: initial)
        _ageMode = State(initialValue: initial.profile.birthDate != nil ? .birthDate
                         : initial.profile.approxAgeYears != nil ? .approximate : .unknown)
    }

    private var asOf: String { store.asOf }
    /// The draft as it is saved: an approximate age becomes an estimated birth date, so the cat keeps ageing;
    /// reproduction is saved as on the web (status `none` for a male or neutered cat, otherwise only its status's fields),
    /// and a neuter date only for a cat marked neutered.
    private var savedDraft: Cat {
        var cat = draft
        cat.name = cat.name.trimmed; for i in cat.meals.indices { cat.meals[i].label = cat.meals[i].label.trimmed }
        cat.profile = cat.profile.approximateAgeAsBirthDate(asOf: asOf); cat.profile.reproduction = cat.profile.savedReproduction
        if cat.profile.neutered != .yes { cat.profile.neuteredDate = nil }
        return cat
    }
    private var candidate: Plan { store.plan.with(savedDraft) }
    /// Saves the draft and shows what was stored (a converted age appears as a birth date).
    private func commit() throws {
        let cat = savedDraft
        try store.save(store.plan.with(cat))
        draft = cat; error = ""
        if cat.profile.birthDate != nil { ageMode = .birthDate }
    }
    private var preview: CatResult? {
        guard invalidFields.isEmpty else { return nil }
        return store.calculate(candidate)?.cats.first { $0.id == draft.id }
    }
    private var validationError: String? {
        do { try PlanValidator.validate(candidate); return nil } catch { return l.error(error) }
    }
    private var hasChanges: Bool { store.plan.cat(draft.id) != draft || pendingWeighIn != nil }
    /// Saving "approximate" with no age would silently clear a birth date the cat had.
    private var approxAgeMissing: Bool { ageMode == .approximate && draft.profile.approxAgeYears == nil }
    /// The target counts as the veterinarian's when either the saved cat or the draft says so.
    private var targetIsVeterinarian: Bool { store.plan.cat(draft.id)?.targetSource == .veterinarian || draft.targetSource == .veterinarian }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                Picker(l.t("editor.view"), selection: $tab) {
                    Text(l.t("editor.tab.plan")).tag(Tab.plan)
                    Text(l.t("editor.tab.weights")).tag(Tab.weights)
                }
                .pickerStyle(.segmented).labelsHidden().padding([.horizontal, .top], 16).padding(.bottom, 4)
                .disabled(Self.tabIsLocked(tab, invalidFields: invalidFields))
                .help(Self.tabIsLocked(tab, invalidFields: invalidFields) ? l.t("editor.tabLocked") : "")
                if Self.tabIsLocked(tab, invalidFields: invalidFields) {
                    Text(l.t("editor.tabLocked")).font(.caption).foregroundStyle(Theme.alert).padding(.horizontal, 16)
                }
                if tab == .plan {
                    CatProfileForm(draft: $draft, ageMode: $ageMode, invalidFields: $invalidFields, plan: store.plan, asOf: asOf)
                        .id(formToken)
                } else {
                    // The editor's own set of invalid fields: text in the weigh-in field that never parsed (pasted "3,5 kg") blocks Save too.
                    WeightLogView(cat: $draft, result: preview, newWeight: $pendingWeighIn, invalidFields: $invalidFields) { pendingSuggestion = $0 }
                        .id(formToken)
                }
                saveBar
            }
            .frame(maxWidth: .infinity)
            Divider()
            ScrollView { sidePanel.padding(18) }
                .frame(width: 360)
                .background(Theme.paper)
        }
        // A failed save's message must not hide the live validation of later edits (as in FoodEditorView).
        .onChange(of: draft, initial: true) { error = ""; syncUnsaved() }
        .onChange(of: store.plan) { syncUnsaved() }
        .onChange(of: invalidFields) { error = ""; syncUnsaved() }
        .onChange(of: ageMode) { error = "" }
        .onChange(of: pendingWeighIn) { error = ""; syncUnsaved() }
        .onDisappear { store.unsaved.release(draft.id) }
        .presentationTrigger([confirmDelete, confirmDiscard, pendingEstimate != nil, pendingSuggestion != nil])
        .confirmationDialog(l.t("confirm.useEstimate.title"), isPresented: Binding(
            get: { pendingEstimate != nil }, set: { if !$0 { pendingEstimate = nil } }), titleVisibility: .visible) {
            if let e = pendingEstimate, let start = e.startKcal {
                Button(targetIsVeterinarian ? l.t("confirm.vetDiscussed", ["kcal": l.int(targetKcal(from: start, floor: e.floorKcal))])
                       : l.t("confirm.useEstimate.button", ["kcal": l.int(targetKcal(from: start, floor: e.floorKcal))])) { applyEstimate(e) }
            }
            Button(l.t("common.cancel"), role: .cancel) { pendingEstimate = nil }
        } message: { Text(useEstimateMessage) }
        .confirmationDialog(l.t("confirm.suggestion.title"), isPresented: Binding(
            get: { pendingSuggestion != nil }, set: { if !$0 { pendingSuggestion = nil } }), titleVisibility: .visible) {
            if let s = pendingSuggestion {
                if let kcal = s.suggestedKcal {
                    Button(targetIsVeterinarian ? l.t("confirm.vetDiscussed", ["kcal": l.int(targetKcal(from: kcal, floor: preview?.estimate.floorKcal))])
                           : l.t("confirm.suggestion.button", ["kcal": l.int(targetKcal(from: kcal, floor: preview?.estimate.floorKcal))])) { applySuggestion(s) }
                } else if s.action == .switchToMaintenance {
                    Button(l.t("trend.switchGoal")) { applySuggestion(s) }
                }
            }
            Button(l.t("common.cancel"), role: .cancel) { pendingSuggestion = nil }
        } message: { Text(suggestionMessage) }
        .confirmationDialog(l.t("confirm.removeCat.title", ["name": draft.name]), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(l.t("editor.removeCat"), role: .destructive) {
                var plan = store.plan; plan.cats.removeAll { $0.id == draft.id }
                do { try store.save(plan); onRemoved() } catch { self.error = l.error(error) }
            }
            Button(l.t("common.cancel"), role: .cancel) { }
        }
    }

    /// Tells the sidebar whether leaving this cat needs a Save / Discard / Cancel question, and how to save.
    private func syncUnsaved() {
        // Text in a number field that never parsed is an edit too, although the draft is unchanged: the sidebar and Quit must ask
        // before it is dropped, as Discard already counts it.
        store.unsaved.register(owner: draft.id, hasChanges: hasChanges || !invalidFields.isEmpty) {
            guard invalidFields.isEmpty else { error = l.t("entry.invalidNumber"); return false }
            guard !approxAgeMissing else { error = l.t("age.approxMissing"); return false }
            guard pendingWeighIn == nil else { error = l.t("weights.pending"); return false }
            do { try commit(); return true } catch { self.error = l.error(error); return false }
        }
    }

    // MARK: Explicit target actions

    private var useEstimateMessage: String {
        guard let e = pendingEstimate else { return "" }
        var text = targetIsVeterinarian ? l.t("confirm.vetFirst") : l.t("confirm.useEstimate.message")
        if let ibw = e.idealWeightToStore { text += "\n\n" + l.t("confirm.useEstimate.storesIdeal", ["kg": l.kg(ibw)]) }
        return text
    }
    private var suggestionMessage: String {
        guard let s = pendingSuggestion else { return "" }
        if s.suggestedKcal == nil { return l.t("confirm.suggestion.goal") }
        var text = targetIsVeterinarian ? l.t("confirm.vetFirst") : l.t("confirm.suggestion.message")
        if s.action == .switchToMaintenance { text += "\n\n" + l.t("confirm.suggestion.goal") }
        return text
    }
    private func applyEstimate(_ e: EnergyEstimate) {
        guard let start = e.startKcal else { return }
        draft.targetKcal = targetKcal(from: start, floor: e.floorKcal)
        draft.targetSource = .provisional
        if let ibw = e.idealWeightToStore { draft.profile.idealWeightKg = ibw; draft.profile.idealWeightSource = .estimate }
        pendingEstimate = nil
    }
    private func applySuggestion(_ s: Suggestion) {
        if let kcal = s.suggestedKcal {
            let newTarget = targetKcal(from: kcal, floor: preview?.estimate.floorKcal)
            if newTarget != draft.targetKcal { draft.targetKcal = newTarget; draft.targetSource = .provisional }
        } else if s.action != .switchToMaintenance { return }
        if s.action == .switchToMaintenance { draft.goal = .maintain }
        pendingSuggestion = nil
    }

    // MARK: Save bar

    private var saveBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(Theme.alert) }
            else if approxAgeMissing { Text(l.t("age.approxMissing")).font(.caption).foregroundStyle(Theme.alert) }
            else if pendingWeighIn != nil { Text(l.t("weights.pending")).font(.caption).foregroundStyle(Theme.alert) }
            else if invalidFields.isEmpty, hasChanges, let message = validationError {
                Text(message).font(.caption).foregroundStyle(Theme.alert)
            }
            HStack {
                Button(l.t("editor.save")) {
                    do { try commit() } catch { self.error = l.error(error) }
                }
                .buttonStyle(.borderedProminent).tint(Theme.accentFill)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!invalidFields.isEmpty || !hasChanges || approxAgeMissing || pendingWeighIn != nil)
                Button(l.t("editor.discard")) { confirmDiscard = true }
                .disabled(!hasChanges && invalidFields.isEmpty) // also clears text that does not parse, as on the web
                // As on the web: one click must not drop the whole draft.
                .confirmationDialog(l.t("confirm.discard.title"), isPresented: $confirmDiscard, titleVisibility: .visible) {
                    Button(l.t("editor.discard"), role: .destructive) {
                        if let original = store.plan.cat(draft.id) {
                            draft = original; error = ""; invalidFields = []; pendingWeighIn = nil; formToken += 1
                            ageMode = original.profile.birthDate != nil ? .birthDate : original.profile.approxAgeYears != nil ? .approximate : .unknown
                        }
                    }
                    Button(l.t("common.cancel"), role: .cancel) { }
                }
                if hasChanges { Text(l.t("editor.unsaved")).font(.caption).foregroundStyle(Theme.sakuraInk) }
                Spacer()
                Button(l.t("editor.removeCat"), role: .destructive) { confirmDelete = true }
                    .disabled(store.plan.cats.count <= 1)
                    .help(store.plan.cats.count <= 1 ? l.t("cat.keepOne") : "")
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    // MARK: Side panel

    @ViewBuilder private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                CatAvatar(id: draft.id, icon: draft.icon, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.name.isEmpty ? l.t("editor.unnamed") : draft.name).roundedHeading(.title2)
                    Text(l.t("editor.subtitle", ["weight": l.kg(draft.weightKg), "goal": l.goal(draft.goal)]))
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            if let result = preview {
                if result.estimate.status == .refer {
                    EstimateSection(cat: draft, result: result, asOf: asOf)
                    PortionsSection(result: result, plan: candidate, showsKcal: false)
                } else {
                    EstimateSection(cat: draft, result: result, asOf: asOf) { pendingEstimate = result.estimate }
                        .stickerCard()
                    NutritionSection(nutrition: result.nutrition, plan: candidate).stickerCard()
                    PortionsSection(result: result, plan: candidate).stickerCard()
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(l.t("editor.previewTitle")).roundedHeading(.headline)
                    Text(l.t("editor.invalidPreview")).foregroundStyle(Theme.muted)
                    if invalidFields.isEmpty, let message = validationError { Text(message).font(.caption).foregroundStyle(Theme.alert) }
                }
            }
        }
    }
}

/// The profile and plan form of the cat editor.
@MainActor
struct CatProfileForm: View {
    @Binding var draft: Cat
    @Binding var ageMode: AgeMode
    @Binding var invalidFields: Set<String>
    let plan: Plan
    let asOf: String
    @Environment(\.l10n) private var l

    private var profile: Profile { draft.profile }
    private var isKitten: Bool { ((try? Estimator.stageOf(draft, asOf: asOf)) ?? nil) == .kitten }
    private var reproductionRelevant: Bool { profile.reproductionRelevant }

    var body: some View {
        Form {
            basics
            age
            sexAndNeutering
            lifestyle
            condition
            weights
            if reproductionRelevant { reproduction }
            health
            target
            meals
            balance
        }
        .formStyle(.grouped)
    }

    private var basics: some View {
        Section(l.t("editor.section.basics")) {
            TextField(l.t("field.name"), text: $draft.name)
            LabeledContent(l.t("icon.legend")) { CatIconPicker(selection: $draft.icon) }
            NumberEntry(label: l.t("field.weightKg"), key: "weight", value: $draft.weightKg, invalidFields: $invalidFields, maxDecimals: 3)
            Picker(l.t("field.goal"), selection: $draft.goal) { ForEach(Goal.allCases, id: \.self) { Text(l.goal($0)).tag($0) } }
        }
    }

    private var age: some View {
        Section(l.t("editor.section.age")) {
            Picker(l.t("field.ageKnownAs"), selection: $ageMode) {
                Text(l.t("age.birthDate")).tag(AgeMode.birthDate)
                Text(l.t("age.approximate")).tag(AgeMode.approximate)
                Text(l.t("age.unknown")).tag(AgeMode.unknown)
            }
            .onChange(of: ageMode) { _, mode in
                switch mode {
                case .birthDate:
                    // The core helper rounds up and ignores ages outside 0–30 years (a huge value would trap in Int()).
                    draft.profile = draft.profile.approximateAgeAsBirthDate(asOf: asOf)
                    // An age it did not convert stays under Approximate, where the range error shows, instead of vanishing.
                    if draft.profile.birthDate == nil, draft.profile.approxAgeYears != nil { ageMode = .approximate }
                case .approximate: draft.profile.birthDate = nil
                case .unknown: draft.profile.birthDate = nil; draft.profile.approxAgeYears = nil
                }
            }
            if ageMode == .birthDate {
                DatePicker(l.t("field.birthDate"), selection: isoDate(\.birthDate), in: ...Date(), displayedComponents: .date)
                if profile.birthDate == nil { Text(l.t("age.pickDate")).font(.caption).foregroundStyle(Theme.muted) }
            } else if ageMode == .approximate {
                OptionalNumberEntry(label: l.t("field.approxAge"), key: "approx-age", value: $draft.profile.approxAgeYears, invalidFields: $invalidFields)
            }
        }
    }

    private var sexAndNeutering: some View {
        Section(l.t("editor.section.sex")) {
            Picker(l.t("field.sex"), selection: $draft.profile.sex) { ForEach(Sex.allCases, id: \.self) { Text(l.sex($0)).tag($0) } }
            Picker(l.t("field.neutered"), selection: $draft.profile.neutered) {
                ForEach(Neutered.allCases, id: \.self) { Text(l.neutered($0)).tag($0) }
            }
            if profile.neutered == .yes {
                Toggle(l.t("field.knowNeuterDate"), isOn: Binding(
                    get: { draft.profile.neuteredDate != nil },
                    set: { draft.profile.neuteredDate = $0 ? (draft.profile.neuteredDate ?? asOf) : nil }))
                if profile.neuteredDate != nil {
                    DatePicker(l.t("field.neuterDate"), selection: isoDate(\.neuteredDate), in: ...Date(), displayedComponents: .date)
                }
            }
        }
    }

    private var lifestyle: some View {
        Section(l.t("editor.section.lifestyle")) {
            Picker(l.t("field.lifestyle"), selection: $draft.profile.lifestyle) {
                Text(l.t("lifestyle.default")).tag(Lifestyle?.none)
                ForEach(Lifestyle.allCases, id: \.self) { Text(l.lifestyle($0)).tag(Lifestyle?.some($0)) }
            }
            Text(profile.lifestyle.map { l.lifestyleDescription($0) } ?? l.t("lifestyle.default.description"))
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private var condition: some View {
        Section(l.t("editor.section.condition")) {
            VStack(alignment: .leading, spacing: 6) {
                Text(l.t("field.bcs"))
                Picker(l.t("field.bcs"), selection: $draft.profile.bcs) {
                    Text("?").accessibilityLabel(l.t("bcs.unknown")).tag(Int?.none)
                    ForEach(1...9, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Text(profile.bcs.map { l.bcsDescription($0) } ?? l.t("bcs.unknown")).font(.caption).foregroundStyle(Theme.muted)
            }
            Picker(l.t("field.mcs"), selection: $draft.profile.mcs) {
                Text(l.t("mcs.none")).tag(MuscleCondition?.none)
                ForEach(MuscleCondition.allCases, id: \.self) { Text(l.mcs($0)).tag(MuscleCondition?.some($0)) }
            }
            Text(l.t("mcs.help")).font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private var weights: some View {
        Section(l.t("editor.section.weights")) {
            OptionalNumberEntry(label: l.t("field.idealWeight"),
                                key: "ideal", value: $draft.profile.idealWeightKg, invalidFields: $invalidFields, maxDecimals: 3)
                .onChange(of: draft.profile.idealWeightKg) { _, kg in
                    // Entering an ideal weight by hand means it comes from the veterinarian; clearing it clears the source.
                    if kg == nil { draft.profile.idealWeightSource = nil }
                    else if draft.profile.idealWeightSource == nil { draft.profile.idealWeightSource = .veterinarian }
                }
            if profile.idealWeightKg != nil {
                Picker(l.t("field.idealWeightSource"), selection: Binding(
                    get: { ProfileAdapter.idealWeightSource(draft.profile) ?? .veterinarian },
                    set: { draft.profile.idealWeightSource = $0 })) {
                    Text(l.t("idealSource.veterinarian")).tag(ProfileIdealWeightSource.veterinarian)
                    Text(l.t("idealSource.estimate")).tag(ProfileIdealWeightSource.estimate)
                }
                if ProfileAdapter.idealWeightSource(profile) == .estimate {
                    Button(l.t("field.reestimate")) {
                        draft.profile.idealWeightKg = nil
                        draft.profile.idealWeightSource = nil
                    }
                }
            }
            Text(l.t("field.idealWeightHelp")).font(.caption).foregroundStyle(Theme.muted)
            if isKitten {
                OptionalNumberEntry(label: l.t("field.expectedAdult"), key: "adult", value: $draft.profile.expectedAdultWeightKg,
                                    invalidFields: $invalidFields, maxDecimals: 3)
            }
        }
    }

    private var reproduction: some View {
        Section(l.t("editor.section.reproduction")) {
            Picker(l.t("field.reproduction"), selection: $draft.profile.reproduction.status) {
                ForEach(ReproductionStatus.allCases, id: \.self) { Text(l.reproduction($0)).tag($0) }
            }
            if profile.reproduction.status == .gestation {
                OptionalNumberEntry(label: l.t("field.preBreeding"), key: "pre-breeding",
                                    value: $draft.profile.reproduction.preBreedingWeightKg, invalidFields: $invalidFields, maxDecimals: 3)
            }
            if profile.reproduction.status == .lactation {
                OptionalIntPicker(label: l.t("field.litterSize"), range: 1...12, value: $draft.profile.reproduction.litterSize)
                OptionalIntPicker(label: l.t("field.lactationWeek"), range: 1...12, value: $draft.profile.reproduction.lactationWeek)
            }
        }
    }

    private var health: some View {
        Section(l.t("editor.section.health")) {
            Text(l.t("health.chronic")).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            ForEach(MedicalFlag.allCases.filter { !$0.isAcute }, id: \.self) { flag in Toggle(l.medical(flag), isOn: medical(flag)) }
            Text(l.t("health.acute")).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            ForEach(MedicalFlag.allCases.filter(\.isAcute), id: \.self) { flag in Toggle(l.medical(flag), isOn: medical(flag)) }
            Toggle(l.t("field.endOfLife"), isOn: $draft.profile.endOfLife)
            OptionalNumberEntry(label: l.t("field.verifiedIntake"), key: "verified", value: $draft.profile.verifiedIntakeKcal,
                                invalidFields: $invalidFields)
            Text(l.t("field.verifiedIntakeHelp")).font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private var target: some View {
        Section(l.t("editor.section.target")) {
            NumberEntry(label: l.t("field.target"), key: "target", value: $draft.targetKcal, invalidFields: $invalidFields)
            Picker(l.t("field.targetSource"), selection: $draft.targetSource) {
                ForEach(TargetSource.allCases, id: \.self) { Text(l.targetSource($0)).tag($0) }
            }
            NumberEntry(label: l.t("field.extras"), key: "extras", value: $draft.extraKcal, invalidFields: $invalidFields)
            Text(l.t("field.targetHelp")).font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private var meals: some View {
        Section(l.t("editor.section.meals")) {
            ForEach(draft.meals) { row in
                let meal = elementBinding($draft.meals, id: row.id, fallback: row)
                VStack(alignment: .leading, spacing: 8) {
                    TextField(l.t("field.mealLabel"), text: meal.label)
                    Picker(l.t("field.food"), selection: meal.foodId) {
                        ForEach(plan.foods) { food in Text(food.name).tag(food.id) }
                    }
                    NumberEntry(label: l.t("field.gramsEaten"), key: "meal-\(row.id)", value: meal.grams, invalidFields: $invalidFields)
                    Button(l.t("editor.removeMeal"), role: .destructive) { draft.meals.removeAll { $0.id == row.id } }
                        .font(.caption).accessibilityLabel("\(l.t("editor.removeMeal")) \(row.label)")
                }
                .padding(.vertical, 5)
            }
            Button(l.t("editor.addMeal"), systemImage: "plus") {
                guard let food = plan.foods.first else { return }
                draft.meals.append(Meal(id: newId("meal"), label: l.t("editor.newMeal"), foodId: food.id, grams: 0))
            }
            .disabled(draft.meals.count >= EnergyModel.Limits.mealsPerCat)
            Text(l.t("editor.mealsHelp")).font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private var balance: some View {
        Section(l.t("editor.section.balance")) {
            Picker(l.t("field.balanceFood"), selection: $draft.balanceFoodId) {
                ForEach(plan.foods) { food in Text(food.name).tag(food.id) }
            }
            Text(l.t("editor.balanceHelp")).font(.caption).foregroundStyle(Theme.muted)
        }
    }

    // MARK: Bindings

    private func medical(_ flag: MedicalFlag) -> Binding<Bool> {
        Binding(get: { draft.profile.medical.contains(flag) }, set: { on in
            var flags = Set(draft.profile.medical)
            if on { flags.insert(flag) } else { flags.remove(flag) }
            draft.profile.medical = MedicalFlag.allCases.filter { flags.contains($0) }
        })
    }
    /// A date picker binding for an optional `YYYY-MM-DD` profile field; shows today while unset.
    private func isoDate(_ keyPath: WritableKeyPath<Profile, String?>) -> Binding<Date> {
        Binding(get: { draft.profile[keyPath: keyPath].flatMap(ISODate.date) ?? ISODate.today() },
                set: { draft.profile[keyPath: keyPath] = ISODate.string($0) })
    }
}
