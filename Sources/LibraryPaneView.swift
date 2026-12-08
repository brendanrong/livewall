import Cocoa

/// Library tab: every video and still image in ~/Movies/LiveWall/Library/
/// as a tile. Click a tile to use it; hover a video to preview it.
final class LibraryPaneView: NSView {

    private weak var controller: WallpaperController?

    /// Called after this pane changes the wallpaper, so the rest of the
    /// Settings window can catch up.
    var onSourceChanged: (() -> Void)?

    private let statusLabel = NSTextField(labelWithString: "Scanning…")
    private let refreshButton = NSButton(title: "Refresh", target: nil, action: nil)
    private let gallery = TileGalleryView()
    private var tilesByPath: [String: WallpaperTileView] = [:]
    private var activePath: String?
    private var activeText = "Now playing"

    init(controller: WallpaperController?) {
        self.controller = controller
        super.init(frame: .zero)
        setUp()
        NotificationCenter.default.addObserver(
            self, selector: #selector(manifestDidLoad),
            name: LibraryService.manifestLoadedNotification, object: nil)
        reload()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func setUp() {
        translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.maximumNumberOfLines = 1
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        refreshButton.target = self
        refreshButton.action = #selector(refreshClicked)
        refreshButton.bezelStyle = .rounded
        refreshButton.controlSize = .small

        let revealButton = NSButton(title: "Show Folder", target: self,
                                    action: #selector(revealFolderClicked))
        revealButton.bezelStyle = .rounded
        revealButton.controlSize = .small

        let rotateButton = NSButton(title: "Rotate Through Library", target: self,
                                    action: #selector(rotateClicked))
        rotateButton.bezelStyle = .rounded
        rotateButton.controlSize = .small
        rotateButton.toolTip = "Use the whole Library as the wallpaper and rotate through it. Interval, shuffle and cross-fade live in Playback."

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let topRow = NSStackView(views: [statusLabel, spacer, rotateButton, revealButton, refreshButton])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 8
        topRow.distribution = .fill
        topRow.translatesAutoresizingMaskIntoConstraints = false

        addSubview(topRow)
        addSubview(gallery)

        NSLayoutConstraint.activate([
            topRow.topAnchor.constraint(equalTo: topAnchor),
            topRow.leadingAnchor.constraint(equalTo: leadingAnchor),
            topRow.trailingAnchor.constraint(equalTo: trailingAnchor),

            gallery.topAnchor.constraint(equalTo: topRow.bottomAnchor, constant: 14),
            gallery.leadingAnchor.constraint(equalTo: leadingAnchor),
            gallery.trailingAnchor.constraint(equalTo: trailingAnchor),
            gallery.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    // MARK: - Data

    /// Re-scan the Library folder. The tiles rebuild when the scan lands.
    func reload() {
        statusLabel.stringValue = "Scanning your library…"
        refreshButton.isEnabled = false
        LibraryService.shared.loadManifest { [weak self] _ in
            self?.refreshButton.isEnabled = true
        }
    }

    @objc private func manifestDidLoad() {
        let items = LibraryService.shared.items
        populate(items)
        if items.isEmpty {
            statusLabel.stringValue = "Nothing in your library yet."
        } else {
            statusLabel.stringValue = "\(items.count) wallpaper\(items.count == 1 ? "" : "s") on disk"
        }
    }

    private func populate(_ items: [LibraryItem]) {
        tilesByPath.removeAll()
        var tiles: [WallpaperTileView] = []

        for item in items {
            let tile = WallpaperTileView()
            tile.configure(title: WallpaperNaming.pretty(item.title), detail: item.category)
            tile.previewURL = item.videoURL
            tile.action = .use
            tile.onActivate = { [weak self] in self?.use(item) }
            tile.menu = contextMenu(for: item)
            TileThumbnailCache.localVideoFrame(for: item.videoURL) { [weak tile] image in
                if let image = image {
                    tile?.setThumbnail(image)
                } else {
                    tile?.setSymbol("film")
                }
            }
            tilesByPath[item.videoURL.standardizedFileURL.path] = tile
            tiles.append(tile)
        }

        gallery.setTiles(tiles, emptyMessage:
            "Nothing here yet. Generate a wallpaper from the Generate tab, " +
            "or drop your own videos and images into ~/Movies/LiveWall/Library/.")
        applyActive()
    }

    private func contextMenu(for item: LibraryItem) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(title: "Use as Wallpaper") { [weak self] in
            self?.use(item)
        })
        menu.addItem(ClosureMenuItem(title: "Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([item.videoURL])
        })
        // A file one level deeper than its category folder belongs to a
        // generated image set, which can be brought back as a carousel.
        let parent = item.videoURL.deletingLastPathComponent()
        if let category = item.category,
           parent.lastPathComponent != category {
            menu.addItem(ClosureMenuItem(title: "Rotate Through This Set") { [weak self] in
                self?.controller?.rotateThroughSet(parent)
                self?.onSourceChanged?()
            })
        }
        return menu
    }

    // MARK: - Active wallpaper

    /// Badge the tile whose file is the current wallpaper. Pass nil for none.
    func setActivePath(_ path: String?, text: String) {
        activePath = path.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        activeText = text
        applyActive()
    }

    private func applyActive() {
        for (path, tile) in tilesByPath {
            tile.setActive(path == activePath, text: activeText)
        }
    }

    // MARK: - Actions

    private func use(_ item: LibraryItem) {
        controller?.setVideoFile(item.videoURL)
        onSourceChanged?()
    }

    @objc private func refreshClicked() {
        reload()
    }

    @objc private func rotateClicked() {
        controller?.rotateThroughLibrary()
        onSourceChanged?()
    }

    @objc private func revealFolderClicked() {
        let folder = LibraryService.shared.rootFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
}
