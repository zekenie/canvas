"""The graders on an invented pull request: a good board gets full marks, and each way of being wrong loses its own.

    python3 scripts/pr-boards/test_grading.py
"""
import contextlib
import copy
import io
import json
import re
import tempfile
import unittest
import unittest.mock
from pathlib import Path

import prs
from grading import Board, Diff, grade, plain, same, same_card

DIFF = """diff --git a/db/migrate/1_create_refunds.rb b/db/migrate/1_create_refunds.rb
new file mode 100644
--- /dev/null
+++ b/db/migrate/1_create_refunds.rb
@@ -0,0 +1,5 @@
+create_table :refunds do |t|
+  t.references :order, null: false, foreign_key: true
+  t.integer :amount_cents
+end
+remove_column :orders, :refund_note
diff --git a/db/schema.rb b/db/schema.rb
--- a/db/schema.rb
+++ b/db/schema.rb
@@ -9,1 +9,0 @@
-    t.text "refund_note"
diff --git a/config/routes.rb b/config/routes.rb
--- a/config/routes.rb
+++ b/config/routes.rb
@@ -4,0 +4,1 @@
+  post "/orders/:id/refunds", to: "refunds#create"
diff --git a/app/services/orders_service.rb b/app/services/orders_service.rb
--- a/app/services/orders_service.rb
+++ b/app/services/orders_service.rb
@@ -2,1 +2,3 @@
-def cancel(order)
+def cancel(order, refund: false)
+  RefundsService.new.create(order) if refund
+  log_cancel(order)
"""

CASE = {"draws": True,
        "must": ["+ [refunds]", "+ POST /v1/orders/{id}/refunds", "~ cancel", "- orders.refund_note"],
        "arrows": ["+ cancel -> create | [RefundsService]", "- cancel -> [ledger]"],
        "not": ["log_cancel"]}


REPOSITORY = Path(__file__).resolve().parents[2]
# Words any code might say, and so tell no one which pull request a page had in mind.
COMMON = {"account", "accounts", "apply", "cancelservice", "client", "clock", "create", "default", "delete", "deleted", "discard", "email", "event", "events",
          "export", "field", "format", "handlers", "invites", "invoices", "mutations", "options", "order", "orders", "patch", "requests", "revoke", "runjob",
          "start", "state", "status", "table", "token", "types", "update", "users", "version"}


def card(kind, title, at, mark=None, **rows):
    return {"id": title, "kind": kind, "title": title, "at": [[at, 0], [200, 100]], "properties": {**rows, **({"diff": mark} if mark else {})}}


def arrow(a, b, mark=None):
    ends = [{"title": end.split(".")[0], **({"row": end.split(".")[1]} if "." in end else {})} for end in (a, b)]
    return {"id": a + b, "kind": "arrow", "properties": {"diff": mark, "channel": "calls"}, "connection": {"from": ends[0], "to": ends[1]}}


GOOD = [
    card("api", "Shop API", 0, endpoints=[{"header": "/v1/orders"}, {"method": "POST", "path": "/{order_id}/refunds", "diff": "added"}, {"method": "GET", "path": "/{id}"}]),
    card("class", "OrdersService", 300, methods=[{"name": "cancel", "diff": "modified", "was": "cancel(order)"}]),
    card("class", "RefundsService", 600, mark="added", methods=[{"name": "create"}]),
    card("table", "orders", 900, columns=[{"name": "id"}, {"name": "refund_note", "diff": "removed"}]),
    card("table", "refunds", 1200, mark="added", columns=[{"name": "order_id"}, {"name": "amount_cents"}]),
    card("class", "ledger", 1500, methods=[]),
    arrow("OrdersService.cancel", "RefundsService.create"),
    arrow("OrdersService.cancel", "ledger", "removed"),
]


def marks(shapes, case=CASE, diff=Diff(DIFF), **more):
    return {one["name"]: one for one in grade(case, shapes, diff, **more)}


def changed_by(change):
    shapes = copy.deepcopy(GOOD)
    change(shapes)
    return shapes


def changed(change):
    return marks(changed_by(change))


class Grading(unittest.TestCase):
    def test_a_good_board_gets_full_marks(self):
        for name, one in marks(GOOD).items():
            self.assertEqual((one["score"], one["passed"]), (1.0, True), f"{name}: {one['explanation']}")

    def test_what_is_left_out_is_named(self):
        found = changed(lambda shapes: shapes.pop(4))["contracts"]
        self.assertEqual((found["score"], found["passed"]), (0.75, False))
        self.assertIn("+ [refunds]   (not there)", found["explanation"])

    def test_the_wrong_mark_is_no_mark(self):
        def flip(shapes):
            shapes[3]["properties"]["columns"][1]["diff"] = "added"
        found = changed(flip)
        self.assertIn("- orders.refund_note   (marked added)", found["contracts"]["explanation"])

    def test_a_change_may_be_the_old_line_out_and_the_new_one_in(self):
        def split(shapes):
            shapes[1]["properties"]["methods"] = [{"name": "cancel", "diff": "removed"}, {"name": "cancel", "diff": "added"}]
        self.assertEqual(changed(split)["contracts"]["score"], 1.0)

    def test_a_mark_the_diff_does_not_bear_out_is_wrong(self):
        def invent(shapes):
            shapes[1]["properties"]["methods"].append({"name": "refund_everything", "diff": "added"})
        found = changed(invent)["marks"]
        self.assertFalse(found["passed"])
        self.assertIn("added refund_everything", found["explanation"])

    def test_a_column_a_framework_names_is_borne_out(self):
        def made(shapes):
            shapes[4]["properties"]["columns"] += [{"name": "customer_id"}]
        self.assertIn("added customer_id", changed(made)["marks"]["explanation"], "order_id is `references :order`, and nothing says customer")

    def test_a_removed_name_has_to_be_on_a_removed_line(self):
        def wrong(shapes):
            shapes[4]["properties"]["columns"] = [{"name": "amount_cents", "diff": "removed"}]
        self.assertFalse(changed(wrong)["marks"]["passed"])

    def test_a_mark_that_says_changed_has_to_be_in_the_diff_too(self):
        def invent(shapes):
            shapes[1]["properties"]["methods"].append({"name": "ship_everything", "diff": "modified"})
        self.assertIn("modified ship_everything", changed(invent)["marks"]["explanation"])

        def far(shapes):
            shapes[0]["properties"]["endpoints"].append({"method": "GET", "path": "/{id}/invoice", "diff": "modified"})
        self.assertEqual(changed(far)["marks"]["score"], 1.0, "an endpoint's response can change in a file that never says its path")

        def wrapper(shapes):
            shapes[1]["properties"]["methods"].append({"name": "ship_everything", "diff": "modified", "was": "ship_everything() → Boolean"})
        self.assertEqual(changed(wrapper)["marks"]["score"], 1.0, "and what a method gives back, in one it calls")

    def test_a_line_far_below_a_name_changes_it(self):
        after = """class ShippingService:
    def ship_everything(
        self, orders,
    ) -> bool:
        for order in orders:
            pack(order)

            label(order)
            send(order, insured=True)
        return True

    def track(self, order):
        return order.parcel
"""
        diff = Diff("""diff --git a/shipping.py b/shipping.py
--- a/shipping.py
+++ b/shipping.py
@@ -7,3 +7,3 @@
 
             label(order)
-            send(order)
+            send(order, insured=True)
""", lambda side, path: after)
        for name, borne_out in {"ship_everything": True, "ShippingService": True, "track": False, "label": True, "pack": False}.items():
            self.assertEqual(diff.has(name, "modified"), borne_out, name)

    def test_a_removed_comment_is_no_file_name(self):
        diff = Diff("diff --git a/orders.sql b/orders.sql\n--- a/orders.sql\n+++ b/orders.sql\n@@ -1,2 +1,1 @@\n--- a/refund_note is kept\n select 1;\n")
        self.assertTrue(diff.has("refund_note", "removed"))

    def test_a_file_made_deleted_or_moved_names_what_is_in_it(self):
        diff = Diff("""diff --git a/RefundPanel.vue b/RefundPanel.vue
new file mode 100644
--- /dev/null
+++ b/RefundPanel.vue
@@ -0,0 +1 @@
+<template />
diff --git a/OrderPanel.vue b/ReceiptPanel.vue
similarity index 100%
rename from OrderPanel.vue
rename to ReceiptPanel.vue
""")
        self.assertEqual([diff.has("RefundPanel", "added"), diff.has("OrderPanel", "removed"), diff.has("ReceiptPanel", "added"), diff.has("RefundPanel", "removed")], [True, True, True, False])

    def test_a_changed_file_is_no_name_added_or_removed(self):
        for mark in ("added", "removed"):
            def file(shapes):
                shapes[5]["properties"].update(diff=mark)
                shapes[5]["title"] = "orders_service"
            self.assertIn(f"{mark} orders_service", changed(file)["marks"]["explanation"])

    def test_a_private_helper_is_no_contract(self):
        def helper(shapes):
            shapes[1]["properties"]["methods"].append({"name": "log_cancel", "diff": "added"})
            shapes[4]["properties"]["columns"] += [{"name": "amount_cents"}] * 40   # one in forty is over the bar, and still private
        found = changed(helper)["marks"]
        self.assertIn("log_cancel: private", found["explanation"])
        self.assertFalse(found["passed"])

        def longer(shapes):
            shapes[2]["properties"]["methods"].append({"name": "amount_cents_with_log_cancellation"})
        self.assertNotIn("private", marks(changed_by(longer), {**CASE, "not": ["log_cancellation"]})["marks"]["explanation"], "a private name inside a public one")

    def test_an_arrow_cut_and_an_arrow_drawn_are_told_apart(self):
        def uncut(shapes):
            shapes[7]["properties"]["diff"] = None
        found = changed(uncut)["arrows"]
        self.assertEqual((found["score"], found["passed"]), (0.5, False))

    def test_an_arrow_at_a_removed_row_is_cut(self):
        def row_goes(shapes):
            shapes[7]["properties"]["diff"] = None
            shapes[5]["properties"]["diff"] = "removed"
        self.assertEqual(changed(row_goes)["arrows"]["score"], 1.0)

    def test_an_arrow_at_a_removed_endpoint_its_header_names_is_cut(self):
        shapes = [card("api", "Shop API", 0, endpoints=[{"header": "/refunds/notes"}, {"method": "POST", "path": "/", "diff": "removed"}]), card("table", "refunds", 300),
                  {"id": "a", "kind": "arrow", "properties": {}, "connection": {"from": {"title": "Shop API", "row": "POST /refunds/notes"}, "to": {"title": "refunds"}}}]
        case = {"draws": True, "must": [], "arrows": ["- POST /refunds/notes -> [refunds]"]}
        self.assertEqual(marks(shapes, case)["arrows"]["score"], 1.0)

    def test_a_type_is_there_where_a_changed_row_newly_says_it(self):
        def row(**more):
            return [card("api", "Shop API", 0, endpoints=[{"method": "GET", "path": "/orders/{id}", "diff": "modified", "was": "GET /orders/{id} → 200 Order",
                                                           "responses": [{"status": "200", "type": {"words": "Order + Refund[]"}}], **more}])]
        case = lambda name: {"draws": True, "must": [f"+ {name}"]}
        self.assertEqual(marks(row(), case("Refund"))["contracts"]["score"], 1.0)
        self.assertEqual(marks(row(), case("Order"))["contracts"]["score"], 0.0, "it was there before")
        self.assertEqual(marks(row(diff=None), case("Refund"))["contracts"]["score"], 0.0, "nothing says the row changed")

    def test_untidy_boards(self):
        for change, words in [(lambda shapes: shapes.append({"id": "n", "kind": "sticky-note", "title": "Legend", "properties": {}}), "a sticky-note"),
                              (lambda shapes: shapes[1].update(at=[[50, 50], [200, 100]]), "Shop API and OrdersService overlap"),
                              (lambda shapes: shapes.extend(card("class", f"C{number}", 2000 + 300 * number, methods=[]) for number in range(8)), "14 cards, over 12")]:
            self.assertIn(words, changed(change)["tidy"]["explanation"])
        self.assertFalse(marks(GOOD, flagged=2)["tidy"]["passed"])
        self.assertTrue(changed(lambda shapes: shapes.append({"id": "r", "kind": "reference", "properties": {}}))["tidy"]["passed"])   # the app's own way with a long arrow

    def test_a_board_in_parts_is_read_whole_and_each_board_is_tidy_by_itself(self):
        def parts(change=lambda shapes: None):
            def split(shapes):
                shapes += [{"id": f"#{name}", "kind": "subboard", "title": name, "at": [[at, 300], [240, 160]], "board": "root", "properties": {"description": f"{name} by the box."}}
                           for name, at in (("Orders", 0), ("Stock", 300))]
                for shape in shapes[:2]:
                    shape["board"] = "#Orders"
                shapes += [{**card("class", f"C{number}", 300 * number, methods=[]), "board": "#Stock"} for number in range(8)]   # where the first board's cards are
                change(shapes)
            return changed(split)
        for name, one in parts().items():
            self.assertEqual((one["score"], one["passed"]), (1.0, True), f"{name}: {one['explanation']}")
        self.assertIn("14 cards and 2 arrows on 3 boards", parts()["tidy"]["explanation"])
        more = lambda count, on, at=5000: lambda shapes: shapes.extend({**card("class", f"D{number}", at + 300 * number, methods=[]), "board": on} for number in range(count))
        for change, words in [(more(5, "#Stock"), "13 cards on Stock, over 12"), (more(7, "root"), "13 cards, over 12"), (more(1, "#Stock", at=50), "C0 and D0 overlap on Stock"),
                              (lambda shapes: shapes.append({"id": "#Staff", "kind": "subboard", "title": "Staff", "at": [[600, 300], [240, 160]], "properties": {}}), "nothing on Staff"),
                              (lambda shapes: shapes.append({"id": "#", "kind": "subboard", "title": "Staff", "at": [[50, 350], [240, 160]], "properties": {}}), "Orders and Staff overlap")]:
            self.assertIn(words, parts(change)["tidy"]["explanation"])

        def few(shapes):
            shapes[:] = [shape for shape in shapes if not shape["id"].startswith("C")]
        self.assertIn("subboards for 6 cards in all, which one board holds", parts(few)["tidy"]["explanation"])

    def test_a_board_in_parts_says_what_is_on_which(self):
        shapes = [{**card("class", "Booking", 0, methods=[{"name": "book", "diff": "added"}]), "board": "#Desk"}, {**arrow("Booking.book", "ledger"), "board": "#Desk"},
                  card("class", "ledger", 0, methods=[]), {"id": "#Desk", "kind": "subboard", "title": "Desk", "at": [[300, 0], [240, 160]], "properties": {"description": "Booked by hand."}}]
        self.assertEqual(Board(shapes).lines(), ["  subboard Desk: Booked by hand.", "  class ledger", "On the subboard Desk:", "  class Booking", "    + book", "  Booking.book -> ledger (calls)"])

    def test_nothing_drawn(self):
        quiet = {"draws": False, "must": []}
        self.assertEqual({name: one["passed"] for name, one in marks([], quiet).items()}, {"nothing_drawn": True})
        self.assertFalse(marks(GOOD, quiet)["nothing_drawn"]["passed"])

    def test_names(self):
        self.assertTrue(same("POST /v1/orders/{id}/refunds", "POST /orders/{order_id}/refunds"))
        self.assertFalse(same("POST /refunds", "POST /orders/{id}/refunds"), "one step is too little to go by")
        self.assertFalse(same("GET /orders/{id}/refunds", "POST /orders/{id}/refunds"))
        self.assertTrue(same("GET /orders", "GET /api/v2/orders"), "an API's version is under all of it")
        self.assertFalse(same("GET /orders", "GET /shops/{id}/orders"))
        self.assertTrue(same("Fasp::Provider", "Provider"))
        self.assertTrue(same("isPinned", "is_pinned"))
        self.assertTrue(same("TerminateBillingJob.perform(organization)", "TerminateBillingJob"))
        self.assertFalse(same("create", "RefundsService"))

    def test_a_card_is_all_of_its_name(self):
        for board, case in [("Fasp::Provider", "Provider"), ("Versionable (on Article)", "Versionable"), ("type Refund", "Refund"), ("RefundPanel.vue", "RefundPanel"), ("@shop/refunds", "refunds")]:
            self.assertTrue(same_card(board, case), board)
        for board, case in [("Closed to the orders", "orders"), ("Archived refunds", "refunds")]:
            self.assertFalse(same_card(board, case), board)

    def test_one_name_in_two_modules_is_two_things(self):
        for board, case, one in [("Invoices::SyncService", "Refunds::SyncService", False), ("SyncService", "Refunds::SyncService", True), ("Shop::Refunds::SyncService", "Refunds::SyncService", True),
                                 ("Shop::SyncService", "Shop::Refunds::SyncService", True), ("Refunds::Shop::SyncService", "Shop::Refunds::SyncService", False)]:
            self.assertEqual((same_card(board, case), same(f"{board}.call", f"{case}.call")), (one, one), (board, case))

    def test_one_card_may_list_several_classes(self):
        rows = [{"name": name, "diff": "added"} for name in ("Shop::RefundJob", "Shop::LabelJob.perform", "invoice.create", "pay")]
        shapes = [card("class", "Shop jobs", 0, methods=rows), card("table", "labels", 300, columns=[{"name": "id"}]), arrow("Shop jobs.Shop::RefundJob", "labels", "added")]
        case = {"draws": True, "must": ["+ [RefundJob]", "+ [Shop::LabelJob]", "+ [Invoice]", "+ [Stock::RefundJob]"], "arrows": ["+ [Shop::RefundJob] -> [labels]", "+ [Shop::LabelJob] -> [labels]"]}
        found = marks(shapes, case)
        self.assertEqual(found["contracts"]["explanation"].split("\n")[1:], ["+ [Invoice]   (not there)", "+ [Stock::RefundJob]   (not there)"])
        self.assertEqual(found["arrows"]["explanation"].split("\n")[1:], ["+ [Shop::LabelJob] -> [labels]"])

    def test_a_card_is_changed_where_a_row_of_it_is(self):
        found = marks(GOOD, {"draws": True, "must": ["~ [orders]", "~ [OrdersService]", "+ [orders]", "~ [refunds]"]})["contracts"]
        self.assertEqual([line.split("   ")[0] for line in found["explanation"].split("\n")[1:]], ["+ [orders]", "~ [refunds]"])

    def test_a_value_is_added_where_its_rule_says_it_now(self):
        rule = {"text": "status in ('open', 'refunded')", "was": "status in ('open', 'void')", "diff": "modified"}
        found = marks([card("table", "orders", 0, columns=[{"name": "status"}], rules=[rule])], {"draws": True, "must": ["+ refunded", "- void", "+ open", "~ orders.status"]})["contracts"]
        self.assertEqual(found["explanation"].split("\n")[1:], ["+ open   (marked modified)"])

    def test_a_row_may_say_part_of_its_card(self):
        case = {"draws": True, "must": ["+ shop.refund.create", "+ shop.label.create"]}
        found = marks([card("class", "shop (RPC)", 0, methods=[{"name": "refund.create", "diff": "added"}, {"name": "label.print", "diff": "added"}])], case)["contracts"]
        self.assertEqual(found["explanation"], "1 of 2 there, marked right.\n+ shop.label.create   (not there)")
        self.assertEqual(marks([card("class", "shop.refund (RPC)", 0, methods=[{"name": "create", "diff": "added"}])], case)["contracts"]["score"], 0.5)

    def test_an_arrow_from_a_card_of_callers_is_each_of_theirs(self):
        callers, called = card("class", "Requests", 0, methods=[{"name": "ApiController"}, {"name": "PortalController"}]), card("class", "Account", 1, methods=[{"name": "suspended?", "diff": "added"}])
        case = {"draws": True, "must": [], "arrows": ["+ PortalController -> suspended?"]}
        score = lambda *shapes: marks([callers, called, *shapes], case)["arrows"]["score"]
        self.assertEqual(score(arrow("Requests", "Account.suspended?")), 1)
        self.assertEqual(score(arrow("Requests.ApiController", "Account.suspended?")), 0, "one row's arrow is only its own")
        self.assertEqual(score(arrow("Account", "Requests.PortalController")), 0)

    def test_an_arrow_into_a_part_reaches_what_its_words_name(self):
        shapes = [card("class", "Clock", 0, methods=[{"name": "nightly", "diff": "added"}]),
                  {"id": "#Stock", "kind": "subboard", "title": "Stock", "at": [[300, 0], [240, 160]], "board": "root", "properties": {}},
                  *({**card("class", f"Stock::{name}", 0, methods=[{"name": row}]), "board": "#Stock"} for name, row in (("CountJob", "count_all"), ("MoveJob", "move_all")))]
        case = {"draws": True, "must": [], "arrows": ["+ nightly -> [CountJob]"]}
        for words, met in (("runs CountJob", 1), ("runs Stock::CountJob.count_all", 1), ("runs MoveJob", 0), ("counts", 0), ("", 0)):
            into = arrow("Clock.nightly", "Stock")
            into["properties"]["text"] = words
            self.assertEqual(marks([*shapes, into], case)["arrows"]["score"], met, words)
            self.assertEqual(marks([*shapes, into], {**case, "arrows": ["+ nightly -> count_all"]})["arrows"]["score"], float("count_all" in words), words)

    def test_a_header_is_part_of_its_endpoints(self):
        self.assertEqual([row["name"] for row in Board(GOOD).rows if row["card"]["kind"] == "api"], ["POST /v1/orders/{order_id}/refunds", "GET /v1/orders/{id}"])

    def test_no_case_is_an_example_in_the_skill(self):
        words = lambda text: {plain(word) for word in re.findall(r"[A-Za-z_][\w-]*", text)}
        pages = words("\n".join(page.read_text() for page in (REPOSITORY / ".claude/skills/canvas-pr").rglob("*.md")))
        self.assertIn("refundsservice", pages)
        for file in (REPOSITORY / "scripts/pr-boards/cases").glob("*.json"):
            case = json.loads(file.read_text())
            told = {word for word in words("\n".join(case["must"] + case["arrows"] + case["not"])) & pages if len(word) >= 5} - COMMON
            with self.subTest(file.stem):
                self.assertEqual(told, set(), "the pages give its answer away")


class Kept(unittest.TestCase):
    """What a run takes over from another: the drawings whose agents read the same pages, not yet judged."""

    def run_named(self, name, page, **more):
        about = {"arms": ["with", "without"], "cases": [next(iter(prs.cases()))], "repeats": 1, "by": "hand", "build": "b1", "model": "m", "effort": "high", "agent": "a", **more}
        run = prs.Run(Path(self.home.name) / name, about)
        for arm, text in (("with", page), ("without", "the canvas skill")):
            (run.skills(arm) / "canvas").mkdir(parents=True)
            (run.skills(arm) / "canvas/SKILL.md").write_text(text)
        return run

    def setUp(self):
        self.home = tempfile.TemporaryDirectory()
        self.addCleanup(self.home.cleanup)
        self.first = self.run_named("first", "one page")
        for job in self.first.jobs:
            (job.folder / "board").mkdir(parents=True)
            (job.folder / "judge.md").write_text("asked")
            job.save("result", {"reply": job.arm})
            job.save("judged", {})

    def test_only_what_read_the_same_pages_is_kept_and_it_is_judged_again(self):
        second = self.run_named("second", "another page")
        second.keep(self.first)
        self.assertEqual([(job.arm, job.load("result")["kept"], (job.folder / "board").is_dir()) for job in second.done()], [("without", "first", True)])
        self.assertFalse(any(job.load("judged") is not None or (job.folder / "judge.md").exists() for job in second.done()))

    def test_what_was_said_at_a_glance_is_marked_where_it_was_asked(self):
        job, yes = self.first.jobs[0], {"ok": True, "why": "so"}
        self.first.diffs[job.case] = Diff("", lambda side, path: "")
        for name, what in {"board": GOOD, "result": {"reply": "", "flagged": 0}, "read": {"glance": "", "answers": [], "unreadable": []}}.items():
            job.save(name, what)
        self.first.about.update(reader="r", judge="j")
        judged = {"quiz": [], "reply": {name: yes for name in ("gist", "left_out", "true")}}
        for more, found in (({}, None), ({"glance": yes}, True), ({"glance": {"ok": False, "why": "no"}}, False)):
            job.save("judged", {**judged, **more})
            self.assertEqual({one["name"]: one["passed"] for one in job.grade()}.get("glance"), found)

    def test_a_board_says_there_is_none_by_showing_none(self):
        job, yes = self.first.jobs[0], {"ok": True, "why": "so"}
        self.first.diffs[job.case] = Diff("", lambda side, path: "")
        self.first.cases[job.case]["quiz"] = [{"ask": "What goes?", "answer": "None.", "none": True}, {"ask": "What's new?", "answer": "Refunds."}]
        self.first.about.update(reader="r", judge="j")
        job.save("board", GOOD)
        job.save("result", {"reply": "", "flagged": 0})
        job.save("judged", {"quiz": [{"ask": ask, "right": False, "why": "no"} for ask in ("What goes?", "What's new?")], "reply": {name: yes for name in ("gist", "left_out", "true")}})
        for answers, score in ((["It doesn't say.", "It doesn't say."], 0.5), (["The note goes.", "It doesn't say."], 0), (["It doesn’t say"], 0.5), ([], 0)):
            job.save("read", {"glance": "", "answers": answers, "unreadable": []})
            self.assertEqual({one["name"]: one["score"] for one in job.grade()}["reader"], score, answers)

    def test_skills_half_put_together_are_not_taken_for_an_arms(self):
        skills = Path(self.home.name) / "agents"
        for name in ("canvas", "canvas-pr"):
            (skills / f"canvas/skills/{name}").mkdir(parents=True)
            (skills / f"canvas/skills/{name}/SKILL.md").write_text("Draw.\nSee canvas-pr.\n")
        run = prs.Run(Path(self.home.name) / "third", {**self.first.about, "app": "x", "skills": str(skills)})
        world = type("World", (), {"__init__": lambda self, *given: None, "about": lambda self: {"name": "n", "build": "b1"}})
        with unittest.mock.patch.object(prs, "World", world):
            with unittest.mock.patch.object(prs.shutil, "rmtree", side_effect=[None, None, KeyboardInterrupt]), self.assertRaises(KeyboardInterrupt):
                run.open_worlds()
            self.assertFalse(run.skills("without").exists())
            run.open_worlds()
        pages = {arm: [page.read_text() for page in sorted(run.skills(arm).rglob("*.md"))] for arm in ("with", "without")}
        self.assertEqual(pages, {"with": ["Draw.\nSee canvas-pr.\n"] * 2, "without": ["Draw.\n"]})

    def test_a_judging_that_stops_halfway_leaves_no_verdict(self):
        job = self.first.jobs[0]
        job.save("board", [])

        def stops(*asked):
            raise RuntimeError("signed out")

        self.first.by.ask = stops
        with self.assertRaises(RuntimeError):
            job.judge()
        self.assertIsNone(job.load("judged"))

    def test_an_arm_is_with_or_without(self):
        with unittest.mock.patch("sys.argv", ["prs.py", "run", "--app", "x", "--arms", "with,witout"]), contextlib.redirect_stderr(io.StringIO()) as said:
            self.assertRaises(SystemExit, prs.main)
        self.assertIn("witout", said.getvalue())

    def test_a_drawing_with_no_reply_is_no_drawing(self):
        class Quiet:
            busy, cost, usage = True, 0, {}
            def __init__(self, *given, **more): pass
            def ask(self, *given, **more): return ""
            def close(self): pass

        place = type("Place", (), {"kit": lambda self, uses: {"env": {}}})()
        with unittest.mock.patch.object(prs, "Session", Quiet), self.assertRaises(RuntimeError):
            prs.Claude().draw(self.first.jobs[0], place, "Show me", "0" * 32)

    def test_nothing_drawn_another_way_is_kept(self):
        with self.assertRaises(SystemExit):
            self.run_named("second", "one page", model="another").keep(self.first)


if __name__ == "__main__":
    unittest.main()
