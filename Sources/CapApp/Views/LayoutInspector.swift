import CapCore
import SwiftUI

/// Review the same nonblank line numbers the model sees. Only Done commits changes.
struct LayoutInspector: View {
    let image: CGImage
    let original: TextLayout
    @Binding var selection: TextLayout?
    @State private var focus: Int?
    @State private var include: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    private let lines: [String]

    init(image: CGImage, text: String, original: TextLayout, selection: Binding<TextLayout?>) {
        self.image = image
        self.original = original
        self._selection = selection
        self._focus = State(initialValue: selection.wrappedValue?.focusLine)
        self._include = State(initialValue: selection.wrappedValue != nil)
        self.lines = text.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }.map(String.init)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Reading Order").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let focus {
                    Text("Focus on line \(focus)").foregroundStyle(.secondary)
                    Button("Clear Focus") { self.focus = nil }
                } else {
                    Text("Select a line to focus the answer.").foregroundStyle(.secondary)
                }
            }
            .padding(14)
            Divider()
            HSplitView {
                preview.frame(minWidth: 260, idealWidth: 370)
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(original.regions, id: \.lines.lowerBound) { region in
                                group(region)
                            }
                        }
                        .padding(14)
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                    .onAppear { if let focus { reader.scrollTo(focus, anchor: .center) } }
                    .onChange(of: focus) { _, line in
                        if let line { reader.scrollTo(line, anchor: .center) }
                    }
                }
                .frame(minWidth: 300)
            }
            WindowActionBar {
                Toggle("Include layout hints", isOn: $include)
                    .toggleStyle(.checkbox)
                    .help("Include positions, line references and focus with the recognized text.")
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") {
                    selection = include ? original.focusing(on: focus) : nil
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
        .onMoveCommand { direction in
            switch direction {
            case .up: select(max(1, (focus ?? 2) - 1))
            case .down: select(min(lines.count, (focus ?? 0) + 1))
            default: break
            }
        }
        .frame(minWidth: 640, idealWidth: 780, minHeight: 360, idealHeight: 480)
    }

    private var preview: some View {
        Image(image, scale: 1, label: Text("Recognized regions"))
            .resizable()
            .accessibilityValue(focus.map { "Focused line \($0)" } ?? "No focus")
            .scaledToFit()
            .overlay {
                Canvas { context, size in
                    let scale = CGAffineTransform(scaleX: size.width, y: size.height)
                    for region in original.regions {
                        let outline = Path(region.frame.applying(scale).insetBy(dx: -2, dy: -2))
                        if contrast == .increased {
                            context.stroke(outline, with: .color(.white), lineWidth: 5)
                            context.stroke(outline, with: .color(.black), lineWidth: 2)
                        } else {
                            context.stroke(outline, with: .color(.accentColor.opacity(0.7)), lineWidth: 1)
                        }
                    }
                    if let focus, let frame = original.frame(of: focus) {
                        let target = Path(frame.applying(scale).insetBy(dx: -2, dy: -2))
                        context.fill(target, with: .color(.accentColor.opacity(0.22)))
                        context.stroke(target, with: .color(.accentColor), lineWidth: 2)
                    }
                }
                .allowsHitTesting(false)
            }
            .overlay {
                GeometryReader { proxy in
                    Color.clear.contentShape(Rectangle()).onTapGesture { point in
                        if let line = original.hitTest(point, in: proxy.size) { select(line) }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))
    }

    @ViewBuilder private func group(_ region: TextLayout.Region) -> some View {
        Text(region.label + " · " + region.position)
            .font(.callout.weight(.medium))
            .foregroundStyle(.secondary)
        if region.isTable {
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    ForEach(region.lines, id: \.self) { number in
                        if let value = text(at: number) {
                            GridRow {
                                lineButton(number, text: value, showText: false)
                                let cells = value.components(separatedBy: "\t")
                                ForEach(cells.indices, id: \.self) { column in
                                    Text(cells[column]).monospacedDigit().textSelection(.enabled)
                                        .foregroundStyle(number == focus ? Color.accentColor : Color.primary)
                                }
                            }
                            .id(number)
                        }
                    }
                }
            }
        } else {
            ForEach(region.lines, id: \.self) { number in
                if let value = text(at: number) {
                    lineButton(number, text: value, showText: true).id(number)
                }
            }
        }
        Divider()
    }

    private func text(at number: Int) -> String? {
        lines.indices.contains(number - 1) ? lines[number - 1] : nil
    }

    private func lineButton(_ number: Int, text: String, showText: Bool) -> some View {
        Button { select(number) } label: {
            HStack(alignment: .firstTextBaseline) {
                Text(String(number)).monospacedDigit()
                    .frame(minWidth: 26, alignment: .trailing)
                    .foregroundStyle(number == focus ? Color.white : Color.accentColor)
                    .padding(.vertical, 2).padding(.horizontal, 4)
                    .background(number == focus ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                if showText {
                    Text(text).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Line \(number), \(text)")
        .accessibilityAddTraits(number == focus ? .isSelected : [])
        .help("Focus on line \(number)")
    }

    private func select(_ line: Int) {
        focus = line
        include = true
    }
}
