import SwiftUI

struct ImageInspectionButton: View {
    let image: CGImage
    @State private var inspecting = false

    var body: some View {
        Button("Zoom…", systemImage: "plus.magnifyingglass") { inspecting = true }
            .help("Inspect the image at full resolution")
            .sheet(isPresented: $inspecting) {
                ImageInspector(image: image)
            }
    }
}

private struct ImageInspector: View {
    let image: CGImage
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat?
    @GestureState private var pinch: CGFloat = 1

    private static let viewport = CGSize(width: 720, height: 460)
    private static let maximum: CGFloat = 8

    // 100% maps each image pixel to one display pixel, including on Retina.
    private var fit: CGFloat {
        min(1, Self.viewport.width * displayScale / CGFloat(image.width),
            Self.viewport.height * displayScale / CGFloat(image.height))
    }

    private func clamped(_ scale: CGFloat) -> CGFloat {
        min(max(scale, fit), Self.maximum)
    }

    var body: some View {
        let scale = clamped((zoom ?? fit) * pinch)
        VStack(spacing: 0) {
            ScrollView([.horizontal, .vertical]) {
                Image(image, scale: displayScale, label: Text("Source image"))
                    .resizable()
                    .frame(width: CGFloat(image.width) * scale / displayScale,
                           height: CGFloat(image.height) * scale / displayScale)
                    .frame(minWidth: Self.viewport.width, minHeight: Self.viewport.height)
            }
            .defaultScrollAnchor(.center)
            .frame(width: Self.viewport.width, height: Self.viewport.height)
            .gesture(MagnifyGesture()
                .updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { zoom = clamped((zoom ?? fit) * $0.magnification) })
            WindowActionBar {
                Text("\(image.width) × \(image.height) px")
                    .foregroundStyle(.secondary)
                    .font(.callout.monospacedDigit())
                Spacer()
                Button("Fit") { zoom = nil }
                    .keyboardShortcut("0")
                    .help("Fit to Window (⌘0)")
                Button("Actual Size") { zoom = 1 }
                    .keyboardShortcut("1")
                    .help("Actual Size (⌘1)")
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { zoom = clamped(scale / 1.5) }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut("-")
                    .disabled(scale <= fit)
                    .help("Zoom Out (⌘−)")
                Text(Double(scale).formatted(.percent.precision(.fractionLength(0))))
                    .font(.callout.monospacedDigit())
                    .frame(width: 48)
                Button("Zoom In", systemImage: "plus.magnifyingglass") { zoom = clamped(scale * 1.5) }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut("=")
                    .disabled(scale >= Self.maximum)
                    .help("Zoom In (⌘=)")
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: Self.viewport.width)
        .onExitCommand { dismiss() }
    }
}
