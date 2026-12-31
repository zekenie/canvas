import Arrows
import Canvas
import Keyboard
import Neighbors
import TestKit

// Arrows' lights for Neighbors (`ArrowLightsPlugin`): what the hovered shape points to and what points
// to it, each a query over `arrow` edges and what a stand-in stands for, and the arrows between. What they light on the
// shipped editor is CompositionTests' (NeighborsShippedTests).

/// What points to `#x`: a stand-in for it counts when an arrow comes into the stand-in, or none leaves it.
private let pointedToBy = ":edge-to(#x, arrow|page-link), :edge-to(#x, stands-for):as-drawn(:edge-from(*, arrow), :not(:edge-to(*, arrow))), :start-of(#x, arrow)"

@MainActor let arrowLightTests = Suite("Arrows' lights for Neighbors", [
    test("two lights, in order: what the hovered shape points to, then what points to it, each titled for its list, an arrow's own end among them") {
        let lights = try Registry(plugins: [KeyboardPlugin(), NeighborsPlugin(reach: ReachSettings(reducesMotion: { false })), ArrowLightsPlugin()]).neighborLights.filter(\.isListed)
        expectEqual(lights.map(\.title), ["Points To", "Pointed To By"])
        expectEqual(lights.map { $0.query("#x") }, [":edge-from(#x, arrow|stands-for|page-link), :end-of(#x, arrow)", pointedToBy])
        expect(lights.count == 2 && lights[0].color != lights[1].color, "a color each")
    },
    test("a plain hover shows what the shape points to, and ⌥ what points to it, which the Keyboard Shortcuts window says") {
        let registry = try Registry(plugins: [KeyboardPlugin(), NeighborsPlugin(reach: ReachSettings(reducesMotion: { false })), ArrowLightsPlugin()])
        expectEqual(registry.neighborLights.filter(\.isListed).map(\.keys), [[], .option])
        // A third, listed nowhere: what links to a page by its words lights on a plain hover too.
        let unlisted = registry.neighborLights.filter { !$0.isListed }
        expectEqual(unlisted.map(\.keys), [[]])
        expectEqual(unlisted.map { $0.query("#x") }, [":edge-to(#x, page-link)"])
        expectEqual(unlisted.map(\.color), [registry.neighborLights[1].color], "after the two, and in Pointed To By's color")
        let without = try Registry(plugins: [KeyboardPlugin(), NeighborsPlugin(reach: ReachSettings(reducesMotion: { false }))]).keyboardHelp
        expectEqual(registry.keyboardHelp.filter { !without.contains($0) }, [KeyboardHelpRow(keys: ["⌥X"], title: "Pin What Points to It", place: .canvas),
                                                                                 KeyboardHelpRow(keys: ["⌥ Hover"], title: "Show What Points to It", place: .pointer)])
    },
    test("each light's arrows run between, lit with its shapes and never listed: the arrows an arrow starts or ends") {
        let lights = try Registry(plugins: [KeyboardPlugin(), NeighborsPlugin(reach: ReachSettings(reducesMotion: { false })), ArrowLightsPlugin()]).neighborLights.filter(\.isListed)
        expectEqual(lights.map { $0.between?("#x") }, [":starts-at(#x, arrow)", ":ends-at(#x, arrow)"])
        expectEqual(lights.map { $0.lit("#x") }, [":edge-from(#x, arrow|stands-for|page-link), :end-of(#x, arrow), :starts-at(#x, arrow)", pointedToBy + ", :ends-at(#x, arrow)"])
        expect(lights.allSatisfy { $0.caption == nil }, "no line under a shape it points to or is pointed to by")
    },
    test("ArrowLightsPlugin needs Neighbors, whose lights it adds to") {
        expectThrows(RegistryError.ownerNotInstalled(point: "NeighborLights", owner: .neighbors, contributor: .arrowLights)) {
            _ = try Registry(plugins: [ArrowLightsPlugin()])
        }
    },
])
