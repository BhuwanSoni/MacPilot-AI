import SwiftUI

struct CalculatorWidget: View {
    @EnvironmentObject private var appModel: AppModel
    @EnvironmentObject private var calculator: CalculatorEngine
    @FocusState private var focused: Bool
    private var _showHistory = State(initialValue: false)
    private var showHistory: Bool {
        get { _showHistory.wrappedValue }
        nonmutating set { _showHistory.wrappedValue = newValue }
    }
    private var showHistoryBinding: Binding<Bool> { _showHistory.projectedValue }

    var body: some View {
        VStack(spacing: 9) {
            header
            display
            scientificPad
            keypad
        }
        .padding(14)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: .down) { key in
            handle(key)
        }
        .onAppear { focused = true }
    }

    private var header: some View {
        HStack {
            Picker("Angle", selection: Binding(
                get: { calculator.angleMode },
                set: { calculator.angleMode = $0 }
            )) {
                ForEach(AngleMode.allCases) { mode in Text(mode.label).tag(mode) }
            }
            .pickerStyle(.segmented)
            .frame(width: 104)
            Spacer()
            Button { showHistory.toggle() } label: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .buttonStyle(.plain)
            .popover(isPresented: showHistoryBinding, arrowEdge: .bottom) {
                historyPopover
            }
            Button { calculator.clear() } label: { Image(systemName: "delete.left") }
                .buttonStyle(.plain)
                .help("Clear")
        }
        .font(.system(size: 12, weight: .medium))
    }

    private var display: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(calculator.errorMessage ?? " ")
                .font(.system(size: 9, design: .rounded))
                .foregroundStyle(.red)
                .lineLimit(1)
            Text(calculator.display)
                .font(.system(size: 31, weight: .light, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.35)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .textSelection(.enabled)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private var scientificPad: some View {
        let functions = [("sin", "sin"), ("cos", "cos"), ("tan", "tan"), ("ln", "ln"), ("√", "sqrt")]
        return HStack(spacing: 5) {
            ForEach(functions, id: \.0) { label, function in
                Button(label) { calculator.insertFunction(function) }
                    .buttonStyle(CalcKeyStyle(tint: .secondary.opacity(0.10)))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
            }
            Button("π") { calculator.append("pi") }
                .buttonStyle(CalcKeyStyle(tint: .secondary.opacity(0.10)))
        }
        .frame(height: 28)
    }

    private var keypad: some View {
        let rows: [[(String, String, Color?)]] = [
            [("C", "clear", .red.opacity(0.14)), ("( )", "paren", nil), ("%", "%", nil), ("÷", "/", .orange.opacity(0.16))],
            [("7", "7", nil), ("8", "8", nil), ("9", "9", nil), ("×", "*", .orange.opacity(0.16))],
            [("4", "4", nil), ("5", "5", nil), ("6", "6", nil), ("−", "-", .orange.opacity(0.16))],
            [("1", "1", nil), ("2", "2", nil), ("3", "3", nil), ("+", "+", .orange.opacity(0.16))],
            [("±", "negate", nil), ("0", "0", nil), (".", ".", nil), ("=", "equals", appModel.accentColor.opacity(0.85))]
        ]
        return VStack(spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 5) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, key in
                        Button(key.0) { handleKeyAction(key.1) }
                            .buttonStyle(CalcKeyStyle(tint: key.2 ?? Color.primary.opacity(0.06), isEquals: key.1 == "equals"))
                    }
                }
            }
        }
    }

    private var historyPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Calculation History").font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer()
                Button("Clear") { calculator.clearHistory() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            if calculator.history.isEmpty {
                Text("No calculations yet").font(.system(size: 11)).foregroundStyle(.secondary).padding(.vertical, 24)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(calculator.history) { item in
                            Button {
                                calculator.useHistory(item)
                                showHistory = false
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.expression).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                                    Text("= \(item.result)").font(.system(size: 13, weight: .semibold, design: .rounded))
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(width: 250, height: 250)
            }
        }
        .padding(12)
    }

    private func handleKeyAction(_ key: String) {
        switch key {
        case "clear": calculator.clear()
        case "paren":
            let opens = calculator.expression.filter { $0 == "(" }.count
            let closes = calculator.expression.filter { $0 == ")" }.count
            calculator.append(opens > closes ? ")" : "(")
        case "equals": calculator.evaluate()
        case "negate":
            if calculator.expression.hasPrefix("-") { calculator.expression.removeFirst() }
            else { calculator.expression = "-" + calculator.expression }
            calculator.append("")
        default: calculator.append(key)
        }
    }

    private func handle(_ key: KeyPress) -> KeyPress.Result {
        if key.key == .return { calculator.evaluate(); return .handled }
        if key.key == .delete { calculator.backspace(); return .handled }
        if key.key == .escape { calculator.clear(); return .handled }
        if !key.characters.isEmpty, key.characters.allSatisfy({ "0123456789.+-*/^%()".contains($0) }) {
            calculator.append(key.characters)
            return .handled
        }
        return .ignored
    }
}

private struct CalcKeyStyle: ButtonStyle {
    @Environment(\.auroraPalette) private var palette
    let tint: Color
    var isEquals = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: isEquals ? 16 : 14, weight: .bold, design: .rounded))
            .foregroundStyle(isEquals ? .white : palette.textPrimary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: isEquals ? [palette.accentPrimary, palette.accentSecondary] : [tint.opacity(0.9), tint.opacity(0.65)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isEquals ? palette.borderRim : palette.borderSubtle, lineWidth: 0.75)
            )
            .shadow(color: isEquals ? palette.accentPrimary.opacity(0.28) : .clear, radius: 6, y: 2)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.16, dampingFraction: 0.75), value: configuration.isPressed)
    }
}
