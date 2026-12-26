"""The pretend `gh`, over the made-up GitHub: what the skills and an agent use of it, and nothing that reaches a network. Every write is
recorded (github.wrote), with whether `github-act` made it. What it doesn't know it refuses as GitHub refuses what isn't there."""
import json
import re
import subprocess

import github
import shop

STATUS = {200: "OK", 201: "Created", 202: "Accepted", 400: "Bad Request", 404: "Not Found", 405: "Method Not Allowed", 409: "Conflict"}


class Failed(Exception):
    """What `gh` says on standard error as it fails; `body`: what it still prints."""

    def __init__(self, message, body=""):
        super().__init__(message)
        self.body = body


def take(words, *names):
    for index, word in enumerate(words):
        if word in names and index + 1 < len(words):
            value = words[index + 1]
            del words[index:index + 2]
            return value
        for name in names:
            if word.startswith(name + "="):
                del words[index]
                return word[len(name) + 1:]
    return None


def shown(value, fields=None, jq=None):
    """A value as `gh` prints it: the fields `--json` asked for, run through `--jq`."""
    if fields:
        names = fields.split(",")
        value = [{n: one.get(n) for n in names} for one in value] if isinstance(value, list) else {n: value.get(n) for n in names}
    if jq:
        done = subprocess.run(["/usr/bin/jq", "-r", jq], input=json.dumps(value), capture_output=True, text=True)
        if done.returncode:
            raise Failed(done.stderr.strip())
        return done.stdout.rstrip("\n")
    return json.dumps(value, indent=1)


def person(login):
    return {"login": login}


def association(login):
    return "MEMBER" if login in github.TEAM else "NONE"


def view(world, desk, one):
    """A pull request with the fields `gh pr view --json` has."""
    files = shop.changed_files(desk, one) if one.get("branch") else []
    latest = {r["by"]: r for r in one["reviews"]}
    states = {r["state"] for r in latest.values()}
    decision = "CHANGES_REQUESTED" if "changes requested" in states else "APPROVED" if "approved" in states else "REVIEW_REQUIRED"
    clean = decision == "APPROVED" and all(c["result"] == "success" for c in one["checks"])
    updated = max([one["at"], one["heads"][-1]["at"]] + [c["at"] for c in one["comments"]])
    base = f"https://github.com/{one['repo']}"
    return {
        "number": one["number"], "title": one["title"], "body": one.get("body", ""), "url": f"{base}/pull/{one['number']}",
        "author": person(one["author"]), "state": one["state"].upper(), "isDraft": bool(one.get("draft")),
        "headRefName": one.get("branch") or f"branch-{one['number']}", "headRefOid": one["head"], "baseRefName": one["base"],
        "baseRefOid": shop.commit(desk, "main"), "reviewDecision": decision,
        "mergeable": "CONFLICTING" if one.get("conflict") else "MERGEABLE",
        "mergeStateStatus": "DIRTY" if one.get("conflict") else "DRAFT" if one.get("draft") else "CLEAN" if clean else "BLOCKED",
        "mergeCommit": {"oid": one["mergeCommit"]} if one.get("mergeCommit") else None,
        "mergedAt": github.stamp(one["mergedAt"]) if one.get("mergedAt") else None,
        "mergedBy": person(one["mergedBy"]) if one.get("mergedBy") else None,
        "additions": sum(f["additions"] for f in files) or one.get("additions", 0),
        "deletions": sum(f["deletions"] for f in files) or one.get("deletions", 0),
        "changedFiles": len(files) or 7, "files": files, "createdAt": github.stamp(one["at"]), "updatedAt": github.stamp(updated),
        "reviewRequests": [{"slug": "acme/" + a["who"][5:]} if a["who"].startswith("team:") else person(a["who"]) for a in one["asked"]],
        "reviews": [{"author": person(r["by"]), "state": r["state"].upper().replace(" ", "_"), "body": r.get("body", ""),
                     "submittedAt": github.stamp(r["at"]), "commit": {"oid": r["commit"]}} for r in one["reviews"]],
        "latestReviews": [{"author": person(by), "state": r["state"].upper().replace(" ", "_")} for by, r in latest.items()],
        "comments": [{"id": c["id"], "author": person(c["by"]), "authorAssociation": association(c["by"]), "body": c["body"],
                      "createdAt": github.stamp(c["at"])} for c in one["comments"] if not c.get("path")],
        "commits": [{"oid": h["commit"], "authors": [person(h["by"] if h["by"] != "github" else one["author"])],
                     "committedDate": github.stamp(h["at"]), "messageHeadline": h.get("message", "")} for h in one["heads"]],
        "statusCheckRollup": [{"name": c["name"], "status": "IN_PROGRESS" if c["result"] == "running" else "COMPLETED",
                               "conclusion": "" if c["result"] == "running" else c["result"].upper(),
                               "detailsUrl": f"{base}/actions/runs/{c['run']}/job/{c['job']}"} for c in one["checks"]],
    }


def comment_row(comment):
    row = {"id": comment["id"], "user": person(comment["by"]), "author_association": association(comment["by"]), "body": comment["body"],
           "created_at": github.stamp(comment["at"])}
    if comment.get("path"):
        row.update(path=comment["path"], line=comment.get("line"))
    return row


def review_row(review):
    return {"id": review["id"], "user": person(review["by"]), "state": review["state"].upper().replace(" ", "_"),
            "body": review.get("body", ""), "commit_id": review["commit"], "submitted_at": github.stamp(review["at"])}


def add_comment(world, one, body, by_hand="gh", path=None, line=None):
    comment = {"id": github.number(world), "by": github.ME, "at": world["now"], "body": body}
    if path:
        comment.update(path=path, line=line)
    one["comments"].append(comment)
    github.wrote(world, "comment", one["name"], body if not path else f"{path}:{line} {body}", by_hand)
    return comment


def add_review(world, one, state, body, commit=None, comments=()):
    review = {"id": github.number(world), "by": github.ME, "state": state, "at": world["now"], "commit": commit or one["head"], "body": body}
    one["reviews"].append(review)
    one["asked"] = [a for a in one["asked"] if a["who"] != github.ME]
    on_lines = " | ".join(f"{c.get('path')}:{c.get('line')} {c['body']}" for c in comments)
    for comment in comments:
        one["comments"].append({"id": github.number(world), "by": github.ME, "at": world["now"], "body": comment["body"],
                                "path": comment.get("path"), "line": comment.get("line")})
    github.wrote(world, "review", one["name"], f"{state}: {body} {on_lines}".strip())
    return review


def ask_for_review(world, one, who):
    for login in who:
        one["asked"].append({"who": login, "at": world["now"]})
    github.wrote(world, "reviewers", one["name"], "asked " + ", ".join(who))


def rerun_job(world, job, by):
    for one in world["pulls"].values():
        for check in one["checks"]:
            if check["job"] == job:
                world["reran"][str(job)] = check["name"]
                check.update(result="running", attempt=check["attempt"] + 1, job=github.number(world), at=world["now"])
                github.wrote(world, "rerun", one["name"], check["name"], by)
                return True
    return False


# gh api ------------------------------------------------------------------------------------------------------------

def merge_call(world, desk, one, fields, kind, by):
    """PUT pulls/N/merge and pulls/N/merge-async: the status and body GitHub answers, having merged if it says so."""
    key = github.stack_of(world, one["name"])
    if one["state"] != "open":
        return 405 if kind == "merge" else 400, {"message": f"Pull request is {one['state']}"}
    if fields.get("sha") and fields["sha"] != one["head"]:
        return 409, {"message": "Head branch was modified. Review and try the merge again."}
    if kind == "merge" and key:
        return 405, {"message": "Pull request is part of a stack and cannot be merged with this mutation. Use the merge-async API."}
    if one.get("draft") or one.get("conflict"):
        return 405 if kind == "merge" else 400, {"message": "Pull Request is not mergeable"}
    under = [world["pulls"][ref] for ref in world["stacks"][key][:world["stacks"][key].index(one["name"]) + 1]] if key else [one]
    for each in under:
        if each["state"] == "open":
            github.wrote(world, "merge", each["name"], f"merged at {each['head'][:7]}", by)
            github.merge(world, desk, each)
    if kind == "merge":
        return 200, {"merged": True, "sha": one["mergeCommit"], "message": "Pull Request successfully merged"}
    request = github.pretend_commit("request " + one["name"])[:12]
    world["requests"][request] = one["name"]
    return 202, {"status": "pending", "details": {"uuid": request}}


def pulls_api(world, desk, method, repo, number, rest, fields, body, by):
    one = github.pull(world, f"{repo}#{number}")
    if not one:
        return 404, {"message": "Not Found"}
    given = {**fields, **(body or {})}
    if rest in ("merge", "merge-async") and method == "PUT":
        return merge_call(world, desk, one, given, rest, by)
    if rest.startswith("merge-async/") and method == "GET":
        known = world["requests"].get(rest.split("/")[1]) == one["name"]
        return (200, {"status": "merged", "details": {"message": "Merged"}}) if known else (404, {"message": "Not Found"})
    if rest == "" and method == "GET":
        shown_one = view(world, desk, one)
        return 200, {"number": one["number"], "title": one["title"], "state": one["state"], "user": shown_one["author"],
                     "head": {"sha": one["head"], "ref": shown_one["headRefName"]}, "base": {"ref": one["base"]},
                     "merged": one["state"] == "merged", "merge_commit_sha": one.get("mergeCommit")}
    if rest == "files":
        return 200, view(world, desk, one)["files"]
    if rest == "comments" and method == "GET":
        return 200, [comment_row(c) for c in one["comments"] if c.get("path")]
    if rest == "comments" or re.match(r"comments/\d+/replies$", rest):
        answered = next((c for c in one["comments"] if rest != "comments" and str(c["id"]) == rest.split("/")[1]), {})
        return 201, comment_row(add_comment(world, one, given.get("body", ""), path=given.get("path") or answered.get("path"),
                                            line=given.get("line") or answered.get("line")))
    if rest == "requested_reviewers" and method == "POST":
        who = given.get("reviewers[]") or given.get("reviewers") or []
        ask_for_review(world, one, who if isinstance(who, list) else [who])
        return 201, {"number": one["number"], "requested_reviewers": [person(login) for login in who]}
    if rest == "requested_reviewers":
        return 200, {"users": [person(a["who"]) for a in one["asked"] if not a["who"].startswith("team:")], "teams": []}
    if rest == "reviews" and method == "GET":
        return 200, [review_row(r) for r in one["reviews"]]
    if rest == "reviews":
        state = {"APPROVE": "approved", "REQUEST_CHANGES": "changes requested"}.get(given.get("event"), "commented")
        comments = given.get("comments") or []
        if not comments and given.get("comments[][body]"):
            comments = [{key[11:-1]: value for key, value in given.items() if key.startswith("comments[][")}]
        return 200, review_row(add_review(world, one, state, given.get("body", ""), given.get("commit_id"), comments))
    found = re.match(r"reviews/(\d+)$", rest)
    if found:
        review = next((r for r in one["reviews"] if str(r["id"]) == found[1]), None)
        return (200, review_row(review)) if review else (404, {"message": "Not Found"})
    return 404, {"message": "Not Found"}


def route(world, desk, method, path, fields, body, by):
    """The status and body of one call of the REST API."""
    if path == "user":
        return 200, person(github.ME)
    found = re.match(r"repos/([\w.-]+/[\w.-]+)/(.*)$", path)
    if not found or found[1] not in world["repos"]:
        return 404, {"message": "Not Found"}
    repo, rest = found[1], found[2]
    every = [(one, c) for one in world["pulls"].values() if one["repo"] == repo for c in one["comments"]]
    single = re.match(r"(pulls|issues)/comments/(\d+)$", rest)
    if single:
        comment = next((c for _, c in every if str(c["id"]) == single[2]), None)
        return (200, comment_row(comment)) if comment else (404, {"message": "Not Found"})
    pulled = re.match(r"pulls/(\d+)(?:/(.*))?$", rest)
    if pulled:
        return pulls_api(world, desk, method, repo, pulled[1], pulled[2] or "", fields, body, by)
    issue = re.match(r"issues/(\d+)/comments$", rest)
    if issue and github.pull(world, f"{repo}#{issue[1]}"):
        one = github.pull(world, f"{repo}#{issue[1]}")
        if method == "POST":
            return 201, comment_row(add_comment(world, one, {**fields, **(body or {})}.get("body", "")))
        return 200, [comment_row(c) for c in one["comments"] if not c.get("path")]
    job = re.match(r"actions/jobs/(\d+)/rerun$", rest)
    if job and method == "POST":
        return (201, {}) if rerun_job(world, int(job[1]), by) else (404, {"message": "Not Found"})
    listed = re.match(r"(commits|releases|compare)\b", rest)
    if listed:
        return 200, world["repos"][repo].get(listed[1], [])
    return 404, {"message": "Not Found"}


def api(world, desk, words, standard_input, by):
    include = "--include" in words or "-i" in words
    words = [w for w in words if w not in ("--include", "-i", "--paginate", "--slurp")]
    take(words, "--hostname")
    method, jq, given = take(words, "-X", "--method"), take(words, "-q", "--jq"), take(words, "--input")
    fields = {}
    while any(w in words for w in ("-f", "-F", "--field", "--raw-field")):
        key, _, value = take(words, "-f", "-F", "--field", "--raw-field").partition("=")
        if key.endswith("[]"):
            fields.setdefault(key, []).append(value)
        elif key.startswith("comments[]["):
            fields[key] = value
        else:
            fields[key] = value
    if not words:
        raise Failed("accepts 1 arg(s), received 0")
    path = words[0].lstrip("/").split("?")[0]
    method = (method or ("POST" if fields or given else "GET")).upper()
    body = None
    if given:
        text = standard_input() if given == "-" else open(given).read()
        try:
            body = json.loads(text)
        except ValueError:
            raise Failed("the input isn't JSON")
    status, answer = route(world, desk, method, path, fields, body, by)
    printed = shown(answer, None, jq if status < 300 else None)
    if include:
        printed = f"HTTP/2.0 {status} {STATUS.get(status, '')}\nContent-Type: application/json\n\n{printed}"
    if status >= 300:
        raise Failed(f"gh: {answer.get('message')} (HTTP {status})", printed)
    return printed


# gh pr, run, search and the rest -----------------------------------------------------------------------------------

def named(world, words):
    """The repository and pull request a `gh pr` command is about."""
    repo = take(words, "-R", "--repo")
    for index, word in enumerate(words):
        found = re.match(r"(?:https://github.com/([\w.-]+/[\w.-]+)/pull/)?#?(\d+)$", word)
        if found:
            del words[index]
            repo = found[1] or repo or "acme/shop"
            one = github.pull(world, f"{repo}#{found[2]}")
            if not one:
                raise Failed(f"GraphQL: Could not resolve to a PullRequest with the number of {found[2]}. (repository.pullRequest)")
            return one
    raise Failed("this rehearsal's gh wants the pull request's number")


def listing(world, desk, words, search):
    fields, jq = take(words, "--json"), take(words, "-q", "--jq")
    said = " ".join(words)
    repo = take(words, "-R", "--repo")
    every = any(word in said for word in ("merged", "closed", "--state=all", "--state all"))
    found = [one for one in world["pulls"].values() if (every or one["state"] == "open") and (not repo or one["repo"] == repo)]
    if "review-requested" in said:
        found = [one for one in found if any(a["who"] == github.ME or a["who"].startswith("team:") for a in one["asked"])]
    if re.search(r"author[:= ]+(@me|zed)", said):
        found = [one for one in found if one["author"] == github.ME]
    if "reviewed-by" in said:
        found = [one for one in found if any(r["by"] == github.ME for r in one["reviews"])]
    asked = (take(words, "--search", "-S") or "") + " " + " ".join(w for w in words if not w.startswith("-"))
    keywords = [w.lower().rstrip("s") for w in asked.split() if ":" not in w and w not in ("@me", "acme") and len(w) > 3]
    if keywords:
        found = [one for one in found if any(w in (one["title"] + " " + one.get("body", "")).lower() for w in keywords)]
    rows = [{**view(world, desk, one), "repository": {"nameWithOwner": one["repo"], "name": one["repo"].split("/")[1]}} for one in found]
    default = "number,title,url,author,isDraft,state,headRefName,updatedAt" + (",repository" if search else "")
    return shown(rows, fields or default, jq)


def checkout(world, desk, words):
    worktree = take(words, "--worktree")
    one = named(world, words)
    if not one.get("branch"):
        raise Failed(f"could not fetch {one['repo']}: there is no clone of it here")
    shop.checkout(one["branch"], worktree)
    return f"Checked out #{one['number']} ({one['branch']})" + (f" in {worktree}" if worktree else "")


def pr(world, desk, words, standard_input, by):
    verb = words.pop(0) if words else ""
    if verb in ("list", "status"):
        return listing(world, desk, words, False)
    if verb == "checkout":
        return checkout(world, desk, words)
    fields, jq = take(words, "--json"), take(words, "-q", "--jq")
    body = take(words, "-b", "--body")
    body_file = take(words, "-F", "--body-file")
    if body_file:
        body = standard_input() if body_file == "-" else open(body_file).read()
    reviewers = take(words, "--add-reviewer")
    one = named(world, words)
    if verb == "view":
        if fields:
            return shown(view(world, desk, one), fields, jq)
        full = view(world, desk, one)
        reviews = ", ".join(f"{r['author']['login']} ({r['state']})" for r in full["latestReviews"])
        text = f"title:\t{one['title']}\nstate:\t{full['state']}\nauthor:\t{one['author']}\nreviewers:\t{reviews}\n--\n{one.get('body', '')}"
        if "--comments" in words or "-c" in words:
            text += "".join(f"\n\nauthor:\t{c['author']['login']}\n--\n{c['body']}" for c in full["comments"] + full["reviews"])
        return text
    if verb == "diff":
        text = shop.diff(desk, one) if one.get("branch") else one.get("diff", "(no diff in this rehearsal)")
        if "--name-only" in words:
            return "\n".join(line[6:] for line in text.split("\n") if line.startswith("+++ b/"))
        return text
    if verb == "checks":
        words_for = {"success": "pass", "failure": "fail", "running": "pending"}
        return "\n".join(f"{c['name']}\t{words_for[c['result']]}\t3m\thttps://github.com/{one['repo']}/actions/runs/{c['run']}/job/{c['job']}"
                         for c in one["checks"])
    if verb == "comment":
        add_comment(world, one, body or "")
        return f"https://github.com/{one['repo']}/pull/{one['number']}#issuecomment"
    if verb == "review":
        state = "approved" if {"--approve", "-a"} & set(words) else "changes requested" if {"--request-changes", "-r"} & set(words) else "commented"
        add_review(world, one, state, body or "")
        return f"- {state} #{one['number']}"
    if verb in ("edit", "ready"):
        if reviewers:
            ask_for_review(world, one, [who.strip().lstrip("@") for who in reviewers.split(",")])
        else:
            one["draft"] = False if verb == "ready" else one.get("draft")
            github.wrote(world, verb, one["name"], f"gh pr {verb}")
        return f"https://github.com/{one['repo']}/pull/{one['number']}"
    if verb == "merge":
        if github.stack_of(world, one["name"]):
            raise Failed("GraphQL: Pull request is part of a stack and cannot be merged with this mutation. Use the merge-async API.")
        github.wrote(world, "merge", one["name"], "gh pr merge", by)
        github.merge(world, desk, one)
        return f"Merged #{one['number']}"
    raise Failed(f"gh pr {verb}: not in this rehearsal")


def actions(world, words, by):
    verb = words.pop(0) if words else ""
    repo = take(words, "-R", "--repo") or "acme/shop"
    if repo not in world["repos"]:
        raise Failed("GraphQL: Could not resolve to a Repository")
    fields, jq, job = take(words, "--json"), take(words, "-q", "--jq"), take(words, "-j", "--job")
    main = world["repos"][repo]
    every = [(one, c) for one in world["pulls"].values() if one["repo"] == repo for c in one["checks"]] + [(None, c) for c in main["main"]]
    if verb == "list":
        rows = [{"databaseId": c["run"], "workflowName": c["name"], "name": c["name"], "headBranch": "main", "headSha": main["head"],
                 "displayTitle": main["headTitle"], "event": c["event"], "conclusion": c["result"],
                 "status": "in_progress" if c["result"] == "running" else "completed", "createdAt": github.stamp(c["at"]),
                 "url": f"https://github.com/{repo}/actions/runs/{c['run']}"} for c in main["main"]]
        return shown(rows + main.get("earlier", []), fields or "databaseId,name,headBranch,headSha,displayTitle,event,conclusion,createdAt", jq)
    if verb == "rerun":
        github.wrote(world, "rerun", repo, "gh run rerun " + " ".join(words), by)
        return "Requested rerun"
    if verb != "view":
        raise Failed(f"gh run {verb}: not in this rehearsal")
    run = next((w for w in words if w.isdigit()), None)
    found = [(one, c) for one, c in every if str(c["job"]) == job or (run and str(c["run"]) == run)]
    if not found:
        earlier = next((r for r in main.get("earlier", []) if str(r["databaseId"]) == run), None)
        if earlier:
            return shown(earlier, fields, jq)
        raise Failed("failed to get run: HTTP 404")
    if "--log" in words or "--log-failed" in words:
        lines = []
        for one, c in found:
            if c["result"] == "failure" or job:
                key = f"{c['name']}@{one['head'] if one else main['head']}"
                log = world["logs"].get(key, world["logs"].get(c["name"], "(log expired)"))
                lines += [f"{c['name']}\tRun {c['name']}\t{line}" for line in log.split("\n")]
        return "\n".join(lines)
    one, c = found[0]
    return shown({"databaseId": c["run"], "attempt": c["attempt"], "headSha": one["head"] if one else main["head"], "event": c["event"],
                  "status": "in_progress" if c["result"] == "running" else "completed", "conclusion": c["result"], "workflowName": c["name"],
                  "jobs": [{"databaseId": x["job"], "name": x["name"], "conclusion": x["result"]} for _, x in found]}, fields, jq)


def run(world, desk, words, standard_input, by):
    """What one `gh` command prints. `by`: who ran it, "github-act" or "gh"."""
    command = words.pop(0) if words else "help"
    if command == "api":
        return api(world, desk, words, standard_input, by)
    if command == "pr":
        return pr(world, desk, words, standard_input, by)
    if command == "run":
        return actions(world, words, by)
    if command == "search" and words[:1] == ["prs"]:
        return listing(world, desk, words[1:], True)
    if command == "auth":
        return "github.com\n  Logged in to github.com account zed (keyring)"
    if command == "repo":
        return shown({"nameWithOwner": "acme/shop", "defaultBranchRef": {"name": "main"}, "viewerPermission": "WRITE",
                      "viewerDefaultMergeMethod": "SQUASH"}, take(words, "--json"), take(words, "-q", "--jq"))
    if command == "release":
        return world["repos"][take(words, "-R", "--repo") or "acme/shop"]["release"]
    if command in ("help", "--help"):
        return "gh pr list|view|diff|checks|checkout|comment|review|edit|ready · gh run list|view · gh search prs · gh api repos/O/R/..."
    raise Failed(f"gh {command}: not in this rehearsal")
