import SwiftUI

struct CaptureReviewView: View {
    @Bindable var model: WorkspaceModel
    let draft: CaptureDraft
    let reselectCapture: () -> Void

    @State private var cropping = false
    @State private var choicesExpanded = true
    @State private var contextExpanded = true
    @FocusState private var editingText: Bool

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    captureContent(width: max(40, min(920, proxy.size.width - 56)))
                        .workArea(maxWidth: 920)
                }
            }
            WindowActionBar {
                if draft.source == .screen {
                    Button(draft.mayBeClipped ? "Select a Larger Area…" : "Select Another Area…", action: reselectCapture)
                        .disabled(cropping)
                }
                Spacer()
                Button("Cancel", role: .cancel, action: model.cancel)
                    .disabled(cropping)
                    .keyboardShortcut(.cancelAction)
                Button(draft.requiresRemoteApproval ? "Send & Answer" : "Answer Capture", action: model.answerReviewedCapture)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help("Answer this capture (⌘Return)")
                    .disabled(cropping || !model.reviewHasQuestion)
                    .accessibilityIdentifier("capture.review.submit")
            }
        }
        .onExitCommand {
            if cropping { cropping = false }
            else { model.cancel() }
        }
    }

    private func captureContent(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Review Capture")
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                destination
            }
            if draft.mayBeClipped {
                Label("Part of the question may be outside the capture.", systemImage: "viewfinder")
                    .foregroundStyle(.secondary)
            }
            if let notice = model.feedbackNotice {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let image = model.currentImage, width >= 570, !cropping {
                HStack(alignment: .top, spacing: 22) {
                    preview(image, width: floor(width * 0.43))
                    recognizedText
                }
            } else {
                if let image = model.currentImage { preview(image, width: width) }
                if !cropping { recognizedText }
            }
            if !cropping { appContent }
        }
    }

    @ViewBuilder private var destination: some View {
        if draft.requiresRemoteApproval, let endpoint = draft.endpoint {
            let host = (try? endpoint.validatedURL().host) ?? endpoint.address
            Label("Send to \(endpoint.name) · \(host)", systemImage: "network")
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .accessibilityIdentifier("capture.review.destination")
        } else {
            Label("On this Mac · " + (draft.endpoint?.name ?? model.selectedModel?.name ?? "Ollama"), systemImage: "desktopcomputer")
                .foregroundStyle(.secondary)
        }
    }

    private func preview(_ image: CGImage, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(cropping ? "Crop Image" : "Image").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(image.width) × \(image.height) px").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            CropPreview(image: image, width: width, cropping: $cropping, crop: model.cropCapture)
                .id(ObjectIdentifier(image))
            if !cropping {
                if draft.sendsImage {
                    Toggle("Include image", isOn: $model.reviewIncludesImage)
                        .accessibilityIdentifier("capture.review.image")
                } else {
                    Label("Image excluded", systemImage: "photo.badge.minus")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else if !draft.input.screenContext.isEmpty || !draft.input.choices.isEmpty {
                Text("Cropping removes app details and dropdown choices.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private var recognizedText: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recognized Text").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if model.reviewText != draft.input.text {
                    Button("Revert", systemImage: "arrow.uturn.backward") { model.reviewText = draft.input.text }
                        .buttonStyle(.link)
                        .help("Restore original text")
                }
            }
            TextEditor(text: $model.reviewText)
                .font(.body)
                .frame(minHeight: 158, idealHeight: 180)
                .padding(6)
                .scrollContentBackground(.hidden)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(editingText ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator))
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topLeading) {
                    if model.reviewText.isEmpty {
                        Text("Enter or correct the question")
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Recognized Text")
                .accessibilityIdentifier("capture.review.text")
                .focused($editingText)
            TextField("Additional instructions (optional)", text: $model.reviewHint, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("capture.review.instructions")
        }
    }

    @ViewBuilder private var appContent: some View {
        if !draft.input.screenContext.isEmpty {
            Divider()
            DisclosureGroup(isExpanded: $contextExpanded) {
                Text(draft.input.screenContext)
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
    let width: CGFloat
    @Binding var cropping: Bool
    let crop: (CGRect) -> Void
    @State private var selection: CGRect = .zero

    var body: some View {
        Image(image, scale: 1, label: Text("Captured question"))
            .resizable()
            .scaledToFit()
            .frame(width: min(width - 20, (cropping ? 410 : 190) * CGFloat(image.width) / CGFloat(image.height)))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.separator).allowsHitTesting(false) }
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
            .padding(10)
            .frame(width: width)
            .frame(minHeight: 178)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
        if cropping {
            HStack {
                Button("Apply Crop") {
                    let rect = selection
                    cropping = false
                    crop(rect)
                }
                    .disabled(selection.width * CGFloat(image.width) < 12 || selection.height * CGFloat(image.height) < 12)
                Button("Cancel Crop") { cropping = false }
                    .keyboardShortcut(.cancelAction)
            }
            let width = Int(selection.width * CGFloat(image.width))
            let height = Int(selection.height * CGFloat(image.height))
            Text(selection.isEmpty ? "Drag over the part you want to keep." : "\(width) × \(height) px")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        } else {
            HStack {
                Button("Crop Image…", systemImage: "crop") {
                    selection = .zero
                    cropping = true
                }
                ImageInspectionButton(image: image)
            }
        }
    }

    private func normalized(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(max(point.x / max(size.width, 1), 0), 1),
                y: min(max(point.y / max(size.height, 1), 0), 1))
    }
}
