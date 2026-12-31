import AppKit
import Calendars
import Canvas
import Clipboard
import DecisionModels
import EmbeddingModels
import FormulaFaces
import Formulas
import Foundation
import GitHub
import LanguageModels
import Neighbors
import Prompts
import StickyNotes
import TestKit

/// The product's plugins, for the tests of what ships: the list the app is made of (`ShippedList`,
/// Package.swift's table, which the build puts in a test executable whose line ends `+ shipped`),
/// each plugin made by its name, with a pasteboard, three models, a GitHub, a calendar and folders of the test's own in
/// place of the six that reach outside the process (`OutwardPlugin`: the clipboard's, the language model's,
/// the decision model's, the embedding model's, GitHub's, the calendar's and the skills' folders'), and Neighbors and FormulaFaces with settings of the
/// test's own in place of the system's Reduce Motion (`reach`, and what an answer lights fading in and
/// out), and one day for the formulas that read `today` (`today`). So a test checks exactly what ships,
/// comes out the same on any day, and reaches neither the network nor the user's pasteboard, files or
/// preferences.
///
/// `model` has no default, so no test asks the real model by leaving it out: every test passes a
/// `ScriptedLanguageModel`, but the two live ones. The decision model is a `ScriptedDecisionModel`
/// unless a test passes its own (`decisionModel:`), so every call site that has no use for one
/// reads as before and none reaches TypeSafe; the embedding model is a hashing
/// `ScriptedEmbeddingModel` unless a test passes its own (`embeddingModel:`), its vectors kept in
/// memory only, so none reaches OpenAI or the vector file; GitHub is an empty `ScriptedGitHub` unless a
/// test passes its own (`gitHub:`), whose pages open nowhere, so none runs `gh`, opens a browser or keeps
/// each plugin made by its name, with a pasteboard, three models, a GitHub, a calendar and folders of the test's own in
/// place of the seven that reach outside the process (`OutwardPlugin`: the clipboard's, the language model's,
/// the decision model's, the embedding model's, GitHub's, the calendar's and the skills' folders'), and Neighbors and FormulaFaces with settings of the
/// all six plugins (`ShippedListError.notSupplied`), and only the app and its extension may load
/// it whole.
@MainActor
public enum ShippedPlugins {
    /// The test's own pasteboard, which `plugins`, `registry` and `makeEditor` take when a test
    /// passes none: made when the test first asks, so its editors share it (two boards cutting and
    /// pasting between them), and released as the test ends (TestKit's `afterThisTest`), so no test
    /// sees what another copied, and none touches the user's.
    public static var pasteboard: NSPasteboard {
        if let testPasteboard { return testPasteboard }
        let made = NSPasteboard.withUniqueName()
        testPasteboard = made
        afterThisTest {
            made.releaseGlobally()
            if testPasteboard === made { testPasteboard = nil }
        }
        return made
    }

    private static var testPasteboard: NSPasteboard?

    /// The test's own reach settings (the pulse on, whatever the system's Reduce Motion), which `plugins`,
    /// `registry` and `makeEditor` take when a test passes none: so no test reads the system's setting.
    public static var reach: ReachSettings { ReachSettings(reducesMotion: { false }) }

    /// Skills' folders under a home that isn't there.
    public static var folders: SkillFolders { SkillFolders(home: URL(filePath: "/nowhere", directoryHint: .isDirectory)) }

    /// The day it is for every formula of a test's: 12 December 2026.
    public static let today = FormulaDay(year: 2026, month: 12, day: 12)

    /// A calendar with nothing on it, which `plugins`, `registry` and `makeEditor` take when a test passes none. `source`: one with something.
    public static func calendar(_ source: PretendCalendar = PretendCalendar()) -> CalendarHub {
        var greenwich = Calendar(identifier: .gregorian)
        greenwich.timeZone = .gmt
        let zone = greenwich, now = zone.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 9))!
        return CalendarHub(source: source, clock: { now }, zone: { zone }, open: { _ in })
    }

    /// The shipped list, its clipboard on `pasteboard`, its language model `model`, its decision
    /// model `decisionModel`, its embedding model `embeddingModel`, its GitHub `gitHub`, its calendar `calendar` and its reach's settings `reach`.
    public static func plugins(pasteboard: NSPasteboard = ShippedPlugins.pasteboard, model: any LanguageModel,
                               decisionModel: any DecisionModel = ScriptedDecisionModel(),
                               embeddingModel: any EmbeddingModel = ScriptedEmbeddingModel.hashing(),
                               gitHub: (any GitHubClient)? = nil,
                               calendar: CalendarHub? = nil,
                               reach: ReachSettings = ShippedPlugins.reach) -> [any CanvasPlugin] {
        do {
            return try ShippedList.plugins(supplying: [ClipboardPlugin(pasteboard: pasteboard), LanguageModelsPlugin(model: model),
                                                       DecisionModelsPlugin(model: decisionModel),
                                                       EmbeddingModelsPlugin(model: embeddingModel), GitHubPlugin(client: gitHub ?? ScriptedGitHub(), open: { _ in }),
                                                       CalendarPlugin(hub: calendar ?? ShippedPlugins.calendar()),
                                                       PromptsPlugin(folders: folders, reducesMotion: { true }), NeighborsPlugin(reach: reach),
                                                       FormulasPlugin(today: { today }), FormulaFacesPlugin(reducesMotion: { false })])
        } catch {
            fatalError("The shipped plugins don't load: \(error)")   // ShippedTests' first test says why
        }
    }

    public static func registry(pasteboard: NSPasteboard = ShippedPlugins.pasteboard, model: any LanguageModel,
                                decisionModel: any DecisionModel = ScriptedDecisionModel(),
                                embeddingModel: any EmbeddingModel = ScriptedEmbeddingModel.hashing(),
                                gitHub: (any GitHubClient)? = nil,
                                calendar: CalendarHub? = nil,
                                reach: ReachSettings = ShippedPlugins.reach) throws(RegistryError) -> Registry {
        try Registry(plugins: plugins(pasteboard: pasteboard, model: model, decisionModel: decisionModel, embeddingModel: embeddingModel, gitHub: gitHub, calendar: calendar,
                                      reach: reach))
    }

    /// An editor of the shipped plugins, on the sample board (`SampleBoard`) unless `document` says.
    public static func makeEditor(document: CanvasDocument = SampleBoard.document(), scheduler: any Scheduler = TaskScheduler(),
                                  pasteboard: NSPasteboard = ShippedPlugins.pasteboard, model: any LanguageModel,
                                  decisionModel: any DecisionModel = ScriptedDecisionModel(),
                                  embeddingModel: any EmbeddingModel = ScriptedEmbeddingModel.hashing(),
                                  gitHub: (any GitHubClient)? = nil,
                                  calendar: CalendarHub? = nil) -> CanvasEditor {
        do {
            return CanvasEditor(registry: try registry(pasteboard: pasteboard, model: model, decisionModel: decisionModel,
                                                       embeddingModel: embeddingModel, gitHub: gitHub, calendar: calendar),
                                document: document, scheduler: scheduler)
        } catch {
            fatalError("The shipped plugins don't register: \(error)")   // ShippedTests catches this first
        }
    }
}
