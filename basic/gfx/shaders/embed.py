# embed.py -- copies core.glsl into gfx.js, between the two lines that mark the place
import os
here = os.path.dirname(os.path.abspath(__file__))
core = open(os.path.join(here, "core.glsl"), encoding="utf-8").read().replace("\r", "")
core = "\n".join(l for l in core[core.index("struct Prim"):].split("\n") if l.strip() and not l.strip().startswith("//"))
assert "`" not in core and "${" not in core
path = os.path.join(here, "..", "gfx.js")
text = open(path, encoding="utf-8", newline="").read()
eol = "\r\n" if "\r\n" in text else "\n"
text = text.replace("\r\n", "\n")
first, last = "\t// ---- core.glsl, copied by shaders/embed.py\n", "\t// ---- end of core.glsl\n"
head, rest = text.split(first); tail = rest.split(last)[1]
text = head + first + "\tconst CORE = `\n" + core + "`;\n" + last + tail
open(path, "w", encoding="utf-8", newline="").write(text.replace("\n", eol))
