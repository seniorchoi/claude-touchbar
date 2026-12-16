"""Prints the folder that "open a new claude session in X" is about, or nothing if the prompt isn't that.
Usage: claudebar-folder.py <prompt in lower case> <current folder>"""
import difflib, json, os, re, sys

ask, cwd = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
# Dictation often hears "cloud" for "claude".
m = re.fullmatch(r"(?:open|start|launch|create|make)(?: up)?(?: me)?(?: a| an| another)?(?: new| another)?"
                 r"(?: (?:claude|cloud)(?: code)?(?: session| tab| window)?| session)"
                 r"(?: (?:in|on|at|for|inside)(?: the| my)? (.+?)(?: (?:folder|directory|project|repo))?)?", ask)
if not m:
    sys.exit()
if not m[1]:
    print(cwd)
    sys.exit()
plain = lambda s: re.sub(r"[^a-z0-9]", "", s.lower())
want = plain(m[1])
if want in ("home", "this", "same", "current"):
    print(home if want == "home" else cwd)
    sys.exit()
folders = {}
try:   # everywhere Claude Code has been used, then (winning on a tie) the home folder
    for p in json.load(open(os.path.join(home, ".claude.json"))).get("projects", {}):
        if os.path.isdir(p) and p != home:
            folders[plain(os.path.basename(p))] = p
except (OSError, ValueError):
    pass
for e in os.scandir(home):
    if not e.name.startswith(".") and e.is_dir():
        folders[plain(e.name)] = e.path
folders.pop("", None)
hit = [want] if want in folders else difflib.get_close_matches(want, folders, n=1, cutoff=0.8)
if hit:
    print(folders[hit[0]])
