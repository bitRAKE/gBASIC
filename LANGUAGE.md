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

| name | type | |
|---|---|---|
| `a` | double | x87 / IEEE, 53 bits |
| `a%` | integer | 32 bits, wraps around |
| `a$` | string | |

`DEFINT` / `DEFDBL` change the type of names without a suffix from that line on. `AS INTEGER`, `AS DOUBLE` and
`AS STRING` override the suffix in `DIM` and parameter lists. Assigning a double to an integer rounds to even and
is range checked. Truth is -1 / 0.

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
DIM v [AS type], a(n), a(n, m)		subscripts 0..n, checked; bounds are constants
CONST name = constant, ...		SWAP a, b
DATA constant, ...    READ v, ...    RESTORE [label]
RANDOMIZE [n]				the same n gives the same numbers on every target
END    STOP
ASM / END ASM				assembly language (x86, x64), see below
```

## Procedures

```
SUB name[(a, b$, c AS INTEGER)] ... END SUB
FUNCTION name[(...)] [AS type] ... END FUNCTION
```

May be used before they are defined, and recursively. Parameters are passed by value; other variables are local
and start at zero. Module variables become visible with `SHARED v` inside the procedure or `DIM SHARED v` at module
level; arrays and constants always are. Labels are local. A function returns with `name = e` or `RETURN e`.

Call a SUB as `name a, b`, `name(a, b)` or `CALL name(a, b)`. At the start of a line `name :` is a label, so use `CALL`
there; the compiler says so.

## ASM blocks

The text between `ASM` and `END ASM` is ordinary source for the assembler: instructions, labels, data, `repeat`, `if`,
`macro`, `include`, and with fasm2 `@@`, `times`, `irps` and every instruction set.

- `gb.name` is the label of a module variable or array and has its size: `fld [gb.x]`, `mov [gb.a%+4*i],5`.
  Doubles are qwords, integers dwords, strings pointers (0 = empty string). Array elements are contiguous, the last
  subscript varies fastest. Local variables and constants have no name.
- All registers except `ebp`/`rbp` and `esp`/`rsp` may be changed. The x87 stack has to be empty again at the end, and its
  control word as it was. On x64 the stack is not aligned for calling API functions.
- A block is never dropped as unreachable, so routines can be placed behind `END`. Labels are global.
- A block directive has to be closed in the block where it was opened; a name defined with `fix` lasts for its block.
- fasm2's `@@:` cannot be followed by a block directive in the same line.

## Functions

`ABS SGN INT FIX CINT CDBL` · `ATN COS EXP LOG SIN SQR TAN` · `RND TIMER` · `LEN ASC VAL INSTR` ·
`CHR$ STR$ LEFT$ RIGHT$ MID$ UCASE$ LCASE$`

`UCASE$` and `LCASE$` affect ASCII letters only.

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

Graphics for Vulkan, OpenGL, Direct3D 12 and WebGL: [gfx/GRAPHICS.md](gfx/GRAPHICS.md).

## Not there yet

Files, string arrays as parameters, arrays by reference, user-defined types, local arrays, `ON ERROR`, `PRINT USING`.
