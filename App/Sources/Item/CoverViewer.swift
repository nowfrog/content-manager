import SwiftUI
import UIKit

/// A cover full screen on black, as in Photos: it zooms out of the cover in the detail (the
/// presenter's zoom transition) and back into it. No buttons and no status bar: a single tap
/// closes it, as does a swipe down, which the cover follows while shrinking. Pinch or double tap
/// to zoom; while zoomed in, a pan moves around the image instead of closing.
struct CoverViewer: View {
    let fileName: String
    let title: String

    @State private var image: UIImage?
    @State private var failed = false

    @Environment(\.dismiss) private var dismiss

    init(fileName: String, title: String) {
        self.fileName = fileName
        self.title = title
        // The detail has decoded this very image: the zoom opens on it, not on a spinner.
        _image = State(initialValue: CoverImage.cachedImage(fileName: fileName, thumbnail: false))
    }

    var body: some View {
        Group {
            if let image {
                ZoomableImage(image: image, label: title) { dismiss() }
            } else {
                // Also closed by a tap while there is no image to show.
                ZStack {
                    Color.black
                    if failed {
                        ContentUnavailableView("Cover Unavailable", systemImage: "photo")
                    } else {
                        ProgressView()
                    }
                }
                .contentShape(.rect)
                .onTapGesture { dismiss() }
                .accessibilityAction(named: "Close") { dismiss() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        // A container, so that its identifier does not replace those inside it.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cover.viewer")
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        // The viewer draws its own black, which the swipe down fades to show the detail.
        .presentationBackground(.clear)
        // The zoom transition's own swipe and pinch cannot tell a zoomed image from a fitted
        // one, so they would fight panning around it; the viewer has its own swipe instead.
        .interactiveDismissDisabled()
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func load() async {
        guard image == nil else { return }
        guard let url = CoverStore.shared.url(for: fileName, thumbnail: false) else {
            failed = true
            return
        }
        image = await Task.detached(priority: .userInitiated) {
            CoverLoader.load(url, maxPixelSize: CoverStore.maxPixelSize)
        }.value
        failed = image == nil
    }
}

/// SwiftUI has no zooming scroll view, so this one is UIKit's, with the gestures of Photos.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let label: String
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> CoverCanvas {
        let canvas = CoverCanvas(image: image)
        let coordinator = context.coordinator
        coordinator.canvas = canvas
        canvas.scrollView.delegate = coordinator
        canvas.imageView.accessibilityLabel = label

        let doubleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        let singleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped))
        // A single tap waits to be sure it is not the first of two.
        singleTap.require(toFail: doubleTap)
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.panned(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = coordinator
        coordinator.dismissPan = pan
        // While zoomed in the pan fails at once, and the scroll view moves the image.
        canvas.scrollView.panGestureRecognizer.require(toFail: pan)
        for recognizer in [doubleTap, singleTap, pan] { canvas.addGestureRecognizer(recognizer) }

        canvas.imageView.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Close") { [weak coordinator] _ in
                coordinator?.onClose()
                return true
            },
        ]
        canvas.onEscape = { [weak coordinator] in coordinator?.onClose() }
        return canvas
    }

    func updateUIView(_ canvas: CoverCanvas, context: Context) {
        context.coordinator.onClose = onClose
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        weak var canvas: CoverCanvas?
        weak var dismissPan: UIPanGestureRecognizer?
        var onClose: () -> Void = {}
        private var isClosing = false

        static let doubleTapScale: CGFloat = 2.5

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            canvas?.imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            canvas?.centerImage()
        }

        /// A pinch that starts during a swipe down takes over from it. The pan lets the pinch
        /// begin (`shouldRecognizeSimultaneouslyWith`), and is then cancelled here.
        func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
            cancelDismissPan()
        }

        /// Only the pan has this delegate: it closes the viewer only at the fitted size, only
        /// downwards, and never while a pinch is under way or two fingers are down.
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let canvas else { return false }
            guard canvas.isFitted, !isPinching else { return false }
            let velocity = pan.velocity(in: canvas)
            return velocity.y > 0 && abs(velocity.y) > abs(velocity.x)
        }

        /// A pinch has begun, or two fingers are on the image: the one-finger pan ignores the
        /// second, so it has to be told.
        private var isPinching: Bool {
            guard let pinch = canvas?.scrollView.pinchGestureRecognizer else { return false }
            return pinch.state == .began || pinch.state == .changed || pinch.numberOfTouches > 1
        }

        /// Stops a swipe down in progress, and brings the image back.
        private func cancelDismissPan() {
            guard let pan = dismissPan, pan.state == .began || pan.state == .changed else { return }
            pan.isEnabled = false
            pan.isEnabled = true
            canvas?.settle()
        }

        /// Only the pan has this delegate: a second finger down during the swipe can still begin
        /// the scroll view's pinch, as in Photos.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other === canvas?.scrollView.pinchGestureRecognizer
        }

        @objc func tapped() {
            close()
        }

        /// Toggles the fitted size and 2.5× around the tapped point.
        @objc func doubleTapped(_ recognizer: UITapGestureRecognizer) {
            guard let canvas else { return }
            let scrollView = canvas.scrollView
            if !canvas.isFitted {
                scrollView.setZoomScale(scrollView.minimumZoomScale, animated: true)
                return
            }
            let point = recognizer.location(in: canvas.imageView)
            let size = CGSize(width: scrollView.bounds.width / Self.doubleTapScale,
                              height: scrollView.bounds.height / Self.doubleTapScale)
            let rect = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                              width: size.width, height: size.height)
            scrollView.zoom(to: rect, animated: true)
        }

        /// The cover follows the finger and shrinks; far or fast enough, it closes.
        @objc func panned(_ recognizer: UIPanGestureRecognizer) {
            guard let canvas else { return }
            let translation = recognizer.translation(in: canvas)
            // A second finger turns the swipe into a pinch, which never closes the viewer.
            if isPinching {
                cancelDismissPan()
                canvas.settle()
                return
            }
            switch recognizer.state {
            case .began, .changed:
                canvas.follow(translation)
            case .ended:
                let velocity = recognizer.velocity(in: canvas)
                // Where a flick would carry it, and never when it ends moving back up.
                let projected = translation.y + velocity.y * 0.2
                if velocity.y >= 0 && projected > 120 {
                    canvas.returnToPlace()
                    close()
                } else {
                    canvas.settle()
                }
            case .cancelled, .failed:
                canvas.settle()
            default:
                break
            }
        }

        private func close() {
            guard !isClosing else { return }
            isClosing = true
            onClose()
        }
    }
}

/// Black, with the zooming scroll view on it; the swipe down moves the scroll view as a whole.
private final class CoverCanvas: UIView {
    let scrollView: ZoomingScrollView
    var imageView: UIImageView { scrollView.imageView }
    var onEscape: () -> Void = {}

    init(image: UIImage) {
        scrollView = ZoomingScrollView(image: image)
        super.init(frame: .zero)
        backgroundColor = .black
        scrollView.frame = bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(scrollView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var isFitted: Bool {
        scrollView.zoomScale <= scrollView.minimumZoomScale + 0.01
    }

    func centerImage() {
        scrollView.centerImage()
    }

    /// Moves with the finger and shrinks, while the black fades, as in Photos.
    func follow(_ translation: CGPoint) {
        let progress = min(max(translation.y, 0) / max(bounds.height, 1), 1)
        let scale = 1 - 0.45 * progress
        scrollView.transform = CGAffineTransform(translationX: translation.x, y: translation.y)
            .scaledBy(x: scale, y: scale)
        backgroundColor = UIColor.black.withAlphaComponent(1 - min(progress * 2.5, 1))
    }

    /// Back to full size and black, as a swipe that did not go far enough.
    func settle() {
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) {
            self.scrollView.transform = .identity
            self.backgroundColor = .black
        }
    }

    /// The image back in the middle while the zoom transition shrinks the viewer into the cover,
    /// so that it lands on the cover's spot; the black stays as faded as it is.
    func returnToPlace() {
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.scrollView.transform = .identity
        }
    }

    /// VoiceOver's two-finger scrub closes it.
    override func accessibilityPerformEscape() -> Bool {
        onEscape()
        return true
    }
}

/// Holds the image at the size that fits, centered, and zooms it up to four times that.
private final class ZoomingScrollView: UIScrollView {
    let imageView: UIImageView
    private var laidOutSize = CGSize.zero

    init(image: UIImage) {
        imageView = UIImageView(image: image)
        super.init(frame: .zero)
        maximumZoomScale = 4
        contentInsetAdjustmentBehavior = .never
        backgroundColor = .clear
        // The cover is not to be blurred or dimmed at the screen's edges.
        topEdgeEffect.isHidden = true
        bottomEdgeEffect.isHidden = true
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        imageView.isAccessibilityElement = true
        imageView.accessibilityTraits = .image
        imageView.accessibilityIdentifier = "cover.viewer.image"
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Also called while scrolling and zooming; only a new size needs the image fitted again.
        guard bounds.size != laidOutSize, let size = imageView.image?.size,
              size.width > 0, size.height > 0 else { return }
        laidOutSize = bounds.size
        zoomScale = 1
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        imageView.frame = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        contentSize = imageView.frame.size
        centerImage()
    }

    func centerImage() {
        let x = max((bounds.width - contentSize.width) / 2, 0)
        let y = max((bounds.height - contentSize.height) / 2, 0)
        contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }
}
