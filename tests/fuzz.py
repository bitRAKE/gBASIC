# fuzz.py [seed [count]] -- random expressions, one program per seed; writes NAME.gbas
# and NAME.out (computed here, independently) into the directory given by FUZZDIR
import math, os, random, sys

def wrap(n): return (n + 2**31) % 2**32 - 2**31
def tdiv(a, b): q = abs(a) // abs(b); return q if (a < 0) == (b < 0) else -q
def f2i(x):
    r = round(x)                                        # to even
    if not -2**31 <= r < 2**31: raise ValueError
    return r
def fmt(v):
    if isinstance(v, int): return str(v)
    if math.isinf(v) or math.isnan(v): raise ValueError
    if v == 0: return "0"
    m, e = ("%.14e" % abs(v)).split("e"); x = int(e); d = m.replace(".", "").rstrip("0"); n = len(d)
    if x >= 15 or (x < 0 and n - 1 - x > 15): s = d[0] + ("." + d[1:] if n > 1 else "") + "E%+03d" % x
    elif x < 0: s = "0." + "0" * (-x - 1) + d
    elif n <= x + 1: s = d + "0" * (x + 1 - n)
    else: s = d[:x + 1] + "." + d[x + 1:]
    return ("-" if v < 0 else "") + s

seed = int(sys.argv[1]) if len(sys.argv) > 1 else 1
count = int(sys.argv[2]) if len(sys.argv) > 2 else 40
R = random.Random(seed)
ivars = {"a%": R.randint(-50, 50), "b%": R.randint(1, 9), "c%": R.randint(-2**31, 2**31 - 1)}
fvars = {"x": R.randint(-400, 400) / 8, "y": R.randint(1, 99) / 4, "z": R.random() * 10}
PREC = {"OR": 1, "XOR": 1, "AND": 2, "=": 4, "<>": 4, "<": 4, "<=": 4, ">": 4, ">=": 4,
        "+": 5, "-": 5, "MOD": 6, "\\": 7, "*": 8, "/": 8}

def gen(d):
    """-> text, value, precedence of its outermost operator"""
    if d <= 0 or R.random() < 0.12:
        k = R.randrange(4)
        if k == 0: n = R.choice(list(ivars)); return n, ivars[n], 20
        if k == 1: n = R.choice(list(fvars)); return n, fvars[n], 20
        if k == 2: v = R.randint(0, 20); return str(v), v, 20
        v = R.randint(0, 80) / 8; return repr(v), v, 20
    k = R.random()
    if k < 0.08:
        t, v, p = gen(d - 1); t = t if p >= 9 else "(" + t + ")"
        return "-" + t, wrap(-v) if isinstance(v, int) else -v, 9
    if k < 0.13:
        t, v, p = gen(d - 1); t = t if p >= 4 else "(" + t + ")"
        return "NOT " + t, ~(v if isinstance(v, int) else f2i(v)), 3
    if k < 0.25:
        f = R.choice(["ABS", "SGN", "INT", "FIX", "CINT", "id", "idi%"]); t, v, p = gen(d - 1)
        i = isinstance(v, int)
        if f == "ABS": v = wrap(abs(v)) if i else abs(v)
        elif f == "SGN": v = (v > 0) - (v < 0)
        elif f == "INT": v = v if i else float(math.floor(v))
        elif f == "FIX": v = v if i else float(math.trunc(v))
        elif f == "id": v = float(v)
        else: v = v if i else f2i(v)
        return f + "(" + t + ")", v, 20
    op = R.choice(list(PREC)); p = PREC[op]
    lt, l, lp = gen(d - 1); rt, r, rp = gen(d - 1)
    if lp < p or (lp == 3 or lp == 9) and R.random() < 0.5 and lp < p: lt = "(" + lt + ")"
    if rp <= p and rp not in (3, 9) or rp in (3, 9) and rp <= p: rt = "(" + rt + ")"
    both = isinstance(l, int) and isinstance(r, int)
    if op in ("OR", "XOR", "AND", "MOD", "\\"):
        l = l if isinstance(l, int) else f2i(l); r = r if isinstance(r, int) else f2i(r)
        if op == "OR": v = l | r
        elif op == "AND": v = l & r
        elif op == "XOR": v = l ^ r
        elif r == 0: raise ZeroDivisionError
        elif op == "MOD": v = l - tdiv(l, r) * r
        else: v = wrap(tdiv(l, r))
    elif op == "/":
        if r == 0: raise ZeroDivisionError
        v = float(l) / float(r)
    elif op in ("+", "-", "*"):
        if not both: l, r = float(l), float(r)
        v = l + r if op == "+" else l - r if op == "-" else l * r
        v = wrap(v) if both else v
    else:
        v = -int({"=": l == r, "<>": l != r, "<": l < r, "<=": l <= r, ">": l > r, ">=": l >= r}[op])
    if isinstance(v, float) and (abs(v) > 1e15 or v != 0 and abs(v) < 1e-9): raise ValueError
    return lt + " " + op + " " + rt, v, p

src, out = [], []
for n, v in list(ivars.items()) + list(fvars.items()): src.append("%s = %s" % (n, repr(v)))
while len(out) < count:
    try: t, v, _ = gen(R.randint(1, 5)); s = fmt(v)
    except (ZeroDivisionError, ValueError, OverflowError): continue
    if len(t) > 400: continue
    k = len(out) % 3
    if k == 0: src.append("PRINT " + t)
    elif k == 1: src += ["t = " + t, "PRINT t"]; s = fmt(float(v))
    else:
        src.append("IF %s THEN PRINT \"yes\" ELSE PRINT \"no\"" % t)
        try: s = "yes" if (v if isinstance(v, int) else f2i(v)) else "no"
        except ValueError: src.pop(); continue
    out.append(s)
src += ["END", "FUNCTION id(p) : id = p : END FUNCTION", "FUNCTION idi%(p%) : RETURN p% : END FUNCTION"]
d = os.environ.get("FUZZDIR", ".")
open(os.path.join(d, "fuzz%d.gbas" % seed), "w", newline="\n").write("\n".join(src) + "\n")
open(os.path.join(d, "fuzz%d.out" % seed), "w", newline="\n").write("\n".join(out) + "\n")
