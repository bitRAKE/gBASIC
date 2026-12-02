# scopes.py -- the rules of LANGUAGE.md, "Names and scopes", for every pair of declarations
#	FASM2 = directory of fasm2	PLAIN, FASMG as for run.sh	-v names every program
#
#	The one name is q. It is declared twice in a scope, or outside and inside of a procedure, in every
#	way there is and in both orders, and used in every way there is. What has to come of it follows
#	from the rules as they are written down here, not from what the compiler does.
import concurrent.futures, os, re, subprocess, sys, tempfile
home = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
win = lambda p: p[1] + ":" + p[2:] if re.match(r"/[a-z]/", p) else p
fasm2 = win(os.environ.get("FASM2") or sys.exit("set FASM2 to the directory of fasm2"))
plain = os.environ.get("PLAIN")
exe = win(os.environ.get("FASMG") or os.path.join(fasm2, "fasmg.exe"))
front = [exe, "-i", "include 'format/format.inc'"] if plain else [exe, "-iInclude('fasm2.inc')"]
env = dict(os.environ, INCLUDE=home + ";" + plain if plain else os.path.join(fasm2, "include") + ";" + home)
# what an error has to say, at the first place where it says anything
class Error(str):
    def times(self, n): e = Error(self); e.n = n; return e	# that many messages, all of them so
ERROR = Error("is the name of a ")			# ... CONST, variable, procedure
IS_CONST = Error("a CONST cannot be changed"); IS_ARRAY = Error("array used without subscript"); IS_RECORD = Error("a record has no value of its own"); NO_COPY = Error("a record of the same type expected")
NO_ARRAY = Error("array was not dimensioned"); NO_RECORD = Error("only a record has fields")
NO_LABEL = Error("undefined label"); RESERVED = Error("is a reserved word"); HERE = Error("belongs at module level"); AGAIN = Error("is already defined")

tests = []
def test(what, text, want): tests.append((what, "TYPE t\n\tx\nEND TYPE\nDIM SHARED given(3), gr AS t\n" + text, want))

# ---- declarations: (text, how its value 10 is read, kind); None where reading has no form of its own
OUT = {
    "use":          ("q = 10", "PRINT q", "var"),
    "dim":          ("DIM q : q = 10", "PRINT q", "var"),
    "dim shared":   ("DIM SHARED q : q = 10", "PRINT q", "var"),
    "dim array":    ("DIM q(3) : q(1) = 10", "PRINT q(1)", "var"),
    "dim record":   ("DIM q AS t : q.x = 10", "PRINT q.x", "var"),
    "shared record":("DIM SHARED q AS t : q.x = 10", "PRINT q.x", "var"),
    "const":        ("CONST q = 10", "PRINT q", "const"),
    "sub":          ("SUB q\n\tPRINT 10\nEND SUB", "CALL q", "proc"),
    "function":     ("FUNCTION q\n\tq = 10\nEND FUNCTION", "PRINT q", "proc"),
}
VISIBLE = {"dim shared", "dim array", "shared record", "const", "sub", "function"}	# without SHARED

# inside: (parameter list, argument, first lines, how 20 is read)
IN = {
    "parameter":    ("q", "20", "", "PRINT q"),
    "byref":        ("BYREF q", "(20)", "", "PRINT q"),
    "array param":  ("q()", "given()", "q(1) = 20", "PRINT q(1)"),
    "record param": ("q AS t", "gr", "q.x = 20", "PRINT q.x"),
    "dim":          ("", "", "DIM q : q = 20", "PRINT q"),
    "dim integer":  ("", "", "DIM q AS INTEGER : q = 20", "PRINT q"),
    "dim array":    ("", "", "DIM q(2) : q(1) = 20", "PRINT q(1)"),
    "dim record":   ("", "", "DIM q AS t : q.x = 20", "PRINT q.x"),
    "const":        ("", "", "CONST q = 20", "PRINT q"),
}
def sub(name, pars, *lines): return "SUB %s%s\n\t%s\nEND SUB" % (name, "(%s)" % pars if pars else "", "\n\t".join(l for l in lines if l))
def call(name, arg): return ("%s %s" % (name, arg)) if arg else "CALL " + name

# ---- rule: one scope, one meaning

for a, (ta, ra, ka) in OUT.items():		# the module
    for b, (tb, rb, kb) in OUT.items():
        want = ERROR
        # the same variable, or something else used in the wrong way
        if b == "use": want = {"dim array": IS_ARRAY, "dim record": NO_COPY, "shared record": NO_COPY, "const": IS_CONST, "sub": ERROR, "function": ERROR}.get(a, "10")
        test("module: %s, %s" % (a, b), ta + "\n" + tb + "\n" + rb + "\n", want)
for a, (pa, aa, ta, ra) in IN.items():		# a procedure
    for b, (pb, ab, tb, rb) in IN.items():
        if pb and not pa: continue			# parameters come first
        test("procedure: %s, %s" % (a, b), sub("s", ", ".join(p for p in (pa, pb) if p), ta, tb, rb) + "\n" + call("s", ", ".join(x for x in (aa, ab) if x)), ERROR)
    for what, line in (("shared", "SHARED q"),):
        test("procedure: %s, %s" % (a, what), "q = 10\n" + sub("s", pa, ta, line) + "\n" + call("s", aa), ERROR)
        if not pa: test("procedure: %s, %s" % (what, a), "q = 10\n" + sub("s", pa, line, ta) + "\n" + call("s", aa), ERROR)
    if not pa: test("procedure: use, %s" % a, sub("s", "", "q = 1", ta) + "\nCALL s", ERROR)
    if not pa: test("procedure: use by reading, %s" % a, sub("s", "", "PRINT q", ta) + "\nCALL s", ERROR)
    # the result of a FUNCTION has its name
    test("function q: " + a, "FUNCTION q%s\n\t%s\n\tq = 1\nEND FUNCTION\n" % ("(%s)" % pa if pa else "", ta), ERROR)
test("procedure: use, shared", "q = 10\n" + sub("s", "", "q = 1", "SHARED q") + "\nCALL s", ERROR)
test("function q: shared", "FUNCTION q\n\tSHARED q\nEND FUNCTION\n", ERROR)
test("procedure: shared, shared", "q = 10\n" + sub("s", "", "SHARED q", "SHARED q", "PRINT q : q = 11") + "\nCALL s : PRINT q", "10 11")

# ---- rule: what a procedure declares hides what is outside, in every use, until its end

for a, (ta, ra, ka) in OUT.items():
    for b, (pb, ab, tb, rb) in IN.items():
        inner = sub("s", pb, tb, rb); other = sub("r", "", ra); go = call("s", ab)
        after = ra
        seen = "10" if a in VISIBLE else {"dim record": None}.get(a, "0")	# by a procedure, without SHARED
        test("%s outside, %s inside" % (a, b), ta + "\n" + inner + "\n" + go + "\n" + after + "\n", "20 10")
        if seen: test("%s outside, %s inside, then another" % (a, b), ta + "\n" + inner + "\n" + other + "\n" + go + "\nCALL r\n", "20 " + seen)
        # the procedure stands first
        test("%s inside, %s outside" % (b, a), inner + "\n" + ta + "\n" + go + "\n" + after + "\n", "20 10")
        # it holds from its line on: before that, the name is what it is outside
        if not pb and a in VISIBLE: test("%s outside, seen before %s inside" % (a, b), ta + "\n" + sub("s", "", ra, tb, rb) + "\n" + go + "\n" + after, "10 20 10")
        # a procedure that is hidden cannot be called
        if ka == "proc":
            for use in ("q 1", "q(1)", "CALL q", "CALL q(1)", "PRINT q(1)", "q", "x = 1 + q(1)", "q(1) = 2", "x = q"):
                outer = ta.replace(" q\n", " q(n)\n") if "1" in use else ta
                want = ERROR
                if rb == "PRINT q(1)":				# the array
                    if use in ("PRINT q(1)", "x = 1 + q(1)", "q(1) = 2"): continue
                    want = {"x = q": IS_ARRAY, "q(1)": Error('"=" expected')}.get(use, ERROR)
                elif use == "x = q":
                    if rb == "PRINT q": continue
                    want = Error("record")
                elif b == "const": want = Error("unexpected") if use in ("PRINT q(1)", "x = 1 + q(1)") else ERROR
                elif use in ("q(1)", "q(1) = 2"): want = NO_ARRAY
                test("%s outside, %s inside: %s" % (a, b, use), outer + "\n" + sub("s", pb, tb, use) + "\n" + go, want)
                test("%s outside, %s inside a FUNCTION: %s" % (a, b, use), outer + "\n" + sub("s", pb, tb, use).replace("SUB", "FUNCTION") + "\n" + go, want)
        # an array, a record or a constant that is hidden cannot be reached
        if a == "dim array" and b != "dim array" and b != "array param":
            test("%s outside, %s inside: q(1) = 1" % (a, b), ta + "\n" + sub("s", pb, tb, "q(1) = 1") + "\n" + go, IS_CONST if b == "const" else NO_ARRAY)
            test("%s outside, %s inside: PRINT q(1)" % (a, b), ta + "\n" + sub("s", pb, tb, "PRINT q(1)") + "\n" + go, Error("unexpected") if b == "const" else ERROR)
        if a == "shared record" and "record" not in b:
            test("%s outside, %s inside: q.x = 1" % (a, b), ta + "\n" + sub("s", pb, tb, "q.x = 1") + "\n" + go, IS_CONST if b == "const" else IS_ARRAY if "array" in b else NO_RECORD)
        if a == "const" and "array" not in b and "record" not in b and b != "const":
            for use in ("q = 21", "q = 20 : FOR q = 21 TO 21 : PRINT q : NEXT q : q = 21", "x = 21 : SWAP q, x", "RESTORE d : READ q\nd: DATA 21"):
                want = "21 21 10" if "FOR" in use else "21 10"
                if b == "byref" and "FOR" in use: want = Error("FOR needs a simple numeric variable")
                if "integer" in b: use = use.replace("SWAP q, x", "SWAP q, x%").replace("x = 21", "x% = 21")
                test("const outside, %s inside: %s" % (b, use), ta + "\n" + sub("s", pb, tb, *use.split("\n"), "PRINT q") + "\n" + go + "\nPRINT q", want)
            test("const outside, %s inside, by reference" % b, ta + "\n" + sub("more", "BYREF v", "v = v + 1") + "\n" + sub("more2", "BYREF v AS INTEGER", "v = v + 1") + "\n" +
                 sub("s", pb, tb, ("more2" if "integer" in b else "more") + " q", "PRINT q") + "\n" + go + "\nPRINT q", "21 10")
test("const in terms of the one outside", "CONST q = 10\n" + sub("s", "", "CONST q = q + 1", "DIM a(q)", "PRINT q : PRINT UBOUND(a)") + "\nCALL s\nPRINT q", "11 11 10")
test("const of its own is changed", sub("s", "", "CONST q = 1", "q = 2"), Error("a CONST cannot be changed."))
test("const of the module is changed inside", "CONST q = 1\n" + sub("s", "", "q = 2"), Error("a CONST cannot be changed (DIM"))
test("bound in terms of the const that is hidden", "CONST q = 10\n" + sub("s", "", "DIM q(q)", "PRINT UBOUND(q)") + "\nCALL s\nPRINT q", "10 10")
test("type of what hides", "CONST q = 10\n" + sub("s", "", "DIM q AS STRING", "q = \"a\" : PRINT q + \"b\"") + "\nCALL s", "ab")
test("type of the const that hides", "DIM SHARED q AS STRING\nq = \"a\"\n" + sub("s", "", "CONST q = 1", "PRINT q + 1") + "\nCALL s\nPRINT q + \"b\"", "2 ab")
test("recursion", "CONST q = 10\n" + sub("s", "q", "IF q > 1 THEN s q - 1", "PRINT q") + "\ns 3", "1 2 3")
test("hidden, then called by another", "SUB q(n)\n\tPRINT n\nEND SUB\n" + sub("s", "q", "PRINT q : CALL r") + "\n" + sub("r", "", "q 5") + "\ns 20", "20 5")

# ---- rule: a name that is not declared is what is visible; if nothing is, it becomes a variable

for a, (ta, ra, ka) in OUT.items():
    read = "x = q" if a == "dim array" else ra
    if a in VISIBLE:
        test("%s outside, read inside" % a, ta + "\n" + sub("s", "", ra) + "\nCALL s", "10")
        if a in ("sub", "function"): test("%s below, read inside" % a, sub("s", "", ra) + "\nCALL s\n" + ta, "10")
        for use in ("q = 20", "FOR q = 1 TO 2 : NEXT", "READ q\n\tDATA 20", "INPUT q", "SWAP q, gr.x"):
            want = {"const": IS_CONST, "dim array": IS_ARRAY, "shared record": IS_RECORD}.get(a, ERROR)
            if a == "shared record" and use[:3] in ("FOR", "SWA"): want = Error("FOR needs" if use[0] == "F" else "SWAP needs")
            if a == "shared record" and use == "q = 20": want = NO_COPY
            if a == "dim shared":
                if use == "INPUT q": continue
                want = {"FOR": "3", "SWA": "0"}.get(use[:3], "20")
            test("%s outside, %s inside" % (a, use), ta + "\n" + sub("s", "", use) + "\nCALL s\n" + ra, want)
            if a in ("sub", "function"): test("%s below, %s inside" % (a, use), sub("s", "", use) + "\nCALL s\n" + ta, ERROR)
    elif a != "dim record":
        test("%s outside, read inside" % a, ta + "\n" + sub("s", "", "PRINT q") + "\nCALL s\nPRINT q", "0 10")
        test("%s outside, assigned inside" % a, ta + "\n" + sub("s", "", "q = 20", "PRINT q") + "\nCALL s\nPRINT q", "20 10")
    else:
        test("dim record outside, read inside", ta + "\n" + sub("s", "", "PRINT q.x") + "\nCALL s", NO_RECORD)
    # a declaration holds from its line on: the procedure above does not see it
    if ka != "proc" and "array" not in a and "record" not in a:
        test("read inside, %s below" % a, sub("s", "", "PRINT q") + "\n" + ta + "\nCALL s\n" + ra, "0 10")
for a in ("sub", "function"):
    for use in ("q = 1", "FOR q = 1 TO 2 : NEXT", "READ q\nDATA 20", "INPUT q", "SWAP q, gr.x"):
        test("%s, %s" % (a, use), OUT[a][0] + "\n" + use, ERROR)
        test("%s, %s" % (use, a), use + "\n" + OUT[a][0], ERROR)
test("assigned in itself", sub("q", "", "q = 1") + "\nCALL q", ERROR)

# ---- rule: SHARED is the module's variable

for a, (ta, ra, ka) in OUT.items():
    if ka != "var": test("%s outside, shared" % a, ta + "\n" + sub("s", "", "SHARED q") + "\nCALL s", ERROR); continue
    test("%s outside, shared" % a, ta + "\n" + sub("s", "", "SHARED q", ra) + "\nCALL s\n" + ra, "10 10")
test("shared, then written", "q = 10\n" + sub("s", "", "SHARED q", "q = q + 1") + "\nCALL s\nPRINT q", "11")
test("shared before the module has it", sub("s", "", "SHARED q", "q = q + 1") + "\nq = 10\nCALL s\nPRINT q", "11")
test("shared before the module dims it", sub("s", "", "SHARED q") + "\nDIM q(3)", ERROR)
test("shared before the module has a const", sub("s", "", "SHARED q") + "\nCONST q = 1", ERROR)
test("shared before the module has a procedure", sub("s", "", "SHARED q") + "\n" + OUT["sub"][0], ERROR)
test("shared at module level", "SHARED q", Error("belongs inside a procedure"))
test("shared ends with the procedure", "q = 10\n" + sub("s", "", "SHARED q", "q = 11") + "\n" + sub("r", "", "PRINT q") + "\nCALL s : CALL r : PRINT q", "0 11")

# ---- rule: the name of a FUNCTION is its result in itself, and itself with arguments or after CALL

fact = "FUNCTION q(n)\n\tIF n < 2 THEN RETURN 1\n\tq = n\n\t%s\nEND FUNCTION\nPRINT q(4)"
test("result and recursion", fact % "q = q * q(n - 1)", "24")
test("recursion as a statement", fact % "q n - 1", "4")
test("recursion as a statement in brackets", fact % "q(n - 1)", "4")
test("recursion by CALL", fact % "CALL q(n - 1)", "4")
test("result by reference", fact % "more q\nEND FUNCTION\nSUB more(BYREF v)\n\tv = v + 1\nEND SUB\nFUNCTION other", "5")
test("not the result of another", "FUNCTION q\n\tq = 10\nEND FUNCTION\nFUNCTION r\n\tq = 1\nEND FUNCTION", ERROR)
test("procedure twice", OUT["sub"][0] + "\n" + OUT["sub"][0], ERROR)
test("scalar with brackets", "q = 1\nPRINT q(1)", ERROR)

# ---- rule: labels, TYPEs and fields are names apart

for a, (ta, ra, ka) in OUT.items():
    test("TYPE and %s" % a, "TYPE q\n\tq\nEND TYPE\n" + ta + "\nDIM z AS q\nz.q = 5\n" + ra + " : PRINT z.q", "10 5")
    if ka != "proc": test("label and %s" % a, ta + "\nGOTO q\nPRINT 1\nq: " + ra, "10")
for b, (pb, ab, tb, rb) in IN.items():
    test("label and %s" % b, sub("s", pb, tb, "GOTO q", "PRINT 1\nq: " + rb) + "\n" + call("s", ab), "20")
    test("TYPE and %s" % b, "TYPE q\n\tq\nEND TYPE\n" + sub("s", pb, "DIM z AS q", "z.q = 5", tb, rb + " : PRINT z.q") + "\n" + call("s", ab), "20 5")
test("labels are local", sub("s", "", "GOTO q", "PRINT 1\nq: PRINT 2") + "\nCALL s\nGOTO q\nPRINT 3\nq: PRINT 4", "2 4")
test("labels of the module are not visible", sub("s", "", "GOTO q") + "\nq: CALL s", NO_LABEL)
test("labels of a procedure are not visible", sub("s", "", "PRINT 1\nq: PRINT 2") + "\nGOTO q", NO_LABEL)
test("RESTORE is local", sub("s", "", "RESTORE q") + "\nq: DATA 1", NO_LABEL)
test("label twice", "q: PRINT 1\nq: PRINT 2", AGAIN)
test("line number in two scopes", sub("s", "", "GOTO 10", "PRINT 1\n10 PRINT 2") + "\nCALL s\nGOTO 10\nPRINT 3\n10 PRINT 4", "2 4")
test("fields of two types", "TYPE u\n\tx AS STRING\nEND TYPE\nDIM a AS t, b AS u\na.x = 1 : b.x = \"b\" : PRINT a.x : PRINT b.x", "1 b")
test("field twice", "TYPE u\n\tq, q\nEND TYPE", AGAIN)
test("TYPE twice", "TYPE u\n\tq\nEND TYPE\nTYPE u\n\tq\nEND TYPE", AGAIN)
test("DATA is one list", "READ a : CALL s : READ b : PRINT a : PRINT b\nDATA 1\n" + sub("s", "", "READ x", "PRINT x", "DATA 2") + "\nDATA 3", "2 1 3")

# ---- rule: the suffix belongs to the name, upper and lower case do not

test("suffixes", "CONST q = 1\nq% = 2 : q$ = \"3\" : PRINT q : PRINT q% : PRINT q$", "1 2 3")
test("suffixes inside", "CONST q = 1\nDIM SHARED q%\nq% = 2\n" + sub("s", "q$", "PRINT q : PRINT q% : PRINT q$") + "\ns \"3\"", "1 2 3")
test("case", "CONST Q = 10\n" + sub("s", "q", "PRINT Q") + "\ns 20\nPRINT q", "20 10")

# ---- rule: there are no other scopes

test("block", "IF 1 THEN\n\tCONST q = 10\n\tDIM a\n\ta = 5\nEND IF\nPRINT q : PRINT a", "10 5")
test("block inside", sub("s", "", "FOR i = 1 TO 1", "DIM q", "q = 20", "NEXT", "PRINT q") + "\nCALL s", "20")
test("block twice", "IF 1 THEN\n\tDIM q\nEND IF\nIF 1 THEN\n\tDIM q\nEND IF", ERROR)

# ---- rule: what belongs to the program is said at module level, and nothing of a procedure remains

test("DIM SHARED inside", sub("s", "", "DIM SHARED q"), HERE)
test("DIM SHARED array inside", sub("s", "", "DIM SHARED q(3)"), HERE)
test("TYPE inside", sub("s", "", "TYPE u", "x", "END TYPE"), HERE)
test("OPTION inside", sub("s", "", "OPTION GUI"), HERE)
test("SUB inside", sub("s", "", "SUB q", "END SUB"), Error("cannot be nested"))
test("DEFINT ends", sub("s", "", "DEFINT", "a = 7 / 2", "PRINT a") + "\nb = 7 / 2 : PRINT b\nCALL s", "3.5 4")
test("DEFDBL ends", sub("s", "", "DEFDBL", "PRINT 1 / 3") + "\nPRINT 1 / 3\nCALL s", "0.3333333 0.333333333333333")
test("DEFINT of the module goes on", "DEFINT\n" + sub("s", "", "DEFSNG", "a = 7 / 2", "PRINT a") + "\nb = 7 / 2 : PRINT b\nCALL s\nq = 1.2 : PRINT q", "4 3.5 1")
test("DEFDBL of the module goes on", "DEFDBL\n" + sub("s", "", "DEFSNG", "PRINT 1 / 3") + "\nPRINT 1 / 3\nCALL s", "0.333333333333333 0.3333333")
test("DEFINT holds inside", "DEFINT\n" + sub("s", "a", "b = 7 / 2", "PRINT a : PRINT b") + "\ns 2.2", "2 4")
test("local array starts at zero", sub("s", "", "DIM q(2)", "PRINT q(1)", "q(1) = 7") + "\nCALL s : CALL s", "0 0")
test("const of a procedure is gone", sub("s", "", "CONST q = 10") + "\nPRINT q", "0")
test("two procedures, two consts", sub("s", "", "CONST q = 10", "PRINT q") + "\n" + sub("r", "", "CONST q = 11", "PRINT q") + "\nCALL s : CALL r", "10 11")
test("two procedures, two arrays", sub("s", "", "DIM q(2)", "PRINT UBOUND(q)") + "\n" + sub("r", "", "DIM q(3)", "PRINT UBOUND(q)") + "\nCALL s : CALL r", "2 3")

# ---- rule: reserved words are nobody's

for w in ("INTEGER", "SINGLE", "DOUBLE", "BYTE", "STRING"):	# these have a meaning after AS only
    test("type " + w, "TYPE %s\n\tx\nEND TYPE" % w, AGAIN)
    test("variable " + w, "%s = 5 : PRINT %s\nDIM z AS %s" % (w, w, w), "5")
for w in ("PRINT", "LEN", "END", "THEN", "AS", "SHARED", "MOD", "BYREF", "TO", "STEP"):
    for what, text in (("variable", "DIM %s"), ("const", "CONST %s = 1"), ("sub", "SUB %s\nEND SUB"), ("function", "FUNCTION %s\nEND FUNCTION"),
                       ("parameter", "SUB s(%s)\nEND SUB"), ("type", "TYPE %s\n\tx\nEND TYPE"), ("shared", "SUB s\n\tSHARED %s\nEND SUB"), ("local const", "SUB s\n\tCONST %s = 1\nEND SUB"),
                       ("assigned", "%s = 1")):
        want = RESERVED
        if what == "assigned": want = {"PRINT": Error("operand expected"), "END": None, "SHARED": Error("belongs inside")}.get(w, RESERVED)
        if what == "variable" and w == "SHARED" or what == "parameter" and w == "BYREF": want = Error("name expected")
        if want: test("%s %s" % (what, w), text % w, want)
for w in ("print", "len", "end", "type", "name", "id", "first", "count"): test("field " + w, "TYPE u\n\tx, %s\nEND TYPE\nDIM a AS u\na.%s = 5 : PRINT a.%s" % (w, w, w), "5")
for w in ("type", "name", "id", "shared_", "argc", "sig", "ret", "first", "q_", "_", "a1"):	# words that the compiler uses for itself
    if w == "type": continue
    test("variable " + w, "CONST c = 1\n%s = 5 : PRINT %s\n" % (w, w) + sub("s", w, "PRINT " + w) + "\ns 6", "5 6")
    test("const " + w, "CONST %s = 5\nPRINT %s\n" % (w, w) + sub("s", w, "PRINT " + w) + "\ns 6", "5 6")

# ---- rule: after OPTION EXPLICIT a variable is declared before it is used

UNDECLARED = Error("is not declared (OPTION EXPLICIT)")
X = "OPTION EXPLICIT\n"
for a, (ta, ra, ka) in OUT.items():			# every declaration still works, and so do they all inside
    if a == "use": continue
    test("explicit: %s" % a, X + ta + "\n" + ra, "10")
    test("explicit: %s, seen inside" % a, X + ta + "\n" + sub("s", "", ra if a in VISIBLE else "SHARED q", ra) + "\nCALL s", "10 10" if a in VISIBLE else "10")
for b, (pb, ab, tb, rb) in IN.items():
    test("explicit: %s inside" % b, X + sub("s", pb, tb, rb) + "\n" + call("s", ab), "20")
test("explicit: given ones", X.replace("\n", "") + " : DIM SHARED q : q = 10\n" + sub("s", "", "SHARED q", "PRINT q + given(1) + gr.x"), "")
test("explicit: function below, without brackets", X + "PRINT q\n" + OUT["function"][0], "10")
test("explicit: result", X + "FUNCTION q(n)\n\tq = n * 2\nEND FUNCTION\nPRINT q(5)", "10")
test("explicit: what came before it", "q = 10\n" + sub("s", "", "x = 2", "PRINT x") + "\n" + X + "PRINT q\nCALL s", "10 2")
for use in ("PRINT q", "q = 1", "x = 1 + q", "FOR q = 1 TO 2 : NEXT", "READ q\nDATA 20", "INPUT q", "SWAP q, gr.x", "more q", "PRINT UBOUND(q)"):
    more = "\n" + sub("more", "BYREF v", "v = 1")
    test("explicit: %s" % use, X + use + more, UNDECLARED)
    test("explicit: %s inside" % use, X + sub("s", "", use) + more, UNDECLARED)
test("explicit: shared without the module's", X + sub("s", "", "SHARED q"), UNDECLARED)
test("explicit: shared before the module's", X + sub("s", "", "SHARED q") + "\nDIM SHARED q", UNDECLARED)
test("explicit: once in a scope", X + "q = 1 : q = q + 1\nPRINT q\nIF q THEN q = 3", UNDECLARED.times(1))
test("explicit: once in each scope", X + "q = 1\n" + sub("s", "", "q = 1", "PRINT q") + "\n" + sub("r", "", "PRINT q") + "\nPRINT q", UNDECLARED.times(3))
test("explicit: each name", X + "a = 1 : b = a + c\n" + sub("s", "", "FOR i = 1 TO 2 : d = d + i : NEXT"), UNDECLARED.times(5))
test("explicit: a draft", X + "DIM a\nCALL draft(a)\n" + sub("draft", "x", "total = total + x", "missing x", "PRINT totl"), Error("").times(3))
test("explicit: the name of a procedure", X + OUT["function"][0] + "\n" + sub("s", "", "q = 1"), Error("is the name of a procedure").times(1))
test("explicit: in a procedure", sub("s", "", "OPTION EXPLICIT"), HERE)
test("explicit: what else", "OPTION EXPLICITLY", Error("GUI or EXPLICIT expected"))

# ---- run

def run(job):
    i, (what, text, want) = job
    src = os.path.join(work, "%04d.gbas" % i); dst = os.path.join(work, "%04d.exe" % i)
    open(src, "w", newline="\n").write(text + "\n")
    try:
        r = subprocess.run([*front, "-e100", "-i", "include 'basic/x64.g'", "-i", "include 'basic/basic.g'", src, dst], env=env, cwd=work, capture_output=True, text=True, timeout=100)
        log = r.stdout + r.stderr
        msg = re.findall(r"gBASIC: ([^\r\n]*)", log)
        if r.returncode and isinstance(want, Error) and hasattr(want, "n"): got = want if len(msg) == want.n and all(want in m for m in msg) else "error: %d messages: %s" % (len(msg), "; ".join(msg))
        elif r.returncode: got = want if msg and isinstance(want, Error) and want in msg[0] else "error: " + (msg[0] if msg else "the assembler's own, " + log[-300:])
        else:
            r = subprocess.run([dst], capture_output=True, text=True, timeout=20, stdin=subprocess.DEVNULL)
            got = " ".join(r.stdout.split()) + (" (exit code %d)" % r.returncode if r.returncode else "")
    except subprocess.TimeoutExpired: got, msg = "no end", []
    return what, text, want, got, msg

with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as work, concurrent.futures.ThreadPoolExecutor(max(2, (os.cpu_count() or 4) - 2)) as pool:
    bad = 0
    for what, text, want, got, msg in pool.map(run, enumerate(tests)):
        if got != want: bad += 1; print("FAIL  %s: %s, not %s%s" % (what.replace("\n", " / "), got, "the error: " if isinstance(want, Error) else "", want))
        if "-v" in sys.argv: print("%-70s %s" % (what.replace("\n", " / "), "; ".join(msg) or got))
    print("%d programs, %d failures" % (len(tests), bad))
    sys.exit(bad != 0)
