// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// One row in the popup list.
final class PopupRowView: NSTableCellView {
    struct Model {
        var index: Int?
        var symbolName: String
        var title: String
        var detail: String
        var isImage: Bool
        var image: NSImage?
        var isPinned: Bool = false
        var isFavorite: Bool = false
        var colorSwatch: NSColor?
        var scale: CGFloat = 1
        var imageHeight: CGFloat = 40
        var showTypeIcon: Bool = true
        var highlightRanges: [NSRange] = []
        var highlightColor: NSColor?
        var highlightBold: Bool = false
        var highlightItalic: Bool = false
        var highlightUnderline: Bool = false
    }

    private let indexLabel = NSTextField(labelWithString: "")
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let thumbView = NSImageView()
    private let pinLabel = NSTextField(labelWithString: "")
    private let swatchView = NSView()
    private var trackingArea: NSTrackingArea?
    var onHover: ((Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    private func setup() {
        indexLabel.alignment = .right
        indexLabel.textColor = .tertiaryLabelColor
        indexLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)

        iconView.imageScaling = .scaleProportionallyDown
        iconView.contentTintColor = .secondaryLabelColor

        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.cell?.truncatesLastVisibleLine = true
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.maximumNumberOfLines = 1
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.alignment = .right

        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.wantsLayer = true
        thumbView.layer?.cornerRadius = 4
        thumbView.layer?.masksToBounds = true

        pinLabel.textColor = .systemOrange
        pinLabel.alignment = .right

        swatchView.wantsLayer = true
        swatchView.layer?.cornerRadius = 4
        swatchView.layer?.borderWidth = 1
        swatchView.layer?.borderColor = NSColor.separatorColor.cgColor

        for v in [indexLabel, iconView, thumbView, swatchView, titleLabel, detailLabel, pinLabel] as [NSView] {
            addSubview(v)
        }
    }

    func configure(_ model: Model) {
        let scale = model.scale
        indexLabel.stringValue = model.index.map { "\($0)" } ?? ""
        indexLabel.font = .monospacedDigitSystemFont(ofSize: 10 * scale, weight: .regular)

        if let symbol = NSImage(systemSymbolName: model.symbolName, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 14 * scale, weight: .regular)
            iconView.image = symbol.withSymbolConfiguration(config)
        } else {
            iconView.image = nil
        }
        iconView.isHidden = !model.showTypeIcon

        let baseFont = NSFont.systemFont(ofSize: 13 * scale)
        if model.highlightRanges.isEmpty || model.highlightColor == nil {
            titleLabel.stringValue = model.title
            titleLabel.font = baseFont
        } else {
            let attributed = NSMutableAttributedString(string: model.title, attributes: [
                .font: baseFont,
                .foregroundColor: NSColor.labelColor,
            ])
            let ns = model.title as NSString
            for range in model.highlightRanges where range.location != NSNotFound && range.length > 0 && range.location + range.length <= ns.length {
                var attrs: [NSAttributedString.Key: Any] = [.foregroundColor: model.highlightColor!]
                var font = baseFont
                if model.highlightBold || model.highlightItalic {
                    var traits: NSFontTraitMask = []
                    if model.highlightBold { traits.insert(.boldFontMask) }
                    if model.highlightItalic { traits.insert(.italicFontMask) }
                    font = NSFontManager.shared.convert(baseFont, toHaveTrait: traits)
                }
                if model.highlightBold || model.highlightItalic { attrs[.font] = font }
                if model.highlightUnderline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                attributed.addAttributes(attrs, range: range)
            }
            titleLabel.attributedStringValue = attributed
        }
        detailLabel.stringValue = model.detail
        detailLabel.font = .systemFont(ofSize: 10.5 * scale)

        thumbView.image = model.image
        thumbView.isHidden = model.image == nil
        titleLabel.isHidden = model.image != nil
        detailLabel.isHidden = model.image != nil

        swatchView.isHidden = model.colorSwatch == nil
        swatchView.layer?.backgroundColor = model.colorSwatch?.cgColor

        var badges = ""
        if model.isPinned { badges += "📌" }
        if model.isFavorite { badges += "♥︎" }
        pinLabel.stringValue = badges
        pinLabel.font = .systemFont(ofSize: 11 * scale)

        self.scale = scale
        self.imageHeight = model.imageHeight
    }

    private var scale: CGFloat = 1
    private var imageHeight: CGFloat = 40

    override func layout() {
        super.layout()
        let h = bounds.height
        let s = max(1, scale)
        let pad = 8 * s
        let indexWidth = 14 * s
        let indexHeight = 14 * s
        indexLabel.frame = NSRect(x: pad, y: (h - indexHeight) / 2, width: indexWidth, height: indexHeight)
        let iconSize = 16 * s
        iconView.frame = NSRect(x: pad + 18 * s, y: (h - iconSize) / 2, width: iconSize, height: iconSize)
        let left = pad + 42 * s
        let rightWidth = 150 * s
        let contentWidth = max(10, bounds.width - left - rightWidth - pad)

        if !thumbView.isHidden {
            let th = min(max(imageHeight, 20), h - 6)
            let tw = min(96 * s, th * 1.8)
            thumbView.frame = NSRect(x: left, y: (h - th) / 2, width: tw, height: th)
        }
        let swatchSize = 18 * s
        swatchView.frame = NSRect(x: left, y: (h - swatchSize) / 2, width: swatchSize, height: swatchSize)
        let titleX = swatchView.isHidden ? left : left + 26 * s
        let titleWidth = max(10, contentWidth - (titleX - left))
        let titleHeight = 20 * s
        titleLabel.frame = NSRect(x: titleX, y: (h - titleHeight) / 2, width: titleWidth, height: titleHeight)
        let pinWidth = 24 * s
        let badgeWidth: CGFloat = pinLabel.stringValue.isEmpty ? 0 : pinWidth
        let detailHeight = 16 * s
        detailLabel.frame = NSRect(x: bounds.width - pad - rightWidth, y: (h - detailHeight) / 2,
                                   width: rightWidth - badgeWidth, height: detailHeight)
        let pinHeight = 18 * s
        pinLabel.frame = NSRect(x: bounds.width - pad - pinWidth, y: (h - pinHeight) / 2, width: pinWidth, height: pinHeight)
    }
}
