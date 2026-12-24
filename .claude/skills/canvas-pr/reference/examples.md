# The shapes a change comes in

Each example is a pull request in a line or two, the script that draws what was there, and the one that draws the change over it. The first, a feature, is in [SKILL.md](../SKILL.md#an-example).

## Something retired

Teams can no longer invite people by link. The two endpoints go, with the service behind them; an invite's `token` may be null now, and a `state` stands in for `accepted`, which stays in the table.

```draw
api "Teams API" endpoints: "/teams/{id}\nPOST /teams/{id}/invite-link → 201 InviteLink\nDELETE /teams/{id}/invite-link → 204\nPOST /teams/{id}/invites (email) → 201 Invite"
class "InviteLinks" right of "Teams API" (gap: 320) methods: "create(team) → InviteLink\nrevoke(team)"
class "Invites" below "InviteLinks" (gap: wide) left level with "InviteLinks" methods: "send(team, email) → Invite\naccepted?(invite) → Boolean"
table "invites" right of "InviteLinks" (gap: 320) columns: "id bigint pk\ntoken string\naccepted boolean default false"
edge "Teams API"."POST /teams/{id}/invite-link" -> "InviteLinks".create
edge "Teams API"."DELETE /teams/{id}/invite-link" -> "InviteLinks".revoke
edge "Teams API"."POST /teams/{id}/invites" -> "Invites".send
edge "InviteLinks".create -> "invites" channel: writes
edge "Invites".send -> "invites" channel: writes
```

```draw
api "Teams API" endpoints: "- POST /teams/{id}/invite-link\n- DELETE /teams/{id}/invite-link"
class "InviteLinks" diff: removed
table "invites" columns: "~ token string null\n+ state string default 'sent'\n+ check (state in ('sent', 'accepted', 'expired'))"
```

The card that goes stays on the board, marked, and so do its arrows: a reader sees what each endpoint used to reach. `accepted` has no mark, since it's still there; that nothing reads it any more is a line for the reply.

## A column that becomes a table

A user's addresses move from a JSON column to a table of their own, and `Address` takes over checking a postcode from `User`.

```draw
class "User" methods: "default_address → Hash\naddresses=(list)\nvalid_postcode?(address) → Boolean"
class "Address" below "User" (gap: wide) left level with "User"
table "users" right of "User" (gap: 360) columns: "id bigint pk\naddresses jsonb default '[]'"
class "PostcodeClient" right of "Address" (gap: 360) level with "Address" methods: "lookup(postcode, country)"
edge "User".valid_postcode? -> "PostcodeClient".lookup
```

```draw
class "User" methods: "~ default_address → Address\n- addresses=\n- valid_postcode?"
class "Address" methods: "+ valid_postcode? → Boolean"
table "users" columns: "- addresses"
table "addresses" above "users" left level with "users" diff: added columns: "id bigint pk\nuser_id bigint → users.id\nline text\npostcode text\nis_default boolean default false"
edge "User".default_address -> "addresses" channel: reads
edge "Address".valid_postcode? -> "PostcodeClient".lookup
```

The check is one row going and one arriving, each with its arrow to the same place, which is how a duty that moved reads. `Address` was there with nothing the change needs, so the first script draws it with no rows.

## One check that many callers gain

Suspended accounts are turned away: `Account.suspended?` is new, and eleven controllers and jobs now ask it before they do anything.

```draw
class "Requests" methods: "Api::BaseController\nGraphql::Context\nWebhooks::Receiver\nPortal::SessionsController"
class "Scheduled work" below "Requests" (gap: wide) left level with "Requests" methods: "Invoices::IssueJob\nInvoices::RemindJob\nUsage::RollupJob\nReports::DailyJob\nExports::NightlyJob\nTrials::EndJob\nPayouts::RunJob"
class "Account" right of "Requests" (gap: 320)
table "accounts" right of "Account" (gap: 320) columns: "id uuid pk"
```

```draw
class "Account" methods: "+ suspended? → Boolean"
table "accounts" columns: "+ suspended_at timestamptz null"
edge "Requests" -> "Account".suspended? text: "403"
edge "Scheduled work" -> "Account".suspended? text: "skipped"
edge "Account".suspended? -> "accounts" channel: reads
```

Eleven cards with an arrow each would say one thing eleven times. A card named for what the callers are, a row for each, says it once, and one arrow from the card as a whole is all of theirs. This is the one case where a card's title isn't the code's.

## The same change, many times

Every `v1` orders endpoint is deprecated.

```draw
api "Orders API v1" endpoints: "/v1\nGET /v1/orders → 200 [Order]\nPOST /v1/orders → 201 Order\nGET /v1/orders/{id} → 200 Order\nPOST /v1/orders/{id}/cancel → 200 Order"
```

```draw
api "Orders API v1" endpoints: [{"method": "GET", "path": "/v1/orders", "deprecated": true, "diff": "modified"}, {"method": "POST", "path": "/v1/orders", "deprecated": true, "diff": "modified"}, {"method": "GET", "path": "/v1/orders/{id}", "deprecated": true, "diff": "modified"}, {"method": "POST", "path": "/v1/orders/{id}/cancel", "deprecated": true, "diff": "modified"}]
```

No arrows: which endpoints is the whole of it. Fifty go on two or three cards, by the path they share. When only some of a family are touched, the ones left out are what to say in the reply.

## A command line, a library

An export command learns to resume: `export` takes `--resume`, a `resume-status` command is new, and the library's `Exporter.run` returns a `Result` where it used to raise.

```draw
class "shop (CLI)" methods: "export(path, --format)"
class "Exporter" right of "shop (CLI)" (gap: 320) methods: "run(path: String, format: Format)"
edge "shop (CLI)".export -> "Exporter".run
```

```draw
class "shop (CLI)" methods: "~ export(path, --format, --resume)\n+ resume-status(path) → text"
class "Exporter" methods: "~ run(path: String, format: Format, from: Position?) → Result"
class "ExportProgress" below "Exporter" (gap: wide) left level with "Exporter" diff: added methods: "latest(path) → Position?\nsave(Position)"
edge "shop (CLI)".resume-status -> "ExportProgress".latest
edge "Exporter".run -> "ExportProgress".save text: "every 1,000 rows"
```

A program's commands are a card's rows as methods are, with their options as arguments. Its exit codes and what it prints are contracts too, when scripts read them: say a change to them in the reply.

## A big change, in parts

A clinic opens a second site, and nearly everything it keeps now belongs to one: ninety files, and fifteen cards once screens and tests are left out. What a site is stays on top, and the mailer, which was there. Appointments, staff and stock are a part each, on a board of their own. First the parts, and what was there on top and in one of them:

```draw
subboard "Appointments" description: "Booked at a site, and listed a site at a time."
subboard "Staff" below "Appointments" (gap: wide) left level with "Appointments" description: "A shift is worked at a site, and nobody is on two at once."
subboard "Stock" below "Staff" (gap: wide) left level with "Appointments" description: "Each site counts its own medicine, and one can send another some."
class "Mailer" right of "Stock" (gap: 380) methods: "send(to, body)"
```

```draw
api "Appointments API" in "Appointments" endpoints: "GET /appointments → 200 [Appointment]\nPOST /appointments (patient_id, starts_at) → 201 Appointment"
class "Booking" in "Appointments" right of "Appointments API" (gap: 320) methods: "book(patient, starts_at) → Appointment"
table "appointments" in "Appointments" right of "Booking" (gap: 320) columns: "id uuid pk"
edge "Appointments API"."POST /appointments" -> "Booking".book
edge "Booking".book -> "appointments" channel: writes
```

Then the change, on top and in that part:

```draw
class "CurrentSite" right of "Staff" (gap: 380) diff: added methods: "of(request) → Site\nrequire(request) → Site"
table "sites" right of "CurrentSite" (gap: 320) diff: added columns: "id uuid pk\nname text\ntime_zone text"
edge "Appointments" -> "CurrentSite" from: right to: left text: "booked at a site"
edge "Staff" -> "CurrentSite" from: right to: left text: "shifts at a site"
edge "Stock" -> "CurrentSite" from: right to: left text: "counted by site"
edge "Stock" -> "Mailer".send diff: added text: "sends some on"
edge "CurrentSite".of -> "sites" channel: reads
```

```draw
api "Appointments API" endpoints: "~ GET /appointments (site_id?) → 200 [Appointment]\n~ POST /appointments (patient_id, starts_at, site_id) → 201 Appointment"
class "Booking" methods: "~ book(patient, starts_at, site) → Appointment"
table "appointments" columns: "+ site_id uuid → sites.id"
edge "Appointments API"."GET /appointments" -> "CurrentSite".of
edge "appointments".site_id -> "sites".id from: right
```

An arrow to `CurrentSite` is marked because the card is new. The one to `Mailer` has to say it itself: a subboard has no mark, and the mailer stays. Staff and stock are drawn the same way, two scripts each, and so is the nightly job that counts what a site has left: it's in Stock, not in the reply's "not drawn". The top board says it in one look: there are sites now, and these three ask which one they're at. What booking an appointment takes now is for whoever opens Appointments, where the arrow to `CurrentSite` is drawn again, from the endpoint that asks it.
