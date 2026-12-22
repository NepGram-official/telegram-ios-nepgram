import UIKit
import QuartzCore

/// NepGram's snowfall: a transparent, non-interactive emitter layer over the whole app, shown while the
/// `nepgram.snow` toggle is on. It never takes touches, so the UI under it works exactly as before.
public final class NepGramSnowOverlay {
    public static let shared = NepGramSnowOverlay()

    private var container: UIView?
    private weak var hostedWindow: UIWindow?
    private var displayedOn = false

    private init() {
    }

    /// Brings the overlay in line with the current toggle. Safe to call from anywhere on the main thread.
    public func sync() {
        let on = NepGramToggle.read(.snow)
        let work = { [weak self] in
            guard let self else { return }
            if on {
                self.show()
            } else {
                self.hide()
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    // MARK: - Private

    private func show() {
        guard let window = Self.hostWindow() else {
            return
        }
        if let container = self.container, self.hostedWindow === window, !self.displayedOn {
            container.isHidden = false
            self.displayedOn = true
            return
        }
        if self.container == nil || self.hostedWindow !== window {
            self.hide()
            let container = SnowContainerView(frame: window.bounds)
            container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.backgroundColor = .clear
            container.isUserInteractionEnabled = false
            window.addSubview(container)
            self.container = container
            self.hostedWindow = window
        }
        self.container?.isHidden = false
        self.displayedOn = true
    }

    private func hide() {
        self.displayedOn = false
        guard let container = self.container else {
            return
        }
        self.container = nil
        self.hostedWindow = nil
        container.removeFromSuperview()
    }

    private static func hostWindow() -> UIWindow? {
        var windows: [UIWindow] = []
        for scene in UIApplication.shared.connectedScenes {
            if let windowScene = scene as? UIWindowScene {
                windows.append(contentsOf: windowScene.windows)
            }
        }
        return windows.first(where: { $0.isKeyWindow }) ?? windows.first
    }
}

/// The falling flakes themselves: a `CAEmitterLayer` sized to the window, rebuilt on rotation.
private final class SnowContainerView: UIView {
    private let emitter = CAEmitterLayer()
    private static var flakeCGImage: CGImage?

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.isOpaque = false
        self.backgroundColor = .clear

        self.emitter.emitterShape = .line
        self.emitter.emitterMode = .outline
        self.emitter.renderMode = .backToFront
        self.emitter.masksToBounds = false
        // Anchor the particle clock to now so the first flakes don't all spawn at once.
        self.emitter.beginTime = CACurrentMediaTime()
        self.layer.addSublayer(self.emitter)
        self.updateEmitter()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.updateEmitter()
    }

    private func updateEmitter() {
        let bounds = self.bounds
        guard bounds.width > 1.0, bounds.height > 1.0 else {
            return
        }

        let cell = CAEmitterCell()
        cell.name = "nepgram.snow.flake"
        cell.contents = SnowContainerView.flakeImage()
        cell.birthRate = 7.0
        cell.lifetime = 12.0
        cell.velocity = 42.0
        cell.velocityRange = 26.0
        cell.yAcceleration = 16.0
        cell.xAcceleration = 0.0
        cell.spin = 0.4
        cell.spinRange = 1.6
        cell.scale = 0.30
        cell.scaleRange = 0.22
        cell.alphaSpeed = -0.045
        cell.color = UIColor(white: 1.0, alpha: 0.9).cgColor

        self.emitter.emitterCells = [cell]
        self.emitter.frame = CGRect(origin: .zero, size: bounds.size)
        self.emitter.emitterPosition = CGPoint(x: bounds.midX, y: -12.0)
        self.emitter.emitterSize = CGSize(width: bounds.width, height: 1.0)
    }

    /// A soft white dot, drawn once and shared by every flake.
    private static func flakeImage() -> CGImage? {
        if let cached = flakeCGImage {
            return cached
        }
        let side: CGFloat = 24.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let image = renderer.image { context in
            let cgContext = context.cgContext
            let center = CGPoint(x: side / 2.0, y: side / 2.0)
            let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0.0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) else {
                return
            }
            cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0.0, endCenter: center, endRadius: side / 2.0, options: [])
        }
        flakeCGImage = image.cgImage
        return image.cgImage
    }
}
