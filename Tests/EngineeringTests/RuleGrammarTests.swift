import Engineering
import Foundation
import TestKit

// The rule grammar, pure: the one way a rule is written, however it was typed, pasted or drawn; the columns it names and what it
// never takes for one; a column renamed in it; the marks a rule is instead; and what is said of it without its values.

@MainActor let ruleGrammarTests = Suite("The rule grammar", [
    test("a block's lines: a rule over several is one, to the line that closes its bracket, a quote's line end among them; one nothing closes, or not before another rule, is a rule alone") {
        func joined(_ text: String) -> [String] { RuleGrammar.joined(text.components(separatedBy: "\n")) }
        expectEqual(joined("id uuid\ncheck (\n  a > 0\n  and (b)\n)\nname text"), ["id uuid", "check ( a > 0 and (b) )", "name text"])
        expectEqual(joined("unique (a, b\nlabel varchar(20)\nnote text"), ["unique (a, b", "label varchar(20)", "note text"])
        expectEqual(joined("unique (a, b\nunique (c, d)"), ["unique (a, b", "unique (c, d)"])
        expectEqual(joined("check (a <> 'x\nunique (' or\nb)\nc int"), ["check (a <> 'x unique (' or b)", "c int"])
        expectEqual(joined("unique (a, b)\nc int"), ["unique (a, b)", "c int"])
        expectEqual(joined(""), [""])
    },
    test("a rule is written one way: SQL's words in lower case, one space after a comma and none inside a bracket's ends, names as typed, its constraint's name left out") {
        for (line, written) in [
            ("unique (job_id, number)", "unique (job_id, number)"),
            ("UNIQUE(job_id,number)", "unique (job_id, number)"),
            ("Unique  ( job_id ,  number )", "unique (job_id, number)"),
            ("CONSTRAINT one_number UNIQUE (job_id, number)", "unique (job_id, number)"),
            ("constraint \"One Number\" unique (job_id, number)", "unique (job_id, number)"),
            ("UNIQUE NULLS NOT DISTINCT (a, b)", "unique nulls not distinct (a, b)"),
            ("unique (a, b) WHERE deleted_at IS NULL", "unique (a, b) where deleted_at is null"),
            ("unique (lower(email), tenantId)", "unique (lower(email), tenantId)"),
            ("UNIQUE (LOWER(email), name(20))", "unique (lower(email), name(20))"),
            ("CHECK (total >= 0)", "check (total >= 0)"),
            ("check(a>0 AND b IS NOT NULL)", "check (a>0 and b is not null)"),
            ("CHECK ((total >= 0))", "check (total >= 0)"),
            ("CHECK (((a > 0) AND (b > 0)))", "check ((a > 0) and (b > 0))"),
            ("CHECK ((a > 0) AND (b > 0))", "check ((a > 0) and (b > 0))"),
            ("CHECK (status IN ('OPEN','It''s done'))", "check (status in ('OPEN', 'It''s done'))"),
            ("CHECK ((status = ANY (ARRAY['open'::text, 'done'::text])))", "check (status = any (array['open'::text, 'done'::text]))"),
            ("check (data->>'kind' is not null)", "check (data->>'kind' is not null)"),
            ("CHECK (due > CURRENT_DATE - INTERVAL '1 day')", "check (due > current_date - interval '1 day')"),
            ("check (note ~ E'it\\'s (')", "check (note ~ E'it\\'s (')"),
            ("EXCLUDE USING GIST (room WITH =, tstzrange(starts_at, ends_at) WITH &&)", "exclude using gist (room with =, tstzrange(starts_at, ends_at) with &&)"),
            ("EXCLUDE USING gist (room WITH =) WHERE ((NOT cancelled))", "exclude using gist (room with =) where (not cancelled)"),
            ("unique (a, b) deferrable initially deferred", "unique (a, b) deferrable initially deferred"),
            ("unique (\"job_id\", \"first name\", `kind`)", "unique (job_id, \"first name\", kind)"),
            ("check (\"end\" > \"start\")", "check (\"end\" > start)"),
            ("primary key (a, b)", "primary key (a, b)"),
            // Left open, or with an end too many: as it'd be read once finished.
            ("unique (job_id, number", "unique (job_id, number)"),
            ("unique (job_id, number, ", "unique (job_id, number)"),
            ("unique (", "unique ()"),
            ("check ((a > 0) or (b", "check ((a > 0) or (b))"),
            ("check (status <> 'open", "check (status <> 'open')"),
            ("check (lower(a) = 'x'))", "check (lower(a) = 'x')"),
            ("unique (job_id, number),", "unique (job_id, number)"),
            ("check (a > 0);", "check (a > 0)"),
        ] {
            let said = try require(RuleGrammar.written(line), line)
            expectEqual(said, written, line)
            expectEqual(RuleGrammar.written(said), said, "written again, the same: \(line)")
        }
    },
    test("the rules a table keeps are unique, check, exclude and a primary key's; a column's line, a foreign key and an index are none") {
        expectEqual(["unique (a)", "check (a > 0)", "exclude using gist (a with =)", "constraint c primary key (a)"].map(RuleGrammar.kind), [.unique, .check, .exclude, .primaryKey])
        for line in ["id uuid pk", "unique boolean", "check text", "foreign key (a) references t (x)", "index (a)", "key (a)", ""] {
            expect(RuleGrammar.kind(of: line) == nil && RuleGrammar.written(line) == nil, line)
        }
    },
    test("the columns a rule names: each once, in its order, in any case or in quotes; never a word in a string, a function, a type, a table or one of SQL's own") {
        let columns = ["id", "status", "email", "total", "date", "text", "time", "order", "first name", "createdAt", "data", "length", "room", "during", "end"]
        for (rule, named) in [
            ("unique (email, status)", ["email", "status"]),
            ("unique (lower(email), status)", ["email", "status"]),
            ("unique (email(20), order)", ["email", "order"]),
            ("unique (order, end)", ["order", "end"]),
            ("check (status <> 'email' and status is not null)", ["status"]),
            ("check (STATUS = 'x' and CreatedAt > now())", ["status", "createdAt"]),
            ("check (length(email) > 3)", ["email"]),
            ("check (total::text <> '' and (data->>'status')::date > date '2020-01-01')", ["total", "data"]),
            ("check (createdAt::timestamp with time zone > now())", ["createdAt"]),
            ("check (createdAt at time zone 'utc' > now())", ["createdAt"]),
            ("check (cast(total as text) = 'x')", ["total"]),
            ("check (date > '2020-01-01' and time is not null)", ["date", "time"]),
            ("check (\"first name\" <> '' and \"end\" > 0)", ["first name", "end"]),
            ("check (\"Status\" = 'x')", []),
            ("check (orders.total > 0 and (data).status = 1)", ["total", "data"]),
            ("check (case when total > 0 then true else false end)", ["total"]),
            ("exclude using gist (room with =, during with &&) where (not status)", ["room", "during", "status"]),
            ("unique (email) include (status) where total > 0", ["email", "status", "total"]),
            ("check (now() > '2020-01-01')", []),
        ] {
            expectEqual(RuleGrammar.columns(in: rule, among: columns), named, rule)
        }
    },
    test("a column renamed is renamed wherever its rules name it, in quotes where its new name needs them, and nowhere else") {
        expectEqual(RuleGrammar.renaming("status", to: "state", in: "check (status in ('status', 'x') or STATUS is null)"), "check (state in ('status', 'x') or state is null)")
        expectEqual(RuleGrammar.renaming("number", to: "job number", in: "unique (job_id, number) where number > 0"), "unique (job_id, \"job number\") where \"job number\" > 0")
        expectEqual(RuleGrammar.renaming("job number", to: "number", in: "unique (job_id, \"job number\")"), "unique (job_id, number)")
        expectEqual(RuleGrammar.renaming("finish", to: "end", in: "check (finish > start)"), "check (\"end\" > start)", "one of SQL's words, in quotes")
        expectEqual(RuleGrammar.renaming("length", to: "size", in: "check (length(name) > length)"), "check (length(name) > size)", "the function stays")
        expectEqual(RuleGrammar.renaming("größe", to: "maß", in: "check (größe > 0 and 'ü' <> größe)"), "check (maß > 0 and 'ü' <> maß)")
        expectEqual(RuleGrammar.renaming("other", to: "x", in: "unique (a, b)"), "unique (a, b)")
        expectEqual(RuleGrammar.spelled("check (STATUS = 'X' and CREATEDAT > TOTAL)", as: ["status", "createdAt"]), "check (status = 'X' and createdAt > TOTAL)",
                    "each written as its column is; a name no column has, as typed")
    },
    test("a rule that says only what its columns say themselves is their mark: unique (a), primary key (a, b), where the table has each; one that says more, or names one it hasn't, is a rule") {
        let columns = ["id", "email", "Job", "first name"]
        expectEqual(RuleGrammar.mark(in: "unique (email)", among: columns), .unique("email"))
        expectEqual(RuleGrammar.mark(in: "UNIQUE (JOB)", among: columns), .unique("Job"))
        expectEqual(RuleGrammar.mark(in: "primary key (id, \"first name\")", among: columns), .primaryKey(["id", "first name"]))
        expectEqual(RuleGrammar.mark(in: "primary key (id)", among: columns), .primaryKey(["id"]))
        for rule in ["unique (id, email)", "unique (lower(email))", "unique (email) where id > 0", "unique nulls not distinct (email)", "unique (email) deferrable",
                     "unique (mail)", "primary key (id, mail)", "unique ()", "primary key ()", "check (email)", "unique (email desc)", "exclude (email with =)"] {
            expect(RuleGrammar.mark(in: rule, among: columns) == nil, rule)
        }
    },
    test("what's said of a rule without its values: its kind and its columns") {
        let columns = ["job_id", "status", "shipped_at", "first name"]
        for (rule, said) in [
            ("unique (job_id, status) where status <> 'secret'", "unique (job_id, status)"),
            ("check (status <> 'secret' or shipped_at is not null)", "check (status, shipped_at)"),
            ("check (\"first name\" <> 'Ann')", "check (\"first name\")"),
            ("exclude using gist (job_id with =)", "exclude (job_id)"),
            ("primary key (job_id, gone)", "primary key (job_id)"),
            ("check (now() > '2020-01-01')", "check"),
        ] {
            expectEqual(RuleGrammar.summary(of: rule, among: columns), said, rule)
        }
    },
    test("what a statement writes joins the rules a table has by what each says: one it has keeps its id and its words, in any case; a new one goes after the one written before it; one it leaves out stays") {
        let held = [TableRule(text: "unique (a, b)"), TableRule(text: "check (status <> 'X')")]
        expectEqual(RuleGrammar.merge([TableRule(text: "unique (A, B)"), TableRule(text: "check (status <> 'X')")], onto: held), held)
        let merged = RuleGrammar.merge([TableRule(text: "unique (a, b)"), TableRule(text: "unique (c, d)")], onto: held)
        expectEqual(merged.map(\.text), ["unique (a, b)", "unique (c, d)", "check (status <> 'X')"])
        expectEqual(merged[0].id, held[0].id)
        expectEqual(RuleGrammar.merge([TableRule(text: "check (status <> 'x')")], onto: held).map(\.text), ["unique (a, b)", "check (status <> 'X')", "check (status <> 'x')"],
                    "a value in another case is another value")
    },
    test("a column has one list of values: a check that lists them anew takes the place of the one the table had, under its id; any other rule of the column stays") {
        let held = [TableRule(text: "check (status in ('pending', 'paid'))"), TableRule(text: "check (status <> 'lost')"), TableRule(text: "unique (a, b)")]
        func joined(_ written: String..., onto held: [TableRule]) -> [TableRule] { RuleGrammar.merge(written.map { TableRule(text: $0) }, onto: held) }
        let longer = joined("check (STATUS in ('pending', 'void', 'paid'))", onto: held)
        expectEqual(longer.map(\.text), ["check (STATUS in ('pending', 'void', 'paid'))", "check (status <> 'lost')", "unique (a, b)"])
        expectEqual(longer.map(\.id), held.map(\.id))
        expectEqual(joined("check (tags <@ array['b'])", onto: [TableRule(text: "check (tags <@ array['a'])")]).map(\.text), ["check (tags <@ array['b'])"], "an array's")
        expectEqual(joined("check (code in (1, 2))", onto: [TableRule(text: "check (code in (1))")]).map(\.text), ["check (code in (1, 2))"], "numbers")
        expectEqual(joined("check (kind in ('a'))", onto: held).count, 4, "another column's is another rule")
        for more in ["check (status in ('a') or status is null)", "check (status not in ('a'))", "check (lower(status) in ('a'))", "check (status in (select s from t))"] {
            expectEqual(joined(more, onto: held).count, 4, "\(more) says more than a list")
        }
        // Two lists of one column written together are two rules, and stay so however often they're written.
        let two = ["check (status in ('a', 'b'))", "check (status in ('b', 'c'))"]
        let both = joined(two[0], two[1], onto: [])
        expectEqual(both.map(\.text), two)
        expectEqual(joined(two[0], two[1], onto: both), both)
    },
    test("a column is typed where one can be: after the rule's bracket or a comma, and at a name inside the brackets or after where") {
        func slot(_ marked: String) -> String? {
            let caret = (marked as NSString).range(of: "|").location
            let line = marked.replacingOccurrences(of: "|", with: "")
            return RuleGrammar.slot(in: line, at: caret).map { (line as NSString).substring(with: $0) }
        }
        for (line, typed) in [("unique (|", ""), ("unique (job_id,|", ""), ("unique (job_id, |", ""), ("unique (jo|", "jo"), ("unique (jo|b_id, number)", "job_id"), ("check (a > 0 and sta|", "sta"),
                              ("unique (a, b) where de|", "de"), ("unique (\"first na|", "\"first na"), ("check (lower(em|", "em")] {
            expectEqual(slot(line), typed, line)
        }
        for line in ["unique|", "unique |", "|unique (a)", "unique (a)|", "check (status = 'op|", "check (a > 1|", "check (a |", "check (a::te|", "unique (\"a b\"|)", "id uuid|"] {
            expect(slot(line) == nil, line)
        }
    },
])
