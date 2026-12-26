import SwiftUI
import UIKit

/// A cover full screen on black: the whole image, pinch to zoom, closed by the button or a swipe down.
struct CoverViewer: View {
    let fileName: String
    let title: String

    @State private var image: UIImage?
    @State private var failed = false

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Group {
                if let image {
                    ZoomableImage(image: image, label: title) { dismiss() }
                } else if failed {
                    ContentUnavailableView("Cover Unavailable", systemImage: "photo")
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()

            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.title3)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .padding()
                .accessibilityIdentifier("cover.viewer.close")
        }
        // A container, so that its identifier does not replace those inside it.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cover.viewer")
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func load() async {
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

/// SwiftUI has no zooming scroll view, so this one is UIKit's.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let label: String
    let onSwipeDown: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ZoomingScrollView {
        let scrollView = ZoomingScrollView(image: image)
        context.coordinator.scrollView = scrollView
        scrollView.delegate = context.coordinator
        scrollView.imageView.accessibilityLabel = label
        let swipe = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.swipedDown))
        swipe.direction = .down
        swipe.delegate = context.coordinator
        scrollView.addGestureRecognizer(swipe)
        return scrollView
    }

    func updateUIView(_ scrollView: ZoomingScrollView, context: Context) {
        context.coordinator.onSwipeDown = onSwipeDown
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        weak var scrollView: ZoomingScrollView?
        var onSwipeDown: () -> Void = {}

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            (scrollView as? ZoomingScrollView)?.imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            (scrollView as? ZoomingScrollView)?.centerImage()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        /// While zoomed in, a swipe moves around the image instead.
        @objc func swipedDown() {
            guard let scrollView, scrollView.zoomScale <= scrollView.minimumZoomScale + 0.01 else { return }
            onSwipeDown()
        }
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
        // The cover is not to be blurred or dimmed under the status bar.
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
