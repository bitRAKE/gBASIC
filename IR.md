# The IR and its projections

`basic.g` parses the whole program first. It records a typed stack-machine IR, then replays it into every projection
that registered itself. The first one owns the output file, the others write side files (`virtual at 0 as 'ext'`).

```
fasmg -i "include 'basic-x64.g'" -i "include 'basic-ir.g'" -i "include 'basic.g'" prog.gbas prog.exe
```

| file | projection | |
|---|---|---|
| `basic-x64.g` `basic-x86.g` | PE console program | share `native.g`, `native-rt.g` |
| `basic-wasm.g` | WebAssembly module | host: `gbasic.js`, `gbasic.html` |
| `basic-c.g` | C99 source | runtime: `gbasic.h` |
| `basic-ir.g` | listing | |

## Operations

An operation is `class.name`, followed by at most one operand that is a plain non-negative number. Classes: `i` integer, `f`
double, `s` string, `x` no type. Classes keep operation names from shadowing instructions inside a projection.

| operation | stack | |
|---|---|---|
| `T.const k` | → T | constant `kon.k` |
| `T.load v` `T.store v` | → T, T → | symbol `v` |
| `T.aload v` `T.astore v` | i → T, i T → | element of array `v` |
| `x.bound n` | i → i | checks 0..n |
| plain operations | | listed with their signatures in `core.g` (`BASIC.operations`) |
| `f.read` `s.read` `x.restore` `x.restore_at l` | | DATA |
| `x.label l` `x.jump l` | | |
| `x.jz l` `x.jnz l` | i → | |
| `x.gosub l` `x.ret` | | |
| `x.proc p` `x.endproc p` `x.leave p` | | body of a procedure, jump to its exit |
| `x.call p` | arguments → result | |
| `x.end` `x.line n` `x.asm text` | | |

Guarantees:

1. At every label, jump and statement boundary the stack is empty, apart from the operand a branch consumes. (`FOR` may
   hold the start value across the evaluation of its bounds, which contains no label.)
2. A string on the stack is owned by it. `load`, `const` and `aload` produce a copy or a counted reference, a consumer
   releases it, `store` takes it over and releases the old value.
3. Main program first, ending with `x.end`, then the procedures. Code that cannot be reached is not replayed.
4. Labels belong to one procedure. Each is defined exactly once.

## Program database (namespace `BASIC`)

Complete before the first operation is replayed.

- `NSYM`, `sym.v.type|name|scope|param|array|dims|d1|d2` – scope 0 is the module; `array` is the element count
- `NPROC`, `proc.p.name|ret|res|argc` – `ret` is a type letter or `none`, `res` the result symbol
- `NKON`, `kon.k` – integer, float or string value
- `NDATA`, `dat.n.kon|str` – DATA items; `labn.l.data` is the index at a label

## Writing a projection

1. `include 'core.g'`, open a namespace inside `BASIC`, give it `define ext '…'`.
2. Define `begin`, `finish` and the operations as CALM instructions. Instantiating `BASIC.operations` covers the plain
   ones; special cases simply redefine some of them afterwards (see `basic-wasm.g`).
3. `define TARGETS yournamespace`.

## How the targets use the stack

- **native**: the top operand is in `EAX`, `ST0` or the flags, and one more above it is *lazy* (constant or variable not
  yet loaded), so most operations get an immediate or memory operand. The rest is on the machine stack, floats as
  qwords, which is why calls and deep expressions need no care about the eight x87 registers.
- **wasm**: the IR stack is the WebAssembly stack. Control flow is a `loop` around `br_table`, one arm per label.
- **c**: three arrays per function, indexed by the depth, which is known at assembly time.

## fasmg notes

- `call` does not hand the result flag of the callee back. Return a variable.
- `take` moves. To copy a symbolic value use `arrange`, for a numeric one `compute`.
- CALM binds a global variable only if it exists when the instruction is defined, so state is declared first.
  A `define` made for that purpose leaves an empty value on the stack; `restore` it before using the stack.
- The value of `define X y<tab>; comment` includes the whitespace, which then splits identifiers built from it.
- `^` `%` `$` `@` `_` are ordinary name characters: in a pattern a bare `^` is a wildcard, the literal is `=^`.
- `emit load store err display check take call` are CALM commands and cannot be CALM labels.
- `postpone` blocks run last-registered first; blocks they declare run at their end.
- `x64.inc` of the core package cannot assemble `retn 8` (`call word` refers to an instruction that does not exist).
