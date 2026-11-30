; basic/wasm.g -- projection: WebAssembly module, run with gbasic.js
;
; WebAssembly has no GOTO. Every procedure becomes one dispatch loop:
;
;	loop
;	  block ... block block		one per arm
;	    local.get pc  br_table
;	  end  arm 0
;	  end  arm 1 ...
;	end
;
; A label, the point after a GOSUB and the exit of a procedure each start an arm, and
; falling from one into the next costs nothing. The number of arms, the arm of a label
; and every size are forward references that the assembler resolves in later passes.
;
; Strings are handles of the host and follow the IR's ownership rule. Arrays, literals,
; DATA and the GOSUB stack are in linear memory, the stack last so that it cannot
; overrun anything.

include 'core.g'

namespace BASIC
	define wasm wasm
	?wasm = 0
	namespace wasm
		define ext 'wasm'
		define SYMS BASIC.sym
		define KONS BASIC.kon
		define PROCS BASIC.proc
		define LABNS BASIC.labn
		define DATS BASIC.dat
		define FLDS BASIC.fld
		define FRMS frm
		define BLOBS BASIC.blob
		define BLOBAREA BASIC.blobs
		define BOFS bofs
		iterate name, size,arms,arm,slot,kofs,vofs,imp,frm,bofs
			?name = 0
		end iterate
		define SIZES size
		define ARMS arms
		define ARMOF arm
		define SLOTS slot
		define KOFS kofs
		define VOFS vofs
		define IMP imp

		?E_BOUNDS = 0
		?E_ZERO = 1
		?E_RETURN = 2
		?FOUR = 4
		?EIGHT = 8
		?TWO = 2
		?THREE = 3
		?ONE = 1
		?SIXTEEN = 16
		?ZERO = 0
		?DATA0 = 16
		?NGLOB = 0
		?MEMSTART = 0
		define SIG
		define RES
		?NM = 0
		; what an import entry writes: types / names
		define MODE

		?FN = 0			; function being written, 0 = main
		?ARM = 0 		; arm being written
		?NARMS = 1		; arms of this function (from the previous pass)
		?CC = 0			; a WebAssembly truth value (1/0) is on the stack
		?NIMP = 0
		?PC = 0			; scratch locals, after the variables
		?TI = 0
		?TF = 0
		?TD = 0
		?FP = 0
		?FSIZE = 0
		?AT0 = 0
		?TB = 0
		?INFN = 0
		?NAMED = 0
		?FSTART = 0
		?CODEAT = 0
		define T_I i
		define T_F f
		define T_S s
		define T_D d
		define T_B b
		?MEMTOP = 0
		?STKBASE = 0
		?GSIZE = 1048576	; bytes for GOSUB and for local arrays and records
		?G_SP = 0		; globals: 0 = GOSUB stack pointer, 1 = DATA pointer

		; --- encodings

		calminstruction u n		; unsigned LEB128
			local	b
			compute n, n
		  next: compute b, n and 7Fh
			compute n, n shr 7
			check	n
			jno	last
			emit	1, b or 80h
			jump	next
		  last: emit	1, b
		end calminstruction

		calminstruction u5 n		; padded, for values that are not known yet
			emit	1, (n and 7Fh) or 80h
			emit	1, ((n shr 7) and 7Fh) or 80h
			emit	1, ((n shr 14) and 7Fh) or 80h
			emit	1, ((n shr 21) and 7Fh) or 80h
			emit	1, (n shr 28) and 0Fh
		end calminstruction

		calminstruction sleb n		; signed LEB128
			local	b
			compute n, n
		  next: compute b, n and 7Fh
			compute n, n shr 7
			check	(n = 0 & b < 40h) | (n = -1 & b >= 40h)
			jyes	last
			emit	1, b or 80h
			jump	next
		  last: emit	1, b
		end calminstruction

		calminstruction const_ n
			emit	1, 41h
			call	sleb, n
		end calminstruction

		iterate <name,code>, lget,20h, lset,21h, ltee,22h, gget,23h, gset,24h, br_,0Ch
			calminstruction name n
				emit	1, code
				call	u, n
			end calminstruction
		end iterate

		; sizes: SIZES.id is published when the region ends
		calminstruction getsize id	; -> NAMED
			local	a
			arrange a, SIZES.id
			compute NAMED, 0
			check	defined a
			jno	done
			compute NAMED, a
		  done:
		end calminstruction

		calminstruction section code, id
			emit	1, code
			call	getsize, id
			call	u5, NAMED
			compute FSTART, $
		end calminstruction

		calminstruction endsection id
			local	a, n
			arrange a, SIZES.id
			compute n, $ - FSTART
			publish a:, n
		end calminstruction

		calminstruction str s		; name
			local	n
			compute n, lengthof s
			call	u, n
			emit	n, s
		end calminstruction

		calminstruction valtype t
			match	=f, t
			jyes	f
			match	=d, t
			jyes	d
			emit	1, 7Fh
			exit
		     f: emit	1, 7Dh
			exit
		     d: emit	1, 7Ch
		end calminstruction

		; --- imported functions: the plain operations plus a few helpers


		calminstruction functype
			local	t, l, n
			emit	1, 60h
			compute n, 0
			arrange l, SIG
		 count: match	t l?, l
			jno	counted
			compute n, n+1
			jump	count
		counted:
			call	u, n
			arrange l, SIG
		  each: match	t l?, l
			jno	done
			call	valtype, t
			jump	each
		  done: match	=none, RES
			jyes	void
			emit	1, 1
			call	valtype, RES
			exit
		  void: emit	1, 0
		end calminstruction

		calminstruction entry
			match	=types, MODE
			jyes	types
			local	s
			compute s, 'g'
			call	str, s
			call	str, NM
			emit	1, 0
			call	u, NIMP
			compute NIMP, NIMP+1
			exit
		 types: call	functype
			compute NIMP, NIMP+1
		end calminstruction

		macro each_import t, op, args, res
			BASIC.wasm.arrange_sig <args>, res
			BASIC.wasm.name_import `t bappend '_' bappend `op
		end macro

		calminstruction arrange_sig a, r
			arrange SIG, a
			arrange RES, r
		end calminstruction

		calminstruction name_import s
			compute NM, s
			call	entry
		end calminstruction

		macro helpers def
			def s,const, <i i>, s
			def s,dup, s, s
			def d,read, i, d
			def s,read, i, s
			def x,error, i, none
		end macro

		; an add-on appends its table here and redefines this, calling the previous one
		macro all_tables def
			BASIC.operations def
			BASIC.wasm.helpers def
		end macro

		calminstruction all_imports
			compute NIMP, 0
			gbasm	all_tables each_import
		end calminstruction

		; index of every import, in the same order
		macro number t, op, args, res
			imp.t.op = NIMP
			?NIMP = NIMP + 1
		end macro
		operations number
		helpers number
		?NIMPORTS = NIMP


		calminstruction host n
			emit	1, 10h
			call	u, n
		end calminstruction

		calminstruction error n
			call	const_, n
			call	host, imp.x.error
		end calminstruction

		; --- operations

		; IR truth is -1/0, WebAssembly's 1/0: converted only when something else than
		; a branch or NOT looks at it
		calminstruction truth
			check	CC
			jno	done
			compute CC, 0
			emit	3, 6C7F41h	; i32.const -1, i32.mul
		  done:
		end calminstruction

		macro imported t, op, args, res
			calminstruction t.op
				call	truth
				call	host, imp.t.op
			end calminstruction
		end macro
		operations imported

		iterate <name,code>, i.add,6Ah, i.sub,6Bh, i.mul,6Ch, i.and,71h, i.or,72h, i.xor,73h, \
				f.add,92h, f.sub,93h, f.mul,94h, f.neg,8Ch, f.abs,8Bh, x.f2d,0BBh, x.d2f,0B6h,		\
				d.add,0A0h, d.sub,0A1h, d.mul,0A2h, d.neg,9Ah, d.abs,99h, d.int,9Ch, d.fix,9Dh, x.i2d,0B7h
			calminstruction name
				call	truth
				emit	1, code
			end calminstruction
		end iterate

		iterate <name,code>, i.eq,46h, i.ne,47h, i.lt,48h, i.gt,4Ah, i.le,4Ch, i.ge,4Eh, \
				f.eq,5Bh, f.ne,5Ch, f.lt,5Dh, f.gt,5Eh, f.le,5Fh, f.ge,60h,			\
				d.eq,61h, d.ne,62h, d.lt,63h, d.gt,64h, d.le,65h, d.ge,66h
			calminstruction name
				call	truth
				emit	1, code
				compute CC, 1
			end calminstruction
		end iterate

		calminstruction i.neg
			call	truth
			emit	3, 6C7F41h
		end calminstruction

		calminstruction i.not
			check	CC
			jyes	flip
			emit	3, 737F41h	; i32.const -1, i32.xor
			exit
		  flip: emit	1, 45h		; i32.eqz
		end calminstruction

		iterate <t,tmp,load,size,equal,divide>, f,TF,43h,4,5Bh,95h, d,TD,44h,8,61h,0A3h
			calminstruction t.div
				call	ltee, tmp
				emit	1, load
				emit	size, 0
				emit	1, equal
				emit	2, 4004h	; if
				call	error, E_ZERO
				emit	1, 0Bh
				call	lget, tmp
				emit	1, divide
			end calminstruction
		end iterate

		calminstruction x.bound n
			call	truth
			call	ltee, TI
			call	const_, n
			emit	1, 4Bh		; i32.gt_u
			emit	2, 4004h
			call	error, E_BOUNDS
			emit	1, 0Bh
			call	lget, TI
		end calminstruction

		calminstruction i.const id
			local	v
			call	truth
			arrange v, KONS.id
			compute v, v
			call	const_, v
		end calminstruction

		calminstruction f.const id
			local	v
			call	truth
			emit	1, 43h
			gbout	=dd KONS.id
		end calminstruction

		calminstruction d.const id
			local	v
			call	truth
			emit	1, 44h
			gbout	=dq KONS.id
		end calminstruction

		calminstruction s.const id
			local	v, o
			call	truth
			arrange o, KOFS.id
			compute v, 0
			check	defined o
			jno	go
			compute v, o
		    go: call	const_, v
			arrange v, KONS.id
			compute v, v
			compute v, lengthof v
			call	const_, v
			call	host, imp.s.const
		end calminstruction

		; variables whose address is taken are in memory, as are arrays and records
		calminstruction inmem id	; -> NAMED
			local	a
			compute NAMED, 1
			arrange a, SYMS.id.=mem
			check	a
			jyes	done
			arrange a, SYMS.id.=array
			check	a
			jyes	done
			arrange a, SYMS.id.=type
			transform a
			match	=r, a
			jyes	done
			match	=b, a
			jyes	done
			compute NAMED, 0
		  done:
		end calminstruction

		calminstruction where id	; address of a variable in memory -> stack
			local	a
			arrange a, SYMS.id.=scope
			check	a
			jyes	loc
			arrange a, VOFS.id
			compute a, a
			call	const_, a
			exit
		   loc: call	lget, FP
			arrange a, FRMS.id
			compute a, a
			check	a
			jno	done
			call	const_, a
			emit	1, 6Ah
		  done:
		end calminstruction

		calminstruction ldop t		; load instruction for a value of type t
			match	=f, t
			jyes	f
			match	=d, t
			jyes	d
			match	=b, t
			jyes	b
			emit	3, 000228h
			exit
		     f: emit	3, 00022Ah
			exit
		     d: emit	3, 00032Bh
			exit
		     b: emit	3, 00002Dh
		end calminstruction

		calminstruction stop t
			match	=f, t
			jyes	f
			match	=d, t
			jyes	d
			match	=b, t
			jyes	b
			emit	3, 000236h
			exit
		     f: emit	3, 000238h
			exit
		     d: emit	3, 000339h
			exit
		     b: emit	3, 00003Ah
		end calminstruction

		calminstruction rd id		; variable -> stack
			local	a, t
			call	inmem, id
			check	NAMED
			jno	plain
			call	where, id
			arrange t, SYMS.id.=type
			transform t
			call	ldop, t
			exit
		 plain: arrange a, SYMS.id.=scope
			check	a
			jyes	loc
			arrange a, SLOTS.id
			compute a, a
			call	gget, a
			exit
		   loc: arrange a, SLOTS.id
			compute a, a
			call	lget, a
		end calminstruction

		calminstruction wr id
			local	a, t, k
			call	inmem, id
			check	NAMED
			jno	plain
			arrange t, SYMS.id.=type
			transform t
			compute k, TI
			match	=f, t
			jyes	f
			match	=d, t
			jyes	d
			jump	go
		     f: compute k, TF
			jump	go
		     d: compute k, TD
		    go: call	lset, k
			call	where, id
			call	lget, k
			call	stop, t
			exit
		 plain: arrange a, SYMS.id.=scope
			check	a
			jyes	loc
			arrange a, SLOTS.id
			compute a, a
			call	gset, a
			exit
		   loc: arrange a, SLOTS.id
			compute a, a
			call	lset, a
		end calminstruction

		iterate t, i,f,d,p
			calminstruction t.load id
				call	truth
				call	rd, id
			end calminstruction
			calminstruction t.store id
				call	truth
				call	wr, id
			end calminstruction
		end iterate

		calminstruction s.load id
			call	truth
			call	rd, id
			call	host, imp.s.dup
		end calminstruction

		calminstruction s.store id	; the old value goes after the new one is known
			call	rd, id
			call	host, imp.s.drop
			call	wr, id
		end calminstruction

		calminstruction memarg id, align
			local	a
			emit	1, align
			arrange a, VOFS.id
			compute a, a
			call	u, a
		end calminstruction

		calminstruction scaled n
			call	const_, n
			emit	1, 6Ch
		end calminstruction


		calminstruction i.aload id
			call	scaled, FOUR
			emit	1, 28h
			call	memarg, id, TWO
		end calminstruction

		calminstruction f.aload id
			call	scaled, FOUR
			emit	1, 2Ah
			call	memarg, id, TWO
		end calminstruction

		calminstruction d.aload id
			call	scaled, EIGHT
			emit	1, 2Bh
			call	memarg, id, THREE
		end calminstruction

		calminstruction s.aload id
			call	scaled, FOUR
			emit	1, 28h
			call	memarg, id, TWO
			call	host, imp.s.dup
		end calminstruction

		calminstruction i.astore id
			call	truth
			call	lset, TI
			call	scaled, FOUR
			call	lget, TI
			emit	1, 36h
			call	memarg, id, TWO
		end calminstruction

		calminstruction f.astore id
			call	lset, TF
			call	scaled, FOUR
			call	lget, TF
			emit	1, 38h
			call	memarg, id, TWO
		end calminstruction

		calminstruction d.astore id
			call	lset, TD
			call	scaled, EIGHT
			call	lget, TD
			emit	1, 39h
			call	memarg, id, THREE
		end calminstruction

		calminstruction s.astore id
			call	lset, TI
			call	scaled, FOUR
			call	ltee, PC	; PC is free between jumps
			emit	1, 28h
			call	memarg, id, TWO
			call	host, imp.s.drop
			call	lget, PC
			call	lget, TI
			emit	1, 36h
			call	memarg, id, TWO
		end calminstruction

		; --- addresses

		calminstruction p.addr id
			call	truth
			call	where, id
		end calminstruction

		calminstruction p.blob id
			local	o
			call	truth
			arrange o, BOFS.id
			compute o, o
			call	const_, o
		end calminstruction

		calminstruction i.blob id
			local	n
			call	truth
			arrange n, BLOBS.id.=size
			compute n, n
			call	const_, n
		end calminstruction

		calminstruction p.field id
			local	o
			arrange o, FLDS.id.=offset
			compute o, o
			check	o
			jno	done
			call	const_, o
			emit	1, 6Ah
		  done:
		end calminstruction

		calminstruction p.index code
			local	n
			call	truth
			compute BASIC.AV, code
			call	BASIC.sizeof_
			compute n, BASIC.TSIZE
			check	n = 1
			jyes	one
			call	scaled, n
		   one: emit	1, 6Ah
		end calminstruction

		iterate <t,k>, i,T_I, f,T_F, d,T_D, b,T_B
			calminstruction t.get
				call	ldop, k
			end calminstruction
			calminstruction t.put
				call	truth
				call	stop, k
			end calminstruction
		end iterate

		calminstruction s.get
			call	ldop, T_S
			call	host, imp.s.dup
		end calminstruction

		calminstruction s.put
			call	lset, TI
			call	ltee, PC
			call	ldop, T_S
			call	host, imp.s.drop
			call	lget, PC
			call	lget, TI
			call	stop, T_S
		end calminstruction

		calminstruction x.check 	; subscript, limit
			call	truth
			call	lset, TI
			call	ltee, PC
			call	lget, TI
			emit	1, 4Bh		; i32.gt_u
			emit	2, 4004h
			call	error, E_BOUNDS
			emit	1, 0Bh
			call	lget, PC
		end calminstruction

		; --- DATA: entries of 16 bytes, read by the host

		iterate t, d,s
			calminstruction t.read
				call	gget, ONE
				call	host, imp.t.read
				call	gget, ONE
				call	const_, SIXTEEN
				emit	1, 6Ah
				call	gset, ONE
			end calminstruction
		end iterate

		calminstruction x.restore
			call	const_, DATA0
			call	gset, ONE
		end calminstruction

		calminstruction x.restore_at id
			local	a
			arrange a, LABNS.id.=data
			compute a, DATA0 + a*16
			call	const_, a
			call	gset, ONE
		end calminstruction

		; --- control flow

		calminstruction goto_arm depth	; arm number is on the stack
			local	d
			call	lset, PC
			compute d, NARMS - 1 - ARM + depth
			check	d < 0		; the arms are not counted yet
			jno	go
			compute d, 0
		    go: call	br_, d
		end calminstruction

		calminstruction arm_of id	; arm of a label, 5 bytes whatever it is
			local	a, n
			arrange a, ARMOF.id
			compute n, 0
			check	defined a
			jno	go
			compute n, a
		    go: emit	1, 41h
			call	u5, n
		end calminstruction

		calminstruction new_arm
			emit	1, 0Bh
			compute ARM, ARM+1
		end calminstruction


		calminstruction x.line n
		end calminstruction

		calminstruction x.label id
			local	a
			call	new_arm
			arrange a, ARMOF.id
			publish a:, ARM
		end calminstruction

		calminstruction x.jump id
			call	arm_of, id
			call	goto_arm, ZERO
		end calminstruction

		calminstruction x.jz id
			compute CC, 0
			emit	1, 45h
			emit	2, 4004h
			call	arm_of, id
			call	goto_arm, ONE
			emit	1, 0Bh
		end calminstruction

		calminstruction x.jnz id
			compute CC, 0
			emit	2, 4004h
			call	arm_of, id
			call	goto_arm, ONE
			emit	1, 0Bh
		end calminstruction

		calminstruction x.gosub id
			local	n
			call	gget, G_SP
			compute n, ARM+1
			call	const_, n
			emit	3, 000236h	; i32.store
			call	gget, G_SP
			call	const_, FOUR
			emit	1, 6Ah
			call	gset, G_SP
			call	arm_of, id
			call	goto_arm, ZERO
			call	new_arm
		end calminstruction

		calminstruction x.ret
			call	gget, G_SP
			call	lget, TB
			emit	1, 46h
			emit	2, 4004h
			call	error, E_RETURN
			emit	1, 0Bh
			call	gget, G_SP
			call	const_, FOUR
			emit	1, 6Bh
			call	gset, G_SP
			call	gget, G_SP
			emit	3, 000228h	; i32.load
			call	goto_arm, ZERO
		end calminstruction

		calminstruction x.end
			call	host, imp.x.end
			emit	1, 0		; unreachable
		end calminstruction

		calminstruction x.asm id
			err	'gBASIC: ASM blocks need a native projection'
		end calminstruction

		; --- functions

		calminstruction frame id	; offsets of what has to be in memory -> FSIZE
			local	i, a
			compute FSIZE, 0
			compute i, 0
			check	id
			jno	done
		  each: check	i < BASIC.NSYM
			jno	done
			arrange a, SYMS.i.=scope
			check	a = id
			jno	step
			call	inmem, i
			check	NAMED
			jno	step
			compute BASIC.VID, i
			call	BASIC.symsize
			arrange a, FRMS.i
			publish a, FSIZE
			compute FSIZE, (FSIZE + BASIC.TSIZE + 7) and not 7
		  step: compute i, i+1
			jump	each
		  done:
		end calminstruction

		calminstruction open_fn id	; locals are numbered, SLOTS.i is set
			local	i, a, t, n, p
			compute FN, id
			compute INFN, 1
			compute ARM, 0
			compute CC, 0
			compute NARMS, 1
			arrange a, ARMS.id
			check	defined a
			jno	size
			compute NARMS, a
		  size: arrange t, =fn#id
			call	getsize, t
			call	u5, NAMED
			compute FSTART, $
			; parameters come first
			compute p, 0
			compute n, 0
			check	id
			jno	laid
			compute i, 0
		 count: check	i < BASIC.NSYM
			jno	counted
			arrange a, SYMS.i.=scope
			check	a = id
			jno	cnext
			arrange a, SYMS.i.=param
			check	a
			jno	cnext
			compute n, a-1
			arrange a, SLOTS.i
			publish a, n
			compute p, p+1
		 cnext: compute i, i+1
			jump	count
		counted:
			compute n, 0
			compute i, 0
		 local_: check	i < BASIC.NSYM
			jno	laid
			arrange a, SYMS.i.=scope
			check	a = id
			jno	lnext
			arrange a, SYMS.i.=param
			check	a
			jyes	lnext
			compute t, p+n
			arrange a, SLOTS.i
			publish a, t
			compute n, n+1
		 lnext: compute i, i+1
			jump	local_
		  laid: call	frame, id
			compute PC, p+n
			compute TI, PC+1
			compute TB, PC+2
			compute TF, PC+3
			compute TD, PC+4
			compute FP, PC+5
			compute t, n+6
			call	u, t		; one declaration per local
			check	id
			jno	scratch
			compute i, 0
		  decl: check	i < BASIC.NSYM
			jno	scratch
			arrange a, SYMS.i.=scope
			check	a = id
			jno	dnext
			arrange a, SYMS.i.=param
			check	a
			jyes	dnext
			emit	1, 1
			arrange t, SYMS.i.=type
			transform t
			call	valtype, t
		 dnext: compute i, i+1
			jump	decl
		scratch:
			emit	12, 7F017C017D017F017F017F01h	; pc, ti, tb: i32, tf: f32, td: f64, fp: i32
			; parameters in memory, locals that need an address, then the GOSUB stack
			check	FSIZE
			jno	noframe
			call	gget, G_SP
			call	ltee, FP
			call	const_, FSIZE
			emit	1, 6Ah
			call	gset, G_SP
			call	lget, FP
			call	const_, ZERO
			call	const_, FSIZE
			emit	3, 000BFCh		; memory.fill
		noframe:
			compute i, 0
		pmem:	check	i < BASIC.NSYM & id > 0
			jno	pdone
			arrange a, SYMS.i.=scope
			check	a = id
			jno	pnext
			arrange a, SYMS.i.=param
			check	a
			jno	pnext
			call	inmem, i
			check	NAMED
			jno	pnext
			call	where, i
			arrange a, SLOTS.i
			compute a, a
			call	lget, a
			arrange t, SYMS.i.=type
			transform t
			call	stop, t
		pnext:	compute i, i+1
			jump	pmem
		pdone:	call	gget, G_SP
			call	lset, TB
			emit	2, 4003h		; loop
			compute i, NARMS
		blocks: emit	2, 4002h
			compute i, i-1
			check	i > 0
			jyes	blocks
			call	lget, PC
			emit	1, 0Eh
			compute i, NARMS-1
			call	u, i
			compute i, 0
		 table: call	u, i
			compute i, i+1
			check	i < NARMS
			jyes	table
			emit	1, 0Bh
		end calminstruction

		calminstruction close_fn	; the last arm must not fall through
			local	a, n
			emit	1, 0
			emit	1, 0Bh			; loop
			emit	1, 0
			emit	1, 0Bh			; function
			compute n, ARM+1
			arrange a, ARMS.FN
			publish a:, n
			arrange a, =fn#FN
			call	endsection, a
			compute INFN, 0
		end calminstruction

		calminstruction x.proc id
			check	INFN
			jno	go
			call	close_fn
		    go: call	open_fn, id
		end calminstruction

		calminstruction x.leave id
			local	a, n
			arrange a, =epi#id
			call	arm_of, a
			call	goto_arm, ZERO
		end calminstruction

		calminstruction x.epilog id
			local	a
			arrange a, =epi#id
			call	x.label, a
		end calminstruction

		calminstruction x.endproc id
			local	i, a, t, res, n
			call	lget, TB
			compute n, FSIZE
			check	n
			jno	unframed
			call	const_, n
			emit	1, 6Bh
		unframed:
			call	gset, G_SP
			arrange a, PROCS.id.=res
			compute res, a
			compute i, 0
		  each: check	i < BASIC.NSYM
			jno	freed
			arrange a, SYMS.i.=scope
			check	a = id & i <> res
			jno	step
			arrange t, SYMS.i.=type
			transform t
			match	=s, t
			jno	step
			arrange t, SYMS.i.=array
			check	t
			jyes	step
			call	rd, i
			call	host, imp.s.drop
		  step: compute i, i+1
			jump	each
		 freed: arrange t, PROCS.id.=ret
			transform t
			match	=none, t
			jyes	fin
			call	rd, res
		   fin: emit	1, 0Fh			; return
			call	close_fn
		end calminstruction

		calminstruction x.call id
			local	n
			call	truth
			compute n, NIMPORTS + id
			call	host, n
		end calminstruction

		; --- module

		calminstruction procsig id	; -> SIG, RES
			local	i, a, t
			arrange SIG,
			compute i, 0
		  each: check	i < BASIC.NSYM
			jno	done
			arrange a, SYMS.i.=scope
			check	a = id
			jno	step
			arrange a, SYMS.i.=param
			check	a
			jno	step
			arrange t, SYMS.i.=type
			transform t
			arrange SIG, SIG t
		  step: compute i, i+1
			jump	each
		  done: arrange RES, PROCS.id.=ret
			transform RES
		end calminstruction


		calminstruction layout		; linear memory: DATA table, strings, arrays, stack
			local	i, a, v, n, t, p, g
			compute p, DATA0 + (BASIC.NDATA+1)*16
			compute i, 0
		  kons: check	i < BASIC.NKON
			jno	kdone
			arrange v, KONS.i
			compute v, v
			check	v eqtype ''
			jno	knext
			arrange a, KOFS.i
			publish a, p
			compute p, p + lengthof v
		 knext: compute i, i+1
			jump	kons
		 kdone: compute i, 0
		  blob: check	i < BASIC.NBLOB
			jno	bdone
			compute p, (p+7) and not 7
			arrange a, BOFS.i
			publish a, p
			arrange a, BLOBS.i.=size
			compute p, p + a
			compute i, i+1
			jump	blob
		 bdone: compute MEMSTART, p
			compute p, (p+7) and not 7
			compute g, 2
			compute i, 0
		  syms: check	i < BASIC.NSYM
			jno	sdone
			arrange a, SYMS.i.=scope
			check	a
			jyes	snext
			call	inmem, i
			check	NAMED
			jno	scalar
			compute BASIC.VID, i
			call	BASIC.symsize
			arrange a, VOFS.i
			publish a, p
			compute p, (p + BASIC.TSIZE + 7) and not 7
			jump	snext
		scalar: arrange a, SLOTS.i
			publish a, g
			compute g, g+1
		 snext: compute i, i+1
			jump	syms
		 sdone: compute STKBASE, p
			compute NGLOB, g
			compute MEMTOP, (p + GSIZE + 0FFFFh) shr 16
			; the stack ends with the memory
			compute STKBASE, (MEMTOP shl 16) - GSIZE
		end calminstruction

		calminstruction begin
			local	i, n, a, t, s
			compute BASIC.LW, 4
			call	BASIC.layout_types
			call	layout
			emit	4, 6D736100h
			emit	4, 1

			arrange t, =types
			compute n, 1
			call	section, n, t
			arrange MODE, =types
			compute n, NIMPORTS + BASIC.NPROC + 1
			call	u, n
			call	all_imports
			arrange SIG,
			arrange RES, =none
			call	functype
			compute i, 1
		 ptype: check	i <= BASIC.NPROC
			jno	ptyped
			call	procsig, i
			call	functype
			compute i, i+1
			jump	ptype
		ptyped: call	endsection, t

			arrange t, =imports
			compute n, 2
			call	section, n, t
			arrange MODE, =names
			call	u, NIMPORTS
			call	all_imports
			call	endsection, t

			arrange t, =functions
			compute n, 3
			call	section, n, t
			compute n, BASIC.NPROC + 1
			call	u, n
			compute i, 0
		 funcs: compute n, NIMPORTS + i
			call	u, n
			compute i, i+1
			check	i <= BASIC.NPROC
			jyes	funcs
			call	endsection, t

			arrange t, =memory
			compute n, 5
			call	section, n, t
			emit	2, 1
			call	u, MEMTOP
			call	endsection, t

			arrange t, =globals
			compute n, 6
			call	section, n, t
			call	u, NGLOB
			emit	2, 17Fh
			call	const_, STKBASE
			emit	1, 0Bh
			emit	2, 17Fh
			call	const_, DATA0
			emit	1, 0Bh
			compute i, 0
		  glob: check	i < BASIC.NSYM
			jno	gdone
			arrange a, SYMS.i.=scope
			check	a
			jyes	gnext
			call	inmem, i
			check	NAMED
			jyes	gnext
			arrange a, SYMS.i.=type
			transform a
			call	valtype, a
			emit	1, 1
			match	=f, a
			jyes	gf
			match	=d, a
			jyes	gd
			emit	2, 41h
			jump	gend
		    gf: emit	1, 43h
			emit	4, 0
			jump	gend
		    gd: emit	1, 44h
			emit	8, 0
		  gend: emit	1, 0Bh
		 gnext: compute i, i+1
			jump	glob
		 gdone: call	endsection, t

			arrange t, =exports
			compute n, 7
			call	section, n, t
			emit	1, 2
			compute s, 'main'
			call	str, s
			emit	1, 0
			call	u, NIMPORTS
			compute s, 'memory'
			call	str, s
			emit	2, 2
			call	endsection, t

			arrange t, =code
			emit	1, 10
			call	getsize, t
			call	u5, NAMED
			compute CODEAT, $
			compute n, BASIC.NPROC + 1
			call	u, n
			compute n, 0
			call	open_fn, n
		end calminstruction

		calminstruction finish
			local	i, n, v, a, t, k
			check	INFN
			jno	closed
			call	close_fn
		closed: ; functions were measured from FSTART, the section from CODEAT
			compute n, $ - CODEAT
			arrange a, SIZES.=code
			publish a:, n

			arrange t, =data
			compute n, 11
			call	section, n, t
			emit	1, 1			; one segment
			emit	1, 0
			call	const_, DATA0
			emit	1, 0Bh
			compute n, MEMSTART - DATA0
			call	u, n
			compute AT0, $
			compute i, 0
		  item: check	i < BASIC.NDATA
			jno	items
			arrange a, DATS.i.=str
			compute k, a
			arrange a, DATS.i.=kon
			compute a, a
			check	k
			jyes	sitem
			emit	8, 0
			gbout	=dq KONS.a
			jump	inext
		 sitem: emit	4, 1
			emit	4, 0
			arrange v, KOFS.a
			compute v, v
			emit	4, v
			arrange v, KONS.a
			compute v, v
			compute v, lengthof v
			emit	4, v
		 inext: compute i, i+1
			jump	item
		 items: emit	16, 2
			compute i, 0
		  kons: check	i < BASIC.NKON
			jno	done
			arrange v, KONS.i
			compute v, v
			check	v eqtype ''
			jno	knext
			emit	lengthof v, v
		 knext: compute i, i+1
			jump	kons
		  done: compute i, 0
		  blob: check	i < BASIC.NBLOB
			jno	bdone
			; the memory at $ is DATA0 + $ - AT0
			arrange a, BOFS.i
			compute n, a - DATA0 - ($ - AT0)
			check	n
			jno	tight
			emit	n, 0
		 tight: arrange a, BLOBS.i.=size
			compute n, a
			arrange a, BLOBAREA.i
			check	n
			jno	bnext
			load	v, a:0, n
			emit	n, v
		 bnext: compute i, i+1
			jump	blob
		 bdone: call	endsection, t
		end calminstruction
	end namespace
	define TARGETS wasm
end namespace
