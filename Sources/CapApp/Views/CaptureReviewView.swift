import SwiftUI

struct CaptureReviewView: View {
    @Bindable var model: WorkspaceModel
    let draft: CaptureDraft
    let reselectCapture: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review Capture").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if draft.requiresRemoteApproval, let endpoint = draft.endpoint {
                let host = (try? endpoint.validatedURL().host) ?? endpoint.address
                Text("Send the selected contents to \(endpoint.name) (\(host)).")
                    .foregroundStyle(.secondary)
            }
            if draft.mayBeClipped {
                Label("Part of the question may be outside the capture.", systemImage: "viewfinder")
            }
            if let image = model.currentImage {
                CropPreview(image: image, crop: model.cropCapture)
                    .id(ObjectIdentifier(image))
            }
            TextField("Recognized text", text: $model.reviewText, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(4...9)
                .accessibilityIdentifier("capture.review.text")
            if !draft.input.choices.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dropdown Choices").font(.headline)
                    ForEach(Array(draft.input.choices.enumerated()), id: \.offset) { index, choice in
                        Text("\(index + 1). \(choice)").textSelection(.enabled)
                    }
                }
            }
            if draft.sendsImage {
                Toggle("Include screenshot", isOn: $model.reviewIncludesImage)
            }
            if let notice = model.feedbackNotice {
                Text(notice).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if draft.source == .screen {
                    Button(draft.mayBeClipped ? "Select a Larger Area…" : "Select Another Area…", action: reselectCapture)
                }
                Spacer()
                Button("Cancel", role: .cancel, action: model.cancel)
                    .keyboardShortcut(.cancelAction)
                Button(draft.requiresRemoteApproval ? "Send & Answer" : "Answer Capture", action: model.answerReviewedCapture)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.reviewedQuestion?.hasInput(includesImage: draft.sendsImage) != true)
                    .accessibilityIdentifier("capture.review.submit")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CropPreview: View {
    let image: CGImage
    let crop: (CGRect) -> Void
    @State private var selection: CGRect = .zero
    @State private var cropping = false

    var body: some View {
        Image(image, scale: 1, label: Text("Captured question"))
            .resizable()
            .scaledToFit()
            .frame(width: min(440, 220 * CGFloat(image.width) / CGFloat(image.height)))
            .overlay {
                if cropping {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(.black.opacity(0.18))
                            .overlay(alignment: .topLeading) {
                                Rectangle()
                                    .strokeBorder(.white, lineWidth: 2)
                                    .shadow(radius: 2)
                                    .frame(width: selection.width * proxy.size.width,
                                           height: selection.height * proxy.size.height)
                                    .offset(x: selection.minX * proxy.size.width, y: selection.minY * proxy.size.height)
                            }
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
        if cropping {
            HStack {
                Button("Apply Crop") { crop(selection) }
                    .disabled(selection.width * CGFloat(image.width) < 12 || selection.height * CGFloat(image.height) < 12)
                Button("Cancel Crop") { cropping = false; selection = .zero }
                Text("Drag to select the area to keep.").font(.callout).foregroundStyle(.secondary)
            }
        } else {
            Button("Crop Image…") { cropping = true }
        }
    }

    private func normalized(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(max(point.x / max(size.width, 1), 0), 1),
                y: min(max(point.y / max(size.height, 1), 0), 1))
    }
}
