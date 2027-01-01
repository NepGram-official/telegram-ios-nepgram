import UIKit
import QuartzCore

/// NepGram's falling-particle effect. A transparent, non-interactive emitter that never takes touches.
///
/// Configurable from the NepGram settings screen (`nepgram.snow.*` keys):
///  * `snow`         – master on/off;
///  * `snowSpeed`    – fall speed multiplier (0.3 … 3.0), read live by the running overlay;
///  * `snowShape`    – what falls: "flake" (a real snowflake), "emoji", "photo";
///  * `snowEmoji`    – the emoji rendered into a particle when the shape is "emoji";
///  * `snowPhoto`    – a JPEG/PNG the user picked, rendered rotating when the shape is "photo".
///
/// When attached to a chat's wallpaper layer (`attach(behind:)`) the particles fall *between* the
/// wallpaper and the message bubbles, so text/photos/GIFs/videos draw on top and stay readable —
/// exactly the behaviour asked for (snow over the chat background, not over the content).
public final class NepGramSnowOverlay {
    public static let shared = NepGramSnowOverlay()

    public enum Shape: String {
        case flake
        case emoji
        case photo
    }

    private var container: SnowContainerView?
    private weak var hostedView: UIView?
    private var displayedOn = false

    private init() {
    }

    // MARK: - Settings

    public static var isOn: Bool {
        return readBool("nepgram.snow", default: false)
    }

    public static var speed: Double {
        let value = UserDefaults.standard.double(forKey: "nepgram.snowSpeed")
        return value == 0.0 ? 1.0 : min(max(value, 0.3), 3.0)
    }

    public static var shape: Shape {
        if let raw = UserDefaults.standard.string(forKey: "nepgram.snowShape"), let shape = Shape(rawValue: raw) {
            return shape
        }
        return .flake
    }

    public static var emoji: String {
        return UserDefaults.standard.string(forKey: "nepgram.snowEmoji") ?? "❄️"
    }

    /// How fast the particles spin: 0 = no rotation, 1 = the default tumble, 3 = fast.
    public static var rotation: Double {
        let value = UserDefaults.standard.double(forKey: "nepgram.snowRotation")
        if UserDefaults.standard.object(forKey: "nepgram.snowRotation") == nil {
            return 1.0
        }
        return min(max(value, 0.0), 3.0)
    }

    /// The user-picked falling photo, if any.
    public static var photo: UIImage? {
        guard let data = UserDefaults.standard.data(forKey: "nepgram.snowPhoto") else {
            return nil
        }
        return UIImage(data: data)
    }

    private static func readBool(_ key: String, default defaultValue: Bool) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: key) == nil {
            return defaultValue
        }
        return defaults.bool(forKey: key)
    }

    // MARK: - Lifecycle

    /// Brings the overlay in line with the current settings. Safe to call from anywhere on the main thread.
    public func sync() {
        let work = { [weak self] in
            guard let self else { return }
            if Self.isOn {
                self.show()
            } else {
                self.hide()
            }
            self.container?.reconfigure()
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    /// Re-reads speed/shape/photo while the effect is running (the settings sliders call this).
    public func reconfigure() {
        let work: () -> Void = { [weak self] in
            self?.container?.reconfigure()
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    /// Pins the effect to a chat's wallpaper/content background so particles fall *under* the message
    /// bubbles. The container is inserted at the back of the host, behind any sibling content.
    public func attach(behind hostView: UIView?) {
        let work = { [weak self] in
            guard let self else { return }
            if self.hostedView !== hostView {
                self.hostedView = hostView
                self.hide()
            }
            if Self.isOn {
                self.show()
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    /// Removes the effect entirely (e.g. when leaving a chat where it should not run).
    public func detach() {
        let work = { [weak self] in
            guard let self else { return }
            self.hostedView = nil
            self.hide()
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    // MARK: - Private

    private func show() {
        guard let host = self.resolveHost() else {
            return
        }
        if let container = self.container, self.hostedView === host, !self.displayedOn {
            container.isHidden = false
            self.displayedOn = true
            return
        }
        if self.container == nil || self.hostedView !== host {
            self.hide()
            let container = SnowContainerView(frame: host.bounds)
            container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.backgroundColor = .clear
            container.isUserInteractionEnabled = false
            // Add on top of the wallpaper's own image content (so the flakes are visible over the background),
            // while the message list is a sibling node that renders above this one — snow falls under the bubbles.
            host.addSubview(container)
            self.container = container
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
        container.removeFromSuperview()
    }

    private func resolveHost() -> UIView? {
        // The effect only ever lives on a chat's wallpaper (never over the whole app window), so it appears
        // exactly where it belongs: in a conversation, over the background, under the messages.
        return self.hostedView?.window != nil ? self.hostedView : nil
    }
}

/// The falling particles: a `CAEmitterLayer` sized to the host, rebuilt on rotation and whenever the
/// settings change. Falls slowly and smoothly (low velocity + gentle gravity) with an occasional sway.
private final class SnowContainerView: UIView {
    private let emitter = CAEmitterLayer()
    private static var flakeImage: CGImage?

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.isOpaque = false
        self.backgroundColor = .clear

        self.emitter.emitterShape = .line
        self.emitter.emitterMode = .outline
        self.emitter.renderMode = .backToFront
        self.emitter.masksToBounds = false
        self.emitter.beginTime = CACurrentMediaTime()
        self.layer.addSublayer(self.emitter)
        self.reconfigure()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.reconfigure()
    }

    func reconfigure() {
        let bounds = self.bounds
        guard bounds.width > 1.0, bounds.height > 1.0 else {
            return
        }

        let speed = NepGramSnowOverlay.speed
        let rotation = NepGramSnowOverlay.rotation
        let cell = CAEmitterCell()
        cell.name = "nepgram.snow.flake"
        cell.contents = SnowContainerView.particleImage()
        // Slow, smooth fall: gentle base velocity scaled by the user's slider, light gravity so the
        // flake drifts rather than plummets.
        cell.birthRate = Float(3.5 * speed)
        // Live just long enough to cross the screen (plus a small margin): long-lived particles keep
        // accumulating horizontal sway and end up in the right corner of the screen.
        let fallSpeed = max(28.0 * speed, 1.0)
        cell.lifetime = Float((Double(bounds.height) + 64.0) / fallSpeed)
        cell.velocity = CGFloat(30.0 * speed)
        cell.velocityRange = 8.0
        cell.yAcceleration = CGFloat(8.0 * speed)
        cell.xAcceleration = 0.0
        // A little sideways sway for natural motion — symmetric around straight down, so nothing
        // drifts to one side.
        cell.emissionLongitude = .pi / 2.0
        cell.emissionRange = .pi / 14.0
        // Rotate photos/emoji gently so a picked image "tumbles"; flakes barely spin. The user's
        // rotation slider (0…3) scales the whole thing.
        let rotating = NepGramSnowOverlay.shape != .flake
        cell.spin = (rotating ? 0.9 : 0.15) * CGFloat(rotation)
        cell.spinRange = (rotating ? 1.8 : 0.5) * CGFloat(rotation)
        cell.scale = rotating ? 0.22 : 0.28
        cell.scaleRange = 0.12
        cell.alphaSpeed = -0.012
        cell.color = UIColor(white: 1.0, alpha: 0.95).cgColor

        self.emitter.emitterCells = [cell]
        self.emitter.frame = CGRect(origin: .zero, size: bounds.size)
        // Centre the emitter on the *visible* part of the container inside its window, so the fall
        // column always lands in the middle of the screen no matter how the host view is offset.
        var emitterX = bounds.midX
        if let window = self.window {
            let frameInWindow = self.convert(self.bounds, to: window)
            let visible = frameInWindow.intersection(window.bounds)
            let reference = visible.isNull || visible.width < 1.0 ? window.bounds : visible
            emitterX = reference.midX - frameInWindow.origin.x
        }
        self.emitter.emitterPosition = CGPoint(x: emitterX, y: -24.0)
        self.emitter.emitterSize = CGSize(width: bounds.width, height: 1.0)
    }

    /// Renders whatever should fall this time: a snowflake, an emoji, or the picked photo.
    private static func particleImage() -> CGImage? {
        switch NepGramSnowOverlay.shape {
        case .photo:
            if let photo = NepGramSnowOverlay.photo {
                return squaredOff(photo).cgImage
            }
            return flake()
        case .emoji:
            return emoji(NepGramSnowOverlay.emoji)
        case .flake:
            return flake()
        }
    }

    /// A six-armed snowflake drawn with strokes, shared by every flake.
    private static func flake() -> CGImage? {
        if let cached = flakeImage {
            return cached
        }
        let side: CGFloat = 64.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let image = renderer.image { context in
            let cg = context.cgContext
            let center = CGPoint(x: side / 2.0, y: side / 2.0)
            let radius = side * 0.42
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.setLineWidth(4.0)
            cg.setLineCap(.round)

            // Six main arms with small side branches — reads as a snowflake, not a dot.
            for i in 0..<6 {
                let angle = CGFloat(i) * .pi / 3.0
                let dx = cos(angle)
                let dy = sin(angle)
                let tip = CGPoint(x: center.x + dx * radius, y: center.y + dy * radius)
                cg.move(to: center)
                cg.addLine(to: tip)

                // two branch pairs per arm
                for t in [0.55, 0.78] {
                    let bx = center.x + dx * radius * t
                    let by = center.y + dy * radius * t
                    let branch = radius * 0.20
                    for sign in [CGFloat(1.0), -1.0] {
                        let bAngle = angle + sign * .pi / 4.0
                        cg.move(to: CGPoint(x: bx, y: by))
                        cg.addLine(to: CGPoint(x: bx + cos(bAngle) * branch, y: by + sin(bAngle) * branch))
                    }
                }
            }
            cg.strokePath()
        }
        flakeImage = image.cgImage
        return image.cgImage
    }

    /// Renders a single emoji into a square particle image.
    private static func emoji(_ emoji: String) -> CGImage? {
        let side: CGFloat = 96.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let image = renderer.image { _ in
            let font = UIFont.systemFont(ofSize: side * 0.8)
            let attributed = NSAttributedString(string: emoji, attributes: [.font: font])
            let size = attributed.size()
            let rect = CGRect(x: (side - size.width) / 2.0, y: (side - size.height) / 2.0, width: size.width, height: size.height)
            attributed.draw(in: rect)
        }
        return image.cgImage
    }

    /// Fits a picked photo into a square so it tumbles evenly.
    private static func squaredOff(_ image: UIImage) -> UIImage {
        let side = max(image.size.width, image.size.height)
        let canvas = CGSize(width: side, height: side)
        let renderer = UIGraphicsImageRenderer(size: canvas)
        return renderer.image { _ in
            let origin = CGPoint(x: (side - image.size.width) / 2.0, y: (side - image.size.height) / 2.0)
            image.draw(at: origin)
        }
    }
}
