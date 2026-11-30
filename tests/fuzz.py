# fuzz.py [seed [count]] -- random expressions, one program per seed; writes NAME.gbas
# and NAME.out (computed here, independently) into the directory given by FUZZDIR
import math, os, random, struct, sys
from fractions import Fraction

def wrap(n): return (n + 2**31) % 2**32 - 2**31
def tdiv(a, b): q = abs(a) // abs(b); return q if (a < 0) == (b < 0) else -q
def f2i(x):
    r = round(x)                                        # to even
    if not -2**31 <= r < 2**31: raise ValueError
    return r
def single(x): return struct.unpack("f", struct.pack("f", x))[0]
def fmt(v, digits):
    if digits == 0: return str(v)
    if v == 0: return "0"
    # exact, a tie is rounded up
    a, x = Fraction(abs(v)), math.floor(math.log10(abs(v)))
    while Fraction(10) ** x > a: x -= 1
    while Fraction(10) ** (x + 1) <= a: x += 1
    n = math.floor(a / Fraction(10) ** (x - digits + 1) + Fraction(1, 2))
    if n == 10 ** digits: n //= 10; x += 1
    d = str(n).rstrip("0"); n = len(d)
    if x >= digits or (x < 0 and n - 1 - x > digits): s = d[0] + ("." + d[1:] if n > 1 else "") + "E%+03d" % x
    elif x < 0: s = "0." + "0" * (-x - 1) + d
    elif n <= x + 1: s = d + "0" * (x + 1 - n)
    else: s = d[:x + 1] + "." + d[x + 1:]
    return ("-" if v < 0 else "") + s

class V:
    """a value: type i, f or d; a constant is kept as a double and adapts to what it meets"""
    def __init__(s, t, v, const=False):
        if t != "i" and v != 0 and not 1e-9 < abs(v) < 1e15: raise ValueError
        s.t, s.const = t, const; s.v = single(v) if t == "f" and not const else v
    def to(s, t):
        if t == "i": return s.v if s.t == "i" else f2i(s.v)
        return single(s.v) if t == "f" else float(s.v)
    def text(s): return fmt(s.to(s.t), {"i": 0, "f": 7, "d": 15}[s.t])

seed = int(sys.argv[1]) if len(sys.argv) > 1 else 1
count = int(sys.argv[2]) if len(sys.argv) > 2 else 40
R = random.Random(seed)
DEF = R.choice("fffd")
var = {"a%": V("i", R.randint(-50, 50)), "b%": V("i", R.randint(1, 9)), "c%": V("i", R.randint(-2**31, 2**31 - 1)),
       "x": V("f", R.randint(-400, 400) / 8), "y": V("f", R.random() * 3), "z": V("f", R.random() * 1e4),
       "u": V("d", R.randint(-400, 400) / 8), "v": V("d", R.randint(1, 99) / 4), "w": V("d", R.random() * 10)}
PREC = {"OR": 1, "XOR": 1, "AND": 2, "=": 4, "<>": 4, "<": 4, "<=": 4, ">": 4, ">=": 4,
        "+": 5, "-": 5, "MOD": 6, "\\": 7, "*": 8, "/": 8}

def float_type(l, r):
    if l.t == r.t == "i": return DEF
    if r.t == "i": return l.t
    if l.t == "i": return r.t
    if l.const != r.const: return r.t if l.const else l.t
    return "d" if "d" in (l.t, r.t) else "f"

def gen(d):
    """-> text, value, precedence of its outermost operator"""
    if d <= 0 or R.random() < 0.12:
        k = R.randrange(5)
        if k < 3: n = R.choice(list(var)); return n, var[n], 20
        if k == 3: v = R.randint(0, 20); return str(v), V("i", v, True), 20
        s = R.choice(["%.3f" % (R.randint(0, 80) / 8), "%.2f" % (R.random() * 9), "%.9f" % (R.random() * 9)])
        long = len(s.lstrip("0.").replace(".", "")) > 7
        return s, V("d" if long or DEF == "d" else "f", float(s), True), 20
    k = R.random()
    if k < 0.08:
        t, v, p = gen(d - 1); t = t if p >= 9 else "(" + t + ")"
        return "-" + t, V(v.t, wrap(-v.v) if v.t == "i" else -v.v, v.const), 9
    if k < 0.13:
        t, v, p = gen(d - 1); t = t if p >= 4 else "(" + t + ")"
        return "NOT " + t, V("i", ~v.to("i"), v.const), 3
    if k < 0.27:
        f = R.choice(["ABS", "SGN", "INT", "FIX", "CINT", "CSNG", "CDBL", "id", "idd", "idi%"]); t, v, p = gen(d - 1)
        x = v.to(v.t)
        if f == "ABS": r = V(v.t, wrap(abs(x)) if v.t == "i" else abs(x))
        elif f == "SGN": x = v.to("i" if v.t == "i" else "d"); r = V("i", (x > 0) - (x < 0))
        elif f in ("INT", "FIX"):
            r = V("i", x) if v.t == "i" else V(v.t, float((math.floor if f == "INT" else math.trunc)(v.to("d"))))
        elif f in ("id", "CSNG"): r = V("f", v.to("f"))
        elif f in ("idd", "CDBL"): r = V("d", v.to("d"))
        else: r = V("i", v.to("i"))
        return f + "(" + t + ")", r, 20
    op = R.choice(list(PREC)); p = PREC[op]
    lt, l, lp = gen(d - 1); rt, r, rp = gen(d - 1)
    if lp < p: lt = "(" + lt + ")"
    if rp <= p: rt = "(" + rt + ")"
    const = l.const and r.const
    if op in ("OR", "XOR", "AND", "MOD", "\\"):
        a, b = l.to("i"), r.to("i")
        if op == "OR": v = a | b
        elif op == "AND": v = a & b
        elif op == "XOR": v = a ^ b
        elif b == 0: raise ZeroDivisionError
        elif op == "MOD": v = a - tdiv(a, b) * b
        else: v = wrap(tdiv(a, b))
        return lt + " " + op + " " + rt, V("i", v, const), p
    t = "i" if l.t == r.t == "i" and op != "/" else float_type(l, r)
    a, b = (l.to(t), r.to(t)) if not const or t == "i" else (float(l.v), float(r.v))
    if op == "/":
        if b == 0: raise ZeroDivisionError
        v = V(t, a / b, const)
    elif op in "+-*":
        v = a + b if op == "+" else a - b if op == "-" else a * b
        v = V(t, wrap(v) if t == "i" else v, const)
    else:
        v = V("i", -int({"=": a == b, "<>": a != b, "<": a < b, "<=": a <= b, ">": a > b, ">=": a >= b}[op]), const)
    return lt + " " + op + " " + rt, v, p

src, out = ["DEFDBL" if DEF == "d" else "DEFSNG", "DIM x AS SINGLE, y AS SINGLE, z AS SINGLE, s AS SINGLE, u AS DOUBLE, v AS DOUBLE, w AS DOUBLE, d AS DOUBLE"], []
for n, v in var.items(): src.append("%s = %r" % (n, v.v))
while len(out) < count:
    try: t, v, _ = gen(R.randint(1, 5)); s = v.text()
    except (ZeroDivisionError, ValueError, OverflowError): continue
    if len(t) > 400: continue
    k = len(out) % 4
    if k == 0: src.append("PRINT " + t)
    elif k == 1: src += ["s = " + t, "PRINT s"]; s = fmt(v.to("f"), 7)
    elif k == 2: src += ["d = " + t, "PRINT d"]; s = fmt(v.to("d"), 15)
    else:
        try: s = "yes" if v.to("i") else "no"
        except ValueError: continue
        src.append("IF %s THEN PRINT \"yes\" ELSE PRINT \"no\"" % t)
    out.append(s)
src += ["END", "FUNCTION id(p AS SINGLE) AS SINGLE : id = p : END FUNCTION", "FUNCTION idd(p AS DOUBLE) AS DOUBLE : idd = p : END FUNCTION",
        "FUNCTION idi%(p%) : RETURN p% : END FUNCTION"]
d = os.environ.get("FUZZDIR", ".")
open(os.path.join(d, "fuzz%d.gbas" % seed), "w", newline="\n").write("\n".join(src) + "\n")
open(os.path.join(d, "fuzz%d.out" % seed), "w", newline="\n").write("\n".join(out) + "\n")
