import AppKit
import Canvas

/// A script or a picture on its full page: the script's text, read-only, where the board holds it, else its first lines and a way to
/// open it; the picture. Tab walks what there is of the three, and past either end, as Escape and ⌘↑, is the way out.
final class AssetPane: NSView {
    private let file: ShapeID
    private unowned let editor: CanvasEditor
    private let text = ReadText()
    private let picture = AssetPicture()
    private let button = NSButton()
    var leave: (@MainActor () -> Void)?

    override var isFlipped: Bool { true }

    init(_ file: ShapeID, editor: CanvasEditor) {
        self.file = file
        self.editor = editor
        super.init(frame: .zero)
        text.setAccessibilityLabel(editor.accessibleName(of: PartAddress(file)))
        text.leave = { [weak self] in self?.leave?() }
        text.walk = { [weak self] forward in self?.walk(forward: forward) }
        picture.imageScaling = .scaleProportionallyDown
        picture.imageAlignment = .alignTopLeft
        button.title = PageMenuStyle.openInEditor
        button.bezelStyle = .rounded
        button.target = self
        button.action = #selector(open)
        for view in [text, picture, button] as [NSView] { addSubview(view) }
        read()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var stops: [NSView] { [text, picture, button].filter { !$0.isHidden } }

    var entry: NSView { stops.first ?? text }

    private func walk(forward: Bool) {
        let stops = stops
        let next = stops.firstIndex { $0 === window?.firstResponder }.map { $0 + (forward ? 1 : -1) }
        guard let next, stops.indices.contains(next) else {
            leave?()
            return
        }
        window?.makeFirstResponder(stops[next])
    }

    override func cancelOperation(_: Any?) { leave?() }

    /// What the picture and the button have no use for comes up here.
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 48: walk(forward: !event.modifierFlags.contains(.shift))
        case 53: leave?()
        case 126 where event.modifierFlags.contains(.command): leave?()
        default: super.keyDown(with: event)
        }
    }

    func read() {
        guard let asset = editor.shape(inFile: file)?.typed(as: SkillFile.self)?.props.asset else { return }
        let image = asset.data.flatMap { NSImage(data: $0) }.flatMap { $0.size.width > 0 ? $0 : nil }
        picture.image = image
        picture.isHidden = image == nil
        picture.setAccessibilityLabel(editor.accessibleName(of: PartAddress(file)))
        let words = asset.data.flatMap { String(data: $0, encoding: .utf8) } ?? asset.firstLines
        text.isHidden = image != nil
        if image == nil { text.show(words, font: FullStyle.mono, color: PageStyle.ink) }
        button.isHidden = asset.data != nil || editor.savedFile(of: [file]) == nil
    }

    @objc private func open() { editor.promptParts?.folder?.openInEditor(file) }

    /// Lays itself out `width` wide, and says how tall that is.
    func height(for width: CGFloat) -> CGFloat {
        var y: CGFloat = 0
        if let image = picture.image {
            let scale = min(1, width / image.size.width)
            picture.frame = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
            y = picture.frame.maxY
        } else {
            y = text.lay(CGPoint.zero, width: width)
        }
        if !button.isHidden {
            button.sizeToFit()
            button.frame.origin = CGPoint(x: 0, y: y + FullStyle.headingGap)
            y = button.frame.maxY
        }
        return y
    }

    func mark(_ query: String) { text.mark(query) }
}

/// The picture, which the keyboard stops on as it does on a script's words.
private final class AssetPicture: NSImageView {
    override var acceptsFirstResponder: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { bounds.fill() }
}
