import AppKit
import Foundation

enum DiffAlertAction {
    case replaceWithRedacted
    case allowOnce
    case pauseFiveMinutes
}

final class DiffAlertPanelController: NSObject, NSWindowDelegate {
    private var panel: NSWindow?
    private var completion: ((DiffAlertAction) -> Void)?
    private var completed = false
    private var previousActiveApp: NSRunningApplication?

    private let maxPreviewUTF16Length = 20_000

    func present(
        appName: String,
        appBundleID: String,
        originalText: String,
        result: ScanResult,
        completion: @escaping (DiffAlertAction) -> Void
    ) {
        if panel != nil {
            finish(with: .replaceWithRedacted)
        }
        self.completion = completion
        self.completed = false
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
            self.previousActiveApp = front
        } else {
            self.previousActiveApp = nil
        }

        let width: CGFloat = 600
        let height: CGFloat = 540
        let rect = NSRect(x: 0, y: 0, width: width, height: height)

        let panel = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = L10n.t("PrivacyGuard — 敏感信息拦截确认", "PrivacyGuard — Sensitive Data Intercepted")
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 560, height: 440)
        panel.delegate = self

        let contentView = NSView(frame: rect)
        panel.contentView = contentView

        // Header (compact centered title & subtitle)
        let titleLabel = NSTextField(labelWithString: L10n.t("检测到剪贴板包含敏感信息（已临时保护剪贴板）", "Sensitive data detected in clipboard (temporarily protected)"))
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.maximumNumberOfLines = 2

        let detailLabel = NSTextField(
            wrappingLabelWithString: L10n.t(
                "目标应用：\(appName) (\(appBundleID)) · 命中规则：\(result.summaryDescription)",
                "Target App: \(appName) (\(appBundleID)) · Matched: \(result.summaryDescription)"
            )
        )
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.alignment = .center
        detailLabel.maximumNumberOfLines = 2
        detailLabel.lineBreakMode = .byTruncatingTail

        // Attributed diff highlighting (truncate very large texts for responsive UI rendering)
        let origRanges = result.matches.map { NSRange(location: $0.startUTF16, length: $0.lengthUTF16) }
        let redRanges = result.matches.map { NSRange(location: $0.redactedStartUTF16, length: $0.redactedLengthUTF16) }

        let (origPreview, origPreviewRanges) = previewSlice(text: originalText, ranges: origRanges)
        let (redPreview, redPreviewRanges) = previewSlice(text: result.redactedText, ranges: redRanges)

        let origAttr = makeHighlightedAttributedString(
            text: origPreview,
            ranges: origPreviewRanges,
            bgColor: NSColor.systemRed.withAlphaComponent(0.20),
            fgColor: NSColor.systemRed
        )
        let redAttr = makeHighlightedAttributedString(
            text: redPreview,
            ranges: redPreviewRanges,
            bgColor: NSColor.systemGreen.withAlphaComponent(0.20),
            fgColor: NSColor.systemGreen
        )

        let originalSection = makeTextSection(
            title: L10n.t("原文（红色高亮为敏感内容）", "Original (sensitive data highlighted in red)"),
            attributedText: origAttr,
            accentColor: .systemRed
        )
        let redactedSection = makeTextSection(
            title: L10n.t("脱敏后（绿色高亮为替换内容）", "Redacted (replacements highlighted in green)"),
            attributedText: redAttr,
            accentColor: .systemGreen
        )

        let textStack = NSStackView(views: [originalSection, redactedSection])
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.orientation = .vertical
        textStack.distribution = .fillEqually
        textStack.alignment = .leading
        textStack.spacing = Space.md

        // Buttons (single centered bottom row, all 3 equal width & height)
        let pauseBtn = AlertActionButton(
            title: L10n.t("暂停防护 5 分钟 (⌘P)", "Pause 5 min (⌘P)"),
            style: .secondary,
            target: self,
            action: #selector(onPause)
        )
        pauseBtn.keyEquivalent = "p"
        pauseBtn.keyEquivalentModifierMask = [.command]
        pauseBtn.toolTip = L10n.t("临时暂停剪贴板防护 5 分钟（快捷键：⌘P）", "Pause clipboard protection for 5 minutes (Shortcut: ⌘P)")

        let allowBtn = AlertActionButton(
            title: L10n.t("本次放行原文 (Esc)", "Allow Once (Esc)"),
            style: .secondary,
            target: self,
            action: #selector(onAllowOnce)
        )
        allowBtn.keyEquivalent = "\u{1b}"
        allowBtn.toolTip = L10n.t("恢复原始文本并放行 10 分钟（快捷键：Esc）", "Restore original text and allow for 10 minutes (Shortcut: Esc)")

        let replaceBtn = AlertActionButton(
            title: L10n.t("保持脱敏文本（推荐） ⏎", "Keep Redacted (Rec.) ⏎"),
            style: .primary,
            target: self,
            action: #selector(onReplace)
        )
        replaceBtn.keyEquivalent = "\r"
        replaceBtn.toolTip = L10n.t("保留已脱敏文本在剪贴板中（快捷键：Return / ⌘W）", "Keep redacted text in clipboard (Shortcut: Return / ⌘W)")

        let buttonStack = NSStackView(views: [pauseBtn, allowBtn, replaceBtn])
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.orientation = .horizontal
        buttonStack.distribution = .fillEqually
        buttonStack.alignment = .centerY
        buttonStack.spacing = Space.md

        contentView.addSubview(titleLabel)
        contentView.addSubview(detailLabel)
        contentView.addSubview(textStack)
        contentView.addSubview(buttonStack)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Space.lg),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Space.margin),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Space.margin),

            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: Space.xs),
            detailLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Space.margin),
            detailLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Space.margin),

            textStack.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: Space.md),
            textStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Space.margin),
            textStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Space.margin),
            textStack.bottomAnchor.constraint(equalTo: buttonStack.topAnchor, constant: -Space.lg),

            originalSection.widthAnchor.constraint(equalTo: textStack.widthAnchor),
            redactedSection.widthAnchor.constraint(equalTo: textStack.widthAnchor),

            buttonStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Space.margin),
            buttonStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Space.margin),
            buttonStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Space.lg),
            buttonStack.heightAnchor.constraint(equalToConstant: 30),

            pauseBtn.heightAnchor.constraint(equalToConstant: 30),
            allowBtn.heightAnchor.constraint(equalToConstant: 30),
            replaceBtn.heightAnchor.constraint(equalToConstant: 30)
        ])

        panel.setContentSize(NSSize(width: width, height: height))
        panel.center()

        self.panel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    private func makeHighlightedAttributedString(
        text: String,
        ranges: [NSRange],
        bgColor: NSColor,
        fgColor: NSColor
    ) -> NSAttributedString {
        let baseFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let boldFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        let attr = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: baseFont,
                .foregroundColor: NSColor.labelColor
            ]
        )
        let totalLen = (text as NSString).length
        for r in ranges where r.location >= 0 && NSMaxRange(r) <= totalLen {
            attr.addAttributes(
                [
                    .backgroundColor: bgColor,
                    .foregroundColor: fgColor,
                    .font: boldFont
                ],
                range: r
            )
        }
        return attr
    }

    private func previewSlice(text: String, ranges: [NSRange]) -> (String, [NSRange]) {
        let nsText = text as NSString
        guard nsText.length > maxPreviewUTF16Length else {
            return (text, ranges)
        }
        let safeRange = nsText.rangeOfComposedCharacterSequences(for: NSRange(location: 0, length: maxPreviewUTF16Length))
        let prefix = nsText.substring(with: safeRange)
        let notice = L10n.t(
            "\n\n[...内容过长，弹窗仅预览前 \(safeRange.length) 字符；剪贴板操作将保留完整文本...]",
            "\n\n[...Text truncated to first \(safeRange.length) chars in preview; clipboard action preserves full text...]"
        )
        let clippedRanges = ranges.filter { $0.location >= 0 && NSMaxRange($0) <= safeRange.length }
        return (prefix + notice, clippedRanges)
    }

    private func makeTextSection(title: String, attributedText: NSAttributedString, accentColor: NSColor) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let header = NSTextField(labelWithString: title)
        header.translatesAutoresizingMaskIntoConstraints = false
        header.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        header.textColor = accentColor

        let box = NSBox()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.boxType = .custom
        box.cornerRadius = Radius.md
        box.borderWidth = 1
        box.borderColor = NSColor.separatorColor
        box.fillColor = NSColor.controlBackgroundColor

        let cv = box.contentView!

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(attributedText)
        textView.textContainerInset = NSSize(width: Space.sm, height: Space.sm)

        scrollView.documentView = textView

        cv.addSubview(scrollView)
        container.addSubview(header)
        container.addSubview(box)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: container.topAnchor),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            box.topAnchor.constraint(equalTo: header.bottomAnchor, constant: Space.xs),
            box.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            box.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            scrollView.topAnchor.constraint(equalTo: cv.topAnchor, constant: Space.xs),
            scrollView.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: Space.xs),
            scrollView.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -Space.xs),
            scrollView.bottomAnchor.constraint(equalTo: cv.bottomAnchor, constant: -Space.xs)
        ])

        return container
    }

    private func finish(with action: DiffAlertAction) {
        guard !completed else { return }
        completed = true
        let targetApp = previousActiveApp
        previousActiveApp = nil
        panel?.orderOut(nil)
        panel = nil
        if let targetApp = targetApp, !targetApp.isTerminated {
            targetApp.activate(options: [])
        }
        let cb = completion
        completion = nil
        cb?(action)
    }

    @objc private func onReplace() {
        finish(with: .replaceWithRedacted)
    }

    @objc private func onAllowOnce() {
        finish(with: .allowOnce)
    }

    @objc private func onPause() {
        finish(with: .pauseFiveMinutes)
    }

    func windowWillClose(_ notification: Notification) {
        // Fail-safe: closing the confirmation window keeps the redacted text instead of allowing raw PII.
        finish(with: .replaceWithRedacted)
    }
}

/// Uniform-size action button for the alert footer (primary always-blue or secondary bordered).
private final class AlertActionButton: NSButton {
    enum Style {
        case primary
        case secondary
    }

    private let buttonStyle: Style
    private let horizontalPadding: CGFloat = 12

    override var wantsUpdateLayer: Bool { true }

    override var intrinsicContentSize: NSSize {
        let base = super.intrinsicContentSize
        return NSSize(width: ceil(base.width) + horizontalPadding * 2, height: max(30, ceil(base.height)))
    }

    init(title: String, style: Style, target: AnyObject?, action: Selector?) {
        self.buttonStyle = style
        super.init(frame: .zero)
        self.translatesAutoresizingMaskIntoConstraints = false
        self.target = target
        self.action = action
        configureStyle()
        setStyledTitle(title)
    }

    required init?(coder: NSCoder) {
        self.buttonStyle = .secondary
        super.init(coder: coder)
        configureStyle()
    }

    private func configureStyle() {
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = Radius.sm
        layer?.masksToBounds = true
        layer?.borderWidth = (buttonStyle == .secondary) ? 1 : 0
    }

    private func setStyledTitle(_ title: String) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let textColor: NSColor = (buttonStyle == .primary) ? .white : .labelColor
        let fontWeight: NSFont.Weight = (buttonStyle == .primary) ? .medium : .regular
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: fontWeight),
                .foregroundColor: textColor,
                .paragraphStyle: paragraph
            ]
        )
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            switch buttonStyle {
            case .primary:
                let baseColor = NSColor.systemBlue
                let fillColor = isHighlighted ? (baseColor.blended(withFraction: 0.22, of: .black) ?? baseColor) : baseColor
                layer?.backgroundColor = fillColor.cgColor
                layer?.borderColor = nil
            case .secondary:
                let baseColor = NSColor.controlBackgroundColor
                let fillColor = isHighlighted ? (baseColor.blended(withFraction: 0.12, of: .labelColor) ?? baseColor) : baseColor
                layer?.backgroundColor = fillColor.cgColor
                layer?.borderColor = NSColor.separatorColor.cgColor
            }
        }
    }
}
