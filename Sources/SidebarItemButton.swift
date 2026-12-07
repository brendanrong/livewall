import Cocoa

enum PrefsSection: Int, CaseIterable {
    // Order matters — this is the order shown in the sidebar.
    // Content tabs (Featured / Library / Generate) come first because
    // changing the wallpaper is what users actually open Settings for.
    // Config tabs (Display / Playback / General) follow. About is last.
    case featured, library, generate, display, playback, hinge, general, about

    var title: String {
        switch self {
        case .featured: return "Featured"
        case .library:  return "Library"
        case .generate: return "Generate"
        case .display:  return "Display"
        case .playback: return "Playback"
        case .hinge:    return "Hinge"
        case .general:  return "General"
        case .about:    return "About"
        }
    }

    var identifier: String {
        switch self {
        case .general:  return "general"
        case .display:  return "display"
        case .playback: return "playback"
        case .hinge:    return "hinge"
        case .library:  return "library"
        case .featured: return "featured"
        case .generate: return "generate"
        case .about:    return "about"
        }
    }

    var icon: String {
        switch self {
        case .general:  return "gearshape"
        case .display:  return "display"
        case .playback: return "play.rectangle"
        case .hinge:    return "laptopcomputer"
        case .library:  return "square.grid.2x2"
        case .featured: return "star"
        case .generate: return "sparkles"
        case .about:    return "info.circle"
        }
    }
}

/// Small borderless button for the sidebar footer row. Shows a soft
/// highlight under the pointer so it still reads as clickable. Pass
/// `title: nil` for an icon-only button.
final class SidebarFooterButton: NSButton {
    private var isHovering = false { didSet { updateHighlight() } }

    init(title: String?, symbol: String, tint: NSColor?, target: AnyObject?, action: Selector) {
        super.init(frame: .zero)
        self.title = title ?? ""
        self.target = target
        self.action = action
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 5
        font = NSFont.systemFont(ofSize: 11, weight: .medium)
        translatesAutoresizingMaskIntoConstraints = false

        if var img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            // Colour just the symbol via SymbolConfiguration so the title
            // keeps the default text colour.
            if let tint = tint {
                let cfg = NSImage.SymbolConfiguration(paletteColors: [tint])
                img = img.withSymbolConfiguration(cfg) ?? img
            } else {
                contentTintColor = .secondaryLabelColor
            }
            image = img
            imagePosition = title == nil ? .imageOnly : .imageLeading
            imageHugsTitle = true
        }

        // Without this, VoiceOver reads the symbol's own name ("love").
        if let title = title { setAccessibilityLabel(title) }

        let width = title == nil ? 24 : ceil(intrinsicContentSize.width) + 10
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width),
            heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHighlight()
    }

    private func updateHighlight() {
        // labelColor flips with the appearance, so resolve it against ours.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = isHovering
                ? NSColor.labelColor.withAlphaComponent(0.1).cgColor
                : NSColor.clear.cgColor
        }
    }
}

/// A single row in the settings sidebar: SF Symbol + label, with a
/// selected/unselected background. Tap-to-activate.
final class SidebarItemButton: NSView {
    let section: PrefsSection
    private let onClick: () -> Void
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private(set) var isSelected = false

    init(section: PrefsSection, onClick: @escaping () -> Void) {
        self.section = section
        self.onClick = onClick
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 6
        translatesAutoresizingMaskIntoConstraints = false

        if let img = NSImage(systemSymbolName: section.icon, accessibilityDescription: section.title) {
            iconView.image = img
            iconView.contentTintColor = .secondaryLabelColor
        }
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyDown

        label.stringValue = section.title
        label.font = NSFont.systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),
            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
        ])

        applyAppearance()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    func setSelected(_ selected: Bool) {
        isSelected = selected
        applyAppearance()
    }

    private func applyAppearance() {
        if isSelected {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
            iconView.contentTintColor = .controlAccentColor
            label.textColor = .labelColor
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
            iconView.contentTintColor = .secondaryLabelColor
            label.textColor = .labelColor
        }
    }

    override func mouseDown(with event: NSEvent) {
        onClick()
    }

    override func updateLayer() {
        super.updateLayer()
        applyAppearance()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
