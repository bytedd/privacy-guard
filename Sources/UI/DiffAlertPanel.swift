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

        let width: CGFloat = 740
        let height: CGFloat = 490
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
        panel.minSize = NSSize(width: 600, height: 400)
        panel.delegate = self
        panel.center()

        let contentView = NSView(frame: rect)
        contentView.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView = contentView

        // Header
        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = IconLoader.appIcon()
        iconView.imageScaling = .scaleProportionallyUpOrDown

        let titleLabel = NSTextField(labelWithString: L10n.t("检测到剪贴板包含敏感信息（已临时保护剪贴板）", "Sensitive data detected in clipboard (temporarily protected)"))
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = NSFont.systemFont(ofSize: 15, weight: .semibold)

        let detailLabel = NSTextField(
            labelWithString: L10n.t(
                "目标应用：\(appName) (\(appBundleID))   ·   命中规则：\(result.summaryDescription)",
                "Target App: \(appName) (\(appBundleID))   ·   Matched: \(result.summaryDescription)"
            )
        )
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        detailLabel.textColor = .secondaryLabelColor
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

        let originalBox = makeTextContainer(title: L10n.t("原文（红色高亮为敏感内容）", "Original (sensitive data highlighted in red)"), attributedText: origAttr, accentColor: .systemRed)
        let redactedBox = makeTextContainer(title: L10n.t("脱敏后（绿色高亮为替换内容）", "Redacted (replacements highlighted in green)"), attributedText: redAttr, accentColor: .systemGreen)

        let stack = NSStackView(views: [originalBox, redactedBox])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 12

        // Buttons
        let pauseBtn = NSButton(title: L10n.t("暂停防护 5 分钟 (⌘P)", "Pause 5 min (⌘P)"), target: self, action: #selector(onPause))
        pauseBtn.translatesAutoresizingMaskIntoConstraints = false
        pauseBtn.bezelStyle = .rounded
        pauseBtn.keyEquivalent = "p"
        pauseBtn.keyEquivalentModifierMask = [.command]
        pauseBtn.toolTip = L10n.t("临时暂停剪贴板防护 5 分钟（快捷键：⌘P）", "Pause clipboard protection for 5 minutes (Shortcut: ⌘P)")

        let allowBtn = NSButton(title: L10n.t("本次放行原文 (Esc)", "Allow Once (Esc)"), target: self, action: #selector(onAllowOnce))
        allowBtn.translatesAutoresizingMaskIntoConstraints = false
        allowBtn.bezelStyle = .rounded
        allowBtn.keyEquivalent = "\u{1b}" // Esc
        allowBtn.toolTip = L10n.t("恢复原始文本并放行 10 分钟（快捷键：Esc）", "Restore original text and allow for 10 minutes (Shortcut: Esc)")

        let replaceBtn = NSButton(title: L10n.t("保持脱敏文本（推荐） ⏎", "Keep Redacted (Recommended) ⏎"), target: self, action: #selector(onReplace))
        replaceBtn.translatesAutoresizingMaskIntoConstraints = false
        replaceBtn.bezelStyle = .rounded
        replaceBtn.keyEquivalent = "\r" // Enter
        replaceBtn.toolTip = L10n.t("保留已脱敏文本在剪贴板中（快捷键：Return / ⌘W）", "Keep redacted text in clipboard (Shortcut: Return / ⌘W)")

        contentView.addSubview(iconView)
        contentView.addSubview(titleLabel)
        contentView.addSubview(detailLabel)
        contentView.addSubview(stack)
        contentView.addSubview(pauseBtn)
        contentView.addSubview(allowBtn)
        contentView.addSubview(replaceBtn)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            iconView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
            iconView.widthAnchor.constraint(equalToConstant: 40),
            iconView.heightAnchor.constraint(equalToConstant: 40),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),

            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            detailLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),

            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: replaceBtn.topAnchor, constant: -16),

            pauseBtn.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            pauseBtn.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16),

            replaceBtn.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            replaceBtn.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16),

            allowBtn.trailingAnchor.constraint(equalTo: replaceBtn.leadingAnchor, constant: -10),
            allowBtn.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16)
        ])

        self.panel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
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

    private func makeTextContainer(title: String, attributedText: NSAttributedString, accentColor: NSColor) -> NSView {
        let box = NSBox()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderWidth = 1
        box.borderColor = NSColor.separatorColor
        box.fillColor = NSColor.controlBackgroundColor

        let cv = box.contentView!

        let header = NSTextField(labelWithString: title)
        header.translatesAutoresizingMaskIntoConstraints = false
        header.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        header.textColor = accentColor

        let sep = NSBox()
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.boxType = .separator

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textStorage?.setAttributedString(attributedText)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.autoresizingMask = [.width]

        scrollView.documentView = textView

        cv.addSubview(header)
        cv.addSubview(sep)
        cv.addSubview(scrollView)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: cv.topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -12),

            sep.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 7),
            sep.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: cv.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: sep.bottomAnchor, constant: 2),
            scrollView.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 4),
            scrollView.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -4),
            scrollView.bottomAnchor.constraint(equalTo: cv.bottomAnchor, constant: -4)
        ])

        return box
    }

    private func finish(with action: DiffAlertAction) {
        guard !completed else { return }
        completed = true
        panel?.orderOut(nil)
        panel = nil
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
