; basic/c.g -- projection: C99 source text, to be compiled with gbasic.h
;
; The evaluation stack becomes five arrays per function, indexed by a depth that is
; known at assembly time; any optimizing compiler turns them back into registers.

include 'core.g'

namespace BASIC
	define c_ c_
	?c_ = 0
	namespace c_
		define ext 'c'
		define SYMS BASIC.sym
		define KONS BASIC.kon
		define PROCS BASIC.proc
		define LABNS BASIC.labn
		define DATS BASIC.dat
		define FLDS BASIC.fld
		define TYPS BASIC.typ
		?rets = 0
		?peak = 0
		define RETS rets
		define PEAK peak

		?D = 0			; current stack depth
		?TOP = 0 		; deepest so far in this function
		?FN = 0			; function being written, 0 = main
		?NRET = 0		; GOSUB return points, numbered through the program
		?RET0 = 0		; first one of this function
		?INMAIN = 0
		define STR		; result of dec, name, ...

		calminstruction text s
			emit	lengthof s, s
			emit	1, 10
		end calminstruction

		calminstruction stmt s
			compute s, 9 bappend s bappend ';'
			call	text, s
		end calminstruction

		calminstruction dec n		; number -> STR
			local	m
			compute m, n
			check	m < 0
			jyes	neg
			arrange m, m
			stringify m
			compute STR, m
			exit
		   neg: compute m, -m
			arrange m, m
			stringify m
			compute STR, '-' bappend m
		end calminstruction

		calminstruction slot t, n	; stack element -> STR
			local	s
			arrange s, t
			stringify s
			call	dec, n
			compute STR, s bappend '[' bappend STR bappend ']'
		end calminstruction

		calminstruction push		; D = D + 1
			compute D, D+1
			check	D > TOP
			jno	done
			compute TOP, D
		  done:
		end calminstruction

		define SIG
		define RES
		define T_I i
		define T_F f
		define T_D d
		define T_P p
		define T_B b
		define T_S s
		?FNAME = 0

		; FNAME(stack operands listed in SIG) -> RES
		calminstruction apply
			local	n, t, r, l, k
			compute n, 0
			arrange l, SIG
		 count: match	t l?, l
			jno	counted
			compute n, n+1
			jump	count
		counted:
			compute D, D-n
			compute k, FNAME bappend '('
			compute n, 0
			arrange l, SIG
		  each: match	t l?, l
			jno	last
			check	n
			jno	first
			compute k, k bappend ', '
		 first: compute r, D+n
			call	slot, t, r
			compute k, k bappend STR
			compute n, n+1
			jump	each
		  last: compute k, k bappend ')'
			match	=none, RES
			jyes	plain
			call	slot, RES, D
			compute k, STR bappend ' = ' bappend k
			call	push
		 plain: call	stmt, k
		end calminstruction

		macro plain_op t, op, args, res
			calminstruction t.op
				local	a, r
				gbinitsym a, args
				gbinitsym r, res
				arrange SIG, a
				arrange RES, r
				compute FNAME, `t bappend '_' bappend `op
				call	apply
			end calminstruction
		end macro
		BASIC.operations plain_op

		calminstruction cname id	; variable -> STR
			call	dec, id
			compute STR, 'v' bappend STR
		end calminstruction

		iterate <t,k>, i,T_I, f,T_F, d,T_D, s,T_S
			calminstruction t.load id
				local	s
				call	cname, id
				compute s, STR
				match	=s, k
				jno	plain
				compute s, 's_dup(' bappend s bappend ')'
			 plain: call	slot, k, D
				compute s, STR bappend ' = ' bappend s
				call	stmt, s
				call	push
			end calminstruction
			calminstruction t.store id
				local	s
				compute D, D-1
				call	slot, k, D
				compute s, STR
				call	cname, id
				match	=s, k
				jyes	str
				compute s, STR bappend ' = ' bappend s
				call	stmt, s
				exit
			   str: compute s, 's_set(&' bappend STR bappend ', ' bappend s bappend ')'
				call	stmt, s
			end calminstruction
			calminstruction t.aload id
				local	s
				compute D, D-1
				call	slot, T_I, D
				compute s, STR
				call	cname, id
				compute s, STR bappend '[' bappend s bappend ']'
				match	=s, k
				jno	plain
				compute s, 's_dup(' bappend s bappend ')'
			 plain: call	slot, k, D
				compute s, STR bappend ' = ' bappend s
				call	stmt, s
				call	push
			end calminstruction
			calminstruction t.astore id
				local	s, d
				compute D, D-2
				call	slot, T_I, D
				compute s, STR
				call	cname, id
				compute s, STR bappend '[' bappend s bappend ']'
				compute d, D+1
				call	slot, k, d
				match	=s, k
				jyes	str
				compute s, s bappend ' = ' bappend STR
				call	stmt, s
				exit
			   str: compute s, 's_set(&' bappend s bappend ', ' bappend STR bappend ')'
				call	stmt, s
			end calminstruction
		end iterate

		calminstruction i.const id
			local	s, v
			arrange v, KONS.id
			compute v, v
			check	v = -80000000h
			jyes	min
			call	dec, v
			compute s, STR
			jump	go
		   min: compute s, '(-2147483647 - 1)'
		    go: call	slot, T_I, D
			compute s, STR bappend ' = ' bappend s
			call	stmt, s
			call	push
		end calminstruction

		iterate <t,k>, f,T_F, d,T_D
			calminstruction t.const id	; a single is written as the double it equals
				local	s
				call	fbits, id
				compute s, 'D(0x' bappend STR bappend ')'
				compute FNAME, s
				call	slot, k, D
				compute s, STR bappend ' = ' bappend FNAME
				call	stmt, s
				call	push
			end calminstruction
		end iterate

		calminstruction s.const id
			local	s
			call	dec, id
			compute FNAME, 's_dup(LIT(S' bappend STR bappend '))'
			call	slot, T_S, D
			compute s, STR bappend ' = ' bappend FNAME
			call	stmt, s
			call	push
		end calminstruction

		calminstruction x.bound n
			local	s
			compute s, D-1
			call	slot, T_I, s
			compute s, 'bound(' bappend STR bappend ', '
			call	dec, n
			compute s, s bappend STR bappend ')'
			call	stmt, s
		end calminstruction

		iterate <op,head>, load,'', addr,'(char *)&'
			calminstruction p.op id
				local	s
				call	cname, id
				compute s, head bappend STR
				call	slot, T_P, D
				compute s, STR bappend ' = ' bappend s
				call	stmt, s
				call	push
			end calminstruction
		end iterate

		iterate <t,k>, p,T_P, i,T_I
			calminstruction t.blob id
				err	'gBASIC: the C projection has no embedded files'
			end calminstruction
		end iterate

		calminstruction p.store id
			local	s
			compute D, D-1
			call	slot, T_P, D
			compute s, STR
			call	cname, id
			compute s, STR bappend ' = ' bappend s
			call	stmt, s
		end calminstruction

		calminstruction p.field id
			local	s, a, n
			compute n, D-1
			call	slot, T_P, n
			compute s, STR
			arrange a, FLDS.id.=owner
			compute a, a
			call	dec, a
			compute FNAME, s bappend ' = (char *)&((struct T' bappend STR bappend ' *)' bappend s bappend ')->f'
			call	dec, id
			compute s, FNAME bappend STR
			call	stmt, s
		end calminstruction

		calminstruction p.index code
			local	s, n, t
			call	ccode, code
			compute t, STR
			compute n, D-1
			call	slot, T_I, n
			compute s, ' += (size_t)' bappend STR bappend ' * sizeof(' bappend t bappend ')'
			compute n, D-2
			call	slot, T_P, n
			compute s, STR bappend s
			call	stmt, s
			compute D, D-1
		end calminstruction

		iterate <t,k,c>, i,T_I,'int32_t', f,T_F,'float', d,T_D,'double', b,T_B,'uint8_t', s,T_S,'str'
			calminstruction t.get
				local	s, n
				compute n, D-1
				call	slot, T_P, n
				compute s, '*(' bappend c bappend ' *)' bappend STR
				match	=s, k
				jno	plain
				compute s, 's_dup(' bappend s bappend ')'
			 plain: match	=b, k
				jno	same
				call	slot, T_I, n
				jump	go
			  same: call	slot, k, n
			    go: compute s, STR bappend ' = ' bappend s
				call	stmt, s
			end calminstruction
			calminstruction t.put
				local	s, n
				compute D, D-2
				call	slot, T_P, D
				compute s, '*(' bappend c bappend ' *)' bappend STR
				compute n, D+1
				match	=b, k
				jno	same
				call	slot, T_I, n
				jump	go
			  same: call	slot, k, n
			    go: match	=s, k
				jyes	str
				compute s, s bappend ' = ' bappend STR
				call	stmt, s
				exit
			   str: compute s, 's_set(&' bappend s bappend ', ' bappend STR bappend ')'
				call	stmt, s
			end calminstruction
		end iterate

		calminstruction x.line n
		end calminstruction

		calminstruction x.label id
			local	s
			call	dec, id
			compute s, 'L' bappend STR bappend ': ;'
			call	text, s
		end calminstruction

		calminstruction x.jump id
			local	s
			call	dec, id
			compute s, 'goto L' bappend STR
			call	stmt, s
		end calminstruction

		iterate <op,head>, jz,'if (!', jnz,'if ('
			calminstruction x.op id
				local	s
				compute D, D-1
				call	slot, T_I, D
				compute s, head bappend STR bappend ') goto L'
				call	dec, id
				compute s, s bappend STR
				call	stmt, s
			end calminstruction
		end iterate

		calminstruction x.gosub id
			local	s
			call	dec, NRET
			compute s, 'gosub(' bappend STR bappend '); goto L'
			call	dec, id
			compute s, s bappend STR
			call	stmt, s
			call	dec, NRET
			compute s, 'R' bappend STR bappend ': ;'
			call	text, s
			compute NRET, NRET+1
		end calminstruction

		calminstruction x.ret
			local	s
			compute s, 'goto ret'
			call	stmt, s
		end calminstruction

		calminstruction x.leave id
			local	s
			compute s, 'goto leave'
			call	stmt, s
		end calminstruction

		calminstruction x.asm id
			err	'gBASIC: ASM blocks need a native projection'
		end calminstruction

		calminstruction x.restore
			local	s
			compute s, 'dptr = 0'
			call	stmt, s
		end calminstruction

		calminstruction x.restore_at id
			local	a, s
			arrange a, LABNS.id.=data
			compute a, a
			call	dec, a
			compute s, 'dptr = ' bappend STR
			call	stmt, s
		end calminstruction

		iterate <t,k>, d,T_D, s,T_S
			calminstruction t.read
				local	s
				call	slot, k, D
				compute s, STR bappend ' = ' bappend `t bappend '_read()'
				call	stmt, s
				call	push
			end calminstruction
		end iterate

		; --- functions

		calminstruction ctype t 	; type letter -> STR
			match	=i, t
			jyes	i
			match	=f, t
			jyes	f
			match	=d, t
			jyes	d
			match	=s, t
			jyes	s
			compute STR, 'void'
			exit
		     i: compute STR, 'int32_t'
			exit
		     f: compute STR, 'float'
			exit
		     d: compute STR, 'double'
			exit
		     s: compute STR, 'str'
		end calminstruction

		calminstruction ccode code	; code of a type -> STR
			local	s
			check	code >= 16
			jyes	record
			compute STR, 'uint8_t'
			check	code = 5
			jyes	done
			compute BASIC.AV, code
			call	BASIC.codetype
			arrange s, =BASIC=.=VT
			transform s
			call	ctype, s
		  done: exit
		record: compute s, code - 16
			call	dec, s
			compute STR, 'struct T' bappend STR
		end calminstruction

		calminstruction symtype i	; type of a variable -> STR
			local	t
			arrange t, SYMS.i.=type
			transform t
			match	=p, t
			jyes	ref
			arrange t, SYMS.i.=code
			compute t, t
			call	ccode, t
			exit
		   ref: compute STR, 'char *'
		end calminstruction

		calminstruction header id	; -> STR
			local	s, i, t, a, n
			arrange t, PROCS.id.=ret
			transform t
			call	ctype, t
			compute s, 'static ' bappend STR bappend ' P'
			call	dec, id
			compute s, s bappend STR bappend '('
			compute i, 0
			compute n, 0
		  each: check	i < BASIC.NSYM
			jno	done
			arrange a, SYMS.i.=scope
			check	a = id
			jno	step
			arrange a, SYMS.i.=param
			check	a
			jno	step
			check	n
			jno	first
			compute s, s bappend ', '
		 first: compute n, n+1
			compute FNAME, s
			call	symtype, i
			compute s, FNAME bappend STR bappend ' v'
			call	dec, i
			compute s, s bappend STR
		  step: compute i, i+1
			jump	each
		  done: check	n
			jyes	some
			compute s, s bappend 'void'
		  some: compute STR, s bappend ')'
		end calminstruction

		calminstruction open_fn 	; stack of the function FN
			local	s, a
			compute D, 0
			compute TOP, 1
			compute RET0, NRET
			arrange a, PEAK.FN
			compute s, 1
			check	defined a
			jno	go
			compute s, a
		    go: call	dec, s
			compute s, 'int32_t i[' bappend STR bappend ']; float f[' bappend STR bappend ']; double d[' bappend STR bappend ']; char *p[' bappend STR bappend ']; str s[' bappend STR bappend ']; int base = gsp'
			call	stmt, s
		end calminstruction

		calminstruction close_fn	; return dispatcher, depth
			local	a, s, n
			compute s, 'ret:	switch (gosub_pop(base)) {'
			call	text, s
			compute n, RET0
		  each: check	n < NRET
			jno	done
			call	dec, n
			compute s, '	case ' bappend STR bappend ': goto R' bappend STR bappend ';'
			call	text, s
			compute n, n+1
			jump	each
		  done: compute s, '	}'
			call	text, s
		end calminstruction

		calminstruction close_main
			local	s
			check	INMAIN
			jno	done
			compute INMAIN, 0
			arrange s, PEAK.FN
			publish s:, TOP
			call	close_fn
			compute s, '	return 0;' bappend 10 bappend '}'
			call	text, s
		  done:
		end calminstruction

		calminstruction x.proc id
			local	s, i, a, t
			call	close_main
			compute FN, id
			call	header, id
			compute s, 10 bappend STR bappend ' {'
			call	text, s
			compute i, 0
		  each: check	i < BASIC.NSYM
			jno	done
			arrange a, SYMS.i.=scope
			check	a = id
			jno	step
			arrange a, SYMS.i.=param
			check	a
			jyes	step
			call	symtype, i
			compute s, STR bappend ' v'
			call	dec, i
			compute s, s bappend STR
			arrange a, SYMS.i.=array
			compute a, a
			check	a
			jno	single
			call	dec, a
			compute s, s bappend '[' bappend STR bappend '] = {0}'
			jump	declare
		single: arrange t, SYMS.i.=type
			transform t
			match	=r, t
			jyes	record
			compute s, s bappend ' = 0'
			jump	declare
		record: compute s, s bappend ' = {0}'
		declare:
			call	stmt, s
		  step: compute i, i+1
			jump	each
		  done: call	open_fn
		end calminstruction

		calminstruction x.epilog id
			local	s
			compute s, '	goto leave;'
			call	text, s
			call	close_fn
			compute s, 'leave:	gsp = base;'
			call	text, s
		end calminstruction

		calminstruction x.endproc id
			local	s, i, a, t, res, n
			arrange a, PEAK.FN
			publish a:, TOP
			arrange a, PROCS.id.=res
			compute res, a
			compute i, 0
		  each: check	i < BASIC.NSYM
			jno	done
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
			call	dec, i
			compute s, 's_drop(v' bappend STR bappend ')'
			call	stmt, s
		  step: compute i, i+1
			jump	each
		  done: arrange t, PROCS.id.=ret
			transform t
			match	=none, t
			jyes	fin
			call	dec, res
			compute s, 'return v' bappend STR
			call	stmt, s
		   fin: compute s, '}'
			call	text, s
		end calminstruction

		calminstruction x.call id
			local	i, a, t, n, l
			; signature of the procedure, parameters in order of their symbols
			arrange l,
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
			arrange l, l t
		  step: compute i, i+1
			jump	each
		  done: arrange SIG, l
			arrange RES, PROCS.id.=ret
			transform RES
			call	dec, id
			compute FNAME, 'P' bappend STR
			call	apply
		end calminstruction

		; --- module

		calminstruction hexbits 	; 64-bit number in FNAME -> STR
			local	n, i, d
			compute STR, ''
			compute i, 16
		  each: compute i, i-1
			compute d, ('0123456789abcdef' shr (8*((FNAME shr (4*i)) and 15))) and 0FFh
			compute STR, STR bappend (string d)
			check	i
			jyes	each
		end calminstruction

		calminstruction cstring id, v	; static literal from a string constant
			local	s, i, n, c
			compute n, lengthof v
			call	dec, id
			compute c, STR
			call	dec, n
			compute s, 'static struct { int n, len; char d[' bappend STR bappend ' + 1]; } S' bappend c bappend ' = { -1, ' bappend STR bappend ', {'
			compute v, +v
			compute i, 0
		  each: check	i < n
			jno	done
			compute c, (v shr (8*i)) and 0FFh
			check	c < 128
			jyes	pos
			compute c, c-256
		   pos: call	dec, c
			compute s, s bappend STR bappend ','
			compute i, i+1
			jump	each
		  done: compute s, s bappend '0} };'
			call	text, s
		end calminstruction

		calminstruction begin
			local	s, i, v, t, a, n
			compute s, '/* generated by gBASIC */' bappend 10 bappend '#include "gbasic.h"'
			call	text, s
			compute i, 0
		  kons: check	i < BASIC.NKON
			jno	kdone
			arrange v, KONS.i
			compute v, v
			check	v eqtype ''
			jno	kstep
			call	cstring, i, v
		 kstep: compute i, i+1
			jump	kons
		 kdone: ; records
			compute i, 1
		  typs: check	i <= BASIC.NTYP
			jno	tdone
			call	dec, i
			compute s, 'struct T' bappend STR bappend ' {'
			arrange t, TYPS.i.=first
			compute t, t
			arrange n, TYPS.i.=count
			compute n, t + n
		 field: arrange a, FLDS.t.=code
			compute a, a
			compute FNAME, s
			call	ccode, a
			compute s, FNAME bappend ' ' bappend STR bappend ' f'
			call	dec, t
			compute s, s bappend STR bappend ';'
			compute t, t+1
			check	t < n
			jyes	field
			compute s, s bappend ' };'
			call	text, s
			compute i, i+1
			jump	typs
		 tdone: compute i, 0
		  syms: check	i < BASIC.NSYM
			jno	sdone
			arrange a, SYMS.i.=scope
			check	a
			jyes	sstep
			call	symtype, i
			compute s, 'static ' bappend STR bappend ' v'
			call	dec, i
			compute s, s bappend STR
			arrange a, SYMS.i.=array
			compute n, a
			check	n
			jno	scalar
			call	dec, n
			compute s, s bappend '[' bappend STR bappend ']'
		scalar: compute s, s bappend ';'
			call	text, s
		 sstep: compute i, i+1
			jump	syms
		 sdone: compute i, 1
		 procs: check	i <= BASIC.NPROC
			jno	pdone
			call	header, i
			compute s, STR bappend ';'
			call	text, s
			compute i, i+1
			jump	procs
		 pdone: ; DATA
			compute s, 'static int dptr; static const struct data data[] = {'
			call	text, s
			compute i, 0
		 items: check	i < BASIC.NDATA
			jno	idone
			arrange a, DATS.i.=str
			compute t, a
			arrange a, DATS.i.=kon
			compute a, a
			check	t
			jyes	istr
			call	fbits, a
			compute s, '	{ 0, 0x' bappend STR bappend 'ull, 0 },'
			call	text, s
			jump	istep
		  istr: call	dec, a
			compute s, '	{ 1, 0, LIT(S' bappend STR bappend ') },'
			call	text, s
		 istep: compute i, i+1
			jump	items
		 idone: compute s, '	{ 2, 0, 0 } };' bappend 10 bappend '#include "gbasic.h"' bappend 10
			call	text, s
			compute s, 'int main(void) {'
			call	text, s
			compute INMAIN, 1
			compute FN, 0
			compute NRET, 0
			call	open_fn
			compute s, 'gb_start()'
			call	stmt, s
		end calminstruction

		calminstruction finish
			call	close_main
		end calminstruction

		; bit pattern of a float constant -> STR in hexadecimal
		calminstruction fbits id
			local	v, e, m, s
			arrange v, KONS.id
			compute v, v
			compute s, 0
			check	v < 0.0
			jno	pos
			compute s, 1
			compute v, -v
		   pos: check	v = 0.0
			jyes	zero
			compute e, bsr v
			check	e < -1022
			jyes	sub_
			; 53 bits, rounded to nearest, ties to even
			compute m, v shl (52 - e)
			jump	round
		  sub_: compute e, -1023
			compute m, v shl 1074
		 round: local	t, r
			compute t, trunc m
			compute r, m - t
			check	r > 0.5 | (r = 0.5 & t and 1)
			jno	down
			compute t, t+1
		  down: check	e = -1023
			jyes	subn
			compute FNAME, (s shl 63) + ((e+1022) shl 52) + t
			jump	hex
		  subn: compute FNAME, (s shl 63) + t
			jump	hex
		  zero: compute FNAME, 0
		   hex: call	hexbits
		end calminstruction
	end namespace
	define TARGETS c_
end namespace
