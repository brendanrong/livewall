import Cocoa
import AVFoundation

/// Turns a video filename into something readable on a tile:
/// "crimson-flow-1762345678.mp4" becomes "Crimson Flow".
enum WallpaperNaming {
    static func pretty(_ raw: String) -> String {
        var name = (raw as NSString).deletingPathExtension
        if let range = name.range(of: #"-\d{8,}$"#, options: .regularExpression) {
            name = String(name[..<range.lowerBound])
        }
        return name
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}

/// In-memory thumbnail cache so tiles don't decode a frame again every time
/// a pane repopulates.
enum TileThumbnailCache {
    private static let cache = NSCache<NSString, NSImage>()

    /// First usable frame of a video on disk. Completion runs on the main queue.
    static func localVideoFrame(for url: URL, completion: @escaping (NSImage?) -> Void) {
        let key = url.path as NSString
        if let hit = cache.object(forKey: key) {
            completion(hit)
            return
        }
        VideoThumbnail.generate(for: url, size: NSSize(width: 320, height: 200)) { img in
            if let img = img { cache.setObject(img, forKey: key) }
            completion(img)
        }
    }

    /// Hosted thumbnail image. Completion runs on the main queue.
    static func remoteImage(at url: URL, completion: @escaping (NSImage?) -> Void) {
        let key = url.absoluteString as NSString
        if let hit = cache.object(forKey: key) {
            completion(hit)
            return
        }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let img = data.flatMap { NSImage(data: $0) }
            DispatchQueue.main.async {
                if let img = img { cache.setObject(img, forKey: key) }
                completion(img)
            }
        }.resume()
    }
}

/// Menu item that runs a closure, so tiles can build context menus inline.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    @objc private func fire() { handler() }
}

/// Capsule label drawn on top of a tile ("Now playing", "Use", "Get").
private final class TilePill: NSView {
    private let label = NSTextField(labelWithString: "")
    private let icon = NSImageView()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        translatesAutoresizingMaskIntoConstraints = false

        label.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        label.translatesAutoresizingMaskIntoConstraints = false
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyDown

        let row = NSStackView(views: [icon, label])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 3
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 20),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    func set(text: String, symbol: String?, background: NSColor, foreground: NSColor) {
        label.stringValue = text
        label.textColor = foreground
        layer?.backgroundColor = background.cgColor
        if let symbol = symbol,
           let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            icon.image = img.withSymbolConfiguration(cfg)
            icon.contentTintColor = foreground
            icon.isHidden = false
        } else {
            icon.isHidden = true
        }
    }
}

/// One wallpaper shown as a picture: thumbnail, name, and a muted looping
/// preview while the pointer is over it. Click anywhere to activate.
final class WallpaperTileView: NSView {

    /// What the capsule in the bottom corner offers.
    enum Action { case none, use, get, downloading }

    /// Called on click (and on the accessibility press action).
    var onActivate: (() -> Void)?

    /// Video to play on hover. A file on disk or a hosted URL.
    var previewURL: URL?

    var action: Action = .use { didSet { applyState() } }

    private(set) var isActive = false
    private var activeText = "Now playing"

    private let mediaView = NSView()
    private let mediaLayer = CALayer()
    private let thumbLayer = CALayer()
    private let scrim = CAGradientLayer()
    private let symbolView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let activePill = TilePill()
    private let actionPill = TilePill()

    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?
    private var readyObservation: NSKeyValueObservation?
    private var hoverWork: DispatchWorkItem?
    private var isHovering = false
    private let showsOverlay: Bool

    /// `showsOverlay: false` gives a bare thumbnail (no name, no capsules),
    /// used for the small preview in the now-playing strip.
    init(showsOverlay: Bool = true) {
        self.showsOverlay = showsOverlay
        super.init(frame: .zero)
        setUp()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setUp() {
        wantsLayer = true
        layer?.cornerRadius = showsOverlay ? 10 : 6
        layer?.masksToBounds = true

        // Layer-hosting view for the picture, the hover video and the scrim,
        // so AppKit never reorders them against the labels above.
        mediaLayer.backgroundColor = NSColor.black.cgColor
        mediaView.layer = mediaLayer
        mediaView.wantsLayer = true
        addSubview(mediaView)

        thumbLayer.contentsGravity = .resizeAspectFill
        thumbLayer.masksToBounds = true
        mediaLayer.addSublayer(thumbLayer)

        scrim.colors = [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.72).cgColor]
        scrim.startPoint = CGPoint(x: 0.5, y: 1)
        scrim.endPoint = CGPoint(x: 0.5, y: 0)
        scrim.isHidden = !showsOverlay
        mediaLayer.addSublayer(scrim)

        symbolView.translatesAutoresizingMaskIntoConstraints = false
        symbolView.contentTintColor = NSColor.white.withAlphaComponent(0.7)
        symbolView.isHidden = true
        addSubview(symbolView)
        NSLayoutConstraint.activate([
            symbolView.centerXAnchor.constraint(equalTo: centerXAnchor),
            symbolView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        guard showsOverlay else { return }

        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        detailLabel.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        detailLabel.textColor = NSColor.white.withAlphaComponent(0.75)
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.maximumNumberOfLines = 1
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let textStack = NSStackView(views: [titleLabel, detailLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1
        textStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(textStack)
        addSubview(activePill)
        addSubview(actionPill)

        NSLayoutConstraint.activate([
            textStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            textStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: actionPill.leadingAnchor, constant: -8),

            actionPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            actionPill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            activePill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            activePill.topAnchor.constraint(equalTo: topAnchor, constant: 8),
        ])

        applyState()
    }

    // MARK: - Content

    func configure(title: String, detail: String?) {
        titleLabel.stringValue = title
        detailLabel.stringValue = detail ?? ""
        detailLabel.isHidden = (detail ?? "").isEmpty
        toolTip = title
        setAccessibilityLabel(title)
    }

    /// Picture to show while the tile isn't playing. Pass nil to clear it.
    /// `trimLetterbox` drops the top and bottom 5%: the hosted Featured
    /// thumbnails are 16:9 frames padded to 1280x800 with black bars
    /// (see prep_featured.sh), and the bars would show on the tile.
    func setThumbnail(_ image: NSImage?, trimLetterbox: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Hand the layer the real bitmap, so aspect-fill uses the video's
        // true proportions and not the logical size we asked for.
        thumbLayer.contents = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        thumbLayer.contentsRect = trimLetterbox
            ? CGRect(x: 0, y: 0.05, width: 1, height: 0.9)
            : CGRect(x: 0, y: 0, width: 1, height: 1)
        CATransaction.commit()
        if image != nil { symbolView.isHidden = true }
    }

    /// Centered SF Symbol for sources that have no picture (folder, web page).
    func setSymbol(_ name: String?) {
        guard let name = name,
              let img = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
            symbolView.isHidden = true
            return
        }
        let cfg = NSImage.SymbolConfiguration(pointSize: showsOverlay ? 28 : 20, weight: .regular)
        symbolView.image = img.withSymbolConfiguration(cfg)
        symbolView.isHidden = false
    }

    /// Mark this tile as the wallpaper in use. `text` is the badge wording
    /// ("Now playing" while the wallpaper is on, "Selected" while it's off).
    func setActive(_ active: Bool, text: String = "Now playing") {
        guard active != isActive || text != activeText else { return }
        isActive = active
        activeText = text
        applyState()
    }

    private func applyState() {
        layer?.borderWidth = (isActive && showsOverlay) ? 2 : 0
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        guard showsOverlay else { return }

        activePill.isHidden = !isActive
        activePill.set(text: activeText, symbol: nil,
                       background: .controlAccentColor, foreground: .white)

        let pillBackground = NSColor.white.withAlphaComponent(0.92)
        let pillForeground = NSColor.black
        switch action {
        case .none:
            actionPill.isHidden = true
        case .use:
            // The tile itself is the button; the capsule is the hover hint.
            actionPill.isHidden = !isHovering || isActive
            actionPill.set(text: "Use", symbol: nil,
                           background: pillBackground, foreground: pillForeground)
        case .get:
            actionPill.isHidden = false
            actionPill.set(text: "Get", symbol: "arrow.down",
                           background: pillBackground, foreground: pillForeground)
        case .downloading:
            actionPill.isHidden = false
            actionPill.set(text: "Downloading…", symbol: nil,
                           background: pillBackground, foreground: pillForeground)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyState()
    }

    // MARK: - Layout

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mediaView.frame = bounds
        thumbLayer.frame = mediaView.bounds
        playerLayer?.frame = mediaView.bounds
        let scrimHeight = min(bounds.height, 64)
        // mediaView isn't flipped, so y = 0 is the bottom edge.
        scrim.frame = CGRect(x: 0, y: 0, width: bounds.width, height: scrimHeight)
        CATransaction.commit()
    }

    // MARK: - Hover preview

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        applyState()
        schedulePreview()
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        alphaValue = 1
        applyState()
        stopPreview()
    }

    private func schedulePreview() {
        hoverWork?.cancel()
        guard previewURL != nil else { return }
        // Short delay so sweeping the pointer across the grid doesn't spin
        // up a decoder for every tile it crosses.
        let work = DispatchWorkItem { [weak self] in self?.startPreview() }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private func startPreview() {
        // A still has nothing to play; its thumbnail is the preview.
        guard isHovering, player == nil, window != nil, let url = previewURL,
              !WallpaperMedia.isImage(url) else { return }

        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))

        let videoLayer = AVPlayerLayer(player: queue)
        videoLayer.videoGravity = .resizeAspectFill
        videoLayer.frame = mediaView.bounds
        videoLayer.opacity = 0
        mediaLayer.insertSublayer(videoLayer, above: thumbLayer)

        // Keep the still picture up until the first video frame is ready,
        // then fade the video in over it.
        readyObservation = videoLayer.observe(\.isReadyForDisplay, options: [.new]) { layer, change in
            guard change.newValue == true else { return }
            DispatchQueue.main.async { layer.opacity = 1 }
        }

        player = queue
        playerLayer = videoLayer
        queue.play()
    }

    /// Stop and tear down the hover video. Safe to call when nothing is playing.
    func stopPreview() {
        hoverWork?.cancel()
        hoverWork = nil
        readyObservation = nil
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player = nil
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(
            self, name: NSWindow.willCloseNotification, object: nil)
        guard let window = window else {
            // Pane switched away or tile removed: no exit event will come.
            isHovering = false
            stopPreview()
            return
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(hostWindowWillClose),
            name: NSWindow.willCloseNotification, object: window)
    }

    @objc private func hostWindowWillClose() {
        isHovering = false
        stopPreview()
        applyState()
    }

    // MARK: - Click

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard onActivate != nil else {
            super.mouseDown(with: event)
            return
        }
        alphaValue = 0.8
    }

    override func mouseUp(with event: NSEvent) {
        guard onActivate != nil else {
            super.mouseUp(with: event)
            return
        }
        alphaValue = 1
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) { onActivate?() }
    }

    // MARK: - Accessibility

    override func isAccessibilityElement() -> Bool { onActivate != nil }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }

    override func accessibilityPerformPress() -> Bool {
        guard let onActivate = onActivate else { return false }
        onActivate()
        return true
    }
}

/// Lays tiles out in equal 16:10 columns and reports its own height, so it
/// can sit inside a scroll view.
final class TileGridView: NSView {
    override var isFlipped: Bool { true }

    var minTileWidth: CGFloat = 200
    var spacing: CGFloat = 12

    private(set) var tiles: [WallpaperTileView] = []
    private var heightConstraint: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightConstraint = heightAnchor.constraint(equalToConstant: 0)
        heightConstraint.isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    func setTiles(_ newTiles: [WallpaperTileView]) {
        tiles.forEach { $0.removeFromSuperview() }
        tiles = newTiles
        tiles.forEach(addSubview)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        guard width > 0 else { return }

        let columns = max(1, Int((width + spacing) / (minTileWidth + spacing)))
        let tileWidth = floor((width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
        let tileHeight = round(tileWidth * 10 / 16)

        for (index, tile) in tiles.enumerated() {
            tile.frame = NSRect(
                x: CGFloat(index % columns) * (tileWidth + spacing),
                y: CGFloat(index / columns) * (tileHeight + spacing),
                width: tileWidth,
                height: tileHeight)
        }

        let rows = (tiles.count + columns - 1) / columns
        let height = rows == 0 ? 0 : CGFloat(rows) * tileHeight + CGFloat(rows - 1) * spacing
        if abs(heightConstraint.constant - height) > 0.5 {
            heightConstraint.constant = height
        }
    }
}

/// Scrolling tile grid with a message for when there's nothing to show.
/// Shared by the Library and Featured panes.
final class TileGalleryView: NSView {
    private final class FlippedDocument: NSView {
        override var isFlipped: Bool { true }
    }

    let grid = TileGridView()
    private let scrollView = NSScrollView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let document = FlippedDocument()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(grid)

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = document
        addSubview(scrollView)

        emptyLabel.font = NSFont.systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.isHidden = true
        addSubview(emptyLabel)

        // Take whatever height the pane has left, without ever being the
        // reason the window grows.
        let fill = heightAnchor.constraint(equalToConstant: 2000)
        fill.priority = .defaultLow

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),

            document.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            grid.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            grid.topAnchor.constraint(equalTo: document.topAnchor),
            grid.bottomAnchor.constraint(equalTo: document.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.topAnchor.constraint(equalTo: topAnchor, constant: 48),
            emptyLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 380),

            heightAnchor.constraint(greaterThanOrEqualToConstant: 200),
            fill,
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    /// Replace the tiles. `emptyMessage` shows when the list is empty.
    func setTiles(_ tiles: [WallpaperTileView], emptyMessage: String) {
        grid.setTiles(tiles)
        emptyLabel.stringValue = emptyMessage
        emptyLabel.isHidden = !tiles.isEmpty
        scrollView.isHidden = tiles.isEmpty
    }
}
