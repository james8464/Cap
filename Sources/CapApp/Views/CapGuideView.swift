import SwiftUI

struct CapGuideView: View {
    let model: WorkspaceModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scenario = GuideScenario.multipleChoice
    @State private var showAnswer = false
    @State private var calculator = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Practice", selection: $calculator) {
                    Text("Answer previews").tag(false)
                    Text("Calculator").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if calculator {
                    CalculatorPracticeView()
                } else {
                    previews
                }
            }
            .workArea(maxWidth: 700)
        }
        .onChange(of: scenario) { _, _ in showAnswer = false }
    }

    @ViewBuilder private var previews: some View {
        HStack {
            Picker("Question type", selection: $scenario) {
                ForEach(GuideScenario.allCases) { Text($0.rawValue).tag($0) }
            }
            .fixedSize()
            Spacer()
            Button(showAnswer ? "Reset Example" : "Show Example Answer") {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { showAnswer.toggle() }
            }
            .buttonStyle(.bordered)
        }
        HStack(alignment: .top, spacing: 18) {
            questionCard
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Example Question")
                .frame(maxWidth: .infinity, alignment: .leading)
            outputPreview
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Answer Preview")
                .frame(width: 210, alignment: .leading)
        }
        Divider()
        VStack(alignment: .leading, spacing: 14) {
            step("Capture", scenario.instruction(shortcut: model.shortcut(for: .pointer).description))
            if showAnswer {
                step("Read the Answer", scenario.feedback(showLight: model.preferences.pulses,
                                                       showMenuAnswer: model.preferences.menuBarAnswer))
                step("Use the Answer", scenario.nextAction)
            }
        }
    }

    private var questionCard: some View {
        let prompt = scenario.preview
        return VStack(alignment: .leading, spacing: 8) {
            Text(prompt.question).font(.system(size: 13, weight: .semibold))
            if scenario == .diagram { miniChart }
            if prompt.options.isEmpty {
                Text(scenario == .blank ? "Type your answer" : "Write your explanation here")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 55, alignment: .topLeading)
                    .padding(9)
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary) }
            } else {
                ForEach(Array(prompt.options.enumerated()), id: \.offset) { index, option in
                    optionRow(index: index, text: option, selected: showAnswer && prompt.selected.contains(index))
                }
            }
        }
        .padding(15)
        .background(.background, in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.separator).allowsHitTesting(false) }
    }

    private func optionRow(index: Int, text: String, selected: Bool) -> some View {
        let color = selected ? Color.accentColor : Color.secondary
        return HStack(spacing: 8) {
            if scenario == .multipleSelect {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .foregroundStyle(color)
            } else {
                Text(String(UnicodeScalar(65 + index) ?? "A"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 20, height: 20)
                    .overlay { Circle().strokeBorder(.quaternary) }
            }
            Text(text)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(selected ? Color.accentColor.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var outputPreview: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Menu bar").fontWeight(.semibold)
            HStack(spacing: 6) {
                Image(systemName: "checkmark.bubble")
                if showAnswer && model.preferences.menuBarAnswer {
                    Text(scenario.preview.answer).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary) }
            .accessibilityLabel("Menu bar answer")
            .accessibilityValue(showAnswer && model.preferences.menuBarAnswer ? scenario.preview.answer : "Waiting")

            Text("Caps Lock light").fontWeight(.semibold).padding(.top, 8)
            HStack(spacing: 8) {
                Image(systemName: "capslock")
                Text("Caps Lock").font(.callout)
                Spacer()
                Circle()
                    .fill(showAnswer && model.preferences.pulses ? Color.green : Color.secondary.opacity(0.25))
                    .frame(width: 7, height: 7)
            }
            .padding(10)
            .background(.background, in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.separator).allowsHitTesting(false) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Caps Lock light")
            .accessibilityValue(showAnswer && model.preferences.pulses ? "On" : "Off")
            Text(model.preferences.pulses ? "A blink pattern indicates the answer." : "Enable this feedback in Answers.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func step(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(.secondary)
        }
    }

    private var miniChart: some View {
        Canvas { context, size in
            var axes = Path()
            axes.move(to: CGPoint(x: 8, y: 7))
            axes.addLine(to: CGPoint(x: 8, y: size.height - 8))
            axes.addLine(to: CGPoint(x: size.width - 8, y: size.height - 8))
            context.stroke(axes, with: .color(Color.primary.opacity(0.45)), lineWidth: 1)
            var graph = Path()
            graph.move(to: CGPoint(x: 8, y: size.height - 8))
            graph.addLine(to: CGPoint(x: size.width - 24, y: 12))
            context.stroke(graph, with: .color(Color.accentColor), lineWidth: 2)
        }
        .frame(height: 74)
        .accessibilityLabel("Line graph where y is 12 when x is 4")
    }
}

private enum GuideScenario: String, CaseIterable, Identifiable {
    case multipleChoice = "Multiple choice"
    case multipleSelect = "Select all that apply"
    case trueFalse = "True or false"
    case dropdown = "Dropdown"
    case matching = "Matching"
    case ordering = "Ordering"
    case diagram = "Graphs and diagrams"
    case blank = "Fill in the blank"
    case written = "Written answers"

    var id: Self { self }

    var preview: (question: String, options: [String], answer: String, selected: [Int]) {
        switch self {
        case .multipleChoice:
            ("Which is the largest ocean on Earth?", ["Atlantic Ocean", "Pacific Ocean", "Indian Ocean", "Arctic Ocean"], "B", [1])
        case .multipleSelect:
            ("Which of these numbers are prime?", ["2", "4", "5", "9"], "A, C", [0, 2])
        case .trueFalse:
            ("The Pacific is the largest ocean on Earth.", ["True", "False"], "True", [0])
        case .dropdown:
            ("The chemical symbol for gold is", ["Ag", "Au", "Fe", "Pb"], "2. Au", [1])
        case .matching:
            ("Match each capital city to its country.", ["Paris", "Cairo", "Tokyo"], "France, Egypt, Japan", [0, 1, 2])
        case .ordering:
            ("Put these inventions in order, earliest first.", ["Telephone", "Printing press", "Airplane"], "B, A, C", [0, 1, 2])
        case .diagram:
            ("According to the graph, what is y when x = 4?", ["8", "10", "12", "16"], "C", [2])
        case .blank:
            ("The powerhouse of the cell is the", [], "mitochondria", [])
        case .written:
            ("Why do leaves appear green? Explain briefly.", [], "Chlorophyll reflects green", [])
        }
    }

    func instruction(shortcut: String) -> String {
        switch self {
        case .dropdown: "Open the dropdown, then press \(shortcut)."
        case .diagram: "Keep the whole graph and the question on screen, or use Select an Area around both."
        default: "Point at the question and press \(shortcut)."
        }
    }

    func feedback(showLight: Bool, showMenuAnswer: Bool) -> String {
        let answer = preview.answer
        let first = showMenuAnswer ? "Your menu bar shows \(answer)." : "Click Cap in the menu bar to see \(answer)."
        guard showLight else { return first }
        switch self {
        case .multipleChoice: return first + "\nCaps Lock light: two blinks. A is 1, B is 2, C is 3, in reading order when the choices have no letters."
        case .multipleSelect: return first + "\nThe Caps Lock light blinks each selected letter."
        case .diagram: return first + "\nThe Cap menu also shows the values read from the graph."
        default: return first
        }
    }

    var nextAction: String {
        switch self {
        case .multipleChoice: "You click the second choice."
        case .multipleSelect: "You select each listed choice."
        case .dropdown: "You pick the second option."
        case .matching: "You set each row from top to bottom."
        case .ordering: "You arrange them B, A, C."
        case .diagram: "You click the third choice."
        case .blank: "You type mitochondria in the blank."
        case .written: "You read the explanation, then write the answer in your own words."
        case .trueFalse: "You choose True."
        }
    }
}
