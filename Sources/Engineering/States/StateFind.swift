import Canvas
import CoreGraphics
import Find
import Foundation
import Titles

// Find over a state: its name, which names it in Find's list, and its words, each hit marked where the card says it. (Titles' own,
// which rings a pill, says nothing of a kind that hides it.)

@MainActor
enum StateFind {
    static func register(into registrar: inout PluginRegistrar) {
        registrar.findableTexts("state", of: MachineState.self, names: true, texts: { state, _ in
            TitleProperty.folded(state[TitleProperty.self]).map { [FindableText(field: TitleProperty.key.rawValue, text: $0)] } ?? []
        }, rects: { state, _, ranges, _ in rects(of: ranges, in: state, inWords: false) })
        registrar.findableTexts("state words", of: MachineState.self, texts: { state, _ in
            state.props.text.isEmpty ? [] : [FindableText(field: "text", text: state.props.text)]
        }, rects: { state, _, ranges, _ in rects(of: ranges, in: state, inWords: true) })
    }

    /// Where `ranges` are drawn, from the card's top left.
    private static func rects(of ranges: [Range<Int>], in state: ShapeRecord<MachineState>, inWords: Bool) -> [[CGRect]] {
        let name = (TitleProperty.folded(state[TitleProperty.self]) ?? StateStyle.label) as NSString
        let inset = StateWords.inset(isSigned: state[DiffProperty.self] != nil)
        return StateWords.of(state).rects(of: ranges, inWords: inWords, afterNameOf: name.length).map { $0.map { $0.offsetBy(dx: inset, dy: StateStyle.topInset) } }
    }
}
