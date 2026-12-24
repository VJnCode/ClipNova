"""Putting a private ClipNova online: the owner (who made everything while sign-in was off) gets an email and
password, and nobody else can make an account."""
import os, sys, tempfile
os.environ["CLIPNOVA_DATA"] = tempfile.mkdtemp(prefix="pc-owner-")
os.environ.update(DATABASE_URL="", CLIPNOVA_ACCOUNTS="1", CLIPNOVA_SIGNUPS="0")
sys.path.insert(0, ".")
from studio import admin, auth, config, db
db.init()
fails = []
def check(n, got, want=True):
    ok = got == want
    print(("PASS " if ok else "FAIL ") + n + ("" if ok else f"   got {got!r}")); ok or fails.append(n)

check("a fresh install has no owner who can sign in", admin._cli(["has-owner"]), 1)
owner = auth.local_user().id
(config.user_dir(owner) / "made-before.txt").write_text("a clip", encoding="utf-8")
try:
    admin.set_owner_login("me@example.com", "short")
    check("a short password is refused", False)
except auth.AuthError:
    check("a short password is refused", True)
check("the owner gets an email and password", admin.set_owner_login("Me@Example.com", "longpassword1"), owner)
check("...and now has one", admin._cli(["has-owner"]), 0)
u = auth.login("me@example.com", "longpassword1")
check("signing in reaches the same account, so nothing made before is lost",
      (u.id, u.is_admin, (config.user_dir(u.id) / "made-before.txt").exists()), (owner, True, True))
try:
    auth.signup("stranger@example.com", "longpassword1")
    check("with sign-ups closed, nobody else can make an account", False)
except auth.AuthError:
    check("with sign-ups closed, nobody else can make an account", True)

print("ALL PASSED" if not fails else f"{len(fails)} failed")
import shutil; db.engine.dispose(); shutil.rmtree(os.environ["CLIPNOVA_DATA"], ignore_errors=True)
sys.exit(1 if fails else 0)
