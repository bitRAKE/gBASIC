; native.g -- projection shared by x86.g and x64.g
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
;	singles   x87, ST0		one machine word when spilled. The x87 computes with 53
;					bits, more than 2*24+2: rounding each result again gives
;					exactly the single. A store does that by itself, so it
;					is put off until something else looks (UNR)
;	strings   owned BSTR, WAX	a load copies, a consumer frees

include 'core.g'

namespace BASIC

define native native
?native = 0

namespace native

define ext 'exe'
?W = BITS/8

iterate name, vars,lbl,prc,epi,S,F,G,run,slot,imp,blb
	?name = 0
end iterate
define VARS vars
define LBL lbl
define PRC prc
define EPI epi
define STRS S
define FLTS F
define SNGS G
define SLOTS slot
define SYMS BASIC.sym
define KONS BASIC.kon
define PROCS BASIC.proc
define LABNS BASIC.labn
define DATS BASIC.dat
define FLDS BASIC.fld
define TYPS BASIC.typ
define RAWB BASIC.rawb
define BLOBS BASIC.blob
define BLOBAREA BASIC.blobs
define BLBS blb

if BITS = 64
	define FP rbp
	?wax = rax
	?wbx = rbx
	?wcx = rcx
	?wdx = rdx
	?wsi = rsi
	?wdi = rdi
	?wbp = rbp
	?wsp = rsp
else
	define FP ebp
	?wax = eax
	?wbx = ebx
	?wcx = ecx
	?wdx = edx
	?wsi = esi
	?wdi = edi
	?wbp = ebp
	?wsp = esp
end if

; ---- operand cache --------------------------------------------------------------

define wax_ wax
define wcx_ wcx
define wdx_ wdx
?LAZY2 = 0
?SK = 0
?EIGHT = 8
define DATA0 run.data
define GB gb
?R = 0
?R_INT = 1
?R_FLT = 2
?R_CC  = 3
?R_STR = 4
?R_SNG = 5
?UNR = 0					; the single in ST0 has not been rounded yet
define CC
define LK				; i / f / d / s / empty
?LV = 0					; 1 = variable, 0 = constant
?LI = 0					; its id
define ADDR
define OPD
?NLOC = 0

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
	gbout	=set#CC =al
	gbasm	movzx eax,al
	gbasm	neg eax
	compute R, R_INT
  done:
end calminstruction

calminstruction spill			; R -> machine stack
	check	R = 0
	jyes	done
	call	truth
	check	R = R_FLT
	jyes	flt
	check	R = R_SNG
	jyes	sng
	gbasm	push wax
	jump	gone
   sng: gbasm	lea wsp,[wsp-W]
	gbasm	fstp dword [wsp]
	compute UNR, 0
	jump	gone
   flt: gbasm	lea wsp,[wsp-8]
	gbasm	fstp qword [wsp]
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
	match	=d, LK
	jyes	vd
	gbout	=mov wax_, [ADDR]
	gbasm	call run.dup
	compute R, R_STR
	jump	gone
    vi: gbout	=mov =eax, [ADDR]
	compute R, R_INT
	jump	gone
    vf: gbout	=fld =dword [ADDR]
	compute R, R_SNG
	jump	gone
    vd: gbout	=fld =qword [ADDR]
	compute R, R_FLT
	jump	gone
 konst: match	=i, LK
	jyes	ci
	match	=f, LK
	jyes	cf
	match	=d, LK
	jyes	cf
	gbout	=lea wax_, [STRS.LI]
	gbasm	call run.dup
	compute R, R_STR
	jump	gone
    ci: arrange v, KONS.LI
	check	v = 0
	jyes	ci0
	gbout	=mov =eax, KONS.LI
	compute R, R_INT
	jump	gone
   ci0: gbasm	xor eax,eax
	compute R, R_INT
	jump	gone
    cf: arrange v, KONS.LI
	compute v, v
	check	v eq 1.0
	jyes	one
	match	=f, LK
	jyes	cs
	gbout	=fld =qword [FLTS.LI]
	compute R, R_FLT
	jump	gone
    cs: gbout	=fld =dword [SNGS.LI]
	compute R, R_SNG
	jump	gone
   one: gbasm	fld1
	compute R, R_FLT
	match	=f, LK
	jno	gone
	compute R, R_SNG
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
	gbasm	pop wax
  done: compute R, 0
end calminstruction

calminstruction need_sng		; top -> ST0, perhaps not rounded yet
	call	loadL
	check	R
	jyes	done
	gbasm	fld dword [wsp]
	gbasm	lea wsp,[wsp+W]
	compute UNR, 0
  done: compute R, 0
end calminstruction

calminstruction rounded 		; ST0 -> single
	check	UNR
	jno	done
	gbasm	push wax
	gbasm	fstp dword [wsp]
	gbasm	fld dword [wsp]
	gbasm	pop wax
	compute UNR, 0
  done:
end calminstruction

calminstruction need_flt		; top -> ST0
	call	loadL
	check	R
	jyes	done
	gbasm	fld qword [wsp]
	gbasm	lea wsp,[wsp+8]
  done: compute R, 0
end calminstruction

calminstruction need_str		; top -> WAX
	call	loadL
	check	R
	jyes	done
	gbasm	pop wax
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
	match	=d, LK
	jyes	q
	arrange OPD, =dword [ADDR]
	jump	gone
     q: arrange OPD, =qword [ADDR]
	jump	gone
 konst: match	=d, LK
	jyes	cq
	match	=f, LK
	jyes	cs
	arrange OPD, KONS.LI
	jump	gone
    cs: arrange OPD, =dword [SNGS.LI]
	jump	gone
    cq: arrange OPD, =qword [FLTS.LI]
  gone: arrange LK,
end calminstruction

define K_I i
define K_F f
define K_D d
define K_S s
?ONE = 1
?ZERO = 0
?STEP_f = W
?STEP_d = 8

; ---- loads, stores -------------------------------------------------------------

iterate <t,k>, i,K_I, f,K_F, d,K_D, s,K_S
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
	gbout	=mov =dword [ADDR], OPD
	exit
   reg: call	need_int
	call	address, id
	gbout	=mov [ADDR], =eax
end calminstruction

calminstruction f.store id
	call	need_sng
	call	address, id
	gbout	=fstp =dword [ADDR]
	compute UNR, 0
end calminstruction

calminstruction d.store id
	call	need_flt
	call	address, id
	gbout	=fstp =qword [ADDR]
end calminstruction

calminstruction s.store id
	call	need_str
	call	address, id
	gbout	=mov wcx_, [ADDR]
	gbout	=mov [ADDR], wax_
	gbasm	mov wax,wcx
	gbasm	call run.free
end calminstruction

calminstruction x.check 			; subscript, limit
	call	second
	check	LAZY2
	jno	regs
	call	operand
	call	need_int
	gbout	=cmp =eax, OPD
	gbasm	ja run.err_bounds
	compute R, R_INT
	exit
  regs: call	need_int
	gbasm	pop wcx
	gbasm	cmp ecx,eax
	gbasm	ja run.err_bounds
	gbasm	mov eax,ecx
	compute R, R_INT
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
	gbout	=cmp =eax, n
	gbasm	ja run.err_bounds
	compute R, R_INT
  done:
end calminstruction

calminstruction i.aload id
	call	need_int
	gbout	=lea wdx_, [VARS.id]
	gbasm	mov eax,[wdx+wax*4]
	compute R, R_INT
end calminstruction

calminstruction f.aload id
	call	need_int
	gbout	=lea wdx_, [VARS.id]
	gbasm	fld dword [wdx+wax*4]
	compute R, R_SNG
end calminstruction

calminstruction d.aload id
	call	need_int
	gbout	=lea wdx_, [VARS.id]
	gbasm	fld qword [wdx+wax*8]
	compute R, R_FLT
end calminstruction

calminstruction s.aload id
	call	need_int
	gbout	=lea wdx_, [VARS.id]
	gbasm	mov wax,[wdx+wax*W]
	gbasm	call run.dup
	compute R, R_STR
end calminstruction

calminstruction i.astore id
	call	need_int
	gbasm	pop wcx
	gbout	=lea wdx_, [VARS.id]
	gbasm	mov [wdx+wcx*4],eax
end calminstruction

calminstruction f.astore id
	call	need_sng
	compute UNR, 0
	gbasm	pop wcx
	gbout	=lea wdx_, [VARS.id]
	gbasm	fstp dword [wdx+wcx*4]
end calminstruction

calminstruction d.astore id
	call	need_flt
	gbasm	pop wcx
	gbout	=lea wdx_, [VARS.id]
	gbasm	fstp qword [wdx+wcx*8]
end calminstruction

calminstruction s.astore id
	call	need_str
	gbasm	pop wcx
	gbout	=lea wdx_, [VARS.id]
	gbasm	mov wbx,[wdx+wcx*W]
	gbasm	mov [wdx+wcx*W],wax
	gbasm	mov wax,wbx
	gbasm	call run.free
end calminstruction

; ---- addresses ----------------------------------------------------------------

calminstruction p.addr id
	call	flush_all
	call	address, id
	gbout	=lea wax_, [ADDR]
	compute R, R_STR
end calminstruction

calminstruction p.blob id		; data that is part of the program, and its size
	call	flush_all
	gbout	=lea wax_, [BLBS.id]
	compute R, R_STR
end calminstruction

calminstruction i.blob id
	local	n
	call	flush_all
	arrange n, BLOBS.id.=size
	compute n, n
	gbout	=mov =eax, n
	compute R, R_INT
end calminstruction

calminstruction p.load id
	call	flush_all
	call	address, id
	gbout	=mov wax_, [ADDR]
	compute R, R_STR
end calminstruction

calminstruction p.store id
	call	need_str
	call	address, id
	gbout	=mov [ADDR], wax_
end calminstruction

calminstruction p.field id
	local	o
	call	need_str
	arrange o, FLDS.id.=offset
	compute o, o
	compute R, R_STR
	check	o
	jno	done
	gbout	=add wax_, o
  done:
end calminstruction

calminstruction p.index code
	local	n
	compute BASIC.AV, code
	call	BASIC.sizeof_
	compute n, BASIC.TSIZE
	call	need_int
	check	n = 1 | n = 2 | n = 4 | n = 8
	jyes	scaled
	gbout	=imul =eax, =eax, n
	compute n, 1
scaled: gbasm	pop wcx
	gbout	=lea wax_, [wcx_+wax_*n]
	compute R, R_STR
end calminstruction

calminstruction i.get
	call	need_str
	gbasm	mov eax,[wax]
	compute R, R_INT
end calminstruction

calminstruction b.get
	call	need_str
	gbasm	movzx eax,byte [wax]
	compute R, R_INT
end calminstruction

calminstruction f.get
	call	need_str
	gbasm	fld dword [wax]
	compute R, R_SNG
	compute UNR, 0
end calminstruction

calminstruction d.get
	call	need_str
	gbasm	fld qword [wax]
	compute R, R_FLT
end calminstruction

calminstruction s.get
	call	need_str
	gbasm	mov wax,[wax]
	gbasm	call run.dup
	compute R, R_STR
end calminstruction

iterate <t,size,reg,mask>, i,dword,eax,0FFFFFFFFh, b,byte,al,0FFh
	calminstruction t.put
		match	=i, LK
		jno	code
		check	LV
		jyes	code
		call	operand
		compute OPD, OPD and mask
		call	need_str
		gbout	=mov =size [wax_], OPD
		exit
	  code: call	need_int
		gbasm	pop wcx
		gbasm	mov [wcx],reg
	end calminstruction
end iterate

calminstruction f.put
	call	need_sng
	compute UNR, 0
	gbasm	pop wcx
	gbasm	fstp dword [wcx]
end calminstruction

calminstruction d.put
	call	need_flt
	gbasm	pop wcx
	gbasm	fstp qword [wcx]
end calminstruction

calminstruction s.put
	call	need_str
	gbasm	pop wcx
	gbasm	mov wdx,[wcx]
	gbasm	mov [wcx],wax
	gbasm	mov wax,wdx
	gbasm	call run.free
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
		gbout	=mnem =eax, OPD
		exit
	  regs: call	need_int
		gbasm	pop wcx
		gbasm	mnem eax,ecx
		compute R, R_INT
	end calminstruction
end iterate

calminstruction i.sub
	call	second
	check	LAZY2
	jno	regs
	call	operand
	call	need_int
	gbout	=sub =eax, OPD
	compute R, R_INT
	exit
  regs: call	need_int
	gbasm	pop wcx
	gbasm	sub ecx,eax
	gbasm	mov eax,ecx
	compute R, R_INT
end calminstruction

iterate op, idiv,mod
	calminstruction i.op		; divisor in ECX, dividend in EAX
		local	v
		match	=i, LK
		jno	regs
		call	operand
		call	need_int
		gbout	=mov =ecx, OPD
		jump	go
	  regs: call	need_int
		gbasm	mov ecx,eax
		gbasm	pop wax
	    go: gbasm	call run.op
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
		gbout	=cmp =eax, OPD
		jump	set
	  regs: call	need_int
		gbasm	pop wcx
		gbasm	cmp ecx,eax
	   set: arrange CC, =cond
		compute R, R_CC
	end calminstruction
end iterate

calminstruction i.neg
	call	need_int
	gbasm	neg eax
	compute R, R_INT
end calminstruction

calminstruction i.not
	call	loadL
	check	R = R_CC
	jyes	flip
	call	need_int
	gbasm	not eax
	compute R, R_INT
	exit
  flip: call	invert
end calminstruction

calminstruction i.abs
	call	need_int
	gbasm	cdq
	gbasm	xor eax,edx
	gbasm	sub eax,edx
	compute R, R_INT
end calminstruction

calminstruction i.sgn
	call	need_int
	gbasm	cdq
	gbasm	neg eax
	gbasm	adc edx,edx
	gbasm	mov eax,edx
	compute R, R_INT
end calminstruction

; ---- floating point --------------------------------------------------------------

iterate <op,mnem,rev>, add,fadd,fadd, sub,fsub,fsubr, mul,fmul,fmul
	calminstruction d.op
		match	=d, LK
		jno	regs
		call	operand
		call	need_flt
		gbout	=mnem OPD
		compute R, R_FLT
		exit
	  regs: call	need_flt
		gbasm	rev qword [wsp]
		gbasm	lea wsp,[wsp+8]
		compute R, R_FLT
	end calminstruction

	calminstruction f.op
		match	=f, LK
		jno	regs
		call	operand
		call	need_sng
		call	rounded
		gbout	=mnem OPD
		jump	done
	  regs: call	need_sng
		call	rounded
		gbasm	rev dword [wsp]
		gbasm	lea wsp,[wsp+W]
	  done: compute R, R_SNG
		compute UNR, 1
	end calminstruction
end iterate

iterate <t,size,res,need>, f,dword,R_SNG,need_sng, d,qword,R_FLT,need_flt
	calminstruction t.div
		local	v
		match	=t, LK
		jno	regs
		check	LV
		jyes	var
		arrange v, KONS.LI
		compute v, v
		check	v eq 0.0
		jyes	regs
		call	operand
		call	need
		call	rounded
		gbout	=fdiv OPD
		jump	done
	   var: call	operand
		call	need
		call	rounded
		gbout	=fld OPD
		gbasm	call run.nonzero
		gbasm	fdivp st1,st0
		jump	done
	  regs: call	need
		call	rounded
		gbasm	call run.nonzero
		gbasm	fdivr size [wsp]
		gbasm	lea wsp,[wsp+STEP_#t]
	  done: compute R, res
		compute UNR, 0
		check	R = R_SNG
		jno	fin
		compute UNR, 1
	   fin:
	end calminstruction
end iterate

calminstruction d.pow
	call	need_flt
	gbasm	fld qword [wsp]
	gbasm	lea wsp,[wsp+8]
	gbasm	call run.pow
	compute R, R_FLT
end calminstruction

iterate <t,size,need>, f,dword,need_sng, d,qword,need_flt
	iterate <op,cond,swapped>, eq,e,e, ne,ne,ne, lt,b,a, le,be,ae, gt,a,b, ge,ae,be
		calminstruction t.op
			match	=t, LK
			jno	regs
			call	operand
			call	need
			call	rounded
			gbout	=fcomp OPD
			arrange CC, =cond
			jump	set
		  regs: call	need
			call	rounded
			gbasm	fcomp size [wsp]
			gbasm	lea wsp,[wsp+STEP_#t]
			arrange CC, =swapped
		   set: gbasm	fnstsw ax
			gbasm	sahf
			compute R, R_CC
		end calminstruction
	end iterate
end iterate

iterate <op,mnem>, neg,fchs, abs,fabs
	calminstruction d.op
		call	need_flt
		gbasm	mnem
		compute R, R_FLT
	end calminstruction
	calminstruction f.op
		call	need_sng
		gbasm	mnem
		compute R, R_SNG
	end calminstruction
end iterate

iterate op, int,fix,atn,cos,exp,log,sin,sqr,tan
	calminstruction d.op
		call	need_flt
		gbasm	call run.op
		compute R, R_FLT
	end calminstruction
end iterate

calminstruction d.sgn
	call	need_flt
	gbasm	call run.sgn
	compute R, R_INT
end calminstruction

calminstruction x.i2d
	match	=i, LK
	jno	reg
	check	LV
	jno	reg
	call	spill
	call	operand
	gbout	=fild OPD
	compute R, R_FLT
	exit
   reg: call	need_int
	gbasm	push wax
	gbasm	fild dword [wsp]
	gbasm	lea wsp,[wsp+W]
	compute R, R_FLT
end calminstruction

calminstruction x.f2d
	call	need_sng
	call	rounded
	compute R, R_FLT
end calminstruction

calminstruction x.d2f
	call	need_flt
	compute R, R_SNG
	compute UNR, 1
end calminstruction

calminstruction x.d2i
	call	need_flt
	gbasm	call run.d2i
	compute R, R_INT
end calminstruction

; ---- strings ------------------------------------------------------------------------

calminstruction s.add
	call	need_str
	gbasm	pop wcx
	gbasm	call run.cat
	compute R, R_STR
end calminstruction

iterate <op,cond>, eq,e, ne,ne, lt,l, le,le, gt,g, ge,ge
	calminstruction s.op
		call	need_str
		gbasm	pop wcx
		gbasm	call run.scmp
		gbasm	cmp eax,0
		arrange CC, =cond
		compute R, R_CC
	end calminstruction
end iterate

iterate <op,res>, len,R_INT, asc,R_INT, val,R_FLT, ucase,R_STR, lcase,R_STR
	calminstruction s.op
		call	need_str
		gbasm	call run.op
		compute R, res
	end calminstruction
end iterate

calminstruction i.chr
	call	need_int
	gbasm	call run.chr
	compute R, R_STR
end calminstruction

calminstruction i.str
	call	need_int
	gbasm	call run.istr
	compute R, R_STR
end calminstruction

calminstruction f.str
	call	need_sng
	compute UNR, 0
	gbasm	call run.fstr
	compute R, R_STR
end calminstruction

calminstruction d.str
	call	need_flt
	gbasm	call run.dstr
	compute R, R_STR
end calminstruction

iterate op, left,right
	calminstruction s.op
		call	need_int
		gbasm	pop wcx
		gbasm	call run.op
		compute R, R_STR
	end calminstruction
end iterate

calminstruction s.mid
	call	need_int
	gbasm	pop wdx
	gbasm	pop wcx
	gbasm	call run.mid
	compute R, R_STR
end calminstruction

calminstruction s.instr
	call	need_str
	gbasm	pop wcx
	gbasm	call run.instr
	compute R, R_INT
end calminstruction

; ---- input, output, data --------------------------------------------------------------

calminstruction i.print
	call	need_int
	gbasm	call run.print_i
end calminstruction

calminstruction f.print
	call	need_sng
	compute UNR, 0
	gbasm	call run.print_f
end calminstruction

calminstruction d.print
	call	need_flt
	gbasm	call run.print_d
end calminstruction

calminstruction s.print 		; a lazy operand is printed in place, without a copy
	match	=s, LK
	jno	own
	call	spill
	check	LV
	jyes	var
	gbout	=lea wax_, [STRS.LI]
	jump	lit
   var: call	address, LI
	gbout	=mov wax_, [ADDR]
   lit: arrange LK,
	gbasm	call run.print_l
	exit
   own: call	need_str
	gbasm	call run.print_s
end calminstruction

calminstruction x.nl
	gbasm	call run.newline
end calminstruction

iterate <t,res>, i,R_INT, d,R_FLT, s,R_STR
	calminstruction t.input
		call	flush_all
		gbasm	call run.input_#t
		compute R, res
	end calminstruction
end iterate

iterate <t,res>, d,R_FLT, s,R_STR
	calminstruction t.read
		call	flush_all
		gbasm	call run.read_#t
		compute R, res
	end calminstruction
end iterate

calminstruction x.restore
	gbasm	lea wax,[run.data]
	gbasm	mov [run.dptr],wax
end calminstruction

calminstruction x.restore_at id
	local	a, n
	arrange a, LABNS.id.=data
	compute n, a*16
	gbout	=lea wax_, [DATA0+n]
	gbasm	mov [run.dptr],wax
end calminstruction

calminstruction f.rnd
	call	flush_all
	gbasm	call run.rnd_f
	compute R, R_SNG
	compute UNR, 0
end calminstruction

calminstruction d.rnd
	call	flush_all
	gbasm	call run.rnd_d
	compute R, R_FLT
end calminstruction

calminstruction x.clock
	call	flush_all
	gbasm	call run.clock
	compute R, R_INT
end calminstruction

calminstruction x.timer
	call	flush_all
	gbasm	call run.timer
	compute R, R_FLT
end calminstruction

calminstruction x.randomize
	call	need_int
	gbasm	mov [run.seed],eax
end calminstruction

calminstruction i.drop
	call	need_int
end calminstruction

calminstruction f.drop
	call	need_sng
	compute UNR, 0
	gbasm	fstp st0
end calminstruction

calminstruction d.drop
	call	need_flt
	gbasm	fstp st0
end calminstruction

calminstruction s.drop
	call	need_str
	gbasm	call run.free
end calminstruction

; ---- control flow ------------------------------------------------------------------------

calminstruction x.line n
end calminstruction

calminstruction x.label id
	gbout	LBL.id:
end calminstruction

calminstruction x.jump id
	gbout	=jmp LBL.id
end calminstruction

calminstruction x.jz id
	call	loadL
	check	R = R_CC
	jyes	flags
	call	need_int
	gbasm	test eax,eax
	gbout	=jz LBL.id
	exit
 flags: call	invert
	gbout	=j#CC LBL.id
	compute R, 0
end calminstruction

calminstruction x.jnz id
	call	loadL
	check	R = R_CC
	jyes	flags
	call	need_int
	gbasm	test eax,eax
	gbout	=jnz LBL.id
	exit
 flags: gbout	=j#CC LBL.id
	compute R, 0
end calminstruction

calminstruction x.gosub id
	gbout	=call LBL.id
end calminstruction

calminstruction x.ret			; the lowest return address of a frame is run.err_return
	gbasm	retn
end calminstruction

calminstruction x.end
	gbasm	jmp run.finish
end calminstruction

; The block becomes real source text: assembling it line by line would break REPEAT,
; ITERATE, MACRO and IF, which read on from where they stand in the source.
calminstruction x.asm id
	local	i, n, line, source, command
	gbinitsym command, eval source
	arrange n, RAWB.id.=n
	compute n, n
	compute i, 0
	compute source, ''
  each: check	i < n
	jno	done
	arrange line, RAWB.id.i
	transform line
	stringify line
	compute source, source bappend line bappend 10
	compute i, i+1
	jump	each
  done: assemble command
end calminstruction

; ---- procedures: arguments pushed left to right, callee removes them

?ARGSIZE = 0

calminstruction x.proc id
	local	i, a, n, p, off, size, t
	; locals and the result are below the frame pointer, in units of eight bytes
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
	compute BASIC.VID, i
	call	BASIC.symsize
	compute n, n + (BASIC.TSIZE + 7) shr 3
	compute off, -8*n
	arrange a, SLOTS.i
	publish a, off
	jump	step
 param: compute size, W
	arrange t, SYMS.i.=type
	transform t
	match	=d, t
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
  code: gbout	PRC.id:
	gbasm	push wbp
	gbasm	mov wbp,wsp
	check	n
	jno	nolocals
	compute n, n*8/W
	gbasm	xor eax,eax
	check	n <= 4
	jyes	push_
	gbout	=mov =ecx, n
	compute NLOC, NLOC+1
	gbout	EPI.=z#NLOC:
	gbasm	push wax
	gbasm	dec ecx
	gbout	=jnz EPI.=z#NLOC
	jump	nolocals
 push_: gbasm	push wax
	compute n, n-1
	check	n
	jyes	push_
nolocals:
	gbasm	lea wax,[run.err_return]
	gbasm	push wax
end calminstruction

calminstruction x.leave id
	gbout	=jmp EPI.id
end calminstruction

calminstruction x.epilog id
	gbout	EPI.id:
end calminstruction

calminstruction x.endproc id
	local	i, a, t, res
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
	call	address, i
	gbout	=mov wax_, [ADDR]
	gbasm	call run.free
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
	match	=d, t
	jyes	rd
	gbout	=mov wax_, [ADDR]
	jump	exit_
    ri: gbout	=mov =eax, [ADDR]
	jump	exit_
    rf: gbout	=fld =dword [ADDR]
	jump	exit_
    rd: gbout	=fld =qword [ADDR]
 exit_: gbasm	mov wsp,wbp
	gbasm	pop wbp
	; RETN n, in bytes: fasmg's core/examples/x86/include/x64.inc lacks this form
	emit	1, 0C2h
	emit	2, ARGSIZE
end calminstruction

calminstruction x.call id
	local	t
	call	flush_all
	gbout	=call PRC.id
	arrange t, PROCS.id.=ret
	transform t
	compute R, 0
	match	=none, t
	jyes	done
	compute R, R_INT
	match	=i, t
	jyes	done
	compute R, R_FLT
	match	=d, t
	jyes	done
	compute R, R_SNG
	compute UNR, 0
	match	=f, t
	jyes	done
	compute R, R_STR
  done:
end calminstruction

; ---- module frame and data ------------------------------------------------------------------

; what an add-on adds to the program: it redefines these, each calls the previous one
macro addon_code
end macro
macro addon_data
end macro
macro addon_exit
end macro
macro addon_fatal
end macro

calminstruction begin
	compute BASIC.LW, W
	call	BASIC.layout_types
	gbasm	program_start
end calminstruction

calminstruction finish
	gbasm	runtime
	gbasm	addon_code
	call	constants
	call	blobs_
	; what has a value first: space behind it does not take room in the file
	gbasm	section '.data' data readable writeable
	gbasm	data_fixed
	gbasm	addon_data
	gbasm	data_space
	call	variables
	gbasm	imports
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

?SIXTEEN = 16
calminstruction blobs_
	local	i, a, n, d
	compute i, 0
  each: check	i < BASIC.NBLOB
	jno	done
	arrange a, BLBS.i
	check	used a
	jno	step
	call	gap, SIXTEEN
	gbout	BLBS.i:
	arrange a, BLOBS.i.=size
	compute n, a
	check	n
	jno	step
	arrange a, BLOBAREA.i
	load	d, a:0, n
	emit	n, d
  step: compute i, i+1
	jump	each
  done:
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
	jno	single
	gbout	FLTS.i:
	gbout	=dq KONS.i
single: arrange a, SNGS.i
	check	used a
	jno	step
	gbout	SNGS.i:
	gbout	=dd KONS.i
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
	gbasm	run.data:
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
	gbout	=dq KONS.a
	jump	dnext
  dstr: gbout	=dq STRS.a
 dnext: compute i, i+1
	jump	item
  last: emit	16, 2
nodata:
end calminstruction

calminstruction variables
	local	i, a, n, t, size, j, o, k
	compute i, 0
  each: check	i < BASIC.NSYM
	jno	done
	arrange a, SYMS.i.=scope
	check	a
	jyes	step
	compute BASIC.VID, i
	call	BASIC.symsize
	compute n, BASIC.TSIZE
	compute size, BASIC.TALIGN
	gbout	=align size
	arrange a, SYMS.i.=name
	transform a
	match	, a
	jyes	anon
	; module variables are visible to ASM blocks as gb.name, labels with the size of an element
	arrange t, SYMS.i.=code
	compute BASIC.AV, t
	compute k, t
	call	BASIC.sizeof_
	compute size, BASIC.TSIZE
	arrange t, GB.a?
	gbout	=label t : size =at VARS.i
	check	k >= 16
	jno	anon
	; and the fields of a record as gb.name.field
	compute k, k - 16
	arrange j, TYPS.k.=first
	compute j, j
	arrange k, TYPS.k.=count
	compute k, j + k
 field: check	j < k
	jno	anon
	arrange o, FLDS.j.=code
	compute BASIC.AV, o
	call	BASIC.sizeof_
	compute size, BASIC.TSIZE
	arrange o, FLDS.j.=offset
	compute o, o
	arrange t, FLDS.j.=name
	transform t
	arrange t, GB.a?.t?
	gbout	=label t : size =at VARS.i+o
	compute j, j+1
	jump	field
  anon: gbout	VARS.i:
	gbout	=rb n
  step: compute i, i+1
	jump	each
  done:
end calminstruction

end namespace

include 'native-rt.g'

define TARGETS native

end namespace
