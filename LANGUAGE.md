# gBASIC language

Syntax is coordinated with fasmg: its tokenizer, comments, numbers and strings are used as they are.

## Text

- `;` starts a comment. `REM` does too. `COMMENT` … `END COMMENT` encloses any text and nests.
- `\` at the end of a line continues it; elsewhere it is integer division.
- `:` separates statements. `name:` or a number at the start of a line is a label.
- Names, keywords and labels are case-insensitive. Names consist of letters, digits and `_`.
- Numbers: `12`, `1.5`, `1e-3`, `$FF`, `0FFh`, `1010b`. Strings: `"…"` or `'…'`, the quote doubled inside.
- `^` is not a token separator in fasmg: write `a ^ b` with spaces, or `a ** b`.

## Types

| name | declared | | |
|---|---|---|---|
| `a` | `AS SINGLE` | floating point, 24 bits | what a name without suffix is |
| | `AS DOUBLE` | floating point, 53 bits | |
| `a%` | `AS INTEGER` | 32 bits, wraps around | |
| `a$` | `AS STRING` | | |
| | `AS BYTE` | 0..255 | a way to store an integer: it is cut to 8 bits when stored |
| | `AS name` | record | see below |

`DEFINT`, `DEFSNG` and `DEFDBL` change the type of names without a suffix from that line on, in a procedure until its end. `AS` overrides the suffix in `DIM`,
`TYPE` and parameter lists. Assigning a floating point value to an integer rounds to even and is range checked. Truth is -1 / 0.

Every operation on singles is rounded to a single, every operation on doubles to a double, on every target alike. A single
and a double give a double, a single and an integer a single. `/` of two integers gives a single, after `DEFDBL` a double. A
single is printed with 7 digits, a double with 15.

A floating point constant has no size of its own: it is kept as a double and takes the type of what it meets. `d = 0.1` is the
double 0.1 if `d` is a double, and `x * 3.14159265358979` stays single if `x` is one. Where nothing decides, as in `PRINT 1 / 3`, it is
a single, or a double if it was written with more than seven digits. `CSNG` and `CDBL` convert.

## Records

```
TYPE vec
	x AS SINGLE, y AS SINGLE
END TYPE
TYPE ball
	pos AS vec, speed AS vec		; a record inside a record
	name$, colour%
END TYPE
DIM b AS ball, all(99) AS ball
b.pos.x = 3 : all(0) = b			; a copy, of everything
```

Fields are declared like variables, by suffix or `AS`. A `TYPE` is defined before it is used, at module level.

## Operators, weakest first

`OR XOR` · `AND` · `NOT` · `= <> < <= > >=` · `+ -` · `MOD` · `\` · `* /` · unary `-` · `** ^`

`/` and `**` are always floating point; `\ MOD AND OR XOR NOT` work on integers. `+` joins strings, and strings
compare by character code. Constant expressions are evaluated by the assembler, except `**`, with the result the
program would get: integers wrap to 32 bits, and floating point values are rounded to a double after every step.

## Statements

```
[LET] v = e				a(i) = e	a(i, j) = e
PRINT e, e, ...				juxtaposed; a final comma suppresses the newline
INPUT ["prompt",] v, ...		one line per variable
IF e THEN ... [ELSE ...]		one line; THEN 100 and IF e GOTO label also work
IF e THEN / ELSEIF e THEN / ELSE / END IF
SELECT CASE e / CASE a, b TO c, IS > d / CASE ELSE / END SELECT
FOR v = a TO b [STEP s] / NEXT [v, ...]
WHILE e / WEND
DO [WHILE e | UNTIL e] / LOOP [WHILE e | UNTIL e]
EXIT FOR|DO|WHILE|SUB|FUNCTION		CONTINUE FOR|DO|WHILE
GOTO l	  GOSUB l    RETURN		ON e GOTO l, ...    ON e GOSUB l, ...
DIM [SHARED] v [AS type], a(n), a(n, m)	subscripts 0..n, checked; bounds are constants
SHARED v, ...				in a procedure: variables of the module
TYPE name / field AS type, ... / END TYPE
CONST name = constant, ...		SWAP a, b		variables, elements, fields
DATA constant, ...    READ v, ...    RESTORE [label]	the DATA of the whole program are one list
RANDOMIZE [n]				the same n gives the same numbers on every target
END    STOP
INCLUDE 'file'				its lines, as if they stood here
OPTION GUI				no console; runtime errors appear in a window (x86, x64)
OPTION EXPLICIT				from here on, a variable is declared before it is used
ASM / END ASM				assembly language (x86, x64), see below
```

The name of an `INCLUDE`d file is relative to the file it stands in, or to the directories of the assembler. `INCLUDE` cannot be used while a `fix` of
fasm2 is in effect that was made outside of the program (one in an `ASM` block ends with it).

## Procedures

```
SUB name[(parameter, ...)] ... END SUB
FUNCTION name[(...)] [AS type] ... END FUNCTION

parameter:	a    b$    c AS DOUBLE		by value
		BYREF n%			the caller's variable, element or field itself
		r AS vec			records are always the caller's
		v()    m(,) AS BYTE		an array of one or two dimensions, the caller's
```

May be used before they are defined, and recursively. Their variables start at zero, arrays and records too. What
they see of the module is said in the next section. A function returns with `name = e` or `RETURN e`, a value that is not a record.

```
SUB sort(v())
	FOR i% = 1 TO UBOUND(v)
		FOR j% = i% TO 1 STEP -1
			IF v(j%) < v(j% - 1) THEN SWAP v(j%), v(j% - 1)
		NEXT
	NEXT
END SUB
SUB move(b AS ball, dx, dy) : b.pos.x = b.pos.x + dx : b.pos.y = b.pos.y + dy : END SUB
SUB count(BYREF n%) : n% = n% + 1 : END SUB

sort a() : move all(3), 1, 0 : count all(3).colour%
```

A `BYREF` argument has exactly the type of the parameter. An expression can be given too, a bracketed variable (`count (n%)+0`, `f((x))`) is one: the procedure then
gets a temporary variable. `UBOUND(a [, dimension])` is the highest subscript, `LBOUND` is 0.

Call a SUB as `name a, b`, `name(a, b)` or `CALL name(a, b)`. At the start of a line `name :` is a label, so use `CALL`
there; the compiler says so.

## Names and scopes

There is the scope of the module, and every `SUB` and `FUNCTION` has one of its own. Blocks and `INCLUDE`d files have none.

1. **One scope, one meaning.** Variables, arrays, records, parameters, constants and procedures share their names: what is declared a second time in a scope is an error, whichever
   comes first. The suffix belongs to the name, so `n`, `n%` and `n$` are three.
2. **What is inside hides what is outside**, in every use: a parameter, `DIM` or `CONST` of a procedure hides a variable, array, constant or procedure of that name until the end of
   the procedure. A procedure that declares what it uses need not know the names of the rest of the program.
3. **A declaration holds from its line on.** Before that, the name is what it is outside, so `CONST N = N + 1` and `DIM n(N)` work. A procedure above a declaration of the module
   does not see it. Procedures and labels hold in the whole of their scope.
4. **Of the module a procedure sees** constants, arrays, procedures, and what was declared with `DIM SHARED`. `SHARED v` is the module's variable `v` in this procedure, and gives the
   module one if it has none yet.
5. **A name that is not declared** is what is visible under that name. If nothing is, it becomes a variable of the scope it stands in. It never hides anything: where a constant or a
   procedure is visible, `n = 1` is an error, and `DIM n` gives the procedure a variable of that name.
   After `OPTION EXPLICIT` that is an error, said once for each name in each scope, also for the variable of a `FOR`. A variable is declared with `DIM`, `DIM SHARED`, `SHARED` of one that the module has, as a
   parameter, or as the result of a `FUNCTION`. Procedures and labels that are missing are errors anyway, so a procedure that is being drafted shows in one build what it still
   lacks (fasm2 shows up to 100 errors). The lines above `OPTION EXPLICIT`, an `INCLUDE`d file among them, are not affected.
6. **In a `FUNCTION` its own name** is the variable for the result, and the function itself with brackets, after `CALL` and as a statement.
7. **Nothing remains of a procedure** when it ends: names, labels, `DEFINT`, `DEFSNG` and `DEFDBL`.
8. **What belongs to the program stands at module level:** `DIM SHARED`, `TYPE`, `OPTION`, `SUB`, `FUNCTION`. `DATA` can stand anywhere, and is one list.
9. **Names apart:** labels, each scope has its own; the names of `TYPE`s; the fields of each `TYPE`. They may be the same as other names, only a label cannot have the name of a procedure.
10. **Reserved words** are nobody's: statements, functions and operators, and those of an add-on if the program includes it. Fields can have them.

```
CONST N = 5
DIM SHARED total
SUB s(n)				; hides the constant
	total = total + n		; the module's
	x = 1				; its own, nothing else has that name
	DIM total(3)			; from here on, total is this array
END SUB
s N
```

`tests/scopes.py` has these rules once more, and tries every pair of declarations.

## ASM blocks

The text between `ASM` and `END ASM` is ordinary source for the assembler: instructions, labels, data, `repeat`, `if`,
`macro`, `include`, and with fasm2 `@@`, `times`, `irps` and every instruction set.

- `gb.name` is the label of a module variable or array and has its size: `fld [gb.x]`, `mov [gb.a%+4*i],5`.
  Singles and integers are dwords, doubles qwords, strings pointers (0 = empty string), the fields of a record `gb.name.field`. Array elements are contiguous, the last
  subscript varies fastest. Local variables and constants have no name.
- All registers except `ebp`/`rbp` and `esp`/`rsp` may be changed. The x87 stack has to be empty again at the end, and its
  control word as it was. On x64 the stack is not aligned for calling API functions.
- A block is never dropped as unreachable, so routines can be placed behind `END`. Labels are global.
- A block directive has to be closed in the block where it was opened; a name defined with `fix` lasts for its block.
- fasm2's `@@:` cannot be followed by a block directive in the same line.

## Functions

`ABS SGN INT FIX CINT CSNG CDBL` · `ATN COS EXP LOG SIN SQR TAN` · `RND TIMER` · `LEN ASC VAL INSTR` · `UBOUND LBOUND` ·
`CHR$ STR$ LEFT$ RIGHT$ MID$ UCASE$ LCASE$`

`UCASE$` and `LCASE$` affect ASCII letters only. `ATN` … `TAN` are computed as doubles; the result has the type of the argument.
`TIMER` is the time in seconds since the program was started, a double. `VAL` is a double.

## Runtime errors

Division by zero, Overflow (integer conversion, or printing a value that is not finite), Illegal function call, Subscript
out of range, RETURN without GOSUB, Out of DATA, Type mismatch in DATA, Input past end. The message goes to the output
and the exit code is 1.

## Differences between targets

- Strings are UTF-16 on x86, x64 and wasm, bytes in C: `LEN`, `ASC`, `CHR$` and slicing differ beyond ASCII.
- A value that rounds up to exactly 1E+15 prints as `1000000000000000` on x64: the 64-bit OLEAUT32 does that.
- The last printed digit of transcendental functions can differ, as their implementations do.
- A NaN, reachable only through infinities, compares equal to everything on x86 and x64.

## Add-ons

Graphics for Vulkan, OpenGL, Direct3D 12 and WebGL: [basic/gfx/GRAPHICS.md](basic/gfx/GRAPHICS.md).

## Not there yet

Files, functions that return records, arrays inside records, bounds that are not constant, `ON ERROR`, `PRINT USING`.
