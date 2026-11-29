; native.g -- projection shared by basic-x86.g and basic-x64.g
;
; Expects:  BITS = 32 or 64, PE header already started, CPU instructions defined.
;
; Evaluation model. The IR stack is the machine stack with two levels cached:
;	L  a constant or variable that has not been loaded yet (lazy)
;	R  the operand under it: EAX, ST0, the flags, or none (= on the machine stack)
; Anything deeper is on the machine stack. A second operand is therefore usually
; an immediate or a memory operand, and compare-and-branch needs no truth value.
;
;	integers  32 bits, EAX		one machine word when spilled
;	doubles   x87, ST0		eight bytes when spilled; never more than one or
;					two FPU registers in use, so calls are always safe
;	strings   owned BSTR, WAX	a load copies, a consumer frees

include 'core.g'

namespace BASIC

define native native
native = 0

namespace native

define ext 'exe'
W = BITS/8

iterate name, vars,lbl,prc,epi,S,F,run,slot,imp
	name = 0
end iterate
define VARS vars
define LBL lbl
define PRC prc
define EPI epi
define STRS S
define FLTS F
define SLOTS slot
define SYMS BASIC.sym
define KONS BASIC.kon
define PROCS BASIC.proc
define LABNS BASIC.labn
define DATS BASIC.dat

if BITS = 64
	define FP rbp
	wax = rax
	wbx = rbx
	wcx = rcx
	wdx = rdx
	wsi = rsi
	wdi = rdi
	wbp = rbp
	wsp = rsp
else
	define FP ebp
	wax = eax
	wbx = ebx
	wcx = ecx
	wdx = edx
	wsi = esi
	wdi = edi
	wbp = ebp
	wsp = esp
end if

; ---- operand cache --------------------------------------------------------------

define wax_ wax
define wcx_ wcx
define wdx_ wdx
LAZY2 = 0
SK = 0
EIGHT = 8
define DATA0 run.data
define GB gb
R = 0
R_INT = 1
R_FLT = 2
R_CC  = 3
R_STR = 4
define CC
define LK				; i / f / s / empty
LV = 0					; 1 = variable, 0 = constant
LI = 0					; its id
define ADDR
define OPD
NLOC = 0

calminstruction address id		; -> ADDR
	local	a, o
	arrange a, SYMS.id.=scope
	check	a
	jno	global
	arrange a, SLOTS.id
	compute o, a
	check	o < 0
	jyes	below
	arrange ADDR, FP+o
	exit
 below: compute o, -o
	arrange ADDR, FP-o
	exit
global: arrange ADDR, VARS.id
end calminstruction

calminstruction invert
	match	=e, CC
	jyes	e
	match	=ne, CC
	jyes	ne
	match	=l, CC
	jyes	l
	match	=ge, CC
	jyes	ge
	match	=g, CC
	jyes	g
	match	=le, CC
	jyes	le
	match	=b, CC
	jyes	b
	match	=ae, CC
	jyes	ae
	match	=a, CC
	jyes	a
	arrange CC, =a
	exit
     e: arrange CC, =ne
	exit
    ne: arrange CC, =e
	exit
     l: arrange CC, =ge
	exit
    ge: arrange CC, =l
	exit
     g: arrange CC, =le
	exit
    le: arrange CC, =g
	exit
     b: arrange CC, =ae
	exit
    ae: arrange CC, =b
	exit
     a: arrange CC, =be
end calminstruction

calminstruction truth			; flags -> EAX
	check	R = R_CC
	jno	done
	out	=set#CC =al
	asm	movzx eax,al
	asm	neg eax
	compute R, R_INT
  done:
end calminstruction

calminstruction spill			; R -> machine stack
	check	R = 0
	jyes	done
	call	truth
	check	R = R_FLT
	jyes	flt
	asm	push wax
	jump	gone
   flt: asm	lea wsp,[wsp-8]
	asm	fstp qword [wsp]
  gone: compute R, 0
  done:
end calminstruction

calminstruction loadL			; L -> R
	local	v
	match	, LK
	jyes	done
	call	spill
	check	LV
	jno	konst
	call	address, LI
	match	=i, LK
	jyes	vi
	match	=f, LK
	jyes	vf
	out	=mov wax_, [ADDR]
	asm	call run.dup
	compute R, R_STR
	jump	gone
    vi: out	=mov =eax, [ADDR]
	compute R, R_INT
	jump	gone
    vf: out	=fld =qword [ADDR]
	compute R, R_FLT
	jump	gone
 konst: match	=i, LK
	jyes	ci
	match	=f, LK
	jyes	cf
	out	=lea wax_, [STRS.LI]
	asm	call run.dup
	compute R, R_STR
	jump	gone
    ci: arrange v, KONS.LI
	check	v = 0
	jyes	ci0
	out	=mov =eax, KONS.LI
	compute R, R_INT
	jump	gone
   ci0: asm	xor eax,eax
	compute R, R_INT
	jump	gone
    cf: arrange v, KONS.LI
	compute v, v
	check	v eq 1.0
	jyes	one
	out	=fld =qword [FLTS.LI]
	compute R, R_FLT
	jump	gone
   one: asm	fld1
	compute R, R_FLT
  gone: arrange LK,
  done:
end calminstruction

calminstruction lazy kind, var, id	; new top of stack
	call	loadL
	arrange LK, kind
	compute LV, var
	compute LI, id
end calminstruction

calminstruction need_int		; top -> EAX
	call	loadL
	call	truth
	check	R
	jyes	done
	asm	pop wax
  done: compute R, 0
end calminstruction

calminstruction need_flt		; top -> ST0
	call	loadL
	check	R
	jyes	done
	asm	fld qword [wsp]
	asm	lea wsp,[wsp+8]
  done: compute R, 0
end calminstruction

calminstruction need_str		; top -> WAX
	call	loadL
	check	R
	jyes	done
	asm	pop wax
  done: compute R, 0
end calminstruction

calminstruction flush_all		; everything -> machine stack
	call	loadL
	call	spill
end calminstruction

calminstruction operand 		; L as an instruction operand -> OPD, L is consumed
	check	LV
	jno	konst
	call	address, LI
	match	=f, LK
	jyes	q
	arrange OPD, =dword [ADDR]
	jump	gone
     q: arrange OPD, =qword [ADDR]
	jump	gone
 konst: match	=f, LK
	jyes	cq
	arrange OPD, KONS.LI
	jump	gone
    cq: arrange OPD, =qword [FLTS.LI]
  gone: arrange LK,
end calminstruction

define K_I i
define K_F f
define K_S s
ONE = 1
ZERO = 0

; ---- loads, stores -------------------------------------------------------------

iterate <t,k>, i,K_I, f,K_F, s,K_S
	calminstruction t.load id
		call	lazy, k, ONE, id
	end calminstruction
	calminstruction t.const id
		call	lazy, k, ZERO, id
	end calminstruction
end iterate

calminstruction i.store id
	match	=i, LK
	jno	reg
	check	LV
	jyes	reg
	call	operand
	call	address, id
	out	=mov =dword [ADDR], OPD
	exit
   reg: call	need_int
	call	address, id
	out	=mov [ADDR], =eax
end calminstruction

calminstruction f.store id
	call	need_flt
	call	address, id
	out	=fstp =qword [ADDR]
end calminstruction

calminstruction s.store id
	call	need_str
	call	address, id
	out	=mov wcx_, [ADDR]
	out	=mov [ADDR], wax_
	asm	mov wax,wcx
	asm	call run.free
end calminstruction

calminstruction x.bound n
	local	v
	match	=i, LK
	jno	code
	check	LV
	jyes	code
	arrange v, KONS.LI
	check	v >= 0 & v <= n
	jyes	done
  code: call	need_int
	out	=cmp =eax, n
	asm	ja run.err_bounds
	compute R, R_INT
  done:
end calminstruction

calminstruction i.aload id
	call	need_int
	out	=lea wdx_, [VARS.id]
	asm	mov eax,[wdx+wax*4]
	compute R, R_INT
end calminstruction

calminstruction f.aload id
	call	need_int
	out	=lea wdx_, [VARS.id]
	asm	fld qword [wdx+wax*8]
	compute R, R_FLT
end calminstruction

calminstruction s.aload id
	call	need_int
	out	=lea wdx_, [VARS.id]
	asm	mov wax,[wdx+wax*W]
	asm	call run.dup
	compute R, R_STR
end calminstruction

calminstruction i.astore id
	call	need_int
	asm	pop wcx
	out	=lea wdx_, [VARS.id]
	asm	mov [wdx+wcx*4],eax
end calminstruction

calminstruction f.astore id
	call	need_flt
	asm	pop wcx
	out	=lea wdx_, [VARS.id]
	asm	fstp qword [wdx+wcx*8]
end calminstruction

calminstruction s.astore id
	call	need_str
	asm	pop wcx
	out	=lea wdx_, [VARS.id]
	asm	mov wbx,[wdx+wcx*W]
	asm	mov [wdx+wcx*W],wax
	asm	mov wax,wbx
	asm	call run.free
end calminstruction

; ---- integer -------------------------------------------------------------------

calminstruction second			; L usable as second operand of an integer operation?
	compute LAZY2, 0
	match	=i, LK
	jno	done
	compute LAZY2, 1
  done:
end calminstruction

iterate <op,mnem>, add,add, and,and, or,or, xor,xor, mul,imul
	calminstruction i.op
		call	second
		check	LAZY2
		jno	regs
		call	operand
		call	need_int
		compute R, R_INT
		match	[a?], OPD
		out	=mnem =eax, OPD
		exit
	  regs: call	need_int
		asm	pop wcx
		asm	mnem eax,ecx
		compute R, R_INT
	end calminstruction
end iterate

calminstruction i.sub
	call	second
	check	LAZY2
	jno	regs
	call	operand
	call	need_int
	out	=sub =eax, OPD
	compute R, R_INT
	exit
  regs: call	need_int
	asm	pop wcx
	asm	sub ecx,eax
	asm	mov eax,ecx
	compute R, R_INT
end calminstruction

iterate op, idiv,mod
	calminstruction i.op		; divisor in ECX, dividend in EAX
		local	v
		match	=i, LK
		jno	regs
		call	operand
		call	need_int
		out	=mov =ecx, OPD
		jump	go
	  regs: call	need_int
		asm	mov ecx,eax
		asm	pop wax
	    go: asm	call run.op
		compute R, R_INT
	end calminstruction
end iterate

iterate <op,cond>, eq,e, ne,ne, lt,l, le,le, gt,g, ge,ge
	calminstruction i.op
		call	second
		check	LAZY2
		jno	regs
		call	operand
		call	need_int
		out	=cmp =eax, OPD
		jump	set
	  regs: call	need_int
		asm	pop wcx
		asm	cmp ecx,eax
	   set: arrange CC, =cond
		compute R, R_CC
	end calminstruction
end iterate

calminstruction i.neg
	call	need_int
	asm	neg eax
	compute R, R_INT
end calminstruction

calminstruction i.not
	call	loadL
	check	R = R_CC
	jyes	flip
	call	need_int
	asm	not eax
	compute R, R_INT
	exit
  flip: call	invert
end calminstruction

calminstruction i.abs
	call	need_int
	asm	cdq
	asm	xor eax,edx
	asm	sub eax,edx
	compute R, R_INT
end calminstruction

calminstruction i.sgn
	call	need_int
	asm	cdq
	asm	neg eax
	asm	adc edx,edx
	asm	mov eax,edx
	compute R, R_INT
end calminstruction

; ---- floating point --------------------------------------------------------------

iterate <op,mnem,rev>, add,fadd,fadd, sub,fsub,fsubr, mul,fmul,fmul
	calminstruction f.op
		match	=f, LK
		jno	regs
		call	operand
		call	need_flt
		out	=mnem OPD
		compute R, R_FLT
		exit
	  regs: call	need_flt
		asm	rev qword [wsp]
		asm	lea wsp,[wsp+8]
		compute R, R_FLT
	end calminstruction
end iterate

calminstruction f.div
	local	v
	match	=f, LK
	jno	regs
	check	LV
	jyes	var
	arrange v, KONS.LI
	compute v, v
	check	v eq 0.0
	jyes	regs
	call	operand
	call	need_flt
	out	=fdiv OPD
	compute R, R_FLT
	exit
   var: call	operand
	call	need_flt
	out	=fld OPD
	asm	call run.nonzero
	asm	fdivp st1,st0
	compute R, R_FLT
	exit
  regs: call	need_flt
	asm	call run.nonzero
	asm	fdivr qword [wsp]
	asm	lea wsp,[wsp+8]
	compute R, R_FLT
end calminstruction

calminstruction f.pow
	call	need_flt
	asm	fld qword [wsp]
	asm	lea wsp,[wsp+8]
	asm	call run.pow
	compute R, R_FLT
end calminstruction

iterate <op,cond,swapped>, eq,e,e, ne,ne,ne, lt,b,a, le,be,ae, gt,a,b, ge,ae,be
	calminstruction f.op
		match	=f, LK
		jno	regs
		call	operand
		call	need_flt
		out	=fcomp OPD
		arrange CC, =cond
		jump	set
	  regs: call	need_flt
		asm	fcomp qword [wsp]
		asm	lea wsp,[wsp+8]
		arrange CC, =swapped
	   set: asm	fnstsw ax
		asm	sahf
		compute R, R_CC
	end calminstruction
end iterate

iterate <op,mnem>, neg,fchs, abs,fabs
	calminstruction f.op
		call	need_flt
		asm	mnem
		compute R, R_FLT
	end calminstruction
end iterate

iterate op, int,fix,atn,cos,exp,log,sin,sqr,tan
	calminstruction f.op
		call	need_flt
		asm	call run.op
		compute R, R_FLT
	end calminstruction
end iterate

calminstruction f.sgn
	call	need_flt
	asm	call run.sgn
	compute R, R_INT
end calminstruction

calminstruction x.i2f
	match	=i, LK
	jno	reg
	check	LV
	jno	reg
	call	spill
	call	operand
	out	=fild OPD
	compute R, R_FLT
	exit
   reg: call	need_int
	asm	push wax
	asm	fild dword [wsp]
	asm	lea wsp,[wsp+W]
	compute R, R_FLT
end calminstruction

calminstruction x.f2i
	call	need_flt
	asm	call run.f2i
	compute R, R_INT
end calminstruction

; ---- strings ------------------------------------------------------------------------

calminstruction s.add
	call	need_str
	asm	pop wcx
	asm	call run.cat
	compute R, R_STR
end calminstruction

iterate <op,cond>, eq,e, ne,ne, lt,l, le,le, gt,g, ge,ge
	calminstruction s.op
		call	need_str
		asm	pop wcx
		asm	call run.scmp
		asm	cmp eax,0
		arrange CC, =cond
		compute R, R_CC
	end calminstruction
end iterate

iterate <op,res>, len,R_INT, asc,R_INT, val,R_FLT, ucase,R_STR, lcase,R_STR
	calminstruction s.op
		call	need_str
		asm	call run.op
		compute R, res
	end calminstruction
end iterate

calminstruction i.chr
	call	need_int
	asm	call run.chr
	compute R, R_STR
end calminstruction

calminstruction i.str
	call	need_int
	asm	call run.istr
	compute R, R_STR
end calminstruction

calminstruction f.str
	call	need_flt
	asm	call run.fstr
	compute R, R_STR
end calminstruction

iterate op, left,right
	calminstruction s.op
		call	need_int
		asm	pop wcx
		asm	call run.op
		compute R, R_STR
	end calminstruction
end iterate

calminstruction s.mid
	call	need_int
	asm	pop wdx
	asm	pop wcx
	asm	call run.mid
	compute R, R_STR
end calminstruction

calminstruction s.instr
	call	need_str
	asm	pop wcx
	asm	call run.instr
	compute R, R_INT
end calminstruction

; ---- input, output, data --------------------------------------------------------------

calminstruction i.print
	call	need_int
	asm	call run.print_i
end calminstruction

calminstruction f.print
	call	need_flt
	asm	call run.print_f
end calminstruction

calminstruction s.print 		; a lazy operand is printed in place, without a copy
	match	=s, LK
	jno	own
	call	spill
	check	LV
	jyes	var
	out	=lea wax_, [STRS.LI]
	jump	lit
   var: call	address, LI
	out	=mov wax_, [ADDR]
   lit: arrange LK,
	asm	call run.print_l
	exit
   own: call	need_str
	asm	call run.print_s
end calminstruction

calminstruction x.nl
	asm	call run.newline
end calminstruction

iterate <t,res>, i,R_INT, f,R_FLT, s,R_STR
	calminstruction t.input
		call	flush_all
		asm	call run.input_#t
		compute R, res
	end calminstruction
end iterate

iterate <t,res>, f,R_FLT, s,R_STR
	calminstruction t.read
		call	flush_all
		asm	call run.read_#t
		compute R, res
	end calminstruction
end iterate

calminstruction x.restore
	asm	lea wax,[run.data]
	asm	mov [run.dptr],wax
end calminstruction

calminstruction x.restore_at id
	local	a, n
	arrange a, LABNS.id.=data
	compute n, a*16
	out	=lea wax_, [DATA0+n]
	asm	mov [run.dptr],wax
end calminstruction

calminstruction x.rnd
	call	flush_all
	asm	call run.rnd
	compute R, R_FLT
end calminstruction

calminstruction x.timer
	call	flush_all
	asm	call run.timer
	compute R, R_FLT
end calminstruction

calminstruction x.randomize
	call	need_int
	asm	mov [run.seed],eax
end calminstruction

calminstruction i.drop
	call	need_int
end calminstruction

calminstruction f.drop
	call	need_flt
	asm	fstp st0
end calminstruction

calminstruction s.drop
	call	need_str
	asm	call run.free
end calminstruction

; ---- control flow ------------------------------------------------------------------------

calminstruction x.line n
end calminstruction

calminstruction x.label id
	out	LBL.id:
end calminstruction

calminstruction x.jump id
	out	=jmp LBL.id
end calminstruction

calminstruction x.jz id
	call	loadL
	check	R = R_CC
	jyes	flags
	call	need_int
	asm	test eax,eax
	out	=jz LBL.id
	exit
 flags: call	invert
	out	=j#CC LBL.id
	compute R, 0
end calminstruction

calminstruction x.jnz id
	call	loadL
	check	R = R_CC
	jyes	flags
	call	need_int
	asm	test eax,eax
	out	=jnz LBL.id
	exit
 flags: out	=j#CC LBL.id
	compute R, 0
end calminstruction

calminstruction x.gosub id
	out	=call LBL.id
end calminstruction

calminstruction x.ret			; the lowest return address of a frame is run.err_return
	asm	retn
end calminstruction

calminstruction x.end
	asm	jmp run.finish
end calminstruction

calminstruction x.asm &line&
	assemble line
end calminstruction

; ---- procedures: arguments pushed left to right, callee removes them

ARGSIZE = 0

calminstruction x.proc id
	local	i, a, n, p, off, size, t
	; locals and the result get eight bytes each below the frame pointer
	compute i, 0
	compute n, 0
	compute ARGSIZE, 0
  each: check	i < BASIC.NSYM
	jno	laid
	arrange a, SYMS.i.=scope
	check	a = id
	jno	step
	arrange a, SYMS.i.=param
	check	a
	jyes	param
	compute n, n+1
	compute off, -8*n
	arrange a, SLOTS.i
	publish a, off
	jump	step
 param: compute size, W
	arrange t, SYMS.i.=type
	transform t
	match	=f, t
	jno	sized
	compute size, 8
 sized: compute ARGSIZE, ARGSIZE+size
	arrange a, SLOTS.i
	publish a, ARGSIZE		; distance from the first argument, fixed below
  step: compute i, i+1
	jump	each
  laid: compute i, 0
 fixup: check	i < BASIC.NSYM
	jno	code
	arrange a, SYMS.i.=scope
	check	a = id
	jno	fnext
	arrange a, SYMS.i.=param
	check	a
	jno	fnext
	arrange a, SLOTS.i
	compute off, 2*W + ARGSIZE - a
	publish a, off
 fnext: compute i, i+1
	jump	fixup
  code: out	PRC.id:
	asm	push wbp
	asm	mov wbp,wsp
	check	n
	jno	nolocals
	compute n, n*8/W
	asm	xor eax,eax
	check	n <= 4
	jyes	push_
	out	=mov =ecx, n
	compute NLOC, NLOC+1
	out	EPI.=z#NLOC:
	asm	push wax
	asm	dec ecx
	out	=jnz EPI.=z#NLOC
	jump	nolocals
 push_: asm	push wax
	compute n, n-1
	check	n
	jyes	push_
nolocals:
	asm	lea wax,[run.err_return]
	asm	push wax
end calminstruction

calminstruction x.leave id
	out	=jmp EPI.id
end calminstruction

calminstruction x.endproc id
	local	i, a, t, res
	out	EPI.id:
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
	call	address, i
	out	=mov wax_, [ADDR]
	asm	call run.free
  step: compute i, i+1
	jump	each
 freed: arrange t, PROCS.id.=ret
	transform t
	match	=none, t
	jyes	exit_
	call	address, res
	match	=i, t
	jyes	ri
	match	=f, t
	jyes	rf
	out	=mov wax_, [ADDR]
	jump	exit_
    ri: out	=mov =eax, [ADDR]
	jump	exit_
    rf: out	=fld =qword [ADDR]
 exit_: asm	mov wsp,wbp
	asm	pop wbp
	; spelled in bytes: RETN with an operand does not assemble with x64.inc
	emit	1, 0C2h
	emit	2, ARGSIZE
end calminstruction

calminstruction x.call id
	local	t
	call	flush_all
	out	=call PRC.id
	arrange t, PROCS.id.=ret
	transform t
	compute R, 0
	match	=none, t
	jyes	done
	compute R, R_INT
	match	=i, t
	jyes	done
	compute R, R_FLT
	match	=f, t
	jyes	done
	compute R, R_STR
  done:
end calminstruction

; ---- module frame and data ------------------------------------------------------------------

calminstruction begin
	asm	program_start
end calminstruction

calminstruction finish
	asm	runtime
	call	constants
	asm	section '.data' data readable writeable
	call	variables
	asm	imports
end calminstruction

calminstruction gap n			; align the output
	local	a
	compute a, (- $%) and (n-1)
	check	a
	jno	done
	emit	a, 0
  done:
end calminstruction

; UTF-8 string -> BSTR image
calminstruction bstr s
	local	n, i, c, len, k
	compute n, lengthof s
	compute s, +s
	; count UTF-16 units
	compute i, 0
	compute len, 0
 count: check	i < n
	jno	counted
	compute c, (s shr (8*i)) and 0FFh
	compute i, i+1
	check	c and 0C0h = 80h
	jyes	count
	compute len, len+1
	check	c >= 0F0h
	jno	count
	compute len, len+1
	jump	count
counted:
	emit	4, 2*len
	arrange c, STRS.SK:
	assemble c
	compute i, 0
  each: check	i < n
	jno	done
	compute c, (s shr (8*i)) and 0FFh
	compute i, i+1
	check	c < 80h
	jyes	unit
	check	c < 0E0h
	jyes	two
	check	c < 0F0h
	jyes	three
	compute c, (c and 7) shl 18 + (((s shr (8*i)) and 3Fh) shl 12) + (((s shr (8*(i+1))) and 3Fh) shl 6) + ((s shr (8*(i+2))) and 3Fh)
	compute i, i+3
	compute c, c - 10000h
	emit	2, 0D800h + (c shr 10)
	compute c, 0DC00h + (c and 3FFh)
	jump	unit
   two: compute c, ((c and 1Fh) shl 6) + ((s shr (8*i)) and 3Fh)
	compute i, i+1
	jump	unit
 three: compute c, ((c and 0Fh) shl 12) + (((s shr (8*i)) and 3Fh) shl 6) + ((s shr (8*(i+1))) and 3Fh)
	compute i, i+2
  unit: emit	2, c
	jump	each
  done: emit	2, 0
end calminstruction

calminstruction constants		; every constant that some instruction refers to
	local	i, v, a
	compute i, 0
  each: check	i < BASIC.NKON
	jno	done
	arrange v, KONS.i
	compute v, v
	check	v eqtype ''
	jyes	str
	check	v eqtype 1.0
	jno	step
	arrange a, FLTS.i
	check	used a
	jno	step
	out	FLTS.i =dq KONS.i
	jump	step
   str: arrange a, STRS.i
	check	used a
	jno	step
	call	gap, EIGHT
	emit	4, 0
	compute SK, i
	call	bstr, v
  step: compute i, i+1
	jump	each
  done: ; DATA table: tag, 0, double or string
	call	gap, EIGHT
	check	used run.data
	jno	nodata
	asm	run.data:
	compute i, 0
  item: check	i < BASIC.NDATA
	jno	last
	arrange a, DATS.i.=str
	compute v, a
	emit	8, v
	arrange a, DATS.i.=kon
	compute a, a
	check	v
	jyes	dstr
	out	=dq KONS.a
	jump	dnext
  dstr: out	=dq STRS.a
 dnext: compute i, i+1
	jump	item
  last: emit	16, 2
nodata:
end calminstruction

calminstruction variables
	local	i, a, n, t, size
	asm	data_fixed
	compute i, 0
  each: check	i < BASIC.NSYM
	jno	done
	arrange a, SYMS.i.=scope
	check	a
	jyes	step
	arrange t, SYMS.i.=type
	transform t
	compute size, 8
	match	=i, t
	jno	count
	compute size, 4
 count: match	=s, t
	jno	sized
	compute size, W
 sized: arrange a, SYMS.i.=array
	compute n, a
	check	n
	jyes	place
	compute n, 1
 place: arrange a, SYMS.i.=name
	transform a
	match	, a
	jyes	anon
	; module variables are visible to ASM blocks as gb.name
	arrange t, GB.a?
	arrange a, VARS.i
	check	defined a
	jno	anon
	compute a, a
	publish t:, a
  anon: out	=align size
	out	VARS.i:
	compute n, n*size
	out	=rb n
  step: compute i, i+1
	jump	each
  done:
end calminstruction

end namespace

include 'native-rt.g'

define TARGETS native

end namespace
