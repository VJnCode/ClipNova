"""Posts keep their spacing: a retried post goes to the next free slot in the queue (not straight away), and a
post that hits the platform's daily limit waits for tomorrow morning without using up a try."""
import os, sys, tempfile, time
os.environ["CLIPNOVA_DATA"] = tempfile.mkdtemp(prefix="pc-spacing-"); os.environ["DATABASE_URL"] = ""
sys.path.insert(0, ".")
from studio import posting, accounts, jobs, creators, ctx, auth, db
db.init()
fails = []
def check(n, ok, x=""):
    print(("PASS " if ok else "FAIL ") + n + (f"  {x}" if x and not ok else "")); ok or fails.append(n)

check("YouTube's upload limit counts as a daily limit",
      posting._is_daily_limit('{"error": {"code": 400, "reason": "uploadLimitExceeded"}}'))
check("an Instagram video problem does not", not posting._is_daily_limit("Media upload has failed with error code 2207076"))
lt = time.localtime(posting._next_morning(time.time()))
check("tomorrow morning is 9:00 the next day", (lt.tm_hour, lt.tm_min) == (9, 0)
      and lt.tm_yday != time.localtime().tm_yday)

# ---- a stand-in account, video and clip, then a post that fails on the daily limit and is retried
uid = "u_test"
with ctx.as_user(uid):
    acc = {"id": "yt_test", "platform": "youtube", "name": "Test channel"}
    accounts.get = lambda aid: acc if aid == acc["id"] else None
    clip = {"id": "c1", "status": "done", "file": "c1.mp4", "title": "A clip"}
    job = {"id": "job_spacing_1", "creator": "nobody", "clips": [clip], "dir": tempfile.mkdtemp()}
    jobs.get = lambda jid: job if jid == job["id"] else None
    jobs.save = lambda j: None
    creators.get = lambda cid: dict(creators.DEFAULTS, post_gap_min=45, daily_cap=6)
    posting._posts.clear()
    earlier = {"id": "p0", "user": uid, "job": "other", "clip": "c0", "creator": "nobody", "account": acc["id"],
               "account_name": acc["name"], "platform": "youtube", "status": "posted", "due_at": time.time(),
               "posted_at": time.time(), "tries": 0, "title": "x"}
    posting._posts.append(earlier)

    def limit(*a, **k):
        raise RuntimeError('{"error": {"reason": "uploadLimitExceeded"}}')
    accounts.youtube_upload = limit
    p = posting.enqueue(job, clip, [acc["id"]], now=True)[0]
    posting._post(p)
    check("a daily limit waits for tomorrow", p["status"] == "scheduled" and p["due_at"] >= posting._next_morning(time.time()) - 1)
    check("...without using up a try", p["tries"] == 0)

    p.update(status="failed")
    posting.retry(p["id"])
    check("a retried post keeps the gap after the last post", p["due_at"] >= earlier["posted_at"] + 45 * 60 - 1,
          p["due_at"] - time.time())

    # ---- several clips picked and sent with "Post now": the first goes at once, the rest keep the gap
    creators.get = lambda cid: dict(creators.DEFAULTS, post_gap_min=5, daily_cap=6)
    posting._posts.clear()
    many = [{"id": f"m{i}", "status": "done", "file": f"m{i}.mp4", "title": f"Clip {i}"} for i in range(3)]
    job["clips"] = many
    t0 = time.time()
    dues = [posting.enqueue(job, c, [acc["id"]], now=True)[0]["due_at"] for c in many]
    check("Post now on several clips: the first goes straight away", dues[0] - t0 < 5, dues[0] - t0)
    check("...the next ones 5 minutes apart, not all in the same second",
          all(abs((dues[i + 1] - dues[i]) - 300) < 2 for i in range(2)), [round(d - t0) for d in dues])

    # ---- ClipNova was closed while three posts came due: on start they are spread out, not all sent at once
    posting._posts.clear()
    late = [dict(p0, id=f"late{i}", user=uid, job="job_spacing_1", clip=f"m{i}", creator="nobody", account=acc["id"],
                 account_name=acc["name"], platform="youtube", status="scheduled", due_at=t0 - 3600 + i * 300, tries=0, title="x")
            for i, p0 in enumerate([{}, {}, {}])]
    other = dict(late[0], id="other", account="ig_other", due_at=t0 - 100)       # alone on its account: just goes now
    posting._posts.extend(late + [other])
    posting.spread_overdue(now=t0)
    check("after a restart, the first late post goes now", late[0]["due_at"] == t0)
    check("...the others follow 5 minutes apart, in the order they were planned",
          [round(p["due_at"] - t0) for p in late] == [0, 300, 600], [round(p["due_at"] - t0) for p in late])
    check("...still waiting in the queue, none failed", all(p["status"] == "scheduled" for p in late))
    check("a single late post on another account is left to go now", other["due_at"] == t0 - 100)

print(f"\n{'all passed' if not fails else str(len(fails)) + ' failed'}")
sys.exit(1 if fails else 0)
