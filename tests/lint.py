# lint.py fasm2-include-directory -- names that gBASIC must not share with fasm2
#
# 1. A CALM label that is also a CALM command is taken for the command, and fasm2 adds
#    commands (word, byte, ...). 2. A CALM command added here must be prefixed "gb" and
#    purged by basic/basic.g: the namespace of commands is shared with every other include.
import glob, os, re, sys

here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
cmds = set("""arrange assemble call check compute display emit end err exit jno jump jyes load local
match publish store stringify take taketext transform""".split())
for f in glob.glob(os.path.join(sys.argv[1], "**", "*.inc"), recursive=True):
    s = open(f, encoding="latin-1").read()
    # names from an enclosing ITERATE are taken from its list
    for m in re.finditer(r"calminstruction\??\.(\w+)\?", s):
        cmds.add(m.group(1).lower())
        for it in re.finditer(r"iterate\s+<?\s*([\w,\s]*\b%s\b[\w,\s]*?)>?\s*,\s*([^\n]+)" % m.group(1), s):
            cmds.update(re.findall(r"[a-z]\w*", it.group(2).lower()))
assert {"word", "dword", "asm", "initsym"} <= cmds, "fasm2 includes not found in " + sys.argv[1]

bad, own, purged = [], set(), set()
for f in sorted(glob.glob(os.path.join(here, "basic", "*.g")) + glob.glob(os.path.join(here, "basic", "*", "*.g"))):
    inside = False
    for n, l in enumerate(open(f, encoding="utf-8").read().split("\n"), 1):
        t = l.split(";")[0]
        m = re.match(r"\s*calminstruction\s+calminstruction\?\.(\w+)\?", t)
        if m: own.add(m.group(1))
        m = re.match(r"\s*purge\s+(.*)", t)
        if m: purged.update(re.findall(r"calminstruction\?\.(\w+)\?", m.group(1)))
        if re.match(r"\s*calminstruction\b", t): inside = True; continue
        if re.match(r"\s*end calminstruction", t): inside = False
        m = re.match(r"\s*([A-Za-z_]\w*):", t) if inside else None
        if m and m.group(1).lower() in cmds | {o.lower() for o in own}:
            bad.append("%s:%d: label %s is a CALM command" % (os.path.basename(f), n, m.group(1)))
bad += ["CALM command %s has no gb prefix" % o for o in own if not o.startswith("gb")]
bad += ["CALM command %s is never purged" % o for o in own - purged]
print("\n".join(bad) if bad else "lint: %d CALM commands known, no label collides, all %d own ones are private" % (len(cmds), len(own)))
sys.exit(bool(bad))
