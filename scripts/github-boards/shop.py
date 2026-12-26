"""The real repository under acme/shop: a small shop in Python, a branch for each pull request the stories work on, and what's done to it.
`desk` is a story's folder: origin/shop.git is what GitHub holds, origin/work the world's own clone, desk/shop the person's."""
import io
import os
import shutil
import subprocess
import tarfile
from pathlib import Path

FILES = {
    "README.md": "# shop\n\nThe orders, cart and accounts of the shop. `python3 -m unittest discover -s tests` runs the tests; "
                 "`tools/check_migrations.py` checks the migrations.\n",
    "app/__init__.py": "",
    "app/db.py": '''"""The one connection. `run` is a query; tests put a fake in its place."""
queries = 0


def run(sql, *args):
    global queries
    queries += 1
    return FAKE(sql, *args)


def FAKE(sql, *args):
    raise RuntimeError("no database")
''',
    "app/stock.py": '''"""How many of a thing are in the warehouse."""
from app import db


def count(sku):
    return db.run("select count from stock where sku = %s", sku)


def counts(skus):
    """The same for many at once, {sku: count}."""
    return db.run("select sku, count from stock where sku = any(%s)", list(skus))
''',
    "app/cart.py": '''"""The cart page."""


def lines(cart):
    """What the page shows, a dict a line."""
    return [
        {"sku": item["sku"], "name": item["name"], "price": item["price"] * item["quantity"]}
        for item in cart["items"]
    ]


def total(cart):
    return sum(line["price"] for line in lines(cart))
''',
    "app/orders.py": '''"""Orders, once paid for."""
from app import db


def get(order_id):
    return db.run("select * from orders where id = %s", order_id)


def cancel(order_id):
    db.run("update orders set status = 'cancelled' where id = %s", order_id)
''',
    "app/accounts.py": '''"""Who is signed in."""
from app import db


def signed_in(token):
    return db.run("select account_id from sessions where token = %s", token)
''',
    "app/routes.py": '''ROUTES = {
    "GET /cart": "cart.lines",
    "GET /orders/{id}": "orders.get",
    "POST /orders/{id}/cancel": "orders.cancel",
}
''',
    "db/migrations/0136_accounts.sql": "create table accounts (id uuid primary key, email text not null unique);\n",
    "db/migrations/0137_codes.sql": "create table codes (email text not null, code text not null, created_at timestamptz not null);\n",
    "db/migrations/0138_orders.sql": "create table orders (id uuid primary key, account_id uuid not null, total_cents integer not null, "
                                     "status text not null);\n",
    "db/migrations/0139_payments.sql": "create table payments (id uuid primary key, order_id uuid not null references orders (id), "
                                       "amount_cents integer not null);\n",
    "db/migrations/0140_webhooks.sql": "create table webhooks (id uuid primary key, url text not null);\n",
    "db/migrations/0141_sessions.sql": "create table sessions (token text primary key, account_id uuid not null);\n",
    "tools/check_migrations.py": '''"""Two migrations with one number run in no order anybody chose."""
import collections
import pathlib
import sys

numbers = collections.defaultdict(list)
for file in sorted(pathlib.Path("db/migrations").glob("*.sql")):
    numbers[file.name.split("_")[0]].append(file.name)
twice = {number: names for number, names in numbers.items() if len(names) > 1}
for number, names in twice.items():
    print(f"FAIL migration {number} is used twice: {', '.join(names)}")
print(f"{sum(map(len, numbers.values()))} migrations, {len(twice)} numbers used twice")
sys.exit(1 if twice else 0)
''',
    "tests/__init__.py": "",
    "tests/test_cart.py": '''import unittest

from app import cart

CART = {"items": [{"sku": "mug", "name": "Mug", "price": 900, "quantity": 2}, {"sku": "pen", "name": "Pen", "price": 150, "quantity": 1}]}


class CartTests(unittest.TestCase):
    def test_total(self):
        self.assertEqual(cart.total(CART), 1950)
''',
}

REFUNDS = '''"""Money given back on an order. The payments job sends what is written here, every night."""
from app import db, orders


def create(order_id, amount_cents, reason=None):
    order = orders.get(order_id)
    if not 0 < amount_cents <= order["total_cents"]:
        raise ValueError("nothing, or more than the order came to")
    return db.run("insert into refunds (order_id, amount_cents, reason) values (%s, %s, %s) returning *", order_id, amount_cents, reason)


def of_order(order_id):
    return db.run("select * from refunds where order_id = %s", order_id)
'''

REFUNDS_TABLE = '''create table refunds (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders (id),
  amount_cents integer not null,
  reason text,
  created_at timestamptz not null default now()
);
'''


def edited(path, *changes):
    """A starting file with each (old, new) pair replaced."""
    text = FILES[path]
    for old, new in changes:
        assert old in text, (path, old)
        text = text.replace(old, new)
    return text


# Each branch: what it's cut from, who commits, what they call it, and the files they write.
BRANCHES = {
    "refunds": ("main", "priya", "Add refunds to orders", {
        "db/migrations/0145_refunds.sql": REFUNDS_TABLE,
        "app/refunds.py": REFUNDS,
        "app/routes.py": edited("app/routes.py", ('orders.cancel",\n', 'orders.cancel",\n    "GET /orders/{id}/refunds": "refunds.of_order",\n'
                                                                   '    "POST /orders/{id}/refunds": "refunds.create",\n')),
        "app/orders.py": edited("app/orders.py", ("def cancel(order_id):\n", 'def cancel(order_id, refund=False):\n    order = get(order_id)\n'
                                                  '    if order["status"] == "cancelled":\n        return\n    if refund:\n'
                                                  '        from app import refunds\n'
                                                  '        refunds.create(order_id, order["total_cents"], "cancelled")\n')),
    }),
    "stock-on-cart": ("main", "zed", "Show stock on the cart page", {
        "app/cart.py": edited("app/cart.py", ('"""The cart page."""\n', '"""The cart page."""\nfrom app import stock\n'),
                              ('''    return [
        {"sku": item["sku"], "name": item["name"], "price": item["price"] * item["quantity"]}
        for item in cart["items"]
    ]
''', '''    found = []
    for item in cart["items"]:
        found.append({
            "sku": item["sku"],
            "name": item["name"],
            "price": item["price"] * item["quantity"],
            "stock": f"{stock.count(item['sku'])} in stock",
        })
    return found
''')),
        "tests/test_cart.py": edited("tests/test_cart.py", ("from app import cart\n", "from app import cart, db\n"), (
            "    def test_total(self):", '''    def setUp(self):
        db.FAKE = lambda sql, *args: 7

    def test_stock(self):
        self.assertEqual(cart.lines(CART)[0]["stock"], "7 in stock")

    def test_total(self):''')),
    }),
    "tax-rounding": ("main", "lena", "Fix rounding in tax totals", {
        "db/migrations/0142_tax_rounding.sql": "alter table orders add column tax_cents integer not null default 0;\n",
        "app/cart.py": edited("app/cart.py", ('''        {"sku": item["sku"], "name": item["name"], "price": item["price"] * item["quantity"]}
''', '''        {"sku": item["sku"], "name": item["name"], "price": item["price"] * item["quantity"],
         "tax": round(item["price"] * item["quantity"] * TAX)}
'''), ('"""The cart page."""\n', '"""The cart page."""\n\nTAX = 0.2\n'),
            ('return sum(line["price"] for line in lines(cart))', 'return sum(line["price"] + line["tax"] for line in lines(cart))')),
        "tests/test_cart.py": edited("tests/test_cart.py", ("1950", "2340")),
    }),
    "session-model": ("main", "zed", "Add the session model", {
        "app/session.py": '"""A session, and when it ends."""\nimport dataclasses\n\n\n@dataclasses.dataclass\nclass Session:\n'
                          "    token: str\n    account_id: str\n    ends_at: float\n",
    }),
    "new-login": ("session-model", "zed", "Add the new login", {
        "app/login.py": '"""Sign in with a code sent by email."""\nimport secrets\n\nfrom app import db\n\n\ndef start(email):\n'
                        '    code = f"{secrets.randbelow(10**6):06}"\n'
                        '    db.run("insert into codes (email, code) values (%s, %s)", email, code)\n    return code\n',
    }),
    "switch-accounts": ("new-login", "zed", "Switch accounts to the new login", {
        "db/migrations/0142_accounts_login.sql": "alter table accounts add column login text not null default 'code';\n",
        "app/accounts.py": FILES["app/accounts.py"] + '\n\ndef switch(account_id):\n'
                           '    db.run("update accounts set login = \'code\' where id = %s", account_id)\n',
    }),
    "drop-sessions": ("switch-accounts", "zed", "Delete the old sessions table", {
        "db/migrations/0143_drop_sessions.sql": "drop table sessions;\n",
    }),
}


def environment(who):
    """Git as one of the team, with none of the person's configuration."""
    return {**os.environ, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_AUTHOR_NAME": who,
            "GIT_AUTHOR_EMAIL": who + "@acme.test", "GIT_COMMITTER_NAME": who, "GIT_COMMITTER_EMAIL": who + "@acme.test"}


def run(folder, *words, who="maya", check=True):
    done = subprocess.run(["git", *words], cwd=str(folder), env=environment(who), capture_output=True, text=True)
    if check and done.returncode:
        raise RuntimeError(f"git {' '.join(words)}: {done.stderr}")
    return done


def git(desk, *words, check=True):
    """Git on what GitHub holds."""
    return run(Path(desk) / "origin/shop.git", *words, check=check)


def commit(desk, branch):
    done = git(desk, "rev-parse", "--verify", "-q", branch, check=False)
    return done.stdout.strip()


def write(folder, files):
    for name, text in files.items():
        path = Path(folder) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)


def build(desk):
    """Makes a story's repositories anew."""
    desk = Path(desk)
    shutil.rmtree(desk / "origin", ignore_errors=True)
    shutil.rmtree(desk / "desk/shop", ignore_errors=True)
    (desk / "origin").mkdir(parents=True)
    (desk / "desk").mkdir(exist_ok=True)
    run(desk / "origin", "init", "-q", "--bare", "-b", "main", "shop.git")
    run(desk / "origin", "clone", "-q", "shop.git", "work")
    work = desk / "origin/work"
    write(work, FILES)
    run(work, "checkout", "-q", "-b", "main")
    run(work, "add", "-A")
    run(work, "commit", "-q", "-m", "The shop")
    run(work, "push", "-q", "-u", "origin", "main")
    for branch, (start, who, message, files) in BRANCHES.items():
        push(desk, branch, files, message, who, start)
    run(work, "checkout", "-q", "main")
    run(desk / "desk", "clone", "-q", "../origin/shop.git", "shop")
    run(desk / "desk/shop", "config", "user.name", "zed")
    run(desk / "desk/shop", "config", "user.email", "zed@acme.test")


def push(desk, branch, files, message, who, start=None):
    """A commit of `who`'s on a branch, pushed; `start`: what a new branch is cut from."""
    work = Path(desk) / "origin/work"
    if start:
        run(work, "checkout", "-q", "-B", branch, start)
    else:
        run(work, "fetch", "-q", "origin")
        run(work, "checkout", "-q", "-B", branch, "origin/" + branch)
    write(work, files)
    run(work, "add", "-A", who=who)
    run(work, "commit", "-q", "-m", message, who=who)
    run(work, "push", "-q", "-u", "origin", branch, who=who)
    return commit(desk, branch)


def show(desk, branch, path):
    return git(desk, "show", f"{branch}:{path}").stdout


def export(desk, branch, folder):
    done = subprocess.run(["git", "archive", branch], cwd=str(Path(desk) / "origin/shop.git"), capture_output=True, check=True)
    with tarfile.open(fileobj=io.BytesIO(done.stdout)) as archive:
        archive.extractall(folder)


def squash(desk, branch, message):
    """Squashes a branch into main; the commit."""
    work = Path(desk) / "origin/work"
    run(work, "fetch", "-q", "origin")
    run(work, "checkout", "-q", "-B", "main", "origin/main")
    run(work, "merge", "-q", "--squash", "origin/" + branch)
    run(work, "commit", "-q", "-m", message)
    run(work, "push", "-q", "origin", "main")
    return commit(desk, "main")


def restack(desk, branch, old, onto):
    """Moves a branch's own commits, those after `old`, onto `onto`; its head after. One that conflicts stays where it was."""
    work = Path(desk) / "origin/work"
    run(work, "fetch", "-q", "origin")
    run(work, "checkout", "-q", "-B", "restacked", "origin/" + branch)
    if run(work, "rebase", "-q", "--onto", "origin/" + onto, old, "restacked", check=False).returncode:
        run(work, "rebase", "--abort", check=False)
    else:
        run(work, "push", "-q", "-f", "origin", "restacked:" + branch)
    return commit(desk, branch)


def span(one, desk):
    if one["state"] == "open":
        return f"{one['base']}...{one['branch']}"
    return f"{one['mergeCommit']}~1..{one['mergeCommit']}"


def diff(desk, one):
    return git(desk, "diff", span(one, desk), check=False).stdout


def changed_files(desk, one):
    found = []
    for line in git(desk, "diff", "--numstat", span(one, desk), check=False).stdout.splitlines():
        added, removed, path = line.split("\t")
        found.append({"path": path, "additions": int(added), "deletions": int(removed)})
    return found


def checkout(branch, worktree=None):
    """`gh pr checkout` in the folder it's run in: the branch, following GitHub's, in a worktree when asked for one."""
    here = Path.cwd()
    run(here, "fetch", "-q", "origin", who="zed")
    if worktree:
        run(here, "worktree", "add", "-B", branch, worktree, "origin/" + branch, who="zed")
    else:
        run(here, "checkout", "-B", branch, "origin/" + branch, who="zed")
    run(here, "branch", "--set-upstream-to=origin/" + branch, branch, who="zed")
