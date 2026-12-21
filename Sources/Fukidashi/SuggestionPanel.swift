import AppKit

private final class FlippedStackView: NSStackView {
    override var isFlipped: Bool { true }
}

@MainActor
final class SuggestionPanel: NSPanel {
    var onPromptSelection: ((UUID) -> Void)?

    private let headingLabel = NSTextField(labelWithString: "Fukidashi")
    private let promptPopUp = PromptPopUpButton()
    private let feedbackLabel = NSTextField(wrappingLabelWithString: "")
    private let suggestionLabel = NSTextField(wrappingLabelWithString: "")
    private let progressIndicator = NSProgressIndicator()
    private let progressLabel = NSTextField(labelWithString: L10n.string("Reviewing selection…"))
    private let progressRow = NSStackView()
    private let bodyScrollView = NSScrollView()
    private let bodyStack = FlippedStackView()
    private let stack = NSStackView()
    private var bodyHeightConstraint: NSLayoutConstraint!
    private var contentWidthConstraints: [NSLayoutConstraint] = []
    private var textWidthConstraints: [NSLayoutConstraint] = []
    private let settings: AppSettings

    private static let horizontalInset: CGFloat = 14
    /// Room kept free on the right of the text for the overlay scroller, which
    /// would otherwise draw over the last characters of each line.
    private static let scrollerGutter: CGFloat = 16
    /// Vertical room the header, spacing and insets take outside the body.
    private static let chromeHeight: CGFloat = 60

    /// Set for the duration of a review so every frame of a growing response is
    /// placed on the same side of the caret.
    private var reservedPlacementHeight: CGFloat?

    /// Top-left corner the user dragged the panel to. Later frames keep the top
    /// edge there instead of snapping back to the caret; nil means caret-anchored.
    private(set) var userPlacedTopLeft: NSPoint?
    private var isPlacingProgrammatically = false

    var placementFootprint: NSSize { settings.resultTextStyle.textSize.panelFootprint }

    init(settings: AppSettings) {
        self.settings = settings
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = false
        // Dragging any non-text area moves the panel; the labels keep drags
        // for text selection.
        isMovableByWindowBackground = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(panelDidMove),
            name: NSWindow.didMoveNotification,
            object: self
        )

        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true
        contentView = effect

        headingLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        headingLabel.textColor = .secondaryLabelColor

        promptPopUp.target = self
        promptPopUp.action = #selector(promptSelectionChanged)
        promptPopUp.isHidden = true

        progressIndicator.style = .spinning
        progressIndicator.controlSize = .small
        progressIndicator.isIndeterminate = true
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false

        progressLabel.font = .systemFont(ofSize: 12)
        progressLabel.textColor = .secondaryLabelColor

        progressRow.orientation = .horizontal
        progressRow.alignment = .centerY
        progressRow.spacing = 7
        progressRow.addArrangedSubview(progressIndicator)
        progressRow.addArrangedSubview(progressLabel)
        progressRow.isHidden = true

        for label in [feedbackLabel, suggestionLabel] {
            label.textColor = .labelColor
            label.allowsEditingTextAttributes = true
            label.isSelectable = true
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byWordWrapping
        }

        let headerRow = NSStackView(views: [headingLabel, promptPopUp])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 6

        bodyStack.orientation = .vertical
        bodyStack.alignment = .leading
        bodyStack.spacing = 7
        bodyStack.addArrangedSubview(progressRow)
        bodyStack.addArrangedSubview(feedbackLabel)
        bodyStack.addArrangedSubview(suggestionLabel)
        bodyStack.frame = NSRect(x: 0, y: 0, width: 352, height: 18)

        bodyScrollView.borderType = .noBorder
        bodyScrollView.drawsBackground = false
        bodyScrollView.hasVerticalScroller = true
        bodyScrollView.hasHorizontalScroller = false
        bodyScrollView.autohidesScrollers = true
        bodyScrollView.scrollerStyle = .overlay
        bodyScrollView.documentView = bodyStack
        bodyScrollView.translatesAutoresizingMaskIntoConstraints = false

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(headerRow)
        stack.addArrangedSubview(bodyScrollView)
        effect.addSubview(stack)

        bodyHeightConstraint = bodyScrollView.heightAnchor.constraint(equalToConstant: 18)
        bodyHeightConstraint.isActive = true

        contentWidthConstraints = [headerRow, bodyScrollView]
            .map { $0.widthAnchor.constraint(equalToConstant: 352) }
        textWidthConstraints = [feedbackLabel, suggestionLabel]
            .map { $0.widthAnchor.constraint(equalToConstant: 352 - Self.scrollerGutter) }

        NSLayoutConstraint.activate(contentWidthConstraints + textWidthConstraints + [
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: Self.horizontalInset),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -Self.horizontalInset),
            stack.topAnchor.constraint(equalTo: effect.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -12),
            promptPopUp.widthAnchor.constraint(lessThanOrEqualToConstant: 180),
            progressIndicator.widthAnchor.constraint(equalToConstant: 14),
            progressIndicator.heightAnchor.constraint(equalToConstant: 14)
        ])
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func setPromptProfiles(_ profiles: [PromptProfile], selectedPromptID: UUID) {
        promptPopUp.setProfiles(profiles, selectedPromptID: selectedPromptID)
    }

    /// Draws a response that is still arriving.
    ///
    /// The scroll position is left alone so text streaming in below the fold
    /// cannot yank the reader back to the top mid-sentence.
    func showStreaming(
        _ partial: PartialReview,
        near accessibilityRect: CGRect?,
        heading: String = "Fukidashi"
    ) {
        showHeader(heading, usesPromptPicker: true)
        let feedback = partial.feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestion = partial.suggestion.trimmingCharacters(in: .whitespacesAndNewlines)

        if !feedback.isEmpty || !suggestion.isEmpty {
            progressIndicator.stopAnimation(nil)
            progressRow.isHidden = true
        }

        render(feedback: feedback, suggestion: suggestion)
        present(near: accessibilityRect, resetScroll: false)
    }

    /// - Parameter preservingScroll: Keeps the reader where they are, for the
    ///   final frame of a response they have already begun scrolling through.
    func show(
        result: ReviewResult,
        near accessibilityRect: CGRect?,
        heading: String = "Fukidashi",
        preservingScroll: Bool = false,
        usesPromptPicker: Bool = true,
        placedAt topLeft: NSPoint? = nil
    ) {
        if let topLeft {
            userPlacedTopLeft = topLeft
        }
        progressIndicator.stopAnimation(nil)
        progressRow.isHidden = true
        showHeader(heading, usesPromptPicker: usesPromptPicker)
        let feedback = result.feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        render(
            feedback: feedback,
            suggestion: result.hasSuggestion ? result.suggestion : ""
        )
        present(near: accessibilityRect, resetScroll: !preservingScroll)
    }

    func showLoading(near accessibilityRect: CGRect?, heading: String = "Fukidashi") {
        showHeader(heading, usesPromptPicker: true)
        feedbackLabel.isHidden = true
        suggestionLabel.isHidden = true
        progressRow.isHidden = false
        progressIndicator.startAnimation(nil)
        reservedPlacementHeight = placementFootprint.height
        present(near: accessibilityRect)
    }

    override func orderOut(_ sender: Any?) {
        reservedPlacementHeight = nil
        userPlacedTopLeft = nil
        super.orderOut(sender)
    }

    @objc private func panelDidMove(_ notification: Notification) {
        if !isPlacingProgrammatically {
            userPlacedTopLeft = NSPoint(x: frame.minX, y: frame.maxY)
        }
    }

    private func showHeader(_ heading: String, usesPromptPicker: Bool) {
        headingLabel.stringValue = heading
        headingLabel.isHidden = usesPromptPicker
        promptPopUp.isHidden = !usesPromptPicker
    }

    private func render(feedback: String, suggestion: String) {
        let style = settings.resultTextStyle
        feedbackLabel.attributedStringValue = FeedbackMarkdown.render(feedback, style: style)
        feedbackLabel.isHidden = feedback.isEmpty
        suggestionLabel.attributedStringValue = FeedbackMarkdown.plainText(
            suggestion,
            style: style,
            weight: .medium
        )
        suggestionLabel.isHidden = suggestion.isEmpty
    }

    @objc private func promptSelectionChanged() {
        guard let id = promptPopUp.selectedPromptID else { return }
        onPromptSelection?(id)
    }

    private func present(near accessibilityRect: CGRect?, resetScroll: Bool = true) {
        // The scroll view draws no background, so AppKit cannot infer contrast
        // from the vibrant material behind it and falls back to the knob meant
        // for light content — a near-black bar over a dark panel. Match the knob
        // to the appearance the labels are already drawn for.
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        bodyScrollView.verticalScroller?.knobStyle = isDark ? .light : .dark

        // Preserve the origin before resizing, and never collapse the document
        // view just to measure it: doing so clamps an in-progress scroll to the top.
        let footprint = placementFootprint
        let contentWidth = footprint.width - Self.horizontalInset * 2
        for constraint in contentWidthConstraints {
            constraint.constant = contentWidth
        }
        for constraint in textWidthConstraints {
            constraint.constant = contentWidth - Self.scrollerGutter
        }

        let preservedScrollOrigin = resetScroll ? nil : bodyScrollView.contentView.bounds.origin
        bodyStack.layoutSubtreeIfNeeded()
        let bodyHeight = max(bodyStack.fittingSize.height, 18)
        bodyStack.setFrameSize(NSSize(width: contentWidth, height: bodyHeight))
        bodyHeightConstraint.constant = min(bodyHeight, footprint.height - Self.chromeHeight)
        bodyScrollView.contentView.scroll(to: preservedScrollOrigin ?? .zero)
        bodyScrollView.reflectScrolledClipView(bodyScrollView.contentView)

        contentView?.layoutSubtreeIfNeeded()
        let fittingHeight = stack.fittingSize.height + 24
        let panelSize = NSSize(
            width: footprint.width,
            height: min(max(fittingHeight, 72), footprint.height)
        )
        let origin: NSPoint
        if let topLeft = userPlacedTopLeft {
            origin = NSPoint(x: topLeft.x, y: topLeft.y - panelSize.height)
        } else {
            origin = PanelPositioning.origin(
                for: panelSize,
                near: accessibilityRect,
                gap: 8,
                reservedHeight: reservedPlacementHeight
            )
        }
        isPlacingProgrammatically = true
        setFrame(NSRect(origin: origin, size: panelSize), display: true)
        isPlacingProgrammatically = false
        orderFrontRegardless()
    }

}
