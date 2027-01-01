import SwiftUI

struct CaptureReviewView: View {
    @Bindable var model: WorkspaceModel
    let draft: CaptureDraft
    let reselectCapture: () -> Void

    @State private var cropping = false
    @State private var inspectingLayout = false
    @State private var choicesExpanded = false
    @State private var contextExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            if cropping, let image = model.currentImage {
                preview(image)
            } else {
                HSplitView {
                    VStack(spacing: 0) {
                        if let image = model.currentImage {
                            preview(image)
                        } else {
                            sourceOptions
                            Spacer()
                        }
                    }
                    .frame(minWidth: 226, idealWidth: 365)
                    editor.frame(minWidth: 270)
                }
                WindowActionBar {
                    if draft.source == .screen {
                        Button("Select Again…", action: reselectCapture)
                    }
                    Spacer()
                    Button("Cancel", role: .cancel, action: model.cancel)
                        .keyboardShortcut(.cancelAction)
                    Button(draft.requiresRemoteApproval ? "Send & Answer" : "Answer", action: model.answerReviewedCapture)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("Answer this capture (⌘Return)")
                        .disabled(!model.reviewHasQuestion)
                        .accessibilityIdentifier("capture.review.submit")
                }
            }
        }
    }

    private func preview(_ image: CGImage) -> some View {
        VStack(spacing: 0) {
            if cropping && (!draft.input.screenContext.isEmpty || !draft.input.choices.isEmpty) {
                Text("Cropping removes app details and dropdown choices.")
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)
            }
            CropPreview(image: image, cropping: $cropping, crop: model.cropCapture)
                .id(ObjectIdentifier(image))
            if !cropping {
                Divider()
                sourceOptions.background(.bar)
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private var sourceOptions: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                if draft.mayBeClipped {
                    Text("Part of the question may be outside the capture.")
                }
                if let stats = model.readingStats, stats.lines > 0, model.reviewText == draft.input.text {
                    Label(stats.weak == 0 ? "No low-confidence lines flagged" : "Uncertain lines: \(stats.weak)",
                          systemImage: stats.weak == 0 ? "text.viewfinder" : "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let notice = model.feedbackNotice {
                    Text(notice).foregroundStyle(.secondary)
                }
                if draft.sendsImage {
                    Toggle("Include image", isOn: $model.reviewIncludesImage)
                        .accessibilityIdentifier("capture.review.image")
                } else {
                    Text("Image excluded").foregroundStyle(.secondary)
                }
                appContent
            }
            .toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 164)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var editor: some View {
        VStack(spacing: 0) {
            destination
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            Divider()
            HStack {
                Text("Recognized Text").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if model.reviewText != draft.input.text {
                    Button("Revert") { model.reviewText = draft.input.text }
                        .buttonStyle(.link)
                        .help("Restore original text")
                } else if let original = draft.input.layout, let image = model.currentImage {
                    Button(layoutLabel) { inspectingLayout = true }
                        .buttonStyle(.link)
                        .keyboardShortcut("l", modifiers: [.command, .shift])
                        .help("Inspect reading order, tables and focus (⇧⌘L)")
                        .accessibilityIdentifier("capture.review.layout")
                        .sheet(isPresented: $inspectingLayout) {
                            LayoutInspector(image: image, text: draft.input.text, original: original,
                                            selection: $model.reviewLayout)
                        }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            QuestionEditor(text: $model.reviewText, placeholder: "Enter or correct the question")
                .accessibilityLabel("Recognized Text")
                .accessibilityIdentifier("capture.review.text")
                .frame(minHeight: 74)
            Divider()
            InstructionsField(text: $model.reviewHint)
                .accessibilityIdentifier("capture.review.instructions")
                .padding(.horizontal, 18)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var layoutLabel: String {
        guard let layout = model.reviewLayout else { return "Layout Off…" }
        if let line = layout.focusLine { return "Focus · L\(line)…" }
        if layout.regions.contains(where: \.isTable) { return "Tables…" }
        return "Layout…"
    }

    @ViewBuilder private var destination: some View {
        if draft.requiresRemoteApproval, let endpoint = draft.endpoint {
            let host = (try? endpoint.validatedURL().host) ?? endpoint.address
            Label("Send to \(host)", systemImage: "network")
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(endpoint.name + " — " + host)
                .accessibilityIdentifier("capture.review.destination")
        } else {
            Text("On this Mac · " + (draft.endpoint?.name ?? model.selectedModel?.name ?? "Ollama"))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    @ViewBuilder private var appContent: some View {
        if !draft.input.screenContext.isEmpty {
            Divider()
            DisclosureGroup(isExpanded: $contextExpanded) {
                Text(draft.contextForReview(text: model.reviewText, layout: model.reviewLayout))
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                    .foregroundStyle(model.reviewIncludesContext ? .primary : .secondary)
            } label: {
                Toggle("Include app details", isOn: $model.reviewIncludesContext)
                    .accessibilityIdentifier("capture.review.context")
            }
        }
        if !draft.input.choices.isEmpty {
            Divider()
            DisclosureGroup(isExpanded: $choicesExpanded) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(draft.input.choices.enumerated()), id: \.offset) { index, choice in
                        Text("\(index + 1). \(choice)").textSelection(.enabled)
                    }
                }
                .foregroundStyle(model.reviewIncludesChoices ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            } label: {
                Toggle("Include dropdown choices", isOn: $model.reviewIncludesChoices)
                    .accessibilityIdentifier("capture.review.choices")
            }
        }
        if !model.reviewHasQuestion {
            Text("Enter a question or include a source to continue.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct CropPreview: View {
    let image: CGImage
    @Binding var cropping: Bool
    let crop: (CGRect) -> Void
    @State private var selection: CGRect = .zero

    var body: some View {
        Image(image, scale: 1, label: Text("Captured question"))
            .resizable()
            .scaledToFit()
            .shadow(color: .black.opacity(0.14), radius: 3, y: 1)
            .overlay {
                if cropping {
                    GeometryReader { proxy in
                        let bounds = CGRect(origin: .zero, size: proxy.size)
                        let area = CGRect(x: selection.minX * bounds.width, y: selection.minY * bounds.height,
                                          width: selection.width * bounds.width, height: selection.height * bounds.height)
                        Path { path in
                            path.addRect(bounds)
                            if !area.isEmpty { path.addRect(area) }
                        }
                            .fill(.black.opacity(0.46), style: FillStyle(eoFill: true))
                            .overlay(alignment: .topLeading) {
                                Rectangle()
                                    .strokeBorder(.white, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                    .shadow(color: .black, radius: 1)
                                    .frame(width: area.width, height: area.height)
                                    .offset(x: area.minX, y: area.minY)
                            }
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 3).onChanged { drag in
                                let start = normalized(drag.startLocation, in: proxy.size)
                                let end = normalized(drag.location, in: proxy.size)
                                selection = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                                                   width: abs(start.x - end.x), height: abs(start.y - end.y))
                            })
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        if cropping {
            WindowActionBar {
                let width = Int(selection.width * CGFloat(image.width))
                let height = Int(selection.height * CGFloat(image.height))
                Text(selection.isEmpty ? "Drag over the part you want to keep." : "\(width) × \(height) px")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel Crop") { cropping = false }
                    .keyboardShortcut(.cancelAction)
                Button("Apply Crop") {
                    let rect = selection
                    cropping = false
                    crop(rect)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(width < 12 || height < 12)
            }
        } else {
            HStack(spacing: 12) {
                Text("\(image.width) × \(image.height) px")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Crop…", systemImage: "crop") { cropping = true }
                    .help("Crop Image")
                ImageInspectionButton(image: image)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(12)
        }
    }

    private func normalized(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(max(point.x / max(size.width, 1), 0), 1),
                y: min(max(point.y / max(size.height, 1), 0), 1))
    }
}
