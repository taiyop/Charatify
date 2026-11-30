import SwiftUI
import CharacterMediaKit

struct CharacterCropPreview: View {
    let image: NSImage?
    let size: Double
    var videoURL: URL? = nil
    @Binding var appearance: CharacterAppearance
    var showsHint = false
    @State private var lastTranslation = CGSize.zero
    @GestureState private var isDragging = false
    @State private var lastMagnification: CGFloat = 1
    @GestureState private var isMagnifying = false
    private let gestureHint: LocalizedStringKey = "スクロール・ピンチで倍率調整\nドラッグで移動"

    var body: some View {
        let preview = CharacterView(image: image, size: size, videoURL: videoURL, appearance: appearance)
        Group {
            if let image, appearance.fillsFrame {
                let frame = appearance.frame(source: image.size, size: size)
                let overflow = appearance.filledMediaOverflow(source: image.size, frame: frame)
                VStack(spacing: 6) {
                    interactivePreview(preview, overflow: overflow)
                    if showsHint {
                        Text(gestureHint).multilineTextAlignment(.center)
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else { preview }
        }
        .onChange(of: isDragging) { _, dragging in
            if !dragging { lastTranslation = .zero }
        }
        .onChange(of: isMagnifying) { _, magnifying in
            if !magnifying { lastMagnification = 1 }
        }
    }

    @ViewBuilder private func interactivePreview(_ preview: CharacterView, overflow: CGSize) -> some View {
        let canDrag = overflow != .zero
        let interactive = preview
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isDragging) { _, dragging, _ in dragging = true }
                .onChanged { value in
                    let translation = value.translation
                    let movement = CGSize(width: translation.width - lastTranslation.width,
                                          height: translation.height - lastTranslation.height)
                    lastTranslation = translation
                    let position = appearance.cropPosition(afterDragging: movement, within: overflow)
                    if position != appearance.cropPosition { appearance.cropPosition = position }
                }
                .onEnded { _ in lastTranslation = .zero })
            .simultaneousGesture(MagnifyGesture()
                .updating($isMagnifying) { _, magnifying, _ in magnifying = true }
                .onChanged { value in
                    zoom(by: Double(value.magnification / lastMagnification))
                    lastMagnification = value.magnification
                }
                .onEnded { _ in lastMagnification = 1 })
            .overlay {
                CropScrollArea { delta, precise in
                    let steps = Double(delta) / (precise ? 180 : 12)
                    zoom(by: exp2(min(2, max(-2, steps))))
                }
                .padding(3)
                .accessibilityHidden(true)
            }
            .help(gestureHint)
        if #available(macOS 15.0, *) {
            interactive.pointerStyle(canDrag ? (isDragging ? .grabActive : .grabIdle) : nil)
        } else {
            interactive
        }
    }

    private func zoom(by factor: Double) {
        var updated = appearance
        updated.cropZoom *= factor
        if updated.cropZoom != appearance.cropZoom { appearance = updated }
    }
}

private struct CropScrollArea: NSViewRepresentable {
    let onScroll: (CGFloat, Bool) -> Void

    func makeNSView(context: Context) -> ScrollView { ScrollView() }
    func updateNSView(_ view: ScrollView, context: Context) { view.onScroll = onScroll }

    final class ScrollView: NSView {
        var onScroll: ((CGFloat, Bool) -> Void)?
        private var monitor: Any?

        // Leave mouse and pinch gestures with the SwiftUI preview.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      !self.isHiddenOrHasHiddenAncestor,
                      self.bounds.intersection(self.visibleRect).contains(self.convert(event.locationInWindow, from: nil)),
                      abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return event }
                if event.momentumPhase.isEmpty {
                    self.onScroll?(event.scrollingDeltaY, event.hasPreciseScrollingDeltas)
                }
                return nil
            }
        }

        private func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
