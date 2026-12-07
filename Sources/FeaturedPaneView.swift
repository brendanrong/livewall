import Cocoa

/// Featured tab: the hosted catalog as tiles. A tile that isn't on disk yet
/// shows "Get"; clicking it downloads the video and sets it as the wallpaper.
final class FeaturedPaneView: NSView {

    private weak var controller: WallpaperController?

    /// Called after this pane changes the wallpaper, so the rest of the
    /// Settings window can catch up.
    var onSourceChanged: (() -> Void)?

    private let statusLabel = NSTextField(labelWithString: "Loading…")
    private let refreshButton = NSButton(title: "Refresh", target: nil, action: nil)
    private let gallery = TileGalleryView()
    private var tilesByID: [String: WallpaperTileView] = [:]
    private var activePath: String?
    private var activeText = "Now playing"

    init(controller: WallpaperController?) {
        self.controller = controller
        super.init(frame: .zero)
        setUp()
        NotificationCenter.default.addObserver(
            self, selector: #selector(catalogDidLoad),
            name: FeaturedService.catalogLoadedNotification, object: nil)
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

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let topRow = NSStackView(views: [statusLabel, spacer, refreshButton])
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

    /// Fetch the catalog again. The tiles rebuild when it lands.
    func reload() {
        statusLabel.stringValue = "Loading featured catalog…"
        refreshButton.isEnabled = false
        FeaturedService.shared.loadCatalog { [weak self] result in
            guard let self = self else { return }
            self.refreshButton.isEnabled = true
            if case .failure(let error) = result {
                self.statusLabel.stringValue = "Couldn't load: \(error.localizedDescription)"
            }
        }
    }

    @objc private func catalogDidLoad() {
        let items = FeaturedService.shared.items
        populate(items)
        if items.isEmpty {
            statusLabel.stringValue = "Nothing featured yet."
        } else {
            statusLabel.stringValue = "\(items.count) curated wallpaper\(items.count == 1 ? "" : "s")"
        }
    }

    private func populate(_ items: [FeaturedItem]) {
        tilesByID.removeAll()
        var tiles: [WallpaperTileView] = []

        for item in items {
            let tile = WallpaperTileView()
            tile.configure(title: item.title, detail: item.category)
            tile.onActivate = { [weak self] in self?.activate(item) }
            TileThumbnailCache.remoteImage(at: item.thumbnailURL) { [weak tile] image in
                if let image = image {
                    tile?.setThumbnail(image, trimLetterbox: true)
                } else {
                    tile?.setSymbol("photo")
                }
            }
            tilesByID[item.id] = tile
            tiles.append(tile)
            refreshTile(for: item)
        }

        gallery.setTiles(tiles, emptyMessage:
            "No featured wallpapers right now. Check back soon, " +
            "or generate your own from the Generate tab.")
        applyActive()
    }

    /// Sync one tile's capsule, hover preview and menu with what's on disk.
    private func refreshTile(for item: FeaturedItem) {
        guard let tile = tilesByID[item.id] else { return }
        let service = FeaturedService.shared
        let downloaded = service.isDownloaded(item)

        if service.isDownloading(item) {
            tile.action = .downloading
        } else {
            tile.action = downloaded ? .use : .get
        }
        // Preview from disk once we have the file, from the catalog before.
        tile.previewURL = downloaded ? service.localURL(for: item) : item.videoURL

        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(title: downloaded ? "Use as Wallpaper" : "Get and Use as Wallpaper") { [weak self] in
            self?.activate(item)
        })
        if downloaded {
            menu.addItem(ClosureMenuItem(title: "Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([service.localURL(for: item)])
            })
        }
        tile.menu = menu
    }

    // MARK: - Active wallpaper

    /// Badge the tile whose downloaded file is the current wallpaper.
    func setActivePath(_ path: String?, text: String) {
        activePath = path.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        activeText = text
        applyActive()
    }

    private func applyActive() {
        let service = FeaturedService.shared
        for item in service.items {
            guard let tile = tilesByID[item.id] else { continue }
            let local = service.localURL(for: item).standardizedFileURL.path
            tile.setActive(local == activePath, text: activeText)
        }
    }

    // MARK: - Actions

    private func activate(_ item: FeaturedItem) {
        let service = FeaturedService.shared

        // Already on disk? Just set it.
        if service.isDownloaded(item) {
            controller?.setVideoFile(service.localURL(for: item))
            onSourceChanged?()
            return
        }
        guard !service.isDownloading(item) else { return }

        service.download(item) { [weak self] result in
            guard let self = self else { return }
            self.refreshTile(for: item)
            switch result {
            case .success(let localURL):
                self.controller?.setVideoFile(localURL)
                self.onSourceChanged?()
            case .failure(let error):
                self.statusLabel.stringValue = "Download failed: \(error.localizedDescription)"
            }
        }
        // download() registers the task synchronously, so this flips the
        // capsule to "Downloading…".
        refreshTile(for: item)
    }

    @objc private func refreshClicked() {
        reload()
    }
}
