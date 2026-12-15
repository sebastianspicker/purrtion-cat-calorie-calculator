import SwiftUI
import PurrtionCore

@MainActor
struct FoodEditorView: View {
    let store: PlanStore
    @State private var draft: Food
    @State private var invalidFields = Set<String>()
    @State private var error = ""
    /// The declared label value before switching to analysis, restored if the analysis yields no energy.
    @State private var labelEnergy: Double?
    /// Constituents of an analysis switched on in this sheet that nobody has typed yet. They show empty, not "0", and block Save:
    /// a zero that was never entered would be calculated with (a wet food at 0 % moisture counts about four times its energy).
    @State private var unentered = Set<String>()
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.l10n) private var l

    /// The food as opened: for a new food, its unsaved starting values.
    private let initial: Food
    /// As a cat editor: Quit and window close ask before this sheet's edits are lost.
    private static let owner = "sheet.food"

    init(store: PlanStore, initial: Food) { self.store = store; self.initial = initial; _draft = State(initialValue: initial) }
    private var existing: Bool { store.plan.foods.contains { $0.id == draft.id } }
    private var inUse: Bool { store.plan.cats.contains { $0.balanceFoodId == draft.id || $0.meals.contains { $0.foodId == draft.id } } }
    private var candidate: Plan {
        var plan = store.plan, food = draft
        food.name = food.name.trimmed; food.note = food.note.trimmed
        if let index = plan.foods.firstIndex(where: { $0.id == draft.id }) { plan.foods[index] = food } else { plan.foods.append(food) }
        return plan
    }
    private static let constituentKeys = ["protein", "fat", "fibre", "ash"]
    /// Labels of the constituents still to be entered; empty without an analysis.
    private var missing: [String] {
        draft.analysis == nil ? [] : Self.constituentKeys.filter(unentered.contains).map { l.t("food.\($0)") }
    }
    /// Nothing may be derived from the analysis yet: a constituent is still open, or a wet food has no moisture (the engine
    /// would then calculate with the 8 % it assumes for dry food, about four times the energy of a wet food).
    private var incomplete: Bool {
        guard let analysis = draft.analysis else { return false }
        return !missing.isEmpty || (draft.type != .dry && analysis.moisture == nil)
    }
    /// A new analysis starts with nothing entered: the four constituents empty, and no moisture (required for wet food, assumed for dry).
    private func newAnalysis() -> Analysis {
        unentered = Set(Self.constituentKeys)
        return Analysis(protein: 0, fat: 0, fibre: 0, ash: 0, moisture: nil)
    }
    private var validationError: String? {
        guard invalidFields.isEmpty else { return nil }
        do { try PlanValidator.validate(candidate); return nil } catch { return l.error(error) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Form {
                basics
                energy
                analysis
                actions
            }
            .formStyle(.grouped)
            .frame(width: 470)
            Divider()
            ScrollView { FoodAnalysisPanel(food: draft, incomplete: incomplete).padding(18) }
                .frame(width: 330)
                .background(Theme.paper)
        }
        .frame(height: 680)
        .onChange(of: draft, initial: true) { syncUnsaved() }
        .onChange(of: invalidFields) { syncUnsaved() }
        .onChange(of: unentered) { error = "" } // typing 0 into an open field leaves the draft as it is, and the message must still go
        .onDisappear { store.unsaved.release(Self.owner) }
        .confirmationDialog(l.t("food.deleteTitle"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(l.t("food.delete"), role: .destructive) {
                var plan = store.plan; plan.foods.removeAll { $0.id == draft.id }
                do { try store.save(plan); dismiss() } catch { self.error = l.error(error) }
            }
            Button(l.t("common.cancel"), role: .cancel) { }
        }
    }

    private var basics: some View {
        Section(existing ? l.t("food.edit") : l.t("food.new")) {
            TextField(l.t("food.name"), text: $draft.name)
            Picker(l.t("food.type"), selection: $draft.type) { ForEach(FoodType.allCases, id: \.self) { Text(l.foodType($0)).tag($0) } }
                .onChange(of: draft) { error = "" } // a failed save must not hide later validation
                .onChange(of: draft.type) { _, type in if type == .dry, draft.analysis?.moisture == 0 { draft.analysis?.moisture = nil } }
            Picker(l.t("food.completeness"), selection: $draft.completeness) {
                ForEach(Completeness.allCases, id: \.self) { Text(l.completeness($0)).tag($0) }
            }
            Picker(l.t("food.lifeStageClaim"), selection: $draft.lifeStageClaim) {
                ForEach(LifeStageClaim.allCases, id: \.self) { Text(l.lifeStageClaim($0)).tag($0) }
            }
            TextField(l.t("food.note"), text: $draft.note, axis: .vertical).lineLimit(2...5)
        }
    }

    private var energy: some View {
        Section(l.t("food.energy")) {
            // Closures, not method references: Swift 6.1 (Xcode 16.4) crashes in IRGen on a method passed as `set:`.
            Picker(l.t("food.energySource"), selection: Binding(get: { draft.energySource }, set: { setSource($0) })) {
                ForEach(EnergySource.allCases, id: \.self) { Text(l.energySource($0)).tag($0) }
            }
            Picker(l.t("food.unit"), selection: Binding(get: { draft.energyUnit }, set: { setUnit($0) })) {
                ForEach(EnergyUnit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if draft.energySource == .analysis {
                LabeledContent(l.t("food.computedEnergy")) {
                    Text((incomplete ? nil : draft.displayEnergy).map { "\(l.num($0, digits: 1)) \(draft.energyUnit.rawValue)" } ?? "–").monospacedDigit()
                }
                Text(l.t("food.computedHelp")).font(.caption).foregroundStyle(Theme.muted)
            } else {
                // Empty while there is no value (e.g. after switching from an incomplete analysis), matching the "enter the energy" message.
                OptionalNumberEntry(label: l.t("food.energyValue"), key: "energy", value: $draft.energyPerUnit, invalidFields: $invalidFields, maxDecimals: 4)
                Text(l.t("food.unitHelp")).font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private var analysis: some View {
        Section(l.t("food.analysis")) {
            Toggle(l.t("food.hasAnalysis"), isOn: Binding(get: { draft.analysis != nil }, set: { on in
                if on { draft.analysis = draft.analysis ?? newAnalysis() }
                else if draft.energySource != .analysis { draft.analysis = nil; unentered = [] }
            }))
            .disabled(draft.energySource == .analysis)
            if draft.analysis != nil {
                Text(l.t("food.analysisHelp")).font(.caption).foregroundStyle(Theme.muted)
                OptionalNumberEntry(label: l.t("food.moisture"), key: "moisture", value: Binding(
                    get: { draft.analysis?.moisture }, set: { draft.analysis?.moisture = $0 }), invalidFields: $invalidFields)
                if draft.type == .dry { Text(l.t("food.moistureDryHelp")).font(.caption).foregroundStyle(Theme.muted) }
                else if draft.analysis?.moisture == nil { Text(l.t("food.moistureWetRequired")).font(.caption).foregroundStyle(Theme.alert) }
                OptionalNumberEntry(label: l.t("food.protein"), key: "protein", value: constituent("protein", \.protein), invalidFields: $invalidFields)
                OptionalNumberEntry(label: l.t("food.fat"), key: "fat", value: constituent("fat", \.fat), invalidFields: $invalidFields)
                OptionalNumberEntry(label: l.t("food.fibre"), key: "fibre", value: constituent("fibre", \.fibre), invalidFields: $invalidFields)
                OptionalNumberEntry(label: l.t("food.ash"), key: "ash", value: constituent("ash", \.ash), invalidFields: $invalidFields)
                Picker(l.t("food.kind"), selection: Binding(get: { draft.analysis?.kind ?? .prepared }, set: { draft.analysis?.kind = $0 })) {
                    ForEach(AnalysisKind.allCases, id: \.self) { Text(l.analysisKind($0)).tag($0) }
                }
            }
        }
    }

    private var actions: some View {
        Section {
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(Theme.alert) }
            else if !missing.isEmpty {
                Text(l.t("food.analysisMissing", ["fields": missing.joined(separator: ", ")])).font(.caption).foregroundStyle(Theme.alert)
            }
            // The translated moisture hint above already says this; the validator's text would repeat it in English.
            else if let message = validationError, draft.type == .dry || draft.analysis == nil || draft.analysis?.moisture != nil {
                Text(message).font(.caption).foregroundStyle(Theme.alert)
            }
            HStack {
                Button(existing ? l.t("food.save") : l.t("food.create")) { if save() { dismiss() } }
                .buttonStyle(.borderedProminent).tint(Theme.accentFill)
                .keyboardShortcut(.defaultAction)
                .disabled(!invalidFields.isEmpty || !missing.isEmpty || validationError != nil)
                Button(l.t("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                if existing {
                    Spacer()
                    Button(l.t("food.delete"), role: .destructive) { confirmDelete = true }.disabled(inUse)
                        .help(inUse ? l.t("food.inUse") : l.t("food.deleteHelp"))
                }
            }
        }
    }

    private func save() -> Bool {
        guard invalidFields.isEmpty else { error = l.t("entry.invalidNumber"); return false }
        guard missing.isEmpty else { error = l.t("food.analysisMissing", ["fields": missing.joined(separator: ", ")]); return false }
        do { try store.save(candidate); return true } catch { self.error = l.error(error); return false }
    }
    private func syncUnsaved() {
        store.unsaved.register(owner: Self.owner, hasChanges: draft != (store.plan.foods.first { $0.id == draft.id } ?? initial)) { save() }
    }

    // MARK: Bindings

    /// An emptied field is "not entered" again, as on the website, where a blank constituent is missing and not zero.
    private func constituent(_ key: String, _ keyPath: WritableKeyPath<Analysis, Double>) -> Binding<Double?> {
        Binding(get: { unentered.contains(key) ? nil : draft.analysis?[keyPath: keyPath] },
                set: { value in
                    draft.analysis?[keyPath: keyPath] = value ?? 0
                    if value == nil { unentered.insert(key) } else { unentered.remove(key) }
                })
    }
    /// Changing the unit converts the stored number so the energy density is preserved.
    private func setUnit(_ unit: EnergyUnit) {
        func convert(_ value: Double) -> Double { FoodAnalysis.labelKcalPerGram(value, draft.energyUnit) * FoodAnalysis.unitScale(unit) }
        if let value = draft.energyPerUnit, draft.energySource != .analysis { draft.energyPerUnit = convert(value) }
        labelEnergy = labelEnergy.map(convert)
        draft.energyUnit = unit
    }
    /// Analysis energy needs an analysis and no declared value. Switching back restores the value declared before the switch;
    /// a food that had none starts from the computed value.
    private func setSource(_ source: EnergySource) {
        if source == .analysis {
            if draft.analysis == nil { draft.analysis = newAnalysis() }
            if draft.energySource != .analysis { labelEnergy = draft.energyPerUnit }
            draft.energySource = .analysis
            draft.energyPerUnit = nil
        } else {
            if draft.energySource == .analysis {
                draft.energyPerUnit = labelEnergy ?? (incomplete ? nil : draft.displayEnergy.map { ($0 * 10).rounded() / 10 })
            }
            draft.energySource = source
        }
    }
}

/// Live derived values from `FoodAnalysis.analyse` (ENGINE.md §4).
struct FoodAnalysisPanel: View {
    let food: Food
    /// A constituent, or the moisture of a wet food, is not entered yet: nothing is derived from what stands in for it.
    var incomplete = false
    @Environment(\.l10n) private var l
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l.t("food.derived")).roundedHeading(.title3)
            if !(incomplete && food.energySource == .analysis),
               let kcalPerGram = try? CalorieCalculator.kcalPerGram(food), kcalPerGram.isFinite, kcalPerGram > 0 {
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.t("food.effectiveEnergy")).font(.caption).foregroundStyle(Theme.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(l.num(kcalPerGram * 100)).bigNumber(size: 30)
                        Text("kcal/100 g").foregroundStyle(Theme.muted)
                    }
                }
            }
            if incomplete {
                Text(l.t("food.analysisIncomplete")).foregroundStyle(Theme.muted)
            } else if food.analysis != nil, let r = analysed(food) {
                results(r)
            } else if food.analysis != nil {
                Text(l.t("food.analysisIncomplete")).foregroundStyle(Theme.muted)
            } else {
                Text(l.t("food.noAnalysis")).foregroundStyle(Theme.muted)
            }
        }
        .stickerCard()
    }

    /// The analysis result, or nil while the values cannot be evaluated (e.g. moisture 100 % or no energy yet).
    private func analysed(_ food: Food) -> FoodAnalysisResult? {
        guard let a = food.analysis, FoodAnalysis.moistureUsed(a) < 100, FoodAnalysis.meKcalPer100g(a) > 0 else { return nil }
        let r = FoodAnalysis.analyse(food)
        guard let r, [r.meKcalPer100g, r.atwaterKcalPer100g, r.proteinGPer1000kcal, r.carbGPer100kcal].allSatisfy(\.isFinite) else { return nil }
        return r
    }

    @ViewBuilder private func results(_ r: FoodAnalysisResult) -> some View {
        EquationChips(equation: r.method.rawValue)
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            row(l.t("food.me4"), "\(l.num(r.meKcalPer100g)) kcal/100 g")
            row(l.t("food.atwater"), "\(l.num(r.atwaterKcalPer100g)) kcal/100 g")
            row(l.t("food.nfe"), l.percent(r.nfe))
            row(l.t("food.moistureUsed"), l.percent(r.moisture))
        }
        .font(.callout)
        Text(l.t("food.dryMatter")).font(.headline).fontDesign(.rounded)
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            row(l.t("food.protein"), l.percent(r.dryMatter.protein))
            row(l.t("food.fat"), l.percent(r.dryMatter.fat))
            row(l.t("food.fibre"), l.percent(r.dryMatter.fibre))
            row(l.t("food.ash"), l.percent(r.dryMatter.ash))
            row(l.t("food.nfe"), l.percent(r.dryMatter.nfe))
        }
        .font(.callout)
        Text(l.t("food.perEnergy")).font(.headline).fontDesign(.rounded)
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            row(l.t("food.proteinPer1000"), "\(l.num(r.proteinGPer1000kcal)) g")
            row(l.t("food.fatPer1000"), "\(l.num(r.fatGPer1000kcal)) g")
            row(l.t("food.carbPer100"), "\(l.num(r.carbGPer100kcal)) g")
            row(l.t("food.carbShare"), l.percent(r.energySharePercent.carbohydrate))
        }
        .font(.callout)
        Text(l.t("food.energyShares")).font(.headline).fontDesign(.rounded)
        EnergyShareBar(shares: r.energySharePercent)
        ForEach(r.warnings, id: \.self) { code in WarningLine(text: l.msg("food.\(code.rawValue)")) }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow { Text(label).foregroundStyle(Theme.muted); Text(value).monospacedDigit() }
    }
}

/// Protein / fat / carbohydrate share of metabolisable energy as a stacked bar with a legend.
struct EnergyShareBar: View {
    let shares: EnergyShares
    @Environment(\.l10n) private var l
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Rectangle().fill(Theme.sakura).frame(width: geo.size.width * shares.protein / 100)
                    Rectangle().fill(Theme.yolk).frame(width: geo.size.width * shares.fat / 100)
                    Rectangle().fill(Theme.sky).frame(width: geo.size.width * shares.carbohydrate / 100)
                }
            }
            .frame(height: 14)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Theme.ink, lineWidth: 1.5))
            HStack(spacing: 12) {
                legend(Theme.sakura, l.t("food.protein"), shares.protein)
                legend(Theme.yolk, l.t("food.fat"), shares.fat)
                legend(Theme.sky, l.t("food.carbs"), shares.carbohydrate)
            }
            .font(.caption)
        }
        .accessibilityElement(children: .combine)
    }
    private func legend(_ color: Color, _ label: String, _ value: Double) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("\(label) \(l.percent(value, digits: 0))").monospacedDigit()
        }
    }
}
