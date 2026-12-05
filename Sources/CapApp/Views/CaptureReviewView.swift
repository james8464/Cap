import SwiftUI

struct CaptureReviewView: View {
    @Bindable var model: WorkspaceModel
    let draft: CaptureDraft
    let reselectCapture: () -> Void

    @State private var cropping = false
    @State private var choicesExpanded = true
    @FocusState private var editingText: Bool

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    captureContent(sideBySide: proxy.size.width >= 620)
                        .workArea()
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
                    .disabled(cropping || !model.reviewHasQuestion)
                    .accessibilityIdentifier("capture.review.submit")
            }
        }
        .onExitCommand {
            if cropping { cropping = false }
            else { model.cancel() }
        }
    }

    private func captureContent(sideBySide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Review Capture")
                .font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if draft.mayBeClipped {
                Label("Part of the question may be outside the capture.", systemImage: "viewfinder")
                    .foregroundStyle(.secondary)
            }
            if let image = model.currentImage {
                if sideBySide {
                    HStack(alignment: .top, spacing: 22) {
                        preview(image).frame(width: 266, alignment: .leading)
                        recognizedText
                    }
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        preview(image)
                        recognizedText
                    }
                }
            } else {
                recognizedText
            }
            if let notice = model.feedbackNotice {
                Text(notice).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func preview(_ image: CGImage) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Image").font(.headline).accessibilityAddTraits(.isHeader)
            CropPreview(image: image, cropping: $cropping, crop: model.cropCapture)
                .id(ObjectIdentifier(image))
            if draft.sendsImage {
                Toggle("Include screenshot", isOn: $model.reviewIncludesImage)
            }
        }
    }

    private var recognizedText: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Recognized Text").font(.headline).accessibilityAddTraits(.isHeader)
            TextEditor(text: $model.reviewText)
                .font(.body)
                .frame(minHeight: 142, idealHeight: 162)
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
            if !draft.input.choices.isEmpty {
                if !model.reviewHasQuestion {
                    Text("Add the question so Cap can choose from these options.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                DisclosureGroup("Dropdown Choices", isExpanded: $choicesExpanded) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(draft.input.choices.enumerated()), id: \.offset) { index, choice in
                            Text("\(index + 1). \(choice)").textSelection(.enabled)
                        }
                    }
                    .padding(.top, 8)
                }
            }
            if draft.requiresRemoteApproval, let endpoint = draft.endpoint {
                Divider()
                let host = (try? endpoint.validatedURL().host) ?? endpoint.address
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Send to \(endpoint.name)").fontWeight(.medium)
                        Text(host).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                } icon: {
                    Image(systemName: "network").foregroundStyle(.secondary)
                }
                .font(.callout)
            }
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
            .frame(width: min(246, 190 * CGFloat(image.width) / CGFloat(image.height)))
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
                            .drawingGroup()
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
            .frame(width: 266)
            .frame(minHeight: 156)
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
            Button("Crop Image…") {
                selection = .zero
                cropping = true
            }
        }
    }

    private func normalized(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(max(point.x / max(size.width, 1), 0), 1),
                y: min(max(point.y / max(size.height, 1), 0), 1))
    }
}
