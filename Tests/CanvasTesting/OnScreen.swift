@_spi(Host) import Canvas

extension CanvasEditor {
    /// The canvas can be seen from now on, or can't, as its window would say (`isOnScreen`), and its services hear it.
    public func setOnScreen(_ isOnScreen: Bool) {
        onScreen = { isOnScreen }
        onScreenDidChange()
    }
}
