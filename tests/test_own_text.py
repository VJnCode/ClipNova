"""A description written for every clip can hold {ai} and {hashtags}: the AI's caption and the clip's hashtags go
there, and everything around them (an @name to tag, the song used) is kept exactly as typed. Without them the
description is posted exactly as written, as before."""
import os, sys, tempfile
os.environ["CLIPNOVA_DATA"] = tempfile.mkdtemp(prefix="pc-own-"); os.environ["DATABASE_URL"] = ""
sys.path.insert(0, ".")
from studio import hashtags, posting
fails = []
def check(n, got, want=True):
    ok = want(got) if callable(want) else got == want
    print(("PASS " if ok else "FAIL ") + n + ("" if ok else f"   got {got!r}")); ok or fails.append(n)

words = [{"w": w, "s": i * 0.5, "e": i * 0.5 + 0.4} for i, w in enumerate("he hits the clutch in fortnite no way".split())]
def clip():
    return {"start": 0, "end": 5, "category": "clutch", "description": "He pulls off the clutch of the year", "hashtags": ["Fortnite"]}

own = "{ai}\n\n🎵 Blinding Lights – The Weeknd\nFollow @kaicenat"
c = hashtags.own_description(clip(), own, words, "Kai plays Fortnite", "Kai Cenat Live")
d = c["description"]
check("the AI's caption goes where {ai} is", d.startswith("He pulls off the clutch of the year\n\n🎵 Blinding Lights"))
check("the person's lines are kept exactly", "🎵 Blinding Lights – The Weeknd\nFollow @kaicenat" in d)
check("without {hashtags}, the hashtags go at the end", d.split("\n\n")[-1].startswith("#") and "#fortnite" in d.split("\n\n")[-1].lower())
check("nothing is added again when it is posted", posting._caption(c, {"post_footer": ""}, {"uploader": "Kai Cenat Live"}), d)
check("the marks are kept for Write again with AI", c.get("own_text"), own)

c = hashtags.own_description(clip(), "@kaicenat {hashtags}\n{AI}", words)
d = c["description"]
check("{hashtags} puts them where it is, the marks in any case", d.startswith("@kaicenat #") and d.endswith("He pulls off the clutch of the year"))

c = hashtags.own_description(clip(), "Follow @kaicenat for more", words)
check("no marks: posted exactly as written, as before", (c["description"], c["fixed_description"], "own_text" in c), ("Follow @kaicenat for more", True, False))

check("a caption already ending in hashtags does not get them twice",
      hashtags.fill("{ai}\n@me", "Nice play #old #tags", ["New"]), "Nice play\n@me\n\n#New")
check("an empty AI caption leaves no gap", hashtags.fill("{ai}\n\n\n@me", "", []), "@me")

print(f"\n{'all passed' if not fails else str(len(fails)) + ' failed'}")
sys.exit(1 if fails else 0)
