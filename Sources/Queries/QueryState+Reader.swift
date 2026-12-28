import Canvas
import QueryLanguage
import Topology

extension QueryState {
    /// The file as it is now, to be asked stored queries one shape at a time, in this turn or off the main actor
    /// (`QueryReader`). Takes the file up as a query does, in this turn: the file and Topology's snapshot in the view
    /// asked for, read without observing them, and each word and text format that reads the file alone and takes no text
    /// prepared (`prepare`, each O(1): a value its plugin keeps), with the facts each took, so that nothing a plan uses
    /// but a word with a text waits for the main actor; a word that takes a text is prepared when a plan with it is first
    /// asked. Refused `board_closed` for an editor that has gone and `no_topology` without Topology.
    /// - Parameter facts: notes every fact the words take, those prepared later among them: what keeps answers from one
    ///   reader to the next asks it whether any has moved (`QueryFactsRead.moved(in:)`), and then which of its plans
    ///   read one that has (`QueryReader.factMarks(of:)`).
    public func reader(edges: EdgeView = .resolved, noting facts: QueryFactsRead? = nil) throws(QueryError) -> sending QueryReader {
        guard let editor else { throw .boardClosed }
        guard let topology = editor.topology else { throw .noTopology }
        let file = editor.withoutObservingDocument { editor.file }
        let graph = topology.snapshot(edges)
        let preparer = WordPreparer(vocabulary: vocabulary, graph: graph, noted: facts)
        var words: [String: any Sendable] = [:], formats: [String: any Sendable] = [:]
        var verdicts: [String: MainFacts.Verdict] = [:], problemers: [String: MainFacts.Problemer] = [:]
        var taken: [String: [ObjectIdentifier: Int?]] = [:]
        for (word, declaration) in vocabulary.contributedWords.sorted(by: { $0.key < $1.key })
        where declaration.reads == .file && (declaration.argument == nil || declaration.argumentIsOptional) {
            guard let prepared = preparer.prepare(word, editor: editor) else { continue }
            words[word] = prepared.value
            taken[word] = prepared.facts
            if let verdict = prepared.verdict { verdicts[word] = verdict }
            if let problemer = prepared.problemer { problemers[word] = problemer }
        }
        for (mediaType, format) in vocabulary.textFormats.sorted(by: { $0.key < $1.key }) where format.reads == .file {
            guard let prepared = preparer.prepare(format: mediaType, editor: editor) else { continue }
            formats[mediaType] = prepared.value
            taken[mediaType] = prepared.facts
        }
        countCapture()
        let snapshot = QuerySnapshot(file: file, topology: graph, shown: editor.board, shownPath: editor.boardPath, revision: editor.revision,
                                     editing: editor.editingShapeID, words: words, formats: formats, live: vocabulary.takeLive(editor), token: live.token())
        let main = MainFacts(editor: editor, revision: editor.revision, derived: vocabulary.naming?.derived, verdicts: verdicts, problemers: problemers)
        main.preparer = preparer
        let evaluation = Evaluation(snapshot: snapshot, vocabulary: vocabulary, facts: main)
        evaluation.wordFacts = taken
        return QueryReader(evaluation: evaluation, vocabulary: vocabulary)
    }
}
