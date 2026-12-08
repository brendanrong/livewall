import Cocoa

/// The option row the Generate pane shows in Image mode: which model, and
/// how many images. Remembers both in Preferences.
final class ImageGenerateOptionsView: NSStackView {

    /// Called whenever the model or count changes, so the pane can refresh
    /// the price on the Generate button.
    var onChange: (() -> Void)?

    private let modelPopup = NSPopUpButton()
    private let countPopup = NSPopUpButton()

    var model: EachlabsImageModel {
        let raw = modelPopup.selectedItem?.representedObject as? String
        return raw.flatMap(EachlabsImageModel.init(rawValue:)) ?? .flux3Klein
    }

    var count: Int {
        (countPopup.selectedItem?.representedObject as? Int) ?? 1
    }

    var estimatedCostUSD: Double {
        model.usdPerImage * Double(count)
    }

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .bottom
        spacing = 28
        translatesAutoresizingMaskIntoConstraints = false

        for model in EachlabsImageModel.allCases {
            modelPopup.addItem(withTitle: model.displayName)
            modelPopup.lastItem?.representedObject = model.rawValue
        }
        for count in EachlabsImageModel.counts {
            countPopup.addItem(withTitle: count == 1 ? "1 image" : "\(count), as a carousel")
            countPopup.lastItem?.representedObject = count
        }
        for popup in [modelPopup, countPopup] {
            popup.controlSize = .large
            popup.target = self
            popup.action = #selector(selectionChanged)
            popup.setContentCompressionResistancePriority(.required, for: .horizontal)
            popup.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        }

        let prefs = Preferences.shared
        if let index = EachlabsImageModel.allCases.firstIndex(where: { $0.rawValue == prefs.generateImageModel }) {
            modelPopup.selectItem(at: index)
        }
        if let index = EachlabsImageModel.counts.firstIndex(of: prefs.generateImageCount) {
            countPopup.selectItem(at: index)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        addArrangedSubview(group("MODEL", modelPopup))
        addArrangedSubview(group("HOW MANY", countPopup))
        addArrangedSubview(spacer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    @objc private func selectionChanged() {
        Preferences.shared.generateImageModel = model.rawValue
        Preferences.shared.generateImageCount = count
        onChange?()
    }

    private func group(_ caption: String, _ popup: NSPopUpButton) -> NSView {
        let label = NSTextField(labelWithString: caption)
        label.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        label.textColor = .tertiaryLabelColor
        let stack = NSStackView(views: [label, popup])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        return stack
    }
}
