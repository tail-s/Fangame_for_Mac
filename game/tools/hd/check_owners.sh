#!/bin/sh
# HD WORLD ownership check (docs/hd/OWNERS.md; rules in docs/hd/owners.tsv). Track T1a owns it.
#
#   game/tools/hd/check_owners.sh <track> [base]
#       Prints every file changed on this branch since it left <base> (default hd-tracks-base;
#       `git diff base...HEAD`, committed changes only) that <track> does not own, with the
#       declarations (functions, vars, consts) or lines that belong to someone else. Exit 0 when
#       the track owns every change, 1 when it does not, 2 on a usage error.
#       --allow-exceptions   rows marked "!" (tests/run_tests.gd) only warn
#       --worktree           also count uncommitted changes (diff base...HEAD plus the work tree)
#   game/tools/hd/check_owners.sh --list [rev]
#       One line per file under game/{scripts,tools,art,tests,docs} at <rev> (default HEAD): its
#       owner, or for a shared file each owner with the declarations it owns (OWNERS.md table).
#   game/tools/hd/check_owners.sh --verify [rev]
#       Exit 1 if any of those files has no owner, or a shared file has a declaration no row owns.
#
# Needs git and python3 (Xcode command line tools). Run from anywhere inside the repository.
set -eu
ROOT=$(git rev-parse --show-toplevel)
exec python3 - "$ROOT" "$@" <<'PY'
import fnmatch, os, re, subprocess, sys

root = sys.argv[1]
args = sys.argv[2:]
RULES = os.path.join(root, "game/docs/hd/owners.tsv")
DIRS = ("scripts/", "tools/", "art/", "tests/", "docs/")


def git(*a, check=True):
    r = subprocess.run(["git", "-C", root] + list(a), capture_output=True, text=True)
    if check and r.returncode != 0:
        sys.stderr.write(r.stderr)
        sys.exit(2)
    return r.stdout


def usage(msg=""):
    if msg:
        print("check_owners: " + msg, file=sys.stderr)
    print("usage: check_owners.sh <track> [base] [--allow-exceptions] [--worktree] | --list [rev] | --verify [rev]",
          file=sys.stderr)
    sys.exit(2)


# --- rules -----------------------------------------------------------------------------------------
tracks, extra_owners, rows = [], [], []


def glob_re(g):
    out, i = "", 0
    while i < len(g):
        if g.startswith("{track}", i):
            out += "(?P<track>" + "|".join(tracks) + ")"
            i += 7
        elif g.startswith("**/", i):
            out += "(?:.*/)?"
            i += 3
        elif g.startswith("**", i):
            out += ".*"
            i += 2
        elif g[i] == "*":
            out += "[^/]*"
            i += 1
        elif g[i] == "?":
            out += "[^/]"
            i += 1
        elif g[i] == "{":
            j = g.index("}", i)
            alts = g[i + 1:j].split(",")
            out += "(?:" + "|".join(glob_re(a)[1:-1] for a in alts) + ")"
            i = j + 1
        else:
            out += re.escape(g[i])
            i += 1
    return "^" + out + "$"


with open(RULES) as f:
    lines = f.read().splitlines()
for n, line in enumerate(lines, 1):
    if line.startswith("@tracks"):
        tracks = line.split("\t", 1)[1].split()
    elif line.startswith("@owners"):
        extra_owners = line.split("\t", 1)[1].split()
for n, line in enumerate(lines, 1):
    if not line.strip() or line.startswith("#") or line.startswith("@"):
        continue
    cols = line.split("\t")
    if len(cols) < 2:
        print("owners.tsv:%d: needs path<TAB>owner" % n, file=sys.stderr)
        sys.exit(2)
    owner = cols[1].strip()
    exc = owner.endswith("!")
    owner = owner.rstrip("!")
    if owner not in tracks + extra_owners + ["{track}"]:
        print("owners.tsv:%d: unknown owner %s" % (n, owner), file=sys.stderr)
        sys.exit(2)
    parts = [p.strip() for p in cols[2].split(",")] if len(cols) > 2 and cols[2].strip() else []
    lre = [re.compile(p[5:]) for p in parts if p.startswith("line:")]
    pats = [p for p in parts if not p.startswith("line:")]
    rows.append({"n": n, "glob": cols[0].strip(), "re": re.compile(glob_re(cols[0].strip())), "owner": owner,
                 "exc": exc, "pats": pats, "lines": lre, "whole": not parts})


def norm(path):
    """Repo path -> path relative to game/ with .uid / .import folded onto the file they follow."""
    if not path.startswith("game/"):
        return None
    p = path[5:]
    for suf in (".uid", ".import"):
        if p.endswith(suf):
            p = p[:-len(suf)]
    return p


def rows_for(p):
    out = []
    for r in rows:
        m = r["re"].match(p)
        if m:
            owner = r["owner"]
            if owner == "{track}":
                owner = m.group("track")
            out.append(dict(r, owner=owner))
            if r["whole"]:
                break
    return out


def owner_of(rs, decl, text=None):
    for r in rs:
        if text is not None and any(x.search(text) for x in r["lines"]):
            return r
        if r["whole"] or any(fnmatch.fnmatchcase(decl, pat) for pat in r["pats"]):
            return r
    return None


# --- GDScript declarations: line number -> enclosing top-level declaration ---------------------------
DECL = [
    (re.compile(r"^(?:static\s+)?func\s+(\w+)"), "{}"),
    (re.compile(r"^class\s+(\w+)"), "class:{}"),
    (re.compile(r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:static\s+)?var\s+(\w+)"), "var:{}"),
    (re.compile(r"^const\s+(\w+)"), "const:{}"),
    (re.compile(r"^signal\s+(\w+)"), "signal:{}"),
    (re.compile(r"^enum\s+(\w+)"), "enum:{}"),
]
INNER_FUNC = re.compile(r"^\t(?:static\s+)?func\s+(\w+)")
INNER_DECL = re.compile(r"^\t(?:@\w+(?:\([^)]*\))?\s+)*(?:static\s+)?(?:var|const|signal)\s+\w+")


def decl_map(text, is_gd):
    lines = text.split("\n")
    out = [None] * len(lines)
    if not is_gd:
        return lines, ["file"] * len(lines)
    cur, cls = "header", None
    for i, l in enumerate(lines):
        s = l.strip()
        if not s or s.startswith("#"):
            continue
        if not l[0].isspace():
            for rx, fmt in DECL:
                m = rx.match(l)
                if m:
                    cur = fmt.format(m.group(1))
                    cls = m.group(1) if fmt == "class:{}" else None
                    break
            else:
                if re.match(r"^(extends|class_name|@tool|@icon|@static_unload)\b", l):
                    cur, cls = "header", None
        elif cls:
            m = INNER_FUNC.match(l)
            if m:
                cur = cls + "." + m.group(1)
            elif INNER_DECL.match(l):
                cur = "class:" + cls
        out[i] = cur
    # blank lines and comments: an indented comment goes with the code above it, a blank line or a
    # column-0 comment with the next code line (doc comments belong to the function they describe)
    for i, l in enumerate(lines):
        if out[i] is not None:
            continue
        nxt = next((j for j in range(i + 1, len(lines)) if out[j] is not None), None)
        prv = next((j for j in range(i - 1, -1, -1) if out[j] is not None), None)
        if l.strip().startswith("#") and l[:1].isspace() and prv is not None:
            out[i] = out[prv]
        elif nxt is not None:
            out[i] = out[nxt]
        elif prv is not None:
            out[i] = out[prv]
        else:
            out[i] = "header"
    return lines, out


def show(rev, path):
    if rev is None:
        try:
            with open(os.path.join(root, path)) as f:
                return f.read()
        except (FileNotFoundError, UnicodeDecodeError):
            return ""
    r = subprocess.run(["git", "-C", root, "show", "%s:%s" % (rev, path)], capture_output=True)
    if r.returncode != 0:
        return ""
    try:
        return r.stdout.decode()
    except UnicodeDecodeError:
        return ""


HUNK = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")


def changed(base_rev, head_rev, path):
    """[(side, line_no 0-based)] of every removed (old) / added (new) line of path."""
    cmd = ["diff", "--no-renames", "-U0", base_rev] + ([head_rev] if head_rev else []) + ["--", path]
    out = []
    for l in git(*cmd).splitlines():
        m = HUNK.match(l)
        if m:
            a, b = int(m.group(1)), int(m.group(2) or 1)
            c, d = int(m.group(3)), int(m.group(4) or 1)
            out += [("old", a - 1 + k) for k in range(b)] + [("new", c - 1 + k) for k in range(d)]
    return out


def label(owner):
    if owner in tracks:
        return owner[0].upper() + owner[1:]
    return {"LEVEL-EFFORT": "LEVEL EFFORT", "CHARACTER-EFFORT": "CHARACTER EFFORT"}.get(owner, owner)


# --- modes ---------------------------------------------------------------------------------------
def files_at(rev):
    return [p for p in git("ls-tree", "-r", "--name-only", rev, "game").splitlines()
            if norm(p) is not None and norm(p).startswith(DIRS)]


def list_mode(rev, verify):
    bad = 0
    for path in files_at(rev):
        p = norm(path)
        if path.endswith((".uid", ".import")):
            continue
        rs = rows_for(p)
        if not rs:
            print("%s\tUNASSIGNED" % p)
            bad += 1
            continue
        if len(rs) == 1 and rs[0]["whole"]:
            print("%s\t%s" % (p, label(rs[0]["owner"]) + ("!" if rs[0]["exc"] else "")))
            continue
        if not rs[-1]["whole"]:
            print("%s\tNO WHOLE-FILE ROW (owners.tsv:%d)" % (p, rs[-1]["n"]))
            bad += 1
        text = show(rev, path)
        lines, decls = decl_map(text, p.endswith(".gd"))
        per = {}
        for i, d in enumerate(decls):
            r = owner_of(rs, d, lines[i])
            key = r["owner"] if r else "UNASSIGNED"
            if r and r["lines"] and any(x.search(lines[i]) for x in r["lines"]):
                per.setdefault(key, []).append("line %d" % (i + 1))
            elif d not in per.setdefault(key, []):
                per[key].append(d)
        parts = []
        for r in rs:
            if r["owner"] in per and r["owner"] != rs[-1]["owner"]:
                parts.append("%s: %s" % (label(r["owner"]), ", ".join(
                    x for x in per[r["owner"]] if x != "header")))
        parts.append("%s: the rest" % label(rs[-1]["owner"]))
        if "UNASSIGNED" in per:
            parts.append("UNASSIGNED: " + ", ".join(per["UNASSIGNED"]))
            bad += 1
        print("%s\t%s" % (p, "; ".join(parts)))
    if verify:
        print("check_owners --verify: %s" % ("OK" if bad == 0 else "%d problem(s)" % bad))
        sys.exit(1 if bad else 0)


def check_mode(track, base, allow_exc, worktree):
    if track not in tracks:
        usage("unknown track %r (tracks: %s)" % (track, " ".join(tracks)))
    if subprocess.run(["git", "-C", root, "rev-parse", "--verify", "-q", base + "^{commit}"],
                      capture_output=True).returncode != 0:
        usage("unknown base %r" % base)
    mb = git("merge-base", base, "HEAD").strip()
    head = None if worktree else "HEAD"
    names = git(*(["diff", "--no-renames", "--name-only", mb] + ([head] if head else []))).splitlines()
    if worktree:
        names += [l for l in git("ls-files", "--others", "--exclude-standard").splitlines()]
    names = sorted(set(names))
    problems, warnings = [], []
    for path in names:
        p = norm(path)
        if p is None:
            problems.append("%s\toutside game/: no track owns it" % path)
            continue
        rs = rows_for(p)
        if not rs:
            problems.append("%s\tUNASSIGNED in owners.tsv" % path)
            continue
        whole = len(rs) == 1 and rs[0]["whole"]
        if whole or path.endswith((".uid", ".import")) or not p.endswith(".gd"):
            # one owner for the file (a shared script's .uid goes with its whole-file row)
            r = rs[0] if whole else rs[-1]
            if r["owner"] != track:
                (warnings if r["exc"] and allow_exc else problems).append(
                    "%s\towned by %s%s" % (path, label(r["owner"]),
                                            " (exception: see OWNERS.md)" if r["exc"] else ""))
            continue
        old_lines, old_decls = decl_map(show(mb, path), True)
        new_lines, new_decls = decl_map(show(None if worktree else "HEAD", path), True)
        foreign = {}
        for side, i in changed(mb, head, path):
            lines, decls = (old_lines, old_decls) if side == "old" else (new_lines, new_decls)
            if i >= len(decls):
                continue
            r = owner_of(rs, decls[i], lines[i])
            if r is None or r["owner"] != track:
                key = label(r["owner"]) if r else "UNASSIGNED"
                d = decls[i]
                if r and r["lines"] and any(x.search(lines[i]) for x in r["lines"]):
                    d = "line %d" % (i + 1)
                foreign.setdefault(key, [])
                if d not in foreign[key]:
                    foreign[key].append(d)
        for key, ds in foreign.items():
            problems.append("%s\t%s owns: %s" % (path, key, ", ".join(ds)))
    for w in warnings:
        print("WARN  " + w)
    for pr in problems:
        print("NOT OWNED  " + pr)
    print("check_owners %s since %s (%s): %d file(s) changed, %s" % (
        track, base, mb[:9], len(names), "all owned" if not problems else "%d not owned" % len(problems)))
    sys.exit(1 if problems else 0)


flags = [a for a in args if a.startswith("--")]
pos = [a for a in args if not a.startswith("--")]
if "--list" in flags or "--verify" in flags:
    list_mode(pos[0] if pos else "HEAD", "--verify" in flags)
elif pos:
    check_mode(pos[0].lower(), pos[1] if len(pos) > 1 else "hd-tracks-base",
               "--allow-exceptions" in flags, "--worktree" in flags)
else:
    usage()
PY
