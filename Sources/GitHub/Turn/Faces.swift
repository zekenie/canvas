import Foundation

/// The words of cards, from what's known at a moment. `says` is passed through as it's given: whether it still shows is `Says.shows`'.
/// Times of day, days and thousands are written for `locale` and `timeZone`, the person's own unless a test fixes them.
public enum Faces {
    /// A pull request's. `headline` stands in for GitHub's title until it's known.
    public static func pull(_ name: PullName, headline: String, _ known: Known<PullFacts>, viewer: String?, noticed: Noticed = Noticed(),
                            in stack: StackFacts? = nil, says: String? = nil, now: Date, locale: Locale = .current,
                            timeZone: TimeZone = .current) -> CardFace {
        var face = CardFace(title: known.facts?.title ?? nonEmpty(headline), says: nonEmpty(says))
        let dates = Dates(now: now, locale: locale, timeZone: timeZone)
        switch Reading(known, dates) {
        case .waiting:
            face.isWaiting = true
        case .words(let lines, let last):
            face.lines = lines + (last.map { [byline($0, viewer: viewer, locale: locale)] } ?? [])
            face.head = last?.head
        case .facts(let pull, let stale, let isDim):
            let turn = viewer.map { TurnRule.turn(of: pull, viewer: $0, noticed: noticed, in: stack ?? pull.stack) }
            var lines: [CardFace.Line] = []
            if let turn {
                let since = turn.since.map { turn.whose == .done ? dates.recent($0) : age($0, now: now) }
                lines.append(CardFace.Line(mark(turn.reason), turn.words, trailing: since))
            } else if let state = stateLine(pull, dates) {
                lines.append(state)
            }
            if let line = checkLine(pull, noticed: noticed, said: turn?.reason) { lines.append(line) }
            if let stale, !lines.isEmpty { lines[0].trailing = stale }
            face.lines = lines + [byline(pull, viewer: viewer, locale: locale)]
            face.tone = turn?.whose == .yours && !isDim ? .bright : .dim
            face.head = pull.head
        }
        return face
    }

    /// A stack's: `rows` are its pull requests, the lowest first, each as it's known.
    public static func stack(_ name: StackName, heading: String, _ known: Known<StackFacts>, rows: [Known<PullFacts>], viewer: String?,
                             noticed: [PullName: Noticed] = [:], says: String? = nil, now: Date, locale: Locale = .current,
                             timeZone: TimeZone = .current) -> CardFace {
        var face = CardFace(title: nonEmpty(heading), says: nonEmpty(says))
        let dates = Dates(now: now, locale: locale, timeZone: timeZone)
        switch Reading(known, dates) {
        case .waiting:
            face.isWaiting = true
        case .words(let lines, _):
            face.lines = lines
        case .facts(let stack, let stale, let isDim):
            var pulls: [PullName: PullFacts] = [:]
            for pull in rows.compactMap(\.facts) { pulls[pull.name] = pull }
            var turns: [PullName: Turn] = [:]
            if let viewer {
                for row in stack.rows where row.state == .open {
                    turns[row.name] = pulls[row.name].map { TurnRule.turn(of: $0, viewer: viewer, noticed: noticed[row.name] ?? Noticed(), in: stack) }
                }
            }
            let yours = stack.rows.first { turns[$0.name]?.whose == .yours }

            // One with nothing under it or on it is no stack: said where a stack says how much of it is merged.
            let isAlone = stack.rows.count < 2 && !stack.isGitHubs
            face.note = isAlone ? "Not in a stack" : "\(stack.rows.count { $0.state == .merged }) of \(stack.rows.count) merged"
            if let next = stack.next {
                if let lead = yours ?? (turns[next.name] == nil ? nil : next), let turn = turns[lead.name] {
                    face.lines = [CardFace.Line(mark(turn.reason), "\(lead.name.short) \(turn.words)",
                                                trailing: stale ?? turn.since.map { age($0, now: now) })]
                }
            } else if !stack.rows.isEmpty {
                let isMerged = stack.rows.allSatisfy { $0.state == .merged }
                face.lines = [CardFace.Line(isMerged ? .merged : .closed, isMerged ? "Merged" : "Closed",
                                            trailing: stale ?? stack.rows.compactMap(\.mergedAt).max().map(dates.recent))]
            }
            face.rows = stack.rows.reversed().map { row in
                let pull = pulls[row.name]
                let place: CardFace.Row.Place = switch row.state {
                case .merged: .merged
                case .closed: .closed
                case .open: row.name == stack.next?.name ? .next : .open
                }
                return CardFace.Row(name: row.name, title: pull?.title ?? row.name.short,
                                    words: rowWords(row, pull, turn: turns[row.name], viewer: viewer, dates: dates),
                                    checks: row.state == .open ? pull.flatMap { rowChecks($0.checks) } : nil, place: place)
            }
            face.base = stack.rows.isEmpty ? nil : stack.base
            face.tone = yours != nil && !isDim ? .bright : .dim
            face.head = stack.next.flatMap { pulls[$0.name]?.head }
        }
        return face
    }

    public static func repository(_ name: RepoName, _ known: Known<RepoFacts>, says: String? = nil, now: Date, locale: Locale = .current,
                                  timeZone: TimeZone = .current) -> CardFace {
        var face = CardFace(says: nonEmpty(says))
        let dates = Dates(now: now, locale: locale, timeZone: timeZone)
        switch Reading(known, dates) {
        case .waiting:
            face.isWaiting = true
        case .words(let lines, _):
            face.lines = lines
        case .facts(let repository, let stale, let isDim):
            let branch = repository.main, checks = branch.checks, failed = checks.failed
            if let first = failed.first {
                let more = failed.count > 1 ? ", \(failed.count - 1) more" : ""
                face.lines.append(CardFace.Line(.failed, "\(first.name) failed on \(branch.name)\(more)",
                                                trailing: failed.compactMap(\.endedAt).min().map { age($0, now: now) }))
            } else if checks.waitsSince != nil {
                face.lines.append(CardFace.Line(.running, "Checks waiting for approval", trailing: checks.waitsSince.map { age($0, now: now) }))
            } else if checks.running > 0 {
                face.lines.append(CardFace.Line(.running, "Checks running on \(branch.name)", trailing: checks.startedAt.map { age($0, now: now) }))
            } else if checks.passed > 0, !checks.isCut {
                face.lines.append(CardFace.Line(.passed, "\(branch.name) is passing", trailing: age(checks.endedAt ?? branch.headAt, now: now)))
            }
            if let release = repository.release { face.lines.append(CardFace.Line(.release, release.tag, trailing: dates.recent(release.at))) }
            let open = switch repository.open {
            case 0: "No open pull requests"
            case 1: "1 open pull request"
            default: "\(grouped(repository.open, locale)) open pull requests"
            }
            face.lines.append(CardFace.Line(.pulls, open))
            if let stale { face.lines[0].trailing = stale }
            face.tone = !failed.isEmpty && !isDim ? .bright : .dim
            face.head = branch.head
        }
        return face
    }

    public static func search(_ known: Known<SearchFacts>, now: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> CardFace {
        var face = CardFace()
        switch Reading(known, Dates(now: now, locale: locale, timeZone: timeZone)) {
        case .waiting:
            face.isWaiting = true
        case .words(let lines, _):
            face.lines = lines
        case .facts(let search, let stale, _):
            guard search.count > 0 || !search.found.isEmpty else {
                face.lines = [CardFace.Line(nil, "Nothing found", trailing: stale, isQuiet: true)]
                break
            }
            face.count = max(search.count, search.found.count)
            face.found = search.found.map { found in
                let (mark, words) = standing(found)
                return CardFace.Found(name: found.name, title: nonEmpty(found.title) ?? found.name.short, mark: mark, words: words)
            }
            face.foot = stale
            face.note = ["\(grouped(face.count ?? 0, locale)) found", stale].compactMap { $0 }.joined(separator: ", ")
        }
        return face
    }

    /// That of anything else with a page: how it stands, and who and which. Never bright, as it's nobody's turn. `headline` stands in for what GitHub
    /// calls it until that's known.
    public static func item(_ name: ItemName, headline: String, _ known: Known<ItemFacts>, viewer: String?, now: Date, locale: Locale = .current,
                            timeZone: TimeZone = .current) -> CardFace {
        var face = CardFace(title: name.ownTitle ?? nonEmpty(known.facts?.title) ?? nonEmpty(headline))
        let dates = Dates(now: now, locale: locale, timeZone: timeZone)
        switch Reading(known, dates) {
        case .waiting:
            face.isWaiting = true
        case .words(let lines, _):
            face.lines = lines
        case .facts(let item, let stale, _):
            if case .account = name.thing { face.title = nonEmpty(item.title) ?? face.title }
            let by = item.by.map { by in viewer.map { by.caseInsensitiveCompare($0) == .orderedSame } == true ? "you" : by }
            face.lines = [standing(name, item, dates, locale: locale), identity(name, item, by: by, locale: locale)].compactMap { $0 }
            if let stale, !face.lines.isEmpty { face.lines[0].trailing = stale }
        }
        return face
    }

    /// The first line of anything else with a page: how it stands, and since when.
    private static func standing(_ name: ItemName, _ item: ItemFacts, _ dates: Dates, locale: Locale) -> CardFace.Line? {
        let ago = item.at.map { age($0, now: dates.now) }
        func count(_ count: Int, _ one: String, _ several: String) -> String { count == 1 ? "1 \(one)" : "\(grouped(count, locale)) \(several)" }
        switch name.thing {
        case .issue:
            guard let state = item.state else { return nil }
            let (mark, words): (CardFace.Mark, String) = switch state {
            case .open: (item.isPull ? .pulls : .issue, "Open")
            case .draft: (.draft, "Draft")
            case .merged: (.merged, "Merged")
            case .closed: (.closed, "Closed")
            case .done: (.done, "Closed")
            case .notPlanned: (.notPlanned, "Closed as not planned")
            }
            return CardFace.Line(mark, words, trailing: state == .open || state == .draft ? ago : item.at.map(dates.recent))
        case .commit: return tested(item.checks, or: "No checks", ago)
        case .tree where item.branch != nil: return tested(item.checks, or: "No checks", ago)
        // A tag, or a commit, linked as a branch is.
        case .tree where item.entries == nil: return tested(item.checks, or: nonEmpty(item.title) ?? "No checks", ago)
        case .tree, .file: return nonEmpty(item.title).map { CardFace.Line(nil, $0, trailing: ago) }
        case .release:
            let words = switch item.release {
            case .latest: "Latest release"
            case .early: "Pre-release"
            case .draft: "Draft release"
            case .other, nil: "Release"
            }
            return CardFace.Line(.release, words, trailing: item.at.map(dates.recent))
        case .run:
            let (mark, words): (CardFace.Mark?, String) = switch item.run {
            case .passed: (.passed, "Passed")
            case .failed: (.failed, "Failed")
            case .running: (.running, "Running")
            case .waiting: (.running, "Waiting")
            case .cancelled: (.closed, "Cancelled")
            case .skipped, nil: (nil, "Skipped")
            }
            return CardFace.Line(mark, words, trailing: ago)
        case .account:
            if let open = item.open { return CardFace.Line(.pulls, open == 0 ? "No open pull requests" : count(open, "open pull request", "open pull requests")) }
            return item.repositories.map { CardFace.Line(nil, count($0, "repository", "repositories")) }
        case .page: return nil
        }
    }

    /// What its checks came to, as one line; `or` where it has none to go by.
    private static func tested(_ checks: Checks?, or none: String, _ ago: String?) -> CardFace.Line {
        guard let checks else { return CardFace.Line(nil, none, trailing: ago) }
        if let words = checks.failedWords { return CardFace.Line(.failed, words, trailing: ago) }
        if checks.waitsSince != nil { return CardFace.Line(.running, "Checks waiting for approval", trailing: ago) }
        if checks.running > 0 { return CardFace.Line(.running, "Checks running", trailing: ago) }
        guard checks.passed > 0, !checks.isCut else { return CardFace.Line(nil, none, trailing: ago) }
        return CardFace.Line(.passed, "\(checks.passed) \(checks.passed == 1 ? "check" : "checks") passed", trailing: ago)
    }

    /// The quiet last line of it: who, which, and how big.
    private static func identity(_ name: ItemName, _ item: ItemFacts, by: String?, locale: Locale) -> CardFace.Line? {
        func line(_ parts: String?..., trailing: String? = nil, comments: Int? = nil) -> CardFace.Line {
            CardFace.Line(nil, parts.compactMap { $0 }.joined(separator: " "), trailing: trailing, isQuiet: true, comments: comments)
        }
        let size = item.additions.map { "+\(grouped($0, locale)) \u{2212}\(grouped(item.deletions ?? 0, locale))" }
        switch name.thing {
        case .issue(let number): return line(by, "#\(number)", comments: item.comments.flatMap { $0 > 0 ? $0 : nil })
        case .commit(let hash): return line(by, ItemName.short(hash), trailing: size)
        case .tree where item.branch != nil:
            guard let main = item.main, main != item.branch else { return line("Default branch") }
            switch (item.ahead ?? 0, item.behind ?? 0) {
            case _ where item.ahead == nil: return line(by)
            case (0, 0): return line("Even with \(main)")
            case (0, let behind): return line("\(grouped(behind, locale)) behind \(main)")
            case (let ahead, let behind): return line("\(grouped(ahead, locale)) ahead of \(main)", trailing: behind > 0 ? "\(grouped(behind, locale)) behind" : nil)
            }
        case .tree, .file:
            let bytes = item.bytes.map { Int64($0).formatted(.byteCount(style: .file).locale(locale)) }
            return line(by, trailing: bytes ?? item.entries.map { $0 == 1 ? "1 item" : "\(grouped($0, locale)) items" } ?? size)
        case .release(let tag): return line(by, tag)
        case .run(let id): return line(item.branch, "#\(item.number ?? id)")
        case .account(let login): return line(item.by ?? login, trailing: item.organization)
        case .page: return line(name.pagePlace)
        }
    }

    private static func standing(_ found: SearchFacts.Found) -> (CardFace.Mark, String) {
        switch found.state {
        case .open where found.name.isIssue: (.issue, "open issue")
        case .open: (.pulls, "open pull request")
        case .draft: (.draft, "draft pull request")
        case .merged: (.merged, "merged pull request")
        case .closed: (.closed, "closed pull request")
        case .done: (.done, "closed issue")
        case .notPlanned: (.notPlanned, "issue closed as not planned")
        }
    }

    /// How long ago, as a card says it: "now", "40 min", "2 days".
    public static func age(_ date: Date, now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(date)) / 60), hours = minutes / 60, days = hours / 24
        func count(_ count: Int, _ unit: String) -> String { "\(count) \(unit)\(count == 1 ? "" : "s")" }
        return switch days {
        case 0 where minutes < 1: "now"
        case 0 where hours < 1: "\(minutes) min"
        case 0: count(hours, "hour")
        case ..<14: count(days, "day")
        case ..<63: count(days / 7, "week")
        case ..<365: count(days / 30, "month")
        default: count(days / 365, "year")
        }
    }

    /// The time of day a fact is from, "as of 18:10"; with its day once it isn't today's.
    public static func asOf(_ date: Date, now: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        "as of \(moment(date, now: now, locale: locale, timeZone: timeZone))"
    }

    /// When something was, as a card says a time: "18:10" today, "Tue 18:10" within the week, else "1 Dec 18:10".
    public static func moment(_ date: Date, now: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        Dates(now: now, locale: locale, timeZone: timeZone).moment(date)
    }

    /// Why nothing can be told, in the words of a card that never knew anything; nil for what a card only waits through.
    static func words(of trouble: GitHubTrouble, now: Date) -> String? {
        if case .words(let lines, _) = Reading(Known<Bool>.trouble(trouble, last: nil), Dates(now: now, locale: .current, timeZone: .current)) {
            return lines.first?.words
        }
        return nil
    }

    // MARK: A pull request's lines

    private static func mark(_ reason: Turn.Reason) -> CardFace.Mark? {
        switch reason {
        case .merged: .merged
        case .closed: .closed
        case .waitingOnYou, .askedAgain: .yourTurn
        case .answeredYou, .commented: .comment
        case .pushedSinceYourReview: .pushed
        case .changesAsked: .changes
        case .checkFailed: .failed
        case .conflicts: .conflicts
        case .behind: .behind
        case .merging: .merging
        case .checksRunning, .checksWait: .running
        case .ready, .readyForMaintainer: .ready
        case .youApproved, .approvedAfter: .approved
        case .draft: .draft
        case .askedOfTeam, .waitingOnAuthor, .needsReviewer, .blocked, .waitingOnSomeone: nil
        }
    }

    /// With nobody to say whose turn it is, where the pull request is.
    private static func stateLine(_ pull: PullFacts, _ dates: Dates) -> CardFace.Line? {
        switch pull.state {
        case .merged: CardFace.Line(.merged, "Merged", trailing: pull.mergedAt.map(dates.recent))
        case .closed: CardFace.Line(.closed, "Closed", trailing: pull.closedAt.map(dates.recent))
        case .open: pull.isDraft ? CardFace.Line(.draft, "Draft", trailing: age(pull.createdAt, now: dates.now)) : nil
        }
    }

    /// The worst the first line (`said`) doesn't say. No line rather than a claim: nothing for a commit without checks, and none that counts
    /// what passed where not all of them are known.
    private static func checkLine(_ pull: PullFacts, noticed: Noticed, said: Turn.Reason?) -> CardFace.Line? {
        switch pull.state {
        case .merged: return CardFace.Line(.branch, "into \(pull.base)")
        case .closed: return nil
        case .open: break
        }
        let checks = pull.checks, failed = checks.failed.count, passed = checks.passed, counted = checks.counted
        if let words = checks.failedWords, said != .checkFailed { return CardFace.Line(.failed, words, trailing: "\(failed) of \(counted)") }
        if pull.hasConflicts, said != .conflicts { return CardFace.Line(.conflicts, "Conflicts with \(pull.base)") }
        if pull.isBehind, said != .behind { return CardFace.Line(.behind, "Behind \(pull.base)") }
        if checks.waitsSince != nil { return said == .checksWait ? nil : CardFace.Line(.running, "Checks waiting for approval") }
        let count = checks.isCut ? nil : "\(passed) of \(counted)"
        if checks.running > 0 {
            if said == .checksRunning { return count.map { CardFace.Line(.running, "\($0) passed") } }
            return CardFace.Line(.running, "Checks running", trailing: count)
        }
        guard passed > 0, let count else { return nil }
        if failed > 0 { return CardFace.Line(.passed, "\(count) passed") }
        if let later = laterTry(pull, noticed: noticed) { return CardFace.Line(.passed, "\(passed) passed, \(later)") }
        return CardFace.Line(.passed, "\(passed) \(passed == 1 ? "check" : "checks") passed")
    }

    /// The checks that passed only when they were run again.
    static func passedLater(_ pull: PullFacts, noticed: Noticed) -> [Check] {
        let passed = pull.checks.all.filter { $0.result == .passed }
        // A failure is noticed by its check's name: where two workflows have one of that name, only its try tells which was run again.
        let names = Dictionary(grouping: pull.checks.all, by: \.name).mapValues(\.count)
        let seen = noticed.head == pull.head ? passed.filter { check in
            guard let failed = noticed.failedHere[check.name], failed != check.job else { return false }
            return names[check.name] == 1 || (check.attempt ?? 1) > 1
        } : []
        return seen.isEmpty ? passed.filter { ($0.attempt ?? 1) > 1 } : seen
    }

    /// "e2e on the second try": what passed only when it was run again. This Mac's own sight of the failure names them; failing that, their
    /// try's number.
    private static func laterTry(_ pull: PullFacts, noticed: Noticed) -> String? {
        let later = passedLater(pull, noticed: noticed)
        guard let first = later.first else { return nil }
        let which = later.count == 1 ? first.name : "\(later.count)"
        let attempt = first.attempt ?? 2
        return attempt > 2 ? "\(which) on try \(attempt)" : "\(which) on the second try"
    }

    /// The quiet last line: who, which, how much is said about it and how big it is.
    private static func byline(_ pull: PullFacts, viewer: String?, locale: Locale) -> CardFace.Line {
        let author = viewer.map(pull.author.isLogin) == true ? "you" : pull.author.login
        return CardFace.Line(nil, "\(author) \(pull.name.short)",
                             trailing: "+\(grouped(pull.additions, locale)) \u{2212}\(grouped(pull.deletions, locale))", isQuiet: true,
                             comments: pull.comments > 0 ? pull.comments : nil)
    }

    // MARK: A stack's rows

    private static func rowWords(_ row: StackFacts.Row, _ pull: PullFacts?, turn: Turn?, viewer: String?, dates: Dates) -> String {
        switch row.state {
        case .merged: return (row.mergedAt ?? pull?.mergedAt).map { "Merged \(dates.day($0))" } ?? "Merged"
        case .closed: return "Closed"
        case .open: break
        }
        guard let pull else { return "" }
        if pull.isDraft { return "Draft" }
        // The checks are said at the right and what's asked for above, so a row says where its review is, unless something else is in the way.
        switch turn?.reason {
        case nil, .checkFailed, .checksRunning, .checksWait, .ready, .readyForMaintainer, .approvedAfter, .blocked, .merging, .askedOfTeam,
             .waitingOnSomeone, .waitingOnAuthor:
            if pull.decision == .approved { return "Approved" }
            if let waited = pull.asked.last(where: { $0.of.waitedOn != nil })?.of.waitedOn {
                return "Waiting on \(viewer.map { waited.caseInsensitiveCompare($0) == .orderedSame } == true ? "you" : waited)"
            }
            if pull.decision == .reviewRequired { return "Needs a reviewer" }
            if pull.reviews.contains(where: { $0.says == .approved }) { return "Approved" }
            return turn?.words ?? ""
        default:
            return turn?.words ?? ""
        }
    }

    private static func rowChecks(_ checks: Checks) -> CardFace.Line? {
        if let words = checks.failedWords { return CardFace.Line(.failed, words) }
        if checks.waitsSince != nil { return CardFace.Line(.running, "Waiting for approval") }
        if checks.running > 0 {
            return CardFace.Line(.running, checks.isCut ? "Checks running" : "\(checks.passed) of \(checks.counted) passed")
        }
        return checks.passed > 0 && !checks.isCut ? CardFace.Line(.passed, "\(checks.passed) passed") : nil
    }

    private static func nonEmpty(_ text: String?) -> String? { text?.isEmpty == false ? text : nil }
    private static func grouped(_ number: Int, _ locale: Locale) -> String { number.formatted(.number.locale(locale)) }

    /// What a card has to go on: nothing yet, only why nothing can be told, or facts, with what stands where their age would when they aren't
    /// fresh.
    private enum Reading<Facts: Equatable & Sendable> {
        case waiting
        case words([CardFace.Line], last: Facts?)
        case facts(Facts, stale: String?, isDim: Bool)

        init(_ known: Known<Facts>, _ dates: Dates) {
            switch known {
            case .waiting:
                self = .waiting
            case .facts(let facts, let asOf):
                self = .facts(facts, stale: asOf.map { "as of \(dates.moment($0))" }, isDim: false)
            case .trouble(let trouble, let last):
                switch trouble {
                case .offline:
                    self = last.map { .facts($0, stale: "offline", isDim: false) } ?? .words([CardFace.Line(.offline, "Offline")], last: nil)
                // These pass by themselves: what was last known stands, dim.
                case .tooMuch, .server, .cancelled:
                    if let last {
                        self = .facts(last, stale: nil, isDim: true)
                    } else {
                        self = trouble == .cancelled ? .waiting : .words([CardFace.Line(.offline, "GitHub didn't answer")], last: nil)
                    }
                case .notInstalled:
                    self = .words([CardFace.Line(.notInstalled, "GitHub CLI isn't installed")], last: last)
                case .signedOut:
                    self = .words([CardFace.Line(.signedOut, "Not signed in"), CardFace.Line(nil, "gh auth login", isQuiet: true)], last: last)
                case .notFound:
                    self = .words([CardFace.Line(.noAccess, "Not found, or no access")], last: last)
                case .limited(let until):
                    let when = until.map { " until \(dates.moment($0))" } ?? ""
                    self = .words([CardFace.Line(.limited, "GitHub's limit is used up\(when)")], last: last)
                }
            }
        }
    }

    /// Days and times as the person writes them.
    private struct Dates {
        let now: Date
        let locale: Locale
        let timeZone: TimeZone

        private var calendar: Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return calendar
        }

        private var style: Date.FormatStyle {
            Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone)
        }

        /// How many days of the calendar ago.
        private func daysAgo(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        }

        private func dayOfMonth(_ date: Date) -> String {
            let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
            return date.formatted(isThisYear ? style.day().month(.abbreviated) : style.day().month(.abbreviated).year())
        }

        /// "18:10" today, "Tue 18:10" within the week, else "1 Dec 18:10". A time to come (a limit's) reads the same way. Where a day is told in
        /// halves, today's nearer than half a day can only be one of the two: "6:10", which leaves room for the words beside it.
        func moment(_ date: Date) -> String {
            if daysAgo(date) == 0, abs(date.timeIntervalSince(now)) < 12 * 3600, locale.hourCycle == .oneToTwelve {
                return date.formatted(style.hour(.defaultDigits(amPM: .omitted)).minute())
            }
            let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone))
            return switch daysAgo(date) {
            case 0: time
            case -6...6: "\(date.formatted(style.weekday(.abbreviated))) \(time)"
            default: "\(dayOfMonth(date)) \(time)"
            }
        }

        /// "today", "yesterday", "Sunday", else "1 Dec".
        func day(_ date: Date) -> String {
            switch daysAgo(date) {
            case ...0: "today"
            case 1: "yesterday"
            case 2...6: date.formatted(style.weekday(.wide))
            default: dayOfMonth(date)
            }
        }

        /// How long ago something happened that's over and done: "yesterday" for the day before, else its age.
        func recent(_ date: Date) -> String { daysAgo(date) == 1 ? "yesterday" : Faces.age(date, now: now) }
    }
}
