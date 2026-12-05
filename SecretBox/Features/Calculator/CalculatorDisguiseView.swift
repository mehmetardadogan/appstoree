import SwiftUI

public struct CalculationHistoryRecord: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID = UUID()
    public let expression: String
    public let result: String
    public let timestamp: Date
}

/// Pure, deterministic calculator state machine testable via XCTest.
public struct CalculatorEngine: Sendable {
    public private(set) var displayText: String = "0"
    public private(set) var pendingOperator: Operator?
    public private(set) var accumulator: Double?
    public private(set) var shouldResetDisplayOnNextDigit: Bool = false
    public private(set) var history: [CalculationHistoryRecord] = []
    private var enteredDigitSequence = ""

    public enum Operator: String, Sendable {
        case add = "+"
        case subtract = "−"
        case multiply = "×"
        case divide = "÷"
    }

    public init() {}

    public mutating func inputDigit(_ digit: String) {
        guard ("0"..."9").contains(digit) else { return }
        if shouldResetDisplayOnNextDigit || displayText == "Error" { enteredDigitSequence = "" }
        if enteredDigitSequence.count < 15 { enteredDigitSequence.append(digit) }
        if shouldResetDisplayOnNextDigit || displayText == "0" || displayText == "Error" {
            displayText = digit
            shouldResetDisplayOnNextDigit = false
        } else if displayText.count < 15 {
            displayText.append(digit)
        }
    }

    public mutating func inputDecimal() {
        enteredDigitSequence = ""
        if shouldResetDisplayOnNextDigit || displayText == "Error" {
            displayText = "0."
            shouldResetDisplayOnNextDigit = false
            return
        }
        if !displayText.contains(".") {
            displayText.append(".")
        }
    }

    public mutating func toggleSign() {
        enteredDigitSequence = ""
        guard let val = Double(displayText), val != 0 else { return }
        displayText = Self.formatNumber(-val)
    }

    /// Applies percentage calculation OR triggers the vault authentication gateway if display matches the gateway code.
    public mutating func applyPercentageOrCheckTrigger(gatewayCode: String) -> Bool {
        if !gatewayCode.isEmpty && enteredDigitSequence == gatewayCode && pendingOperator == nil {
            clearAll()
            return true
        }
        enteredDigitSequence = ""
        guard let val = Double(displayText) else { return false }
        let computed: Double
        if let acc = accumulator, (pendingOperator == .add || pendingOperator == .subtract) {
            computed = acc * (val / 100.0)
        } else {
            computed = val / 100.0
        }
        displayText = Self.formatNumber(computed)
        shouldResetDisplayOnNextDigit = true
        return false
    }

    public mutating func selectOperator(_ op: Operator) {
        enteredDigitSequence = ""
        if let currentVal = Double(displayText) {
            if let existingOp = pendingOperator, let acc = accumulator, !shouldResetDisplayOnNextDigit {
                if let res = Self.evaluate(lhs: acc, rhs: currentVal, op: existingOp) {
                    accumulator = res
                    displayText = Self.formatNumber(res)
                } else {
                    displayText = "Error"
                    accumulator = nil
                    pendingOperator = nil
                    shouldResetDisplayOnNextDigit = true
                    return
                }
            } else {
                accumulator = currentVal
            }
        }
        pendingOperator = op
        shouldResetDisplayOnNextDigit = true
    }

    public mutating func evaluateEquals() {
        enteredDigitSequence = ""
        guard let op = pendingOperator,
              let lhs = accumulator,
              let rhs = Double(displayText) else { return }

        let lhsFormatted = Self.formatNumber(lhs)
        let rhsFormatted = Self.formatNumber(rhs)

        if let result = Self.evaluate(lhs: lhs, rhs: rhs, op: op) {
            let formatted = Self.formatNumber(result)
            let expr = "\(lhsFormatted) \(op.rawValue) \(rhsFormatted)"
            history.insert(
                CalculationHistoryRecord(expression: expr, result: formatted, timestamp: Date()),
                at: 0
            )
            if history.count > 50 {
                history.removeLast(history.count - 50)
            }
            displayText = formatted
        } else {
            displayText = "Error"
        }

        accumulator = nil
        pendingOperator = nil
        shouldResetDisplayOnNextDigit = true
    }

    public mutating func clearAll() {
        enteredDigitSequence = ""
        displayText = "0"
        accumulator = nil
        pendingOperator = nil
        shouldResetDisplayOnNextDigit = false
    }

    public mutating func clearHistory() {
        history.removeAll()
    }

    private static func evaluate(lhs: Double, rhs: Double, op: Operator) -> Double? {
        switch op {
        case .add:
            return lhs + rhs
        case .subtract:
            return lhs - rhs
        case .multiply:
            return lhs * rhs
        case .divide:
            guard rhs != 0 else { return nil }
            return lhs / rhs
        }
    }

    public static func formatNumber(_ value: Double) -> String {
        guard value.isFinite else { return "Error" }
        if value.truncatingRemainder(dividingBy: 1) == 0 && abs(value) < 1e14 {
            return String(format: "%.0f", value)
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ""
        formatter.decimalSeparator = "."
        formatter.maximumFractionDigits = 8
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

/// Functional Calculator Mode interface that routes strictly to the Vault Authentication screen (never bypassing PIN/Face ID).
public struct CalculatorDisguiseView: View {
    public let gatewayTriggerCode: String
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let onProceedToVaultAuth: () -> Void

    @State private var engine = CalculatorEngine()
    @State private var showHistorySheet: Bool = false

    public init(
        gatewayTriggerCode: String,
        themeManager: ThemeManager,
        l10n: LocalizationManager,
        onProceedToVaultAuth: @escaping () -> Void
    ) {
        self.gatewayTriggerCode = gatewayTriggerCode
        self.themeManager = themeManager
        self.l10n = l10n
        self.onProceedToVaultAuth = onProceedToVaultAuth
    }

    public var body: some View {
        ZStack {
            Color(red: 0.03, green: 0.04, blue: 0.08)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                // Header Bar (Long-press transitions safely to Vault Auth screen)
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "function")
                            .foregroundStyle(themeManager.activeTheme.primaryAccent)
                        Text(l10n.text(.calcTitle))
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.9) {
                        HapticsManager.rigidVaultClick(enabled: themeManager.hapticsEnabled)
                        onProceedToVaultAuth()
                    }
                    .accessibilityIdentifier("calculator_secret_header")

                    Spacer()

                    Button {
                        showHistorySheet = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.8))
                            .padding(8)
                    }
                    .accessibilityLabel(l10n.text(.calcHistoryTitle))
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)

                Spacer()

                // Calculator Readout
                VStack(alignment: .trailing, spacing: 6) {
                    if let acc = engine.accumulator, let op = engine.pendingOperator {
                        Text("\(CalculatorEngine.formatNumber(acc)) \(op.rawValue)")
                            .font(.title3.monospacedDigit())
                            .foregroundStyle(.gray)
                    }

                    Text(engine.displayText)
                        .font(.system(size: 58, weight: .light, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.42)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityIdentifier("calculator_display")
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 8)

                // Keypad Grid
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        calcButton("AC", role: .utility) { engine.clearAll() }
                        calcButton("±", role: .utility) { engine.toggleSign() }
                        calcButton("%", role: .utility) {
                            if engine.applyPercentageOrCheckTrigger(gatewayCode: gatewayTriggerCode) {
                                HapticsManager.rigidVaultClick(enabled: themeManager.hapticsEnabled)
                                onProceedToVaultAuth()
                            }
                        }
                        calcButton("÷", role: .operation(active: engine.pendingOperator == .divide)) {
                            engine.selectOperator(.divide)
                        }
                    }

                    HStack(spacing: 12) {
                        calcButton("7") { engine.inputDigit("7") }
                        calcButton("8") { engine.inputDigit("8") }
                        calcButton("9") { engine.inputDigit("9") }
                        calcButton("×", role: .operation(active: engine.pendingOperator == .multiply)) {
                            engine.selectOperator(.multiply)
                        }
                    }

                    HStack(spacing: 12) {
                        calcButton("4") { engine.inputDigit("4") }
                        calcButton("5") { engine.inputDigit("5") }
                        calcButton("6") { engine.inputDigit("6") }
                        calcButton("−", role: .operation(active: engine.pendingOperator == .subtract)) {
                            engine.selectOperator(.subtract)
                        }
                    }

                    HStack(spacing: 12) {
                        calcButton("1") { engine.inputDigit("1") }
                        calcButton("2") { engine.inputDigit("2") }
                        calcButton("3") { engine.inputDigit("3") }
                        calcButton("+", role: .operation(active: engine.pendingOperator == .add)) {
                            engine.selectOperator(.add)
                        }
                    }

                    GeometryReader { geo in
                        let spacing: CGFloat = 12
                        let unit = (geo.size.width - spacing * 3) / 4
                        HStack(spacing: spacing) {
                            Button {
                                HapticsManager.lightTap(enabled: themeManager.hapticsEnabled)
                                engine.inputDigit("0")
                            } label: {
                                Text("0")
                                    .font(.title.weight(.medium))
                                    .foregroundStyle(.white)
                                    .frame(width: unit * 2 + spacing, height: 72, alignment: .leading)
                                    .padding(.leading, 28)
                                    .background(Color.white.opacity(0.10), in: Capsule())
                            }
                            .buttonStyle(.plain)

                            calcButton(".") { engine.inputDecimal() }
                                .frame(width: unit)

                            calcButton("=", role: .operation(active: false)) {
                                engine.evaluateEquals()
                            }
                            .frame(width: unit)
                        }
                    }
                    .frame(height: 72)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
        }
        .sheet(isPresented: $showHistorySheet) {
            NavigationStack {
                Group {
                    if engine.history.isEmpty {
                        ContentUnavailableView(
                            l10n.text(.calcNoHistory),
                            systemImage: "clock"
                        )
                    } else {
                        List(engine.history) { row in
                            Button {
                                engine.clearAll()
                                for ch in row.result {
                                    if ch == "." { engine.inputDecimal() }
                                    else { engine.inputDigit(String(ch)) }
                                }
                                showHistorySheet = false
                            } label: {
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(row.expression)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Text("= \(row.result)")
                                        .font(.title3.monospacedDigit().weight(.bold))
                                        .foregroundStyle(.primary)
                                }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                    }
                }
                .navigationTitle(l10n.text(.calcHistoryTitle))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(l10n.text(.close)) { showHistorySheet = false }
                    }
                    if !engine.history.isEmpty {
                        ToolbarItem(placement: .destructiveAction) {
                            Button(l10n.text(.calcClearHistory), role: .destructive) {
                                engine.clearHistory()
                            }
                        }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private enum CalcKeyRole {
        case number
        case utility
        case operation(active: Bool)
    }

    private func calcButton(_ label: String, role: CalcKeyRole = .number, action: @escaping () -> Void) -> some View {
        Button {
            HapticsManager.lightTap(enabled: themeManager.hapticsEnabled)
            action()
        } label: {
            Text(label)
                .font(.title.weight(.medium))
                .foregroundStyle(foreground(for: role))
                .frame(maxWidth: .infinity)
                .frame(height: 72)
                .background(background(for: role), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("calc_key_\(label)")
    }

    private func background(for role: CalcKeyRole) -> Color {
        switch role {
        case .number:
            return Color.white.opacity(0.10)
        case .utility:
            return Color.white.opacity(0.24)
        case .operation(let active):
            return active ? .white : themeManager.activeTheme.primaryAccent
        }
    }

    private func foreground(for role: CalcKeyRole) -> Color {
        switch role {
        case .operation(let active) where active:
            return themeManager.activeTheme.primaryAccent
        default:
            return .white
        }
    }
}
