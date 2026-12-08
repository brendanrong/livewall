import Cocoa

/// Strip across the top of Settings, above every tab: a small preview of
/// the current wallpaper, its name, and the master on/off switch.
final class NowPlayingStripView: NSView {

    static let height: CGFloat = 84

    private weak var controller: WallpaperController?

    private let preview = WallpaperTileView(showsOverlay: false)
    private let captionLabel = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let toggle = NSSwitch()

    /// Which source the preview is showing, so a slow thumbnail for an old
    /// source can't land on top of a newer one.
    private var previewKey = ""

    init(controller: WallpaperController?) {
        self.controller = controller
        super.init(frame: .zero)
        setUp()
        NotificationCenter.default.addObserver(
            self, selector: #selector(enabledStateChanged),
            name: WallpaperController.enabledStateChangedNotification, object: nil)
        reload()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func setUp() {
        translatesAutoresizingMaskIntoConstraints = false

        preview.translatesAutoresizingMaskIntoConstraints = false

        captionLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        captionLabel.textColor = .secondaryLabelColor
        captionLabel.lineBreakMode = .byTruncatingTail
        captionLabel.maximumNumberOfLines = 1
        captionLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let textStack = NSStackView(views: [captionLabel, titleLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        toggle.target = self
        toggle.action = #selector(toggleChanged)
        toggle.translatesAutoresizingMaskIntoConstraints = false
        toggle.toolTip = "Turn the wallpaper on or off"
        toggle.setAccessibilityLabel("Wallpaper")

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        addSubview(preview)
        addSubview(textStack)
        addSubview(toggle)
        addSubview(separator)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),

            // 28pt side margins line the strip up with the pane below it.
            preview.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            preview.centerYAnchor.constraint(equalTo: centerYAnchor),
            preview.widthAnchor.constraint(equalToConstant: 96),
            preview.heightAnchor.constraint(equalToConstant: 60),

            textStack.leadingAnchor.constraint(equalTo: preview.trailingAnchor, constant: 14),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -16),

            toggle.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
            toggle.centerYAnchor.constraint(equalTo: centerYAnchor),

            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    // MARK: - Content

    /// Re-read the current source and on/off state from Preferences.
    func reload() {
        let prefs = Preferences.shared
        let on = prefs.wallpaperEnabled
        let offCaption = "Off. Your normal desktop is showing."
        toggle.state = on ? .on : .off
        toggle.isEnabled = true

        switch prefs.contentMode {
        case .singleVideo:
            guard let path = prefs.contentPath else { showNothingPicked(); return }
            let url = URL(fileURLWithPath: path)
            titleLabel.stringValue = WallpaperNaming.pretty(url.lastPathComponent)
            captionLabel.stringValue = on ? "Now playing" : offCaption
            showVideo(url)

        case .videoFolder:
            // A generated image set's folder ends in a timestamp that keeps
            // it unique on disk; it isn't worth showing.
            let name = (prefs.contentPath.map { ($0 as NSString).lastPathComponent } ?? "Folder")
                .replacingOccurrences(of: #"-\d{8,}$"#, with: "", options: .regularExpression)
            titleLabel.stringValue = name
            captionLabel.stringValue = on ? "Rotating through this folder" : offCaption
            if let current = controller?.currentFolderVideo {
                showVideo(current)
            } else {
                showSymbol("folder.fill", key: "folder:\(name)")
            }

        case .web:
            let raw = prefs.contentPath ?? ""
            titleLabel.stringValue = URL(string: raw)?.host ?? raw
            captionLabel.stringValue = on ? "Showing a web page" : offCaption
            showSymbol("globe", key: "web:\(raw)")

        case .none:
            showNothingPicked()
        }
        titleLabel.toolTip = prefs.contentPath
    }

    private func showNothingPicked() {
        titleLabel.stringValue = "No wallpaper picked yet"
        captionLabel.stringValue = "Choose one from Featured or Library."
        showSymbol("photo.on.rectangle", key: "none")
    }

    private func showVideo(_ url: URL) {
        let key = url.path
        guard key != previewKey else { return }
        previewKey = key
        preview.stopPreview()
        preview.previewURL = url
        preview.setThumbnail(nil)
        preview.setSymbol("film")
        TileThumbnailCache.localVideoFrame(for: url) { [weak self] image in
            guard let self = self, self.previewKey == key, let image = image else { return }
            self.preview.setThumbnail(image)
        }
    }

    private func showSymbol(_ name: String, key: String) {
        previewKey = key
        preview.stopPreview()
        preview.previewURL = nil
        preview.setThumbnail(nil)
        preview.setSymbol(name)
    }

    // MARK: - Actions

    @objc private func toggleChanged() {
        // setEnabled posts enabledStateChangedNotification, which brings
        // us back through reload().
        controller?.setEnabled(toggle.state == .on)
    }

    @objc private func enabledStateChanged() {
        reload()
    }
}
