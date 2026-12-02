# The IR and its projections

`basic/basic.g` parses the whole program first. It records a typed stack-machine IR, then replays it into every projection
that registered itself. The first one owns the output file, the others write side files (`virtual at 0 as 'ext'`).

```
fasm2 -i "include 'basic/x64.g'" -i "include 'basic/ir.g'" -i "include 'basic/basic.g'" prog.gbas
```

Plain fasmg works too. The PE targets then need an instruction set and `format` in front, from `packages/x86/include` or
`core/examples/x86/include` of the fasmg repository: `fasmg -i "include 'format/format.inc'" -i "include 'basic/x64.g'" …`

With fasm2, headers such as `win64a.inc`, `macro/if.inc` or `listing.inc` can be included before or after the target.
`win32ax.inc` and `win64ax.inc` have to come after it, as they always have to come after `format`.

| file in `basic` | projection | |
|---|---|---|
| `x64.g` `x86.g` | PE console program | share `native.g`, `native-rt.g` |
| `wasm.g` | WebAssembly module | host: `gbasic.js`, `gbasic.html` |
| `c.g` | C99 source | runtime: `gbasic.h` |
| `ir.g` | listing | |

## Operations

An operation is `class.name`, followed by at most one operand that is a plain non-negative number. Classes: `i` integer, `f`
single, `d` double, `s` string, `p` address, `b` byte (in memory only), `x` no type. Classes keep operation names from shadowing
instructions inside a projection.

| operation | stack | |
|---|---|---|
| `T.const k` | → T | constant `kon.k` |
| `T.load v` `T.store v` | → T, T → | symbol `v` |
| `T.aload v` `T.astore v` | i → T, i T → | element of array `v`; only arrays of the module with elements i f d s |
| `x.bound n` | i → i | checks 0..n |
| `x.check` | i i → i | checks 0..second |
| `p.addr v` | → p | address of symbol `v`, which has `mem` set then |
| `p.load v` `p.store v` | → p, p → | an address kept in symbol `v` (`BYREF`, records and arrays as parameters) |
| `p.field n` | p → p | address of field `n` of the record there |
| `p.index c` | p i → p | address of an element, `c` = code of its type |
| `T.get` `T.put` | p → T, p T → | what is at an address; `b.get` gives, and `b.put` takes, an i |
| `p.blob n` `i.blob n` | → p, → i | address and size of embedded file `n` |
| plain operations | | listed with their signatures in `core.g` (`BASIC.operations`) |
| `d.read` `s.read` `x.restore` `x.restore_at l` | | DATA |
| `x.label l` `x.jump l` | | |
| `x.jz l` `x.jnz l` | i → | |
| `x.gosub l` `x.ret` | | |
| `x.proc p` `x.epilog p` `x.endproc p` `x.leave p` | | body of a procedure; what it does before it returns; jump to there |
| `x.call p` | arguments → result | |
| `x.end` `x.line n` | | |
| `x.asm n` | | block `n` of `rawb.n.0` … `rawb.n.(count-1)`, count in `rawb.n.n` |

The mathematical functions exist for doubles only, with `x.f2d` and `x.d2f` around them for singles. The result of `x.d2f` and of every
operation of class `f` is rounded to 24 bits.

Guarantees:

1. At every label, jump and statement boundary the stack is empty, apart from the operand a branch consumes. (`FOR` may
   hold the start value across the evaluation of its bounds, which contains no label.)
2. A string on the stack is owned by it. `load`, `const` and `aload` produce a copy or a counted reference, a consumer
   releases it, `store` and `put` take it over and release the old value. Strings in local arrays and records are emptied
   between `x.epilog` and `x.endproc`, in plain IR.
3. Main program first, ending with `x.end`, then the procedures. Code that cannot be reached is not replayed,
   except ASM blocks; what follows one counts as reachable.
4. Labels belong to one procedure. Each is defined exactly once.

## Program database (namespace `BASIC`)

Complete before the first operation is replayed.

- `NSYM`, `sym.v.type|name|scope|param|array|dims|d1|d2|code|rec|mem|open|l1|l2` – scope 0 is the module; `array` is the element count. `type`
  is the letter of what the variable holds (`r` record, `b` byte); `code` the type of its value or elements: 1 `i`, 2 `f`, 3 `s`, 4 `d`, 5 `b`,
  16 + record. A parameter by reference has type `p`, and `code` says what is there. An array parameter is `open`: `l1`, `l2` are the symbols
  with its limits, which follow it in the parameter list.
- `NTYP`, `typ.t.name|first|count`, `NFLD`, `fld.n.name|code|owner`. `layout_types` computes `typ.t.size|align` and `fld.n.offset` for strings of
  `LW` bytes.
- `NBLOB`, `blob.n.path|size`, contents in the area `blobs.n`
- `NPROC`, `proc.p.name|ret|res|argc` – `ret` is a type letter or `none`, `res` the result symbol
- `NKON`, `kon.k` – integer, float or string value
- `NDATA`, `dat.n.kon|str` – DATA items; `labn.l.data` is the index at a label

## Writing a projection

1. `include 'core.g'` (`'basic/core.g'` from outside), open a namespace inside `BASIC`, give it `define ext '…'`.
2. Define `begin`, `finish` and the operations as CALM instructions. Instantiating `BASIC.operations` covers the plain
   ones; special cases simply redefine some of them afterwards (see `wasm.g`).
3. `define TARGETS yournamespace`.

## Writing an add-on

An add-on brings statements, functions and IR operations of its own, and has a folder of its own under `basic`; `gfx` is one. `build`
finds what is in there by its short name. It consists of

1. a table of operations in the form of `BASIC.operations`, with a class letter of its own (`g`), and
   `define ADDONS 'path'` naming
2. the language part, which `basic.g` includes at its end, in namespace `BASIC`, when everything it needs is defined:
   `define fn.NAME? arguments : result : operation` and `calminstruction stmt.NAME?`. These words become reserved. An instruction that gives a name to something
   calls `declare` first, one that uses a name asks `findcon` before `findvar`;
3. where needed, functions that compile themselves (`define fn.NAME? custom : …` and `calminstruction fnx.NAME?`), and
   `addon_ready` for what has to be finished once the program has been read;
4. for each target an implementation, included after the target. Native: define the operations, and redefine the macros
   `addon_code`, `addon_data`, `addon_exit`, `addon_fatal` and `libraries`, calling the previous one. Wasm: number the
   table, declare its operations as imported, extend `all_tables`; the functions come with `addons` of `runBasic`.

## How the targets use the stack

- **native**: the top operand is in `EAX`, `ST0` or the flags, and one more above it is *lazy* (constant or variable not
  yet loaded), so most operations get an immediate or memory operand. The rest is on the machine stack, floats as
  qwords, which is why calls and deep expressions need no care about the eight x87 registers.
- **wasm**: the IR stack is the WebAssembly stack. Control flow is a `loop` around `br_table`, one arm per label.
  Variables whose address is taken, arrays and records are in linear memory, those of a procedure in a frame on the GOSUB stack.
- **c**: five arrays per function, indexed by the depth, which is known at assembly time.

## fasmg notes

- `call` does not hand the result flag of the callee back. Return a variable.
- `take` moves. To copy a symbolic value use `arrange`, for a numeric one `compute`.
- CALM binds a global variable only if it exists when the instruction is defined, so state is declared first.
  A `define` made for that purpose leaves an empty value on the stack; `restore` it before using the stack.
- The value of `define X y<tab>; comment` includes the whitespace, which then splits identifiers built from it.
- `^` `%` `$` `@` `_` are ordinary name characters: in a pattern a bare `^` is a wildcard, the literal is `=^`.
- CALM commands cannot be CALM labels. Besides the built-in ones fasm2 adds `byte word dword pword fword qword tword wchar
  init initsym asm xcall`.
- The namespace of CALM commands is shared, and an instruction that is defined once is forward-referenced: a command `out`
  breaks every include with a label `out:`, even one that comes before it. Added commands carry the prefix `gb` and are
  purged at the end of `basic.g`. `tests/lint.py` checks this and the previous point.
- `name = value` at the start of a line is an instruction when there is a macro of that name (`proc`, `stack`, …).
  `?name = value` never is.
- fasm2's labelled data directives drop the context of their arguments (`&definitions`). Put the label on its own line.
- `push [mem]` needs a size with fasm2.
- Lines assembled one by one cannot contain REPEAT or ITERATE, which read on from their place in the source. `eval` can.
- The local variables of a CALM instruction are shared by the levels of a recursion, and it can call itself only when it is defined as `name:`.
- An instruction, and so the macro `?`, does not see itself while it is being executed. The lines of an included file are read while `include` is
  being executed; a `?` that has to see them is defined in the line that `include 'file', line` runs first.
- `a.b` is one name to the tokenizer. `match a?=.b, x` takes it apart.
- A parameter of `irpv` or `iterate` is replaced in the files that its body includes, too, and in the name of an instruction that it defines.
- `postpone` blocks run last-registered first; blocks they declare run at their end.
- fasmg's `core/examples/x86/include/x64.inc` cannot assemble `retn n`; `packages/x86` and fasm2 can.
