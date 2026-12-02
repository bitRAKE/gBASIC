; basic/basic.g -- gBASIC language: parser, type checker, IR recorder
;
;	fasm2 -i "include 'basic/x64.g'" -i "include 'basic/basic.g'" prog.gbas
;
; The language never generates code. It records a typed stack-machine IR and,
; once the whole program has been read, replays it into every projection that
; registered itself in BASIC.TARGETS. See IR.md for the contract.
;
; Conventions:
;   - parser state lives in namespace BASIC as symbolic/numeric variables, bound
;     into the CALM instructions at definition; nesting uses their value stacks
;   - IR operands are always plain non-negative numbers (ids), so IR text is free
;     of recognition context and of names that could collide with anything

if ~ defined gBASIC.core
	err 'gBASIC: include a projection (basic/x64.g, basic/ir.g, ...) before basic/basic.g'
end if

namespace BASIC

; ---- lexer -------------------------------------------------------------------
; TEXT is what remains of the line, TOK the current token, KIND its class.

?K_EOL = 0
?K_NUM = 1
?K_STR = 2
?K_ID  = 3
?K_OP  = 4

define TEXT
define TOK
define HEAD
define TAIL
?KIND = 0

calminstruction next
	match	, TEXT
	jyes	eol
	match	TOK:number TEXT?, TEXT, :
	jyes	num
	match	TOK:quoted TEXT?, TEXT, :
	jyes	str
	match	TOK:name TEXT?, TEXT, :
	jyes	id
	compute KIND, K_OP
	match	=<== TEXT?, TEXT
	jyes	le
	match	=<> TEXT?, TEXT
	jyes	ne
	match	>== TEXT?, TEXT
	jyes	ge
	match	** TEXT?, TEXT
	jyes	pow
	match	TOK TEXT?, TEXT
	exit
    le: arrange TOK, =<==
	exit
    ne: arrange TOK, =<>
	exit
    ge: arrange TOK, >==
	exit
    pow:arrange TOK, **
	exit
    eol:arrange TOK,
	compute KIND, K_EOL
	exit
    num:match	TOK, TOK
	compute KIND, K_NUM
	exit
    str:compute KIND, K_STR
	exit
    id:	match	TOK, TOK
	compute KIND, K_ID
	; "a.b" is one name for fasmg: here it is a name, a point and another name
	match	HEAD?=.TAIL, TOK
	jno	whole
	match	, HEAD
	jyes	point
	arrange TOK, HEAD
	arrange TEXT, =.TAIL TEXT
	exit
 point: arrange TOK, =.
	arrange TEXT, TAIL TEXT
	compute KIND, K_OP
 whole:
end calminstruction

; report an error and abandon the line
calminstruction fail msg
	err	msg
	arrange TEXT,
	arrange TOK,
	compute KIND, K_EOL
end calminstruction

define EMSG
calminstruction calminstruction?.gboops? msg&
	local	cmd
	arrange cmd, =compute =EMSG=, msg
	assemble cmd
	arrange cmd, =call =fail=, =EMSG
	assemble cmd
	arrange cmd, =exit
	assemble cmd
end calminstruction

calminstruction need_lparen
	match	(, TOK
	jno	no
	call	next
	exit
    no: gboops	'gBASIC: "(" expected'
end calminstruction

calminstruction need_rparen
	match	), TOK
	jno	no
	call	next
	exit
    no: gboops	'gBASIC: ")" expected'
end calminstruction

calminstruction need_eq
	match	==, TOK
	jno	no
	call	next
	exit
    no: gboops	'gBASIC: "=" expected'
end calminstruction

; ---- IR recorder -------------------------------------------------------------
; Main program and procedures are recorded apart, so a SUB may appear anywhere.

?sym = 0
define SYM sym
define QMAIN
define QPROC
define BUF
?SCOPE = 0				; 0 = module level, else procedure id

calminstruction put
	local	a, v
	match	=p.=addr v, BUF
	jno	plain
	arrange a, SYM.v.=mem
	compute v, 1
	publish a, v
 plain: check	SCOPE
	jyes	proc
	take	QMAIN, BUF
	exit
  proc: take	QPROC, BUF
end calminstruction

; ir pattern -- ARRANGE one IR operation and record it
calminstruction calminstruction?.gbir? pattern&
	local	cmd
	arrange cmd, =arrange =BUF=, pattern
	assemble cmd
	arrange cmd, =call =put
	assemble cmd
end calminstruction

; ---- program database ----------------------------------------------------------
; Anchors are defined before use so that every reference is resolved here.

iterate name, var,lab,labn,kon,proc,fwd,con,res,stmt,fn,typ,typn,fld,fldn,blob,blobs,fnx
	?name = 0
end iterate
; VAR.scope.name?  -> symbol id
define VAR var
; SYM.id.attribute, see above
; LABS.scope.name? -> label id
define LABS lab
; LABN.id.attribute
define LABN labn
; KON.id           -> constant value
define KON kon
; PROC.id.attribute
define PROC proc
; FWD.name?.attribute, forward-referenceable
define FWD fwd
; CON.scope.name?  -> CONST
define CON con
; RES.word?        -> reserved word
define RES res
; STMT.word?       -> statement handler
define STMT stmt
; FN.word?         -> builtin function
define FN fn
; TYPN.NAME?       -> record type, TYP.id.attribute
define TYPN typn
define TYP typ
; FLDN.type.NAME?  -> field, FLD.id.attribute; the fields of a type are consecutive
define FLDN fldn
define FLD fld
; BLOB.id.path     -> file that becomes part of the program
define BLOB blob
; BLOBAREA.id	   -> its contents, an addressing space
define BLOBAREA blobs
; FNX.word?	   -> instruction that compiles a function's call, where FN says "custom"
define FNX fnx

?NSYM = 0
?NLAB = 0
?NKON = 0
?NPROC = 0
?NDATA = 0
?NTYP = 0
?NFLD = 0
?NBLOB = 0
; type of a name without suffix, and of a floating point value that nothing else decides
define DEFTYPE f
define DEFFLT f
define DEFTYPE0 f			; outside of the procedure
define DEFFLT0 f

iterate word, THEN,TO,STEP,ELSE,ELSEIF,AND,OR,XOR,NOT,MOD,IS,AS,UNTIL,USING,SHARED,BYREF
	res.word? = 1
end iterate

; what AS knows by itself cannot be the name of a TYPE
iterate word, INTEGER,SINGLE,DOUBLE,BYTE,STRING
	typn.word? = 0
end iterate

define NAME
; type letter of the symbol in VID: i f d s, b byte, r record, p address
define VT
?VREC = 0				; the record type, when VT is r
?VID = 0
?INTYPE = 0				; inside TYPE: its id
?FOUND = 0				; result of findvar (the flag does not survive CALL)
?LID = 0 				; current label
?LINENO = 0
?RAW = 0 				; inside a raw block: 1 = COMMENT, 2 = ASM
?NEST = 0
?PKIND = 0				; inside a procedure: 1 = SUB, 2 = FUNCTION
?RESULT = 0				; its result variable
?EXPLICIT = 0				; OPTION EXPLICIT: a name has to be declared before it is used
define NMSTK
define TYSTK
define LOOPK
define FSTK
define WTYPE
define TY_I i
?dat = 0
?rawb = 0
; a place is code that leaves an address, with the code of the type found there
; (typecode): 1 i, 2 f, 3 s, 4 d, 5 b, 16 + id of a record
define AV
define PLACE
?PTYPE = 0
define ICODE
; RAWB.block.line, RAWB.block.n
define RAWB rawb
?NRAW = 0
?RAWLINE = 0
; DAT.index.attribute
define DAT dat

calminstruction newlabel		; -> LID
	compute LID, NLAB
	compute NLAB, NLAB+1
end calminstruction

; only letters, digits, "_" and a type suffix: fasmg would accept "a^b" as a name
calminstruction checkname
	local	s, i, n, c, p
	match	p:name, NAME, :
	jno	bad
	arrange s, NAME
	stringify s
	compute n, lengthof s
	compute i, 0
  scan: check	i < n
	jno	fine
	compute c, (s shr (8*i)) and 0FFh
	check	(c >= 'a' & c <= 'z') | (c >= 'A' & c <= 'Z') | c = '_'
	jyes	ok
	check	i > 0 & c >= '0' & c <= '9'
	jyes	ok
	check	i > 0 & i = n-1 & (c = '$' | c = '%')
	jyes	ok
   bad: arrange s, NAME
	stringify s
	gboops	'gBASIC: invalid name "' bappend s bappend '" (operators may need spaces: a ^ b, a \ b)'
    ok: compute i, i+1
	jump	scan
  fine: arrange s, RES.NAME?
	check	definite s
	jyes	named
	arrange s, STMT.NAME?
	match	p:priormacro, s, :
	jyes	named
	arrange s, FN.NAME?
	transform s
	jyes	named
	exit
  named: arrange s, NAME
	stringify s
	gboops	'gBASIC: "' bappend s bappend '" is a reserved word'
end calminstruction

; ---- scopes ("Names and scopes" in LANGUAGE.md)
; The module is scope 0, every procedure has one of its own, and nothing else has. A name is looked
; up in the scope of the procedure first; of the module it then sees CON.0, VAR.shared and FWD.
; Whatever gives a name to something calls DECLARE, which alone decides whether it may.

; NAME has already been given to WHAT -> EMSG
?WHAT = 0
calminstruction misnamed
	local	s
	arrange s, NAME
	stringify s
	compute EMSG, 'gBASIC: "' bappend s bappend '" is the name of ' bappend WHAT
end calminstruction

; NAME is about to get a meaning in SCOPE: it must not have one there. The line is read on in any
; case, so that what follows finds the name. FWD also knows the procedures that are still to come.
calminstruction declare
	local	a
	compute WHAT, 'a CONST'
	arrange a, CON.SCOPE.NAME?
	check	definite a
	jyes	taken
	compute WHAT, 'a variable'
	arrange a, VAR.SCOPE.NAME?
	check	definite a
	jyes	taken
	check	SCOPE
	jyes	done
	compute WHAT, 'a procedure'
	arrange a, FWD.NAME?.=id
	check	defined a
	jno	done
 taken: call	misnamed
	err	EMSG
  done:
end calminstruction

; is NAME the result of the FUNCTION that is being read? There it is also the FUNCTION. Flag: FOUND
calminstruction own
	local	a
	compute FOUND, 0
	check	SCOPE & PKIND = 2
	jno	done
	arrange a, VAR.SCOPE.NAME?
	check	definite a
	jno	done
	check	a = RESULT
	jno	done
	compute FOUND, 1
  done:
end calminstruction

; may NAME be called, or does something in SCOPE hide the procedure? Flag: FOUND
calminstruction callable
	local	a
	check	SCOPE
	jno	yes
	compute WHAT, 'a CONST'
	arrange a, CON.SCOPE.NAME?
	check	definite a
	jyes	taken
	compute WHAT, 'a variable'
	arrange a, VAR.SCOPE.NAME?
	check	definite a
	jno	yes
	call	own
	check	FOUND
	jyes	yes
 taken: call	misnamed
	call	fail, EMSG
	compute FOUND, 0
	exit
   yes: compute FOUND, 1
end calminstruction

; type implied by the spelling of NAME -> VT
calminstruction nametype
	local	s, c
	compute VREC, 0
	arrange s, NAME
	stringify s
	compute c, (s shr (8*(lengthof s - 1))) and 0FFh
	arrange VT, =s
	check	c = '$'
	jyes	done
	arrange VT, =i
	check	c = '%'
	jyes	done
	arrange VT, DEFTYPE
  done:
end calminstruction

; create a symbol of type VT in SCOPE -> VID   (NAME may be empty: hidden)
calminstruction newsym
	local	a, v
	compute VID, NSYM
	compute NSYM, NSYM+1
	arrange a, SYM.VID.=type
	publish a, VT
	arrange a, SYM.VID.=name
	publish a, NAME
	arrange a, SYM.VID.=scope
	publish a, SCOPE
	compute v, 0
	arrange a, SYM.VID.=array	; element count, 0 = scalar
	publish a, v
	arrange a, SYM.VID.=param	; 1.. = parameter position
	publish a, v
	arrange a, SYM.VID.=dims	; 0 = not an array
	publish a, v
	arrange a, SYM.VID.=open	; 1 = array parameter: an address and the limits l1, l2
	publish a, v
	arrange a, SYM.VID.=mem 	; 1 = somebody takes the address
	publish a, v
	arrange a, SYM.VID.=rec 	; record type
	publish a, VREC
	call	typecode
	arrange a, SYM.VID.=code	; of the value; for a parameter that is an address, of what is there
	publish a, AV
	match	, NAME
	jyes	done
	arrange a, VAR.SCOPE.NAME?
	publish a, VID
  done:
end calminstruction

calminstruction symtype 		; VID -> VT, VREC
	local	a
	arrange VT, SYM.VID.=type
	transform VT
	arrange a, SYM.VID.=rec
	compute VREC, a
end calminstruction

calminstruction typecode		; VT, VREC -> AV
	compute AV, 1
	match	=i, VT
	jyes	done
	compute AV, 2
	match	=f, VT
	jyes	done
	compute AV, 4
	match	=d, VT
	jyes	done
	compute AV, 5
	match	=b, VT
	jyes	done
	compute AV, 16 + VREC
	match	=r, VT
	jyes	done
	compute AV, 3
  done:
end calminstruction

calminstruction codetype		; AV -> VT, VREC
	compute VREC, 0
	arrange VT, =i
	check	AV = 1
	jyes	done
	arrange VT, =f
	check	AV = 2
	jyes	done
	arrange VT, =s
	check	AV = 3
	jyes	done
	arrange VT, =d
	check	AV = 4
	jyes	done
	arrange VT, =b
	check	AV = 5
	jyes	done
	arrange VT, =r
	compute VREC, AV - 16
  done:
end calminstruction

; the address of the variable VID -> PLACE, PTYPE
calminstruction symplace
	local	a
	arrange a, SYM.VID.=code
	compute PTYPE, a
	arrange a, SYM.VID.=type
	transform a
	match	=p, a
	jyes	ref
	arrange PLACE, =p.=addr VID
	exit
   ref: arrange PLACE, =p.=load VID
end calminstruction

; may the elements of array VID be reached without an address? the flag is in FOUND
calminstruction direct
	local	a
	compute FOUND, 0
	arrange a, SYM.VID.=scope
	check	a = 0
	jno	done
	arrange a, SYM.VID.=open
	check	a = 0
	jno	done
	arrange a, SYM.VID.=code
	check	a < 5
	jno	done
	compute FOUND, 1
  done:
end calminstruction

; NAME -> VID, VT if it exists; FOUND tells
calminstruction findvar
	local	a
	compute FOUND, 1
	arrange a, VAR.SCOPE.NAME?
	check	definite a
	jyes	found
	arrange a, VAR.=shared.NAME?
	check	definite a
	jyes	found
	compute FOUND, 0
	exit
 found: compute VID, a
	call	symtype
end calminstruction

calminstruction getvar			; as above, but declare when missing
	local	a
	call	findvar
	check	FOUND
	jyes	done
	call	checkname
	call	declare
	check	SCOPE
	jno	new
	arrange a, FWD.NAME?.=id
	check	defined a
	jno	new
	compute WHAT, 'a procedure (DIM gives this one a variable of that name)'
	call	misnamed
	err	EMSG
	jump	make
   new: check	EXPLICIT
	jno	make
	; said once for each scope: from here on, it is a variable
	arrange a, NAME
	stringify a
	err	'gBASIC: "' bappend a bappend '" is not declared (OPTION EXPLICIT)'
  make: call	nametype
	call	newsym
  done:
end calminstruction

; label NAME in the current scope -> LID
calminstruction getlabel
	local	a, v
	arrange a, LABS.SCOPE.NAME
	match	v:number, NAME, :
	jyes	ready
	arrange a, LABS.SCOPE.NAME?
 ready: check	definite a
	jyes	found
	call	newlabel
	publish a, LID
	arrange a, LABN.LID.=line
	publish a, LINENO
	arrange a, LABN.LID.=scope
	publish a, SCOPE
	arrange a, LABN.LID.=name
	publish a, NAME
	arrange a, LABN.LID.=def
	compute v, 0
	publish a, v
	exit
 found: compute LID, a
end calminstruction

calminstruction need_label		; current token names a label -> LID
	check	KIND = K_NUM | KIND = K_ID
	jno	no
	arrange NAME, TOK
	call	getlabel
	call	next
	exit
    no: gboops	'gBASIC: label expected'
end calminstruction

; ---- expressions ---------------------------------------------------------------
; Operand stack: EC = is constant, ET = type letter, EV = value or code text.
; Code text is IR operations separated by "|"; an operand can therefore still be
; converted after the operand to its right has been parsed.

define EC
define ET
define EV
; the place an operand was read from, and its type: only as long as nothing was done to it
define EP
define ER
define AP
?AC = 0
?BC = 0
?AR = 0
define AT
define BT
define BV
define CODE

calminstruction pushA
	take	EC, AC
	take	ET, AT
	take	EV, AV
	arrange AP,
	compute AR, 0
	take	EP, AP
	take	ER, AR
end calminstruction

calminstruction setplace		; the top operand was read from PLACE
	take	, EP
	arrange AP, PLACE
	take	EP, AP
	take	, ER
	compute AR, PTYPE
	take	ER, AR
end calminstruction

calminstruction popA
	take	, AC
	take	, AT
	take	, AV
	take	, AP
	take	, AR
	take	AC, EC
	jno	none
	take	AT, ET
	take	AV, EV
	take	AP, EP
	take	AR, ER
	exit
  none: compute AC, 1			; an error was reported: something to go on with
	arrange AT, =i
	compute AV, 0
	arrange AP,
	compute AR, 0
end calminstruction

calminstruction pushB
	take	EC, BC
	take	ET, BT
	take	EV, BV
	arrange AP,
	compute AR, 0
	take	EP, AP
	take	ER, AR
end calminstruction

calminstruction popB
	take	, BC
	take	, BT
	take	, BV
	take	, AP
	take	, AR
	take	BC, EC
	jno	none
	take	BT, ET
	take	BV, EV
	take	AP, EP
	take	AR, ER
	exit
  none: compute BC, 1
	arrange BT, =i
	compute BV, 0
	arrange AP,
	compute AR, 0
end calminstruction

; AV (a float) -> AV rounded to a double or a single
; The assembler computes with 128 bits. That is more than 2*53+2, so for + - * / one
; rounding at the end gives exactly the result of double arithmetic. FOK = 0 outside the
; range of normal numbers, where the program has to do the operation itself.
?FOK = 0
?FBITS = 53
?FEXP = 1023
calminstruction rounded
	local	v, e, n, m, t, r, s
	compute FOK, 1
	check	AV = 0
	jyes	done
	compute s, 1
	compute v, AV
	check	v < 0
	jno	pos
	compute s, -1
	compute v, -v
   pos: compute e, bsr v
	compute n, FBITS - 1 - e
	check	e < 1 - FEXP
	jno	scale
	compute n, FEXP + FBITS - 2
	compute FOK, 0
 scale: compute m, v shl n
	compute t, trunc m
	compute r, m - t
	check	r > 0.5 | (r = 0.5 & t and 1)
	jno	down
	compute t, t+1
  down: check	e > FEXP | (e = FEXP & t = 1 shl FBITS)
	jyes	big
	compute AV, ((float t) shl (-n)) * s
	exit
   big: compute FOK, 0
	compute AV, (1.0 shl (FEXP + 1)) * s
  done:
end calminstruction

calminstruction round53
	compute FBITS, 53
	compute FEXP, 1023
	call	rounded
end calminstruction

calminstruction round24
	compute FBITS, 24
	compute FEXP, 127
	call	rounded
end calminstruction

; NAME -> AV, AT if it is a CONST here; FOUND tells. What a procedure declares itself hides
; the constants of the module.
calminstruction findcon
	local	a
	compute FOUND, 0
	arrange a, CON.SCOPE.NAME?
	check	definite a
	jyes	found
	check	SCOPE
	jno	done
	arrange a, VAR.SCOPE.NAME?
	check	definite a
	jyes	done
	arrange a, CON.0.NAME?
	check	definite a
	jno	done
 found: compute FOUND, 1
	compute AV, a
	arrange AT, =s
	check	AV eqtype ''
	jyes	done
	arrange AT, =i
	check	AV eqtype 1.0
	jno	done
	arrange AT, a.=type
	transform AT
  done:
end calminstruction

; constant AV of type AT -> KON.NKON; counting NKON is left to the caller
calminstruction newkon
	local	a
	match	=f, AT
	jno	fits
	call	round24
	check	AV > -1 shl 128 & AV < 1 shl 128
	jyes	fits
	compute AV, 0.0
	gboops	'gBASIC: number is too large for SINGLE'
  fits: arrange a, KON.NKON
	publish a:, AV
end calminstruction

; the file named AV becomes part of the program -> BLOBID
?BLOBID = 0
calminstruction newblob
	local	a, n
	compute BLOBID, NBLOB
	compute NBLOB, NBLOB+1
	arrange a, BLOB.BLOBID.=path
	publish a:, AV
	arrange n, BLOBAREA.BLOBID
	gbout	=virtual =at 0
	gbout	n::
	gbout	=file a
	compute AV, $
	gbasm	end virtual
	arrange a, BLOB.BLOBID.=size
	publish a, AV
end calminstruction

calminstruction dummy			; operand that keeps a faulty line going
	compute AC, 1
	compute AV, 0
	arrange AT, =i
	call	pushA
end calminstruction

; top operand becomes code
calminstruction mat
	call	popA
	match	=r, AT
	jyes	record
	match	=a, AT
	jyes	array
	check	AC
	jno	done
	call	newkon
	arrange AV, AT.=const NKON
	compute NKON, NKON+1
	compute AC, 0
  done: call	pushA
	exit
record: call	dummy
	gboops	'gBASIC: a record has no value of its own, name a field'
 array: call	dummy
	gboops	'gBASIC: array used without subscript'
end calminstruction

define WANT
calminstruction conv			; top operand -> type WANT
	local	t, r
	call	popA
	match	=r, AT
	jyes	whole
	match	=a, AT
	jyes	whole
	match	=s, AT
	jyes	isstr
	match	=s, WANT
	jyes	bad
	match	=i, AT
	jyes	isint
	match	=i, WANT
	jyes	toint
	arrange t, AT WANT
	arrange AT, WANT
	check	AC
	jyes	done
	match	=f =d, t
	jyes	f2d
	match	=d =f, t
	jno	done
	arrange AV, AV | =x.=d2f
	jump	done
   f2d: arrange AV, AV | =x.=f2d
	jump	done
 toint: check	AC
	jno	d2i
	; round to even; a value out of range is left to the program, which reports it
	compute t, trunc AV
	compute r, AV - t
	check	r > 0.5 | (r = 0.5 & t and 1)
	jno	low
	compute t, t+1
   low: check	r < -0.5 | (r = -0.5 & t and 1)
	jno	range
	compute t, t-1
 range: check	t >= -80000000h & t <= 7FFFFFFFh
	jno	late
	compute AV, t
	arrange AT, =i
	jump	done
  late: arrange AT, =d
	call	pushA
	call	mat
	call	popA
   d2i: match	=d, AT
	jyes	wide
	arrange AV, AV | =x.=f2d
  wide: arrange AV, AV | =x.=d2i
	arrange AT, =i
	jump	done
 isint: match	=i, WANT
	jyes	done
	arrange AT, WANT
	check	AC
	jyes	fold
	arrange AV, AV | =x.=i2d
	match	=d, WANT
	jyes	done
	arrange AV, AV | =x.=d2f
	jump	done
  fold: compute AV, float AV
	jump	done
 isstr: match	=s, WANT
	jyes	done
   bad: err	'gBASIC: type mismatch (string and number)'
	compute AC, 1
	arrange AT, WANT
	compute AV, 0
	match	=i, WANT
	jyes	done
	compute AV, 0.0
	match	=s, WANT
	jno	done
	compute AV, ''
	jump	done
 whole: call	pushA			; has no value, says MAT
	call	mat
	exit
  done: call	pushA
end calminstruction

; make the two top operands numeric of type WANT
calminstruction conv2
	call	conv
	call	popB
	call	conv
	call	pushB
end calminstruction

define OPR
calminstruction plainval			; the top operand has to be a plain value
	local	t
	arrange t, ET
	match	=r, t
	jyes	no
	match	=a, t
	jno	done
    no: call	mat
  done:
end calminstruction

calminstruction unary
	local	s
	call	plainval
	match	=not, OPR
	jyes	not_
	call	popA
	match	=s, AT
	jyes	bad
	check	AC
	jno	code
	compute AV, -AV
	check	AV eqtype 0 & AV > 7FFFFFFFh
	jno	done
	compute AV, AV - 1 shl 32
	jump	done
  code: arrange AV, AV | AT.=neg
	jump	done
  not_: arrange WANT, =i
	call	conv
	call	popA
	match	=s, AT
	jyes	bad
	check	AC
	jno	ncode
	compute AV, not AV
	jump	done
 ncode: arrange AV, AV | =i.=not
  done: call	pushA
	exit
   bad: call	pushA
	gboops	'gBASIC: numeric operand expected'
end calminstruction

; type of a floating point operation on the two top operands -> WANT
; A constant takes the type of what it is combined with; two integers give DEFFLT.
calminstruction fltype
	local	t
	call	popB
	call	popA
	arrange t, AT BT
	arrange WANT, DEFFLT
	match	=i =i, t
	jyes	done
	arrange WANT, AT
	match	t =i, t
	jyes	done
	arrange WANT, BT
	match	=i t, t
	jyes	done
	check	AC & ~ BC
	jyes	done
	arrange WANT, AT
	check	BC & ~ AC
	jyes	done
	match	=d, AT
	jyes	done
	arrange WANT, BT
  done: call	pushA
	call	pushB
end calminstruction

define RTYPE
calminstruction binary
	local	t, x
	call	plainval
	call	popB
	call	plainval
	call	pushB
	match	=div, OPR
	jyes	float
	match	=pow, OPR
	jyes	float
	match	=idiv, OPR
	jyes	int
	match	=mod, OPR
	jyes	int
	match	=and, OPR
	jyes	int
	match	=or, OPR
	jyes	int
	match	=xor, OPR
	jyes	int
	; + - * and comparisons follow their operands
	call	popB
	call	popA
	arrange t, AT BT
	call	pushA
	call	pushB
	match	=s =s, t
	jyes	str
	match	=s t, t
	jyes	bad
	match	t =s, t
	jyes	bad
	match	=i =i, t
	jyes	int
 float: call	popB
	call	popA
	arrange t, AT BT
	call	pushA
	call	pushB
	match	=s t, t
	jyes	bad
	match	t =s, t
	jyes	bad
	call	fltype
	arrange RTYPE, WANT
	match	=pow, OPR
	jno	go
	arrange WANT, =d
	call	conv2
	call	popB
	call	popA
	jump	code
   int: arrange WANT, =i
    go: call	conv2
	jump	op
   str: arrange WANT, =s
    op: call	popB
	call	popA
	; a constant result is what the program would have computed: integers wrap to 32
	; bits, floats are rounded to doubles after every step
	check	AC & BC
	jno	code
	match	=i, WANT
	jyes	fold
	match	=s, WANT
	jyes	code
	compute x, AV
	match	=add, OPR
	jyes	x_add
	match	=sub, OPR
	jyes	x_sub
	match	=mul, OPR
	jyes	x_mul
	match	=div, OPR
	jno	fold
	check	BV = 0
	jyes	zero
	compute AV, AV / BV
	jump	x_end
 x_add: compute AV, AV + BV
	jump	x_end
 x_sub: compute AV, AV - BV
	jump	x_end
 x_mul: compute AV, AV * BV
 x_end: call	round53
	check	FOK
	jyes	done
	compute AV, x
  code: call	pushA
	call	mat
	call	pushB
	call	mat
	call	popB
	call	popA
	arrange AV, AV | BV | WANT.OPR
	compute AC, 0
	arrange AT, WANT
	match	=pow, OPR
	jyes	power
	match	=eq, OPR
	jyes	bool
	match	=ne, OPR
	jyes	bool
	match	=lt, OPR
	jyes	bool
	match	=le, OPR
	jyes	bool
	match	=gt, OPR
	jyes	bool
	match	=ge, OPR
	jyes	bool
	match	=s, WANT
	jno	done
	match	=add, OPR
	jyes	done
   bad: call	pushA
	gboops	'gBASIC: operator does not apply to these operands'
  bool: arrange AT, =i
	jump	done
 power: match	=d, RTYPE
	jyes	done
	arrange AT, RTYPE
	arrange AV, AV | =x.=d2f
  done: call	pushA
	exit

  fold: match	=add, OPR
	jyes	f_add
	match	=sub, OPR
	jyes	f_sub
	match	=mul, OPR
	jyes	f_mul
	match	=and, OPR
	jyes	f_and
	match	=or, OPR
	jyes	f_or
	match	=xor, OPR
	jyes	f_xor
	match	=idiv, OPR
	jyes	f_div
	match	=mod, OPR
	jyes	f_mod
	match	=eq, OPR
	jyes	f_eq
	match	=ne, OPR
	jyes	f_ne
	match	=lt, OPR
	jyes	f_lt
	match	=le, OPR
	jyes	f_le
	match	=gt, OPR
	jyes	f_gt
	check	AV >= BV
	jump	truth
 f_eq:	check	AV = BV
	jump	truth
 f_ne:	check	AV <> BV
	jump	truth
 f_lt:	check	AV < BV
	jump	truth
 f_le:	check	AV <= BV
	jump	truth
 f_gt:	check	AV > BV
 truth: arrange AT, =i
	compute AV, 0
	jno	done
	compute AV, -1
	jump	done
 f_add: compute AV, AV + BV
	jump	wrap
 f_sub: compute AV, AV - BV
	jump	wrap
 f_mul: compute AV, AV * BV
	jump	wrap
 f_and: compute AV, AV and BV
	jump	done
 f_or:	compute AV, AV or BV
	jump	done
 f_xor: compute AV, AV xor BV
	jump	done
 f_div: check	BV = 0
	jyes	zero
	compute AV, AV / BV
	jump	wrap
 f_mod: check	BV = 0
	jyes	zero
	compute AV, AV mod BV
	jump	done
 wrap:	compute AV, ((AV + 1 shl 31) and 0FFFFFFFFh) - 1 shl 31
	jump	done
 zero:	call	pushA
	gboops	'gBASIC: division by zero in constant expression'
end calminstruction

; Operator stack: OPS holds operators and bracket markers, OPP their precedence
;   base		start of an expression
;   paren		(
;   call kind id	f( or a(   with the argument count on ARGC
define OPS
define OPP
define ARGC
?NARGS = 0
?PREC = 0

calminstruction reduce			; apply operators of precedence >= PREC
	local	p, o
  loop: check	OPP >= PREC
	jno	done
	take	p, OPP
	take	o, OPS
	take	, OPR
	take	OPR, o
	take	, p
	match	=neg, OPR
	jyes	un
	match	=not, OPR
	jyes	un
	call	binary
	jump	loop
    un: call	unary
	jump	loop
  done:
end calminstruction

define MARK
calminstruction pushmark
	local	p
	compute p, -1
	take	OPP, p
	take	OPS, MARK
end calminstruction

calminstruction popmark
	take	, OPP
	take	, OPS
end calminstruction

; pop NARGS operands, converting to the types listed in SIG -> CODE
define SIG
define TSTK
calminstruction gather
	local	t, n, r
	compute n, 0
  list: match	t r?, SIG
	jno	listed
	take	TSTK, t
	arrange SIG, r
	compute n, n+1
	jump	list
listed: check	n = NARGS
	jno	count
	arrange CODE,
  each: take	t, TSTK
	jno	done
	arrange WANT, t
	take	, t
	match	=n, WANT
	jyes	raw
	call	conv
   raw: call	mat
	call	popA
	match	, CODE
	jyes	first
	arrange CODE, AV | CODE
	jump	each
 first: arrange CODE, AV
	jump	each
 count: take	, TSTK
	jyes	count
	gboops	'gBASIC: wrong number of arguments'
  done:
end calminstruction

; array element: NARGS subscripts on the stack, VID -> ICODE, PLACE, PTYPE
calminstruction element
	local	d1, d2, t, n, l1, l2
	arrange t, SYM.VID.=dims
	compute n, t
	check	n = NARGS
	jno	count
	arrange t, SYM.VID.=open
	check	t
	jyes	open
	arrange t, SYM.VID.=d1
	compute d1, t
	check	n = 2
	jyes	two
	arrange SIG, =i
	call	gather
	arrange ICODE, CODE | =x.=bound d1
	jump	found
   two: arrange t, SYM.VID.=d2
	compute d2, t
	arrange WANT, =i
	call	conv
	call	mat
	call	popB
	call	conv
	call	mat
	call	popA
	arrange t, KON.NKON
	compute n, d2+1
	publish t:, n
	arrange ICODE, AV | =x.=bound d1 | =i.=const NKON | =i.=mul | BV | =x.=bound d2 | =i.=add
	compute NKON, NKON+1
	jump	found
  open: arrange t, SYM.VID.=l1
	compute l1, t
	check	n = 2
	jyes	open2
	arrange SIG, =i
	call	gather
	arrange ICODE, CODE | =i.=load l1 | =x.=check
	jump	found
 open2: arrange t, SYM.VID.=l2
	compute l2, t
	arrange WANT, =i
	call	conv
	call	mat
	call	popB
	call	conv
	call	mat
	call	popA
	arrange t, KON.NKON
	compute n, 1
	publish t:, n
	arrange ICODE, AV | =i.=load l1 | =x.=check | =i.=load l2 | =i.=const NKON | =i.=add | =i.=mul | BV | =i.=load l2 | =x.=check | =i.=add
	compute NKON, NKON+1
 found: call	symplace
	arrange PLACE, PLACE | ICODE | =p.=index PTYPE
	exit
 count: gboops	'gBASIC: wrong number of subscripts'
end calminstruction

calminstruction placeval		; PLACE, PTYPE -> operand AT, AV
	compute AC, 0
	arrange AT, =r
	arrange AV, PLACE
	check	PTYPE >= 16
	jyes	done
	compute AV, PTYPE
	call	codetype
	arrange AT, VT
	arrange AV, PLACE | VT.=get
	match	=b, AT
	jno	done
	arrange AT, =i
  done:
end calminstruction

; TOK is a point: PLACE, PTYPE of a record -> the same of a field, and the next ones
calminstruction fields
	local	a
  each: match	., TOK
	jno	done
	check	PTYPE >= 16
	jno	norec
	call	next
	check	KIND = K_ID
	jno	noname
	compute AV, PTYPE - 16
	arrange a, FLDN.AV.TOK?
	check	definite a
	jno	nofield
	compute AV, a
	arrange PLACE, PLACE | =p.=field AV
	arrange a, FLD.AV.=code
	compute PTYPE, a
	call	next
	jump	each
 norec: gboops	'gBASIC: only a record has fields'
noname: gboops	'gBASIC: name of a field expected after "."'
nofield:
	arrange a, TOK
	stringify a
	gboops	'gBASIC: the record has no field "' bappend a bappend '"'
  done:
end calminstruction

calminstruction fielded 		; fields of the top operand
	match	=., TOK
	jno	done
	arrange PLACE, EP
	compute PTYPE, ER
	call	fields
	call	popA
	call	placeval
	call	pushA
	call	setplace
  done:
end calminstruction

; user procedure call, NARGS operands, NAME -> CODE, VT (empty for a SUB)
; FWD attributes are constants, so a procedure may be used before it is defined.
; The signature has 32 bits per parameter: code of the type, flags in the topmost byte
; (1 by reference, 2 and 4 array of one or two dimensions).
calminstruction usercall
	local	a, id, n, s, i, t, c, g, r, code, l
	arrange a, FWD.NAME?.=id
	check	defined a
	jno	none
	compute id, a
	arrange a, FWD.NAME?.=argc
	compute n, a
	arrange a, FWD.NAME?.=sig
	compute s, a
	arrange a, FWD.NAME?.=ret
	compute t, a
	check	n = NARGS
	jno	count
	arrange code,
	compute i, n
   arg: check	i > 0
	jno	go
	compute i, i-1
	compute c, (s shr (32*i)) and 0FFFFFFh
	compute g, (s shr (32*i+24)) and 0FFh
	check	g = 0
	jno	ref
 value: compute AV, c
	call	codetype
	arrange WANT, VT
	call	conv
	call	mat
	call	popA
	arrange r, AV
	jump	have
   ref: check	g > 1
	jyes	array
	call	popA
	match	, AP
	jyes	temp
	match	=a, AT
	jyes	noarr
	check	AR = c
	jno	other
	arrange r, AP
	jump	have
  temp: ; not a variable: the procedure gets a temporary one
	check	c < 5
	jno	other
	call	pushA
	compute AV, c
	call	codetype
	arrange WANT, VT
	call	conv
	call	mat
	call	popA
	arrange r, AV
	arrange VT, WANT
	compute VREC, 0
	call	hidden
	arrange r, r | VT.=store VID | =p.=addr VID
	jump	have
 array: call	popA
	match	=a, AT
	jno	notarr
	compute VID, AV
	arrange a, SYM.VID.=dims
	check	a = g shr 1
	jno	other
	arrange a, SYM.VID.=code
	check	a = c
	jno	other
	call	symplace
	arrange r, PLACE
	compute l, 0
 limit: compute l, l+1
	arrange a, SYM.VID.=open
	check	a
	jyes	open
	arrange a, SYM.VID.=d#l
	compute AV, a
	arrange a, KON.NKON
	publish a:, AV
	arrange r, r | =i.=const NKON
	compute NKON, NKON+1
	jump	lnext
  open: arrange a, SYM.VID.=l#l
	compute AV, a
	arrange r, r | =i.=load AV
 lnext: check	l < g shr 1
	jyes	limit
  have: match	, code
	jyes	first
	arrange code, r | code
	jump	arg
 first: arrange code, r
	jump	arg
    go: arrange CODE, code
	match	, CODE
	jyes	bare
	arrange CODE, CODE | =x.=call id
	jump	ret
  bare: arrange CODE, =x.=call id
   ret: arrange VT,
	check	t = 0
	jyes	done
	compute AV, t
	call	codetype
  done: exit
 count: gboops	'gBASIC: wrong number of arguments'
 noarr: gboops	'gBASIC: a variable is expected here, not an array'
notarr: gboops	'gBASIC: an array is expected here'
 other: gboops	'gBASIC: the argument has another type than the parameter'
  none: ; perhaps just not seen yet, in the first pass: the line has to go on, or blocks
	; would stay open and the definition could never be reached
	arrange s, NAME
	stringify s
	err	'gBASIC: "' bappend s bappend '" is neither an array, a function nor a SUB'
  lose: check	NARGS
	jno	lost
	call	popA
	compute NARGS, NARGS-1
	jump	lose
  lost: arrange CODE, =x.=nop
	call	nametype
end calminstruction

calminstruction arrayref		; operand for the whole array VID
	compute AC, 0
	arrange AT, =a
	compute AV, VID
	call	pushA
end calminstruction

; a closing bracket was read: finish the construct of the marker in OPS
calminstruction finish_call
	local	k, r, o, t, a
	arrange t, MARK
	match	=call =fn r, t
	jyes	builtin
	match	=call =arr VID, t
	jyes	array
	match	=call =user r, t
	arrange NAME, r
	call	usercall
	match	, VT
	jyes	sub
	compute AC, 0
	arrange AT, VT
	arrange AV, CODE
	call	pushA
	exit
   sub: compute AC, 1
	compute AV, 0
	arrange AT, =i
	call	pushA
	gboops	'gBASIC: a SUB has no value'

 array: compute VID, VID
	check	NARGS
	jyes	index
	call	arrayref
	exit
 index: call	element
	call	placeval
	call	direct
	check	FOUND
	jno	byplace
	call	symtype
	arrange AT, VT
	arrange AV, ICODE | VT.=aload VID
byplace:
	call	pushA
	call	setplace
	call	fielded
	exit

builtin:
	match	=UBOUND?, r
	jyes	ubound
	match	=LBOUND?, r
	jyes	lbound
	arrange t, FN.r?
	transform t
	match	SIG : k : o, t
	match	=custom, SIG
	jno	usual
	arrange t, FNX.r?
	assemble t
	exit
 usual: match	=none, SIG
	jno	args
	arrange SIG,
  args: match	=MID$?, r
	jno	opt
	check	NARGS = 2
	jno	gath
	compute AC, 1
	arrange AT, =i
	compute AV, 7FFFFFFFh
	call	pushA
	compute NARGS, 3
	jump	gath
   opt: check	NARGS = 1
	jno	gath
	match	=n, SIG
	jyes	kept
	match	=m, SIG
	jyes	math
	match	=q, SIG
	jyes	whole
	match	=v, SIG
	jno	gath
	; SGN: an integer, or a double
	arrange SIG, =i
	match	=i, ET
	jyes	signed
	arrange SIG, =d
signed: match	=v.r, o
	arrange o, SIG.r
	jump	gath
	; INT and FIX of an integer are the integer
 whole: match	=i, ET
	jno	math
	arrange SIG, =i
	arrange k, =i
	arrange o, =x.=nop
	jump	gath
	; computed as a double, the result has the type of the argument
  math: arrange SIG, =d
	arrange k, =d
	arrange RTYPE, ET
	match	=i, RTYPE
	jno	mtype
	arrange RTYPE, DEFFLT
 mtype: match	=f, RTYPE
	jno	gath
	arrange k, =f
	arrange o, o | =x.=d2f
	jump	gath
	; numeric type of the argument is kept: ABS STR$
  kept: arrange SIG, ET
	match	=s, SIG
	jno	gath
	arrange SIG, =i
  gath: match	=r, k
	jno	typed
	arrange k, DEFFLT
	match	=r.r, o
	arrange o, DEFFLT.r
 typed: match	=n, k
	jno	kind
	arrange k, SIG
  kind: match	=n.r, o
	jno	run
	arrange o, SIG.r
   run: call	gather
	match	, CODE
	jyes	bare
	arrange AV, CODE | o
	jump	push
  bare: arrange AV, o
  push: compute AC, 0
	arrange AT, k
	call	pushA
	exit

	; UBOUND(array [, dimension])
ubound: compute o, 1
	check	NARGS = 2
	jno	oneof
	call	popA
	check	AC
	jno	baddim
	check	AV = 1 | AV = 2
	jno	baddim
	compute o, AV
	jump	which
 oneof: check	NARGS = 1
	jno	baddim
 which: call	popA
	match	=a, AT
	jno	noarray
	compute VID, AV
	arrange a, SYM.VID.=dims
	check	a >= o
	jno	baddim
	arrange a, SYM.VID.=open
	check	a
	jyes	limit
	arrange a, SYM.VID.=d#o
	compute AV, a
	compute AC, 1
	arrange AT, =i
	call	pushA
	exit
 limit: arrange a, SYM.VID.=l#o
	compute o, a
	compute AC, 0
	arrange AT, =i
	arrange AV, =i.=load o
	call	pushA
	exit
lbound: compute o, NARGS
	call	popA
	check	o = 2
	jno	zero
	call	popA
  zero: compute AC, 1
	compute AV, 0
	arrange AT, =i
	call	pushA
	exit
noarray:
	call	dummy
	gboops	'gBASIC: name of an array expected'
baddim: call	dummy
	gboops	'gBASIC: the array does not have this dimension'
end calminstruction

; does TOK, a floating point number, have more than seven significant digits? -> AC
calminstruction digits
	local	s, i, n, c, k
	arrange s, TOK
	stringify s
	compute n, lengthof s
	compute i, 0
	compute k, 0
  scan: check	i < n
	jno	done
	compute c, (s shr (8*i)) and 0FFh
	compute i, i+1
	check	c = 'e' | c = 'E'
	jyes	done
	check	c >= '0' & c <= '9'
	jno	scan
	check	k > 0 | c <> '0'
	jno	scan
	compute k, k+1
	jump	scan
  done: check	k > 7
	compute AC, 0
	jno	few
	compute AC, 1
   few:
end calminstruction

; parse one expression from the token stream, leaves one operand on the stack
calminstruction expr
	local	a, n, depth, t
	arrange MARK, =base
	call	pushmark
	compute depth, 0

operand:
	check	KIND = K_NUM
	jyes	number
	check	KIND = K_STR
	jyes	string
	check	KIND = K_ID
	jyes	ident
	match	-, TOK
	jyes	neg
	match	+, TOK
	jyes	plus
	match	(, TOK
	jyes	open
	match	), TOK
	jyes	empty
	match	=,, TOK
	jyes	pair
	check	KIND = K_EOL
	jyes	missing
	arrange t, TOK
	stringify t
	gboops	'gBASIC: operand expected, found "' bappend t bappend '"'
missing:
	gboops	'gBASIC: operand expected'
  pair: arrange t, OPS			; a(,) names an array of two dimensions
	match	=call =arr a, t
	jno	missing
	check	ARGC = 0
	jno	missing
	call	next
	match	), TOK
	jyes	empty
	jump	missing
  plus: call	next
	jump	operand
   neg: arrange t, =neg
	compute n, 9
	jump	prefix
   not_:arrange t, =not
	compute n, 3
prefix: take	OPP, n
	take	OPS, t
	call	next
	jump	operand
  open: arrange MARK, =paren
	call	pushmark
	compute depth, depth+1
	call	next
	jump	operand
 empty: arrange t, OPS
	match	=call a, t
	jno	missing
	check	ARGC = 0
	jno	missing
	jump	close_call

number: compute AV, TOK
	check	AV eqtype 1.0
	jno	whole
	arrange AT, DEFFLT
	match	=d, AT
	jyes	have
	check	AV < 1 shl 128 & (AV = 0 | AV > 1.0 shl (-149))
	jno	wide
	call	digits
	check	AC
	jno	have
  wide: arrange AT, =d
	jump	have
 whole: compute AC, 1
	arrange AT, =f
	check	AV > 7FFFFFFFh & AV <= 0FFFFFFFFh
	jyes	high
	check	AV > 0FFFFFFFFh
	jyes	big
	arrange AT, =i
	jump	have
  high: ; $FFFFFFFF is the 32-bit pattern, 4294967295 is a number
	arrange t, TOK
	stringify t
	arrange a, AV
	stringify a
	check	t = a & lengthof t = lengthof a
	jyes	big
	compute AV, AV - 1 shl 32
	arrange AT, =i
	jump	have
   big: compute AV, float AV
	arrange AT, =d
  have: compute AC, 1
	match	=i, AT
	jyes	exact
	call	round53
	check	AV > -1 shl 1024 & AV < 1 shl 1024
	jyes	exact
	gboops	'gBASIC: number is too large'
 exact: call	pushA
	call	next
	jump	operator

string: compute AC, 1
	arrange AT, =s
	compute AV, TOK
	call	pushA
	call	next
	jump	operator

ident:	match	=NOT?, TOK
	jyes	not_
	arrange NAME, TOK
	call	findcon
	check	FOUND
	jyes	const
	arrange a, FN.NAME?
	transform a
	jyes	func
	call	next
	match	(, TOK
	jyes	applied
	; a function without arguments may be called without brackets, except that
	; inside its own body the name is the result variable
	call	findvar
	check	FOUND
	jyes	scalar
	arrange a, FWD.NAME?.=id
	check	defined a
	jyes	call0
	call	getvar
scalar: arrange a, SYM.VID.=dims
	check	a
	jyes	array
	call	symplace
	call	symtype
	compute AC, 0
	arrange AT, VT
	arrange AV, VT.=load VID
	match	=b, AT
	jyes	stored
	match	=p, AT
	jyes	stored
	match	=r, AT
	jno	plain
stored: call	placeval
 plain: call	pushA
	call	setplace
	call	fielded
	jump	operator
 array: call	arrayref
	jump	operator
 call0: arrange MARK, =call =user NAME
	compute NARGS, 0
	call	finish_call
	jump	operator
 const: compute AC, 1
	call	pushA
	call	next
	jump	operator
  func: call	next
	match	(, TOK
	jyes	fnargs
	match	=none : t, a
	jno	fnneed
	arrange MARK, =call =fn NAME
	compute NARGS, 0
	call	finish_call
	jump	operator
fnneed: gboops	'gBASIC: "(" expected after function name'
fnargs: arrange MARK, =call =fn NAME
	jump	enter
applied:
	call	findvar
	check	FOUND
	jno	user
	arrange a, SYM.VID.=dims
	check	a
	jno	bare
	arrange MARK, =call =arr VID
	jump	enter
  bare: call	own
	check	FOUND
	jyes	user
	compute WHAT, 'a variable'
	call	misnamed
	call	fail, EMSG
	exit
  user: arrange MARK, =call =user NAME
 enter: call	pushmark
	compute n, 0
	take	ARGC, n
	compute depth, depth+1
	call	next
	jump	operand

operator:
	check	KIND = K_ID
	jyes	named
	check	KIND = K_OP
	jno	finish
	match	+, TOK
	jyes	b_add
	match	-, TOK
	jyes	b_sub
	match	*, TOK
	jyes	b_mul
	match	/, TOK
	jyes	b_div
	match	\, TOK
	jyes	b_idiv
	match	**, TOK
	jyes	b_pow
	match	==, TOK
	jyes	b_eq
	match	=<>, TOK
	jyes	b_ne
	match	=<==, TOK
	jyes	b_le
	match	>==, TOK
	jyes	b_ge
	match	=<, TOK
	jyes	b_lt
	match	>, TOK
	jyes	b_gt
	match	), TOK
	jyes	close
	match	=,, TOK
	jyes	comma
	jump	finish
  named: match	=AND?, TOK
	jyes	b_and
	match	=OR?, TOK
	jyes	b_or
	match	=XOR?, TOK
	jyes	b_xor
	match	=MOD?, TOK
	jyes	b_mod
	match	=^, TOK
	jyes	b_pow
	jump	finish
 b_or:	arrange t, =or
	compute PREC, 1
	jump	infix
 b_xor: arrange t, =xor
	compute PREC, 1
	jump	infix
 b_and: arrange t, =and
	compute PREC, 2
	jump	infix
 b_eq:	arrange t, =eq
	jump	rel
 b_ne:	arrange t, =ne
	jump	rel
 b_lt:	arrange t, =lt
	jump	rel
 b_le:	arrange t, =le
	jump	rel
 b_gt:	arrange t, =gt
	jump	rel
 b_ge:	arrange t, =ge
   rel: compute PREC, 4
	jump	infix
 b_add: arrange t, =add
	compute PREC, 5
	jump	infix
 b_sub: arrange t, =sub
	compute PREC, 5
	jump	infix
 b_mod: arrange t, =mod
	compute PREC, 6
	jump	infix
 b_idiv:arrange t, =idiv
	compute PREC, 7
	jump	infix
 b_mul: arrange t, =mul
	compute PREC, 8
	jump	infix
 b_div: arrange t, =div
	compute PREC, 8
	jump	infix
 b_pow: arrange t, =pow
	compute PREC, 10
 infix: call	reduce
	take	OPP, PREC
	take	OPS, t
	call	next
	jump	operand

 close: check	depth
	jno	finish
	compute PREC, 0
	call	reduce
	arrange t, OPS
	match	=paren, t
	jyes	unparen
	compute ARGC, ARGC+1
close_call:
	take	, MARK
	take	MARK, OPS
	take	, OPP
	take	, NARGS
	take	NARGS, ARGC
	compute depth, depth-1
	call	next
	call	finish_call
	jump	operator
unparen:
	call	popmark
	compute depth, depth-1
	call	next
	; in brackets a variable is a value, and goes by value
	arrange t, ET
	match	=r, t
	jyes	operator
	match	=a, t
	jyes	operator
	call	popA
	call	pushA
	jump	operator

 comma: check	depth
	jno	finish
	compute PREC, 0
	call	reduce
	arrange t, OPS
	match	=call a, t
	jno	unbal
	compute ARGC, ARGC+1
	call	next
	jump	operand

finish: check	depth
	jyes	unbal
	compute PREC, 0
	call	reduce
	call	popmark
	exit
 unbal: gboops	'gBASIC: unbalanced parentheses'
end calminstruction

; drop anything a failed line has left behind
calminstruction reset
   l1:	take	, EC
	jyes	l1
   l2:	take	, ET
	jyes	l2
   l3:	take	, EV
	jyes	l3
   l4:	take	, OPS
	jyes	l4
   l5:	take	, OPP
	jyes	l5
   l6:	take	, ARGC
	jyes	l6
   l7:	take	, EP
	jyes	l7
   l8:	take	, ER
	jyes	l8
end calminstruction

; record the IR operations in CODE
calminstruction putcode
	local	rest
  loop: match	BUF | rest, CODE
	jyes	one
	match	, CODE
	jyes	done
	arrange BUF, CODE
	call	put
	arrange CODE,
  done: exit
   one: arrange CODE, rest
	call	put
	jump	loop
end calminstruction

; top operand -> recorded code, its type in VT
calminstruction flush
	call	mat
	call	popA
	arrange VT, AT
	arrange CODE, AV
	call	putcode
end calminstruction

; expression of any type / converted to WANT, recorded
calminstruction expr_any
	call	expr
	call	flush
end calminstruction

calminstruction expr_as t
	arrange WTYPE, t
	call	expr
	arrange WANT, WTYPE
	call	conv
	call	flush
end calminstruction


calminstruction expr_int
	call	expr_as, TY_I
end calminstruction

; ---- builtin functions ---------------------------------------------------------
;	define fn.NAME? parameters : result : operation
;	n = any numeric type, kept; n.op = operation on that type
;	m = floating point of the argument's type, computed as a double; q = the same, but an
;	integer stays as it is; v = integer or double; r = the default floating point type

define fn.ABS?	 n : n : n.abs
define fn.STR$?  n : s : n.str
define fn.SGN?	 v : i : v.sgn
define fn.INT?	 q : d : d.int
define fn.FIX?	 q : d : d.fix
define fn.ATN?	 m : d : d.atn
define fn.COS?	 m : d : d.cos
define fn.EXP?	 m : d : d.exp
define fn.LOG?	 m : d : d.log
define fn.SIN?	 m : d : d.sin
define fn.SQR?	 m : d : d.sqr
define fn.TAN?	 m : d : d.tan
define fn.RND?	 none : r : r.rnd
define fn.TIMER? none : d : x.timer
define fn.CINT?  i : i : x.nop
define fn.CSNG?  f : f : x.nop
define fn.CDBL?  d : d : x.nop
define fn.UBOUND? n : i : x.nop
define fn.LBOUND? n : i : x.nop
define fn.LEN?	 s : i : s.len
define fn.ASC?	 s : i : s.asc
define fn.VAL?	 s : d : s.val
define fn.CHR$?  i : s : i.chr
define fn.LEFT$? s i : s : s.left
define fn.RIGHT$? s i : s : s.right
define fn.MID$?  s i i : s : s.mid
define fn.INSTR? s s : i : s.instr
define fn.UCASE$? s : s : s.ucase
define fn.LCASE$? s : s : s.lcase

; ---- assignment targets ----------------------------------------------------------
; current token is the name -> LVT (type of the value) and
;	LVKIND 0: variable LVID   1: element of LVID, subscript code in LVCODE
;	       2: anything else, its address in LVCODE, type LVPT

?LVID = 0
define LVT
define LVCODE
?LVKIND = 0
?LVPT = 0
define LVPLACE

calminstruction lvalue
	local	a, n
	check	KIND = K_ID
	jno	none
	arrange NAME, TOK
	call	findcon
	check	FOUND
	jyes	const
	call	next
	arrange LVCODE,
	match	(, TOK
	jyes	array
	call	getvar
	arrange a, SYM.VID.=dims
	check	a
	jyes	bare
	call	symplace
	compute LVID, VID
	compute LVKIND, 0
	arrange LVT, VT
	match	=b, LVT
	jyes	stored
	match	=p, LVT
	jyes	stored
	match	=r, LVT
	jyes	stored
	match	=., TOK
	jyes	stored
	compute LVPT, PTYPE
	arrange LVPLACE, PLACE
	exit
 array: call	findvar
	check	FOUND
	jno	undim
	arrange a, SYM.VID.=dims
	check	a
	jno	undim
	compute LVID, VID
	call	next
	compute n, 0
 index: call	expr
	compute n, n+1
	match	=,, TOK
	jno	close
	call	next
	jump	index
 close: call	need_rparen
	compute NARGS, n
	compute VID, LVID
	call	element
	call	direct
	check	FOUND
	jno	stored
	compute LVKIND, 1
	compute LVPT, PTYPE
	arrange LVPLACE, PLACE
	arrange LVCODE, ICODE
	call	symtype
	arrange LVT, VT
	exit
stored: call	fields
	compute LVKIND, 2
	arrange LVCODE, PLACE
	arrange LVPLACE, PLACE
	compute LVPT, PTYPE
	compute AV, PTYPE
	call	codetype
	arrange LVT, VT
	match	=b, LVT
	jno	done
	arrange LVT, =i
  done: exit
  none: gboops	'gBASIC: variable expected'
 const: arrange a, CON.SCOPE.NAME?
	check	definite a
	jyes	fixed
	gboops	'gBASIC: a CONST cannot be changed (DIM gives the procedure a variable of that name)'
 fixed: gboops	'gBASIC: a CONST cannot be changed'
 undim: gboops	'gBASIC: array was not dimensioned (DIM)'
  bare: gboops	'gBASIC: array used without subscript'
end calminstruction

; record the subscript or address, then (the caller records a value), then the store
calminstruction lvindex
	arrange CODE, LVCODE
	call	putcode
end calminstruction

calminstruction lvstore
	match	=r, LVT
	jyes	record
	check	LVKIND = 1
	jyes	elem
	check	LVKIND = 2
	jyes	addr
	gbir	LVT.=store LVID
	exit
  elem: gbir	LVT.=astore LVID
	exit
  addr: check	LVPT = 5
	jyes	narrow
	gbir	LVT.=put
	exit
  narrow: gbir	=b.=put
	exit
record: gboops	'gBASIC: a record has no value of its own, name a field'
end calminstruction

; ---- statements --------------------------------------------------------------------
; A handler starts with the token after its keyword and stops at the first one it
; does not own. Open blocks are frames on BLK: a kind followed by numeric ids.

define BLK
define FRAME
?STARTED = 0				; statement may follow without ":"

calminstruction top			; FRAME = innermost open block
	local	f
	take	, FRAME
	take	FRAME, BLK
	jno	none
	arrange f, FRAME
	take	BLK, f
	exit
  none: arrange FRAME, =none
end calminstruction

calminstruction drop
	take	, BLK
end calminstruction

calminstruction jumpto			; unconditional, to label LID
	gbir	=x.=jump LID
end calminstruction

calminstruction place			; label LID here
	gbir	=x.=label LID
end calminstruction

; locals are shared by the levels of a recursion: what has to survive goes to RSTK
define RSTK
; copy the record of type PTYPE at the address in symbol CFROM to the one in CTO
?CFROM = 0
?CTO = 0
define PATH
calminstruction copyrec:
	local	a, n, i, c, p, t
	arrange p, PATH
	compute t, PTYPE
	compute a, t - 16
	arrange i, TYP.a.=first
	compute i, i
	arrange n, TYP.a.=count
	compute n, i + n
  each: check	i < n
	jno	done
	arrange a, FLD.i.=code
	compute c, a
	arrange PATH, p | =p.=field i
	check	c >= 16
	jyes	nested
	compute AV, c
	call	codetype
	arrange CODE, =p.=load CTO PATH | =p.=load CFROM PATH | VT.=get | VT.=put
	call	putcode
	jump	step
nested: compute PTYPE, c
	take	RSTK, i
	take	RSTK, n
	take	RSTK, t
	take	RSTK, p
	call	copyrec
	take	, p
	take	p, RSTK
	take	, t
	take	t, RSTK
	take	, n
	take	n, RSTK
	take	, i
	take	i, RSTK
  step: compute i, i+1
	jump	each
  done: arrange PATH, p
	compute PTYPE, t
end calminstruction

calminstruction address_of		; an address on top of the IR stack -> hidden symbol VID
	arrange VT, =p
	compute VREC, 0
	call	hidden
	gbir	=p.=store VID
end calminstruction

calminstruction assign
	local	t
	call	lvalue
	call	need_eq
	match	=r, LVT
	jyes	record
	call	lvindex
	call	expr
	arrange WANT, LVT
	call	conv
	call	flush
	call	lvstore
	exit
record: compute t, LVPT
	call	lvindex
	call	address_of
	compute CTO, VID
	call	expr
	call	popA
	match	=r, AT
	jno	no
	check	AR = t
	jno	no
	arrange CODE, AV
	call	putcode
	call	address_of
	compute CFROM, VID
	arrange PATH,
	compute PTYPE, t
	call	copyrec
	exit
    no: gboops	'gBASIC: a record of the same type expected'
end calminstruction

calminstruction stmt.LET?
	call	assign
end calminstruction

calminstruction stmt.REM?
	arrange TEXT,
	call	next
end calminstruction

calminstruction stmt.PRINT?
	local	nl
	compute nl, 1
  loop: check	KIND = K_EOL
	jyes	done
	match	:, TOK
	jyes	done
	match	=ELSE?, TOK
	jyes	done
	compute nl, 1
	call	expr
	call	flush
	gbir	VT.=print
	match	=,, TOK
	jno	done
	compute nl, 0
	call	next
	jump	loop
  done: check	nl
	jno	quiet
	gbir	=x.=nl
 quiet:
end calminstruction

calminstruction stmt.INPUT?
	local	a
	check	KIND = K_STR
	jno	vars
	call	expr
	call	flush
	gbir	=s.=print
	match	=,, TOK
	jno	comma
	call	next
  vars: call	lvalue
	call	lvindex
	match	=f, LVT
	jyes	single
	gbir	LVT.=input
	jump	fill
single: gbir	=d.=input
	gbir	=x.=d2f
  fill: call	lvstore
	match	=,, TOK
	jno	done
	call	next
	jump	vars
 comma: gboops	'gBASIC: "," expected after the prompt'
  done:
end calminstruction

calminstruction stmt.SWAP?
	local	a, t, k, p, c, u
	call	lvalue
	compute a, LVID
	compute k, LVKIND
	compute c, LVPT
	arrange p, LVPLACE
	arrange t, LVT
	match	=,, TOK
	jno	no
	call	next
	call	lvalue
	check	c = LVPT & c < 16
	jno	no
	check	k = 0 & LVKIND = 0
	jno	places
	gbir	t.=load a
	gbir	t.=load LVID
	gbir	t.=store a
	gbir	t.=store LVID
	exit
places: arrange CODE, p
	call	putcode
	call	address_of
	compute a, VID
	arrange CODE, LVPLACE
	call	putcode
	call	address_of
	compute k, VID
	arrange u, t
	check	c = 5
	jno	value
	arrange u, =b
 value: gbir	=p.=load a
	gbir	u.=get
	arrange VT, t
	call	hidden
	gbir	t.=store VID
	gbir	=p.=load a
	gbir	=p.=load k
	gbir	u.=get
	gbir	u.=put
	gbir	=p.=load k
	gbir	t.=load VID
	gbir	u.=put
	exit
    no: gboops	'gBASIC: SWAP needs two variables of the same type'
end calminstruction

calminstruction stmt.CONST?
	local	a
 again: check	KIND = K_ID
	jno	no
	arrange NAME, TOK
	call	checkname
	call	declare
	call	next
	call	need_eq
	take	NMSTK, NAME
	call	expr
	take	, NAME
	take	NAME, NMSTK
	call	popA
	check	AC
	jno	notconst
	arrange a, CON.SCOPE.NAME?
	publish a, AV
	arrange a, CON.SCOPE.NAME?.=type
	publish a, AT
	match	=,, TOK
	jno	done
	call	next
	jump	again
    no: gboops	'gBASIC: name expected after CONST'
notconst:
	gboops	'gBASIC: CONST needs a constant expression'
  done:
end calminstruction

; AS INTEGER | SINGLE | DOUBLE | BYTE | STRING | record -> VT, VREC
calminstruction astype
	local	a
	match	=AS?, TOK
	jno	done
	call	next
	compute VREC, 0
	arrange VT, =i
	match	=INTEGER?, TOK
	jyes	ok
	arrange VT, =f
	match	=SINGLE?, TOK
	jyes	ok
	arrange VT, =d
	match	=DOUBLE?, TOK
	jyes	ok
	arrange VT, =b
	match	=BYTE?, TOK
	jyes	ok
	arrange VT, =s
	match	=STRING?, TOK
	jyes	ok
	check	KIND = K_ID
	jno	no
	arrange a, TYPN.TOK?
	check	definite a
	jno	no
	arrange VT, =r
	compute VREC, a
	jump	ok
    no: gboops	'gBASIC: INTEGER, SINGLE, DOUBLE, BYTE, STRING or a TYPE expected after AS'
    ok: call	next
  done:
end calminstruction

; --- TYPE name / field AS type, ... / END TYPE

calminstruction stmt.TYPE?
	local	a, v
	check	SCOPE
	jyes	inproc
	check	KIND = K_ID
	jno	no
	arrange NAME, TOK
	call	checkname
	arrange a, TYPN.NAME?
	check	definite a
	jyes	dup
	compute NTYP, NTYP+1
	publish a, NTYP
	compute INTYPE, NTYP
	arrange a, TYP.NTYP.=name
	publish a, NAME
	arrange a, TYP.NTYP.=first
	publish a, NFLD
	compute v, 0
	arrange a, TYP.NTYP.=count
	publish a, v
	call	next
	exit
    no: gboops	'gBASIC: name expected after TYPE'
   dup: gboops	'gBASIC: this TYPE is already defined'
inproc: gboops	'gBASIC: TYPE belongs at module level'
end calminstruction

calminstruction typefields		; a line inside TYPE
	local	a, n
	match	=END?, TOK
	jno	each
	match	=TYPE? n?, TEXT
	jno	each
	call	next
	call	next
	arrange a, TYP.INTYPE.=count
	compute n, a
	compute INTYPE, 0
	check	n
	jyes	done
	gboops	'gBASIC: a TYPE needs at least one field'
  each: check	KIND = K_ID
	jno	no
	arrange NAME, TOK
	arrange a, FLDN.INTYPE.NAME?
	check	definite a
	jyes	dup
	call	nametype
	call	next
	call	astype
	check	VREC = INTYPE
	jyes	self
	arrange a, FLDN.INTYPE.NAME?
	publish a, NFLD
	arrange a, FLD.NFLD.=name
	publish a, NAME
	arrange a, FLD.NFLD.=owner
	publish a, INTYPE
	call	typecode
	arrange a, FLD.NFLD.=code
	publish a, AV
	compute NFLD, NFLD+1
	arrange a, TYP.INTYPE.=count
	compute n, a + 1
	publish a, n
	match	=,, TOK
	jno	done
	call	next
	jump	each
    no: gboops	'gBASIC: name of a field or END TYPE expected'
   dup: gboops	'gBASIC: the field is already defined'
  self: gboops	'gBASIC: a record cannot contain itself'
  done:
end calminstruction

calminstruction dimsize 		; constant subscript bound -> AV
	call	expr
	call	popA
	check	AC
	jno	no
	check	AV eqtype 1
	jno	no
	check	AV >= 0 & AV < 1 shl 24
	jyes	done
    no: compute AV, 0
	gboops	'gBASIC: array bound must be a non-negative integer constant'
  done:
end calminstruction

calminstruction stmt.DIM?
	local	shared, a, n, d1, d2, cnt, v
	compute shared, 0
	match	=SHARED?, TOK
	jno	each
	check	SCOPE
	jyes	inproc
	compute shared, 1
	call	next
  each: check	KIND = K_ID
	jno	no
	arrange NAME, TOK
	call	checkname
	call	declare
	call	nametype
	call	next
	compute n, 0
	match	(, TOK
	jno	typed
	take	NMSTK, NAME
	take	TYSTK, VT
	call	next
	call	dimsize
	compute d1, AV
	compute d2, 0
	compute n, 1
	match	=,, TOK
	jno	close
	call	next
	call	dimsize
	compute d2, AV
	compute n, 2
 close: take	, NAME
	take	NAME, NMSTK
	take	, VT
	take	VT, TYSTK
	call	need_rparen
 typed: compute VREC, 0
	call	astype
	call	newsym
	check	n
	jno	plain
	compute cnt, (d1+1)*(d2+1)
	check	n = 2
	jyes	sized
	compute cnt, d1+1
 sized: arrange a, SYM.VID.=array
	publish a, cnt
	arrange a, SYM.VID.=dims
	publish a, n
	arrange a, SYM.VID.=d1
	publish a, d1
	arrange a, SYM.VID.=d2
	publish a, d2
	check	SCOPE
	jno	share
	jump	comma
 plain: check	shared
	jno	comma
 share: arrange a, VAR.=shared.NAME?
	publish a, VID
 comma: match	=,, TOK
	jno	done
	call	next
	jump	each
    no: gboops	'gBASIC: name expected after DIM'
inproc: gboops	'gBASIC: DIM SHARED belongs at module level'
  done:
end calminstruction

calminstruction stmt.SHARED?		; in a procedure: use the module's variable
	local	a, v, s
	check	SCOPE
	jno	no
  each: check	KIND = K_ID
	jno	no
	arrange NAME, TOK
	compute s, SCOPE
	compute SCOPE, 0
	call	getvar
	compute SCOPE, s
	arrange a, VAR.SCOPE.NAME?
	check	definite a
	jno	new
	check	a = VID
	jyes	said
   new: call	declare
	publish a, VID
  said: call	next
	match	=,, TOK
	jno	done
	call	next
	jump	each
    no: gboops	'gBASIC: SHARED name[, name] belongs inside a procedure'
  done:
end calminstruction

calminstruction stmt.DEFINT?
	arrange DEFTYPE, =i
end calminstruction

calminstruction stmt.DEFSNG?
	arrange DEFTYPE, =f
	arrange DEFFLT, =f
end calminstruction

calminstruction stmt.DEFDBL?
	arrange DEFTYPE, =d
	arrange DEFFLT, =d
end calminstruction

; --- IF: frame  IF next end   (IF1 = single line)

calminstruction stmt.IF?
	local	n, e
	call	expr_int
	call	newlabel
	compute n, LID
	call	newlabel
	compute e, LID
	gbir	=x.=jz n
	match	=THEN?, TOK
	jyes	then
	match	=GOTO?, TOK
	jyes	line
	gboops	'gBASIC: THEN expected'
  then: call	next
	check	KIND = K_EOL
	jyes	block
  line: arrange FRAME, =IF1 n e
	take	BLK, FRAME
	compute STARTED, 1
	check	KIND = K_NUM
	jno	done
	call	need_label
	call	jumpto
	compute STARTED, 0
  done: exit
 block: arrange FRAME, =IF n e
	take	BLK, FRAME
end calminstruction

calminstruction else_part		; FRAME kind n e -> jump to end, place next
	local	k, n, e
	match	k n e, FRAME
	compute LID, +e
	call	jumpto
	compute LID, +n
	call	place
end calminstruction

calminstruction stmt.ELSE?
	local	n, e
	call	top
	match	=IF1 n e, FRAME
	jyes	single
	match	=IF n e, FRAME
	jno	no
	call	else_part
	call	drop
	arrange FRAME, =ELSE n e
	take	BLK, FRAME
	compute STARTED, 1
	exit
single: call	else_part
	call	drop
	arrange FRAME, =ELSE1 n e
	take	BLK, FRAME
	compute STARTED, 1
	check	KIND = K_NUM
	jno	done
	call	need_label
	call	jumpto
	compute STARTED, 0
  done: exit
    no: gboops	'gBASIC: ELSE without IF'
end calminstruction

calminstruction stmt.ELSEIF?
	local	n, e
	call	top
	match	=IF n e, FRAME
	jno	no
	call	else_part
	call	expr_int
	call	top
	match	=IF n e, FRAME
	call	newlabel
	compute n, LID
	gbir	=x.=jz n
	call	drop
	arrange FRAME, =IF n e
	take	BLK, FRAME
	match	=THEN?, TOK
	jno	then
	call	next
	exit
  then: gboops	'gBASIC: THEN expected'
    no: gboops	'gBASIC: ELSEIF without IF'
end calminstruction

calminstruction end_if			; FRAME on top is an IF of some kind
	local	n, e, k
	call	drop
	match	k n e, FRAME
	match	=ELSE, k
	jyes	fin
	match	=ELSE1, k
	jyes	fin
	compute LID, +n
	call	place
   fin: compute LID, +e
	call	place
end calminstruction

calminstruction close_if
	local	r
	call	top
	match	=IF r, FRAME
	jyes	ok
	match	=ELSE r, FRAME
	jyes	ok
	gboops	'gBASIC: END IF without IF'
    ok: call	end_if
end calminstruction

calminstruction stmt.ENDIF?
	call	close_if
end calminstruction

; --- WHILE top end

calminstruction stmt.WHILE?
	local	t, e
	call	newlabel
	compute t, LID
	call	place
	call	newlabel
	compute e, LID
	arrange FRAME, =WHILE t e
	take	BLK, FRAME
	call	expr_int
	gbir	=x.=jz e
end calminstruction

calminstruction stmt.WEND?
	local	t, e
	call	top
	match	=WHILE t e, FRAME
	jno	no
	call	drop
	gbir	=x.=jump t
	gbir	=x.=label e
	exit
    no: gboops	'gBASIC: WEND without WHILE'
end calminstruction

; --- DO top continue end

calminstruction stmt.DO?
	local	t, c, e
	call	newlabel
	compute t, LID
	call	place
	call	newlabel
	compute c, LID
	call	newlabel
	compute e, LID
	arrange FRAME, =DO t c e
	take	BLK, FRAME
	match	=WHILE?, TOK
	jyes	while
	match	=UNTIL?, TOK
	jno	done
	call	next
	call	expr_int
	gbir	=x.=jnz e
	exit
 while: call	next
	call	expr_int
	gbir	=x.=jz e
  done:
end calminstruction

calminstruction stmt.LOOP?
	local	t, c, e
	call	top
	match	=DO t c e, FRAME
	jno	no
	gbir	=x.=label c
	match	=WHILE?, TOK
	jyes	while
	match	=UNTIL?, TOK
	jyes	until
	gbir	=x.=jump t
	jump	fin
 while: call	next
	call	expr_int
	gbir	=x.=jnz t
	jump	fin
 until: call	next
	call	expr_int
	gbir	=x.=jz t
   fin: call	drop
	gbir	=x.=label e
	exit
    no: gboops	'gBASIC: LOOP without DO'
end calminstruction

; --- FOR type var limit top continue end sign step
;     sign: 0 = step is the symbol "step", 1/2 = constant >=0 / <0 with KON id

calminstruction hidden			; unnamed symbol of type VT -> VID
	arrange NAME,
	compute VREC, 0
	call	newsym
end calminstruction

calminstruction stmt.FOR?
	local	v, t, lim, stp, sgn, top, c, e, a, body, up
	check	KIND = K_ID
	jno	no
	call	lvalue
	check	LVKIND = 0
	jno	no
	match	=s, LVT
	jyes	no
	compute v, LVID
	arrange t, LVT
	call	need_eq
	call	expr_as, t
	; the start value stays on the stack until limit and step are known, so
	; FOR i = a TO i evaluates all bounds with the old i
	match	=TO?, TOK
	jno	noto
	call	next
	call	expr_as, t
	arrange VT, t
	call	hidden
	compute lim, VID
	gbir	t.=store lim
	compute sgn, 1
	match	=STEP?, TOK
	jyes	step
	compute AC, 1
	arrange AT, t
	compute AV, 1
	match	=i, t
	jyes	known
	compute AV, 1.0
	jump	known
  step: call	next
	call	expr
	arrange WANT, t
	call	conv
	call	popA
	check	AC
	jyes	known
	call	pushA
	call	flush
	compute sgn, 0
	arrange VT, t
	call	hidden
	compute stp, VID
	gbir	t.=store stp
	jump	ready
 known: check	AV >= 0
	jyes	pos
	compute sgn, 2
   pos: call	newkon
	compute stp, NKON
	compute NKON, NKON+1
 ready: gbir	t.=store v
	call	newlabel
	compute top, LID
	call	newlabel
	compute c, LID
	call	newlabel
	compute e, LID
	gbir	=x.=label top
	check	sgn = 0
	jyes	both
	gbir	t.=load v
	gbir	t.=load lim
	check	sgn = 2
	jyes	down
	gbir	t.=le
	jump	test
  down: gbir	t.=ge
  test: gbir	=x.=jz e
	jump	open
	; run-time step: the sign selects the comparison
  both: call	newlabel
	compute up, LID
	call	newlabel
	compute body, LID
	arrange a, KON.NKON
	compute AV, 0
	match	=i, t
	jyes	zero
	compute AV, 0.0
  zero: publish a:, AV
	gbir	t.=load stp
	gbir	t.=const NKON
	compute NKON, NKON+1
	gbir	t.=ge
	gbir	=x.=jnz up
	gbir	t.=load v
	gbir	t.=load lim
	gbir	t.=ge
	gbir	=x.=jnz body
	gbir	=x.=jump e
	gbir	=x.=label up
	gbir	t.=load v
	gbir	t.=load lim
	gbir	t.=le
	gbir	=x.=jz e
	gbir	=x.=label body
  open: arrange FRAME, =FOR t v lim top c e sgn stp
	take	BLK, FRAME
	exit
    no: gboops	'gBASIC: FOR needs a simple numeric variable'
  noto: gboops	'gBASIC: TO expected'
end calminstruction

calminstruction stmt.NEXT?
	local	t, v, lim, top, c, e, sgn, stp
 again: call	top
	match	=FOR t v lim top c e sgn stp, FRAME
	jno	no
	check	KIND = K_ID
	jno	anon
	match	=ELSE?, TOK
	jyes	anon
	arrange NAME, TOK
	call	findvar
	check	FOUND
	jno	other
	check	VID = v
	jno	other
	call	next
  anon: gbir	=x.=label c
	gbir	t.=load v
	check	sgn = 0
	jyes	var
	gbir	t.=const stp
	jump	add
   var: gbir	t.=load stp
   add: gbir	t.=add
	gbir	t.=store v
	gbir	=x.=jump top
	gbir	=x.=label e
	call	drop
	match	=,, TOK
	jno	done
	call	next
	jump	again
    no: gboops	'gBASIC: NEXT without FOR'
 other: gboops	'gBASIC: NEXT variable does not match FOR'
  done:
end calminstruction

; --- SELECT type temp next end seen

calminstruction stmt.SELECT?
	local	n, e
	match	=CASE?, TOK
	jno	no
	call	next
	call	expr
	call	flush
	call	hidden
	gbir	VT.=store VID
	call	newlabel
	compute n, LID
	call	newlabel
	compute e, LID
	arrange FRAME, =SELECT VT VID n e 0
	take	BLK, FRAME
	exit
    no: gboops	'gBASIC: CASE expected after SELECT'
end calminstruction

; compare the selector with the next expression: OPR
calminstruction case_test
	local	t, v, n, e, s, o
	call	top
	match	=SELECT t v n e s, FRAME
	arrange o, OPR
	gbir	t.=load v
	call	expr_as, t
	gbir	t.o
end calminstruction

calminstruction stmt.CASE?
	local	t, v, n, e, s, body, miss
	call	top
	match	=SELECT t v n e s, FRAME
	jno	no
	check	s = 2
	jyes	late
	check	s = 1
	jno	first
	gbir	=x.=jump e
	gbir	=x.=label n
	call	newlabel
	compute n, LID
 first: compute s, 1
	match	=ELSE?, TOK
	jyes	else
	arrange FRAME, =SELECT t v n e s
	call	drop
	take	BLK, FRAME
	call	newlabel
	compute body, LID
  item: match	=IS?, TOK
	jyes	is
	arrange OPR, =eq
	; "a TO b" needs the first bound compared with >=, so look at what follows it
	call	top
	match	=SELECT t v n e s, FRAME
	call	expr
	match	=TO?, TOK
	jyes	range
	arrange WANT, t
	call	conv
	gbir	t.=load v
	call	flush
	gbir	t.=eq
	gbir	=x.=jnz body
	jump	more
 range: arrange WANT, t
	call	conv
	gbir	t.=load v
	call	flush
	gbir	t.=ge
	call	newlabel
	compute miss, LID
	gbir	=x.=jz miss
	call	next
	arrange OPR, =le
	call	case_test
	gbir	=x.=jnz body
	gbir	=x.=label miss
	jump	more
    is: call	next
	match	==, TOK
	jyes	i_eq
	match	=<>, TOK
	jyes	i_ne
	match	=<==, TOK
	jyes	i_le
	match	>==, TOK
	jyes	i_ge
	match	=<, TOK
	jyes	i_lt
	match	>, TOK
	jyes	i_gt
	gboops	'gBASIC: comparison expected after IS'
  i_eq: arrange OPR, =eq
	jump	rel
  i_ne: arrange OPR, =ne
	jump	rel
  i_le: arrange OPR, =le
	jump	rel
  i_ge: arrange OPR, =ge
	jump	rel
  i_lt: arrange OPR, =lt
	jump	rel
  i_gt: arrange OPR, =gt
   rel: call	next
	call	case_test
	gbir	=x.=jnz body
  more: match	=,, TOK
	jno	endlist
	call	next
	jump	item
endlist:
	call	top
	match	=SELECT t v n e s, FRAME
	gbir	=x.=jump n
	gbir	=x.=label body
	exit
  else: call	next
	arrange FRAME, =SELECT t v n e 2
	call	drop
	take	BLK, FRAME
	exit
    no: gboops	'gBASIC: CASE without SELECT'
  late: gboops	'gBASIC: CASE after CASE ELSE'
end calminstruction

calminstruction close_select
	local	t, v, n, e, s
	call	top
	match	=SELECT t v n e s, FRAME
	jno	no
	call	drop
	gbir	=x.=label n
	gbir	=x.=label e
	exit
    no: gboops	'gBASIC: END SELECT without SELECT'
end calminstruction

; --- jumps

calminstruction stmt.GOTO?
	call	need_label
	call	jumpto
end calminstruction

calminstruction stmt.GOSUB?
	call	need_label
	gbir	=x.=gosub LID
end calminstruction

calminstruction stmt.ON?
	local	v, n, skip, done, gosub
	call	expr_int
	arrange VT, =i
	call	hidden
	compute v, VID
	gbir	=i.=store v
	compute gosub, 0
	match	=GOTO?, TOK
	jyes	go
	compute gosub, 1
	match	=GOSUB?, TOK
	jno	no
    go: call	newlabel
	compute done, LID
	compute n, 0
  each: call	next
	compute n, n+1
	arrange VT, KON.NKON
	publish VT:, n
	call	newlabel
	compute skip, LID
	gbir	=i.=load v
	gbir	=i.=const NKON
	compute NKON, NKON+1
	gbir	=i.=eq
	gbir	=x.=jz skip
	call	need_label
	check	gosub
	jyes	sub
	call	jumpto
	jump	step
   sub: gbir	=x.=gosub LID
	gbir	=x.=jump done
  step: gbir	=x.=label skip
	match	=,, TOK
	jyes	each
	gbir	=x.=label done
	exit
    no: gboops	'gBASIC: GOTO or GOSUB expected'
end calminstruction

calminstruction stmt.STOP?
	gbir	=x.=end
end calminstruction

; EXIT / CONTINUE: search outwards for the loop, leaving the frames in place
calminstruction findloop		; LOOPK -> FRAME, its innermost frame (or empty)
	local	f, c, k, r, want
	arrange want, LOOPK
	stringify want
	arrange FRAME,
  down: take	, f
	take	f, BLK
	jno	up
	match	k r, f
	arrange c, f
	take	FSTK, c
	stringify k
	check	k = want
	jno	down
	arrange FRAME, f
    up: take	BLK, FSTK
	jyes	up
end calminstruction

calminstruction stmt.EXIT?
	local	a, b, c, d, e, f, g, h
	arrange LOOPK, =FOR
	match	=FOR?, TOK
	jyes	for
	arrange LOOPK, =DO
	match	=DO?, TOK
	jyes	do
	arrange LOOPK, =WHILE
	match	=WHILE?, TOK
	jyes	while
	match	=SUB?, TOK
	jyes	proc
	match	=FUNCTION?, TOK
	jyes	proc
	gboops	'gBASIC: FOR, DO, WHILE, SUB or FUNCTION expected after EXIT'
   for: call	next
	call	findloop
	match	=FOR a b c d e f g h, FRAME
	jno	none
	gbir	=x.=jump f
	exit
    do: call	next
	call	findloop
	match	=DO a b c, FRAME
	jno	none
	gbir	=x.=jump c
	exit
 while: call	next
	call	findloop
	match	=WHILE a b, FRAME
	jno	none
	gbir	=x.=jump b
	exit
  proc: check	SCOPE
	jno	outside
	call	next
	gbir	=x.=leave SCOPE
	exit
  none: gboops	'gBASIC: EXIT outside of such a loop'
outside:
	gboops	'gBASIC: not inside a procedure'
end calminstruction

calminstruction stmt.CONTINUE?
	local	a, b, c, d, e, f, g, h
	arrange LOOPK, =FOR
	match	=FOR?, TOK
	jyes	for
	arrange LOOPK, =DO
	match	=DO?, TOK
	jyes	do
	arrange LOOPK, =WHILE
	match	=WHILE?, TOK
	jyes	while
	gboops	'gBASIC: FOR, DO or WHILE expected after CONTINUE'
   for: call	next
	call	findloop
	match	=FOR a b c d e f g h, FRAME
	jno	none
	gbir	=x.=jump e
	exit
    do: call	next
	call	findloop
	match	=DO a b c, FRAME
	jno	none
	gbir	=x.=jump b
	exit
 while: call	next
	call	findloop
	match	=WHILE a b, FRAME
	jno	none
	gbir	=x.=jump a
	exit
  none: gboops	'gBASIC: CONTINUE outside of such a loop'
end calminstruction

; --- DATA / READ / RESTORE

calminstruction stmt.DATA?
	local	a, neg, t
  item: call	expr
	call	popA
	check	AC
	jno	no
	compute t, 1
	match	=s, AT
	jyes	have
	compute t, 0
	match	=i, AT
	jno	have
	compute AV, float AV
  have: arrange a, KON.NKON
	publish a:, AV
	arrange a, DAT.NDATA.=kon
	publish a:, NKON
	arrange a, DAT.NDATA.=str
	publish a:, t
	compute NKON, NKON+1
	compute NDATA, NDATA+1
	match	=,, TOK
	jno	done
	call	next
	jump	item
    no: gboops	'gBASIC: DATA items are literals or constants'
  done:
end calminstruction

calminstruction stmt.READ?
  each: call	lvalue
	call	lvindex
	match	=s, LVT
	jyes	str
	gbir	=d.=read
	match	=d, LVT
	jyes	put_it
	match	=f, LVT
	jyes	single
	gbir	=x.=d2i
	jump	put_it
single: gbir	=x.=d2f
	jump	put_it
   str: gbir	=s.=read
put_it: call	lvstore
	match	=,, TOK
	jno	done
	call	next
	jump	each
  done:
end calminstruction

calminstruction stmt.RESTORE?
	check	KIND = K_NUM | KIND = K_ID
	jno	all
	match	=ELSE?, TOK
	jyes	all
	call	need_label
	gbir	=x.=restore_at LID
	exit
   all: gbir	=x.=restore
end calminstruction

calminstruction stmt.RANDOMIZE?
	check	KIND = K_EOL
	jyes	time
	match	:, TOK
	jyes	time
	call	expr_int
	gbir	=x.=randomize
	exit
  time: gbir	=x.=clock
	gbir	=x.=randomize
end calminstruction

; --- procedures
; parameters are the first symbols of the scope, the result comes after them


calminstruction procedure
	local	pname, a, n, sig, v, id, rt, k, flags, t, w
	check	SCOPE
	jyes	nested
	call	top
	match	=none, FRAME
	jno	inblock
  open: check	KIND = K_ID
	jno	no
	arrange NAME, TOK
	arrange pname, TOK
	call	checkname
	call	nametype
	arrange rt, VT
	compute NPROC, NPROC+1
	compute id, NPROC
	compute SCOPE, id
	arrange DEFTYPE0, DEFTYPE
	arrange DEFFLT0, DEFFLT
	arrange a, PROC.id.=name
	publish a, pname
	gbir	=x.=proc id
	call	next
	compute n, 0			; arguments
	compute k, 0			; the symbols that carry them: an array needs several
	compute sig, 0
	match	(, TOK
	jno	params_done
	call	next
	match	), TOK
	jyes	close
 param: compute flags, 0
	match	=BYREF?, TOK
	jno	pname_
	compute flags, 1
	call	next
pname_: check	KIND = K_ID
	jno	no
	arrange NAME, TOK
	call	checkname
	call	declare
	call	nametype
	call	next
	match	(, TOK
	jno	ptype
	compute flags, 2
	call	next
	match	=,, TOK
	jno	pclose
	compute flags, 4
	call	next
pclose: call	need_rparen
 ptype: call	astype
	check	flags
	jyes	byref
	match	=r, VT
	jyes	record
	match	=b, VT
	jno	byval
	arrange VT, =i
 byval: call	typecode
	compute t, AV
	call	newsym
	jump	counted
record: compute flags, 1
 byref: call	typecode
	compute t, AV
	compute w, VREC
	arrange VT, =p
	call	newsym
	arrange a, SYM.VID.=code
	publish a, t
counted:
	compute sig, sig + (t + flags shl 24) shl (32*n)
	compute n, n+1
	compute k, k+1
	arrange a, SYM.VID.=param
	publish a, k
	check	flags > 1
	jno	psep
	compute w, flags shr 1
	arrange a, SYM.VID.=dims
	publish a, w
	compute v, 1
	arrange a, SYM.VID.=open
	publish a, v
	compute t, VID
	compute v, 0
 limit: compute v, v+1
	arrange VT, =i
	call	hidden
	compute k, k+1
	arrange a, SYM.VID.=param
	publish a, k
	arrange a, SYM.t.=l#v
	publish a, VID
	check	v < w
	jyes	limit
  psep: match	=,, TOK
	jno	close
	call	next
	jump	param
 close: call	need_rparen
params_done:
	compute RESULT, 0
	arrange v, =none
	check	PKIND = 2
	jno	sub
	arrange VT, rt
	compute VREC, 0
	call	astype
	match	=r, VT
	jyes	noret
	match	=b, VT
	jyes	noret
	arrange NAME, pname
	call	declare
	call	newsym
	call	typecode
	compute RESULT, VID
	arrange v, VT
	compute rt, AV
	jump	attr
   sub: compute rt, 0
  attr: arrange a, PROC.id.=ret
	publish a, v
	arrange a, PROC.id.=res
	publish a, RESULT
	arrange a, PROC.id.=argc
	publish a, n
	arrange a, FWD.pname?.=id
	check	definite a
	jyes	dup
	publish a:, id
	arrange a, FWD.pname?.=argc
	publish a:, n
	arrange a, FWD.pname?.=sig
	publish a:, sig
	arrange a, FWD.pname?.=ret
	publish a:, rt
	exit
   dup: arrange NAME, pname
	compute WHAT, 'a procedure'
	call	misnamed
	call	fail, EMSG
	exit
noret:	gboops	'gBASIC: a FUNCTION returns INTEGER, SINGLE, DOUBLE or STRING'
nested: gboops	'gBASIC: procedures cannot be nested'
inblock:
	err	'gBASIC: a procedure cannot be defined inside a block'
 unopen: take	, BLK
	jyes	unopen
	jump	open
    no: gboops	'gBASIC: name expected'
end calminstruction

calminstruction stmt.SUB?
	compute PKIND, 1
	call	procedure
end calminstruction

calminstruction stmt.FUNCTION?
	compute PKIND, 2
	call	procedure
end calminstruction

; strings inside local arrays and records end with the procedure
calminstruction release
	local	i, n, a, c, v, top, end_, one
	compute i, 0
	compute n, NSYM
  each: check	i < n
	jno	done
	arrange a, SYM.i.=scope
	check	a = SCOPE
	jno	step
	arrange a, SYM.i.=type
	transform a
	match	=p, a
	jyes	step
	arrange a, SYM.i.=code
	compute c, a
	arrange a, SYM.i.=array
	compute v, a
	check	v
	jyes	array
	check	c >= 16
	jno	step
	arrange PATH, =p.=addr i
	compute PTYPE, c
	call	release_at
	jump	step
 array: compute FOUND, 0
	compute PTYPE, c
	call	holds_strings
	check	FOUND
	jno	step
	; from the last element down to 0
	compute one, v
	arrange a, KON.NKON
	publish a:, one
	gbir	=i.=const NKON
	compute NKON, NKON+1
	arrange VT, =i
	call	hidden
	compute v, VID
	gbir	=i.=store v
	call	newlabel
	compute top, LID
	gbir	=x.=label top
	arrange a, KON.NKON
	compute one, 1
	publish a:, one
	gbir	=i.=load v
	gbir	=i.=const NKON
	compute NKON, NKON+1
	gbir	=i.=sub
	gbir	=i.=store v
	arrange PATH, =p.=addr i | =i.=load v | =p.=index c
	compute PTYPE, c
	call	release_at
	gbir	=i.=load v
	gbir	=x.=jnz top
  step: compute i, i+1
	jump	each
  done:
end calminstruction

calminstruction release_at:		; PATH, PTYPE: empty every string there
	local	a, i, n, p, t, c
	arrange p, PATH
	compute t, PTYPE
	check	t = 3
	jyes	str
	check	t >= 16
	jno	done
	compute a, t - 16
	arrange i, TYP.a.=first
	compute i, i
	arrange n, TYP.a.=count
	compute n, i + n
  each: check	i < n
	jno	done
	arrange a, FLD.i.=code
	compute PTYPE, a
	arrange PATH, p | =p.=field i
	take	RSTK, i
	take	RSTK, n
	take	RSTK, t
	take	RSTK, p
	call	release_at
	take	, p
	take	p, RSTK
	take	, t
	take	t, RSTK
	take	, n
	take	n, RSTK
	take	, i
	take	i, RSTK
	compute i, i+1
	jump	each
   str: arrange a, KON.NKON
	compute c, ''
	publish a:, c
	arrange CODE, p | =s.=const NKON | =s.=put
	compute NKON, NKON+1
	call	putcode
  done: arrange PATH, p
	compute PTYPE, t
end calminstruction

calminstruction holds_strings:		; PTYPE -> FOUND = 1
	local	a, i, n, t
	compute t, PTYPE
	check	t = 3
	jyes	yes
	check	t >= 16
	jno	done
	compute a, t - 16
	arrange i, TYP.a.=first
	compute i, i
	arrange n, TYP.a.=count
	compute n, i + n
  each: check	i < n
	jno	done
	arrange a, FLD.i.=code
	compute PTYPE, a
	take	RSTK, i
	take	RSTK, n
	take	RSTK, t
	call	holds_strings
	take	, t
	take	t, RSTK
	take	, n
	take	n, RSTK
	take	, i
	take	i, RSTK
	compute i, i+1
	jump	each
   yes: compute FOUND, 1
  done: compute PTYPE, t
end calminstruction

calminstruction outside 		; the procedure is over, and what it has set for its lines
	compute SCOPE, 0
	arrange DEFTYPE, DEFTYPE0
	arrange DEFFLT, DEFFLT0
end calminstruction

calminstruction close_proc
	local	k
	check	SCOPE & PKIND = AV
	jno	no
	call	top
	match	=none, FRAME
	jno	open
	gbir	=x.=epilog SCOPE
	call	release
	gbir	=x.=endproc SCOPE
	call	check_labels
	call	outside
	exit
  open: match	k FRAME, FRAME
	stringify k
	call	outside
  lose: take	, BLK
	jyes	lose
	gboops	'gBASIC: unclosed ' bappend k bappend ' at the end of the procedure'
    no: gboops	'gBASIC: END SUB/FUNCTION does not match'
end calminstruction

; RETURN from GOSUB, or RETURN expr from a FUNCTION
calminstruction stmt.RETURN?
	local	t, r
	check	KIND = K_EOL
	jyes	gosub
	match	:, TOK
	jyes	gosub
	match	=ELSE?, TOK
	jyes	gosub
	check	SCOPE & PKIND = 2
	jno	no
	compute VID, RESULT
	call	symtype
	arrange t, VT
	call	expr_as, t
	gbir	t.=store RESULT
	gbir	=x.=leave SCOPE
	exit
 gosub: gbir	=x.=ret
	exit
    no: gboops	'gBASIC: RETURN with a value belongs inside a FUNCTION'
end calminstruction

; procedure call as a statement; brackets around the whole list are optional
calminstruction callstmt
	local	n, name, bracket, a, r, depth
	arrange name, NAME
	call	callable
	check	FOUND
	jno	done
	compute n, 0
	compute bracket, 0
	check	KIND = K_EOL
	jyes	go
	match	:, TOK
	jyes	go
	match	=ELSE?, TOK
	jyes	go
	match	(, TOK
	jno	args
	arrange a, TEXT
	; find the closing bracket and see whether the statement ends there
	compute depth, 1
  scan: match	r a?, a
	jno	args
	match	(, r
	jyes	deeper
	match	), r
	jno	scan
	compute depth, depth-1
	check	depth
	jyes	scan
	match	, a
	jyes	listed
	match	: r?, a
	jyes	listed
	match	=ELSE? r?, a
	jyes	listed
	jump	args
deeper: compute depth, depth+1
	jump	scan
listed: compute bracket, 1
	call	next
	match	), TOK
	jyes	close
  args: call	expr
	compute n, n+1
	match	=,, TOK
	jno	close
	call	next
	jump	args
 close: check	bracket
	jno	go
	call	need_rparen
    go: compute NARGS, n
	arrange NAME, name
	call	usercall
	call	putcode
	match	, VT
	jyes	done
	gbir	VT.=drop
  done:
end calminstruction

calminstruction stmt.CALL?
	check	KIND = K_ID
	jno	no
	arrange NAME, TOK
	call	next
	call	callstmt
	exit
    no: gboops	'gBASIC: procedure name expected'
end calminstruction

; --- END and its compounds

calminstruction stmt.END?
	match	=IF?, TOK
	jyes	if
	match	=SELECT?, TOK
	jyes	select
	match	=SUB?, TOK
	jyes	sub
	match	=FUNCTION?, TOK
	jyes	function
	match	=WHILE?, TOK
	jyes	while
	gbir	=x.=end
	exit
    if: call	next
	call	close_if
	exit
select: call	next
	call	close_select
	exit
 while: call	next
	gbasm	stmt.WEND
	exit
   sub: call	next
	compute AV, 1
	call	close_proc
	exit
function:
	call	next
	compute AV, 2
	call	close_proc
end calminstruction

; --- raw blocks


; INCLUDE 'file': done at the end of the line, by INTERCEPT
define INCL
calminstruction stmt.INCLUDE?
	check	KIND = K_STR
	jno	no
	arrange INCL, TOK
	call	next
	exit
    no: gboops	'gBASIC: file name expected after INCLUDE'
end calminstruction

; OPTION GUI: no console, errors are shown in a window
; OPTION EXPLICIT: from here on, every variable is declared before it is used
define GUI_ gui
calminstruction stmt.OPTION?
	local	v
	check	SCOPE
	jyes	inproc
	match	=EXPLICIT?, TOK
	jyes	strict
	match	=GUI?, TOK
	jno	no
	compute v, 1
	publish GUI_:, v
	call	next
	exit
strict: compute EXPLICIT, 1
	call	next
	exit
    no: gboops	'gBASIC: GUI or EXPLICIT expected after OPTION'
inproc: gboops	'gBASIC: OPTION belongs at module level'
end calminstruction

calminstruction stmt.COMMENT?
	compute RAW, 1
	compute NEST, 1
	arrange TEXT,
	call	next
end calminstruction

calminstruction stmt.ASM?
	compute RAW, 2
	compute RAWLINE, 0
end calminstruction

; ---- program driver ------------------------------------------------------------------


calminstruction check_labels		; every mentioned label of SCOPE is defined
	local	i, a, n
	compute i, 0
  loop: check	i < NLAB
	jno	done
	arrange a, LABN.i.=scope
	check	definite a
	jno	step
	check	a = SCOPE
	jno	step
	arrange a, LABN.i.=def
	check	a
	jyes	step
	arrange a, LABN.i.=line
	compute n, a
	arrange n, n
	stringify n
	arrange a, LABN.i.=name
	transform a
	stringify a
	err	'gBASIC: undefined label "' bappend a bappend '" (mentioned in line ' bappend n bappend ')'
  step: compute i, i+1
	jump	loop
  done:
end calminstruction

calminstruction deflabel		; NAME is defined here
	local	a, v
	arrange v, NAME
	match	a:name, v, :
	jno	number
	arrange a, FWD.NAME?.=id
	check	defined a
	jyes	taken
number:
	call	getlabel
	arrange a, LABN.LID.=def
	check	a
	jyes	dup
	compute v, 1
	publish a, v
	arrange a, LABN.LID.=data
	publish a:, NDATA
	call	place
	exit
   dup: gboops	'gBASIC: label is already defined'
 taken: gboops	'gBASIC: a line starting with a procedure name and ":" would be a label; use CALL'
end calminstruction

calminstruction statement
	local	a, r
	check	INTYPE
	jno	plain
	call	typefields
	exit
 plain: check	KIND = K_ID
	jno	bad
	arrange a, STMT.TOK?
	match	r:priormacro, a, :
	jyes	keyword
	arrange NAME, TOK
	; name(...) = value, name = value, or a SUB call
	match	== r?, TEXT
	jyes	let
	match	=. r?, TEXT
	jyes	let
	match	( r?, TEXT
	jyes	bracket
	jump	sub
bracket:
	call	own
	check	FOUND
	jyes	sub
	call	findvar
	check	FOUND
	jno	sub
   let: call	assign
	exit
   sub: call	next
	call	callstmt
	exit
keyword:
	call	next
	assemble a
	exit
   bad: arrange a, TOK
	stringify a
	gboops	'gBASIC: statement expected, found "' bappend a bappend '"'
end calminstruction

; Every line of the program comes here, through INTERCEPT, which is the macro "?". It does not
; see the lines of an INCLUDEd file, because they are read while it is being executed; ENTER
; defines another one for them.
?DEPTH = 0
calminstruction handle: &line&
	local	a, n, any
	match	=BASIC=.=finish, line
	jyes	finish
	; with FIX in use fasm2 ends every include with this line, meaning its own "?"
	match	=purge ? =, =include any?, line
	jyes	fix
	; the end of an INCLUDE, said below
	match	=purge ?, line
	jyes	leave
	check	RAW
	jyes	raw
	match	, line
	jyes	done
	arrange TEXT, line
	compute LINENO, __line__
	call	reset
	call	next
	; line number or label
	check	KIND = K_NUM
	jyes	label
	check	KIND = K_ID
	jno	body
	match	: a?, TEXT
	jno	body
	arrange a, STMT.TOK?
	match	n:priormacro, a, :
	jyes	body
	arrange NAME, TOK
	call	next
	call	next
	jump	define
 label: arrange NAME, TOK
	call	next
define: call	deflabel
  body: check	KIND = K_EOL
	jyes	eol
	match	:, TOK
	jyes	colon
	compute STARTED, 0
	gbir	=x.=line LINENO
	call	statement
	check	KIND = K_EOL
	jyes	eol
	match	:, TOK
	jyes	colon
	match	=ELSE?, TOK
	jyes	body
	check	STARTED
	jyes	body
	arrange a, TOK
	stringify a
	err	'gBASIC: unexpected "' bappend a bappend '"'
	jump	eol
 colon: call	next
	jump	body
   eol: call	top			; single-line IFs end with the line
	match	=IF1 a, FRAME
	jyes	if1
	match	=ELSE1 a, FRAME
	jno	done
   if1: call	end_if
	jump	eol
  done: match	, INCL
	jyes	over
	arrange a, =include INCL=, =BASIC=.=enter
	arrange INCL,
	compute DEPTH, DEPTH+1
	check	DEPTH > 8
	jyes	deep
	assemble a
	gbasm	purge ?
	compute DEPTH, DEPTH-1
	exit
  deep: compute DEPTH, DEPTH-1
	err	'gBASIC: INCLUDE is nested too deeply'
  over: exit

   raw: check	RAW = 2
	jyes	rawasm
	match	=END? =COMMENT?, line
	jyes	unnest
	match	=COMMENT? a?, line
	jno	done
	compute NEST, NEST+1
	exit
unnest: compute NEST, NEST-1
	check	NEST
	jyes	done
	compute RAW, 0
	exit
rawasm: match	=END? =ASM?, line
	jyes	endraw
	match	, line
	jyes	done
	arrange a, RAWB.NRAW.RAWLINE
	publish a:, line
	compute RAWLINE, RAWLINE+1
	exit
endraw: compute RAW, 0
	arrange a, RAWB.NRAW.=n
	publish a:, RAWLINE
	gbir	=x.=asm NRAW
	compute NRAW, NRAW+1
	exit

 leave: assemble line
	exit

   fix: gbasm	mvmacro intercept,?
	assemble line
	gbasm	mvmacro ?,intercept
	exit

finish: gbasm	mvmacro intercept,?
	call	close
end calminstruction

calminstruction intercept! &line&
	call	handle, line
end calminstruction

; given to INCLUDE as the line to start the file with
macro enter
	calminstruction ?! &line&
		call	BASIC.handle, line
	end calminstruction
end macro

; ---- layout of records ---------------------------------------------------------------
; For a projection with addresses: TYP.t.size and FLD.n.offset, with strings and addresses
; of LW bytes. Valid until the next projection asks.

?LW = 4
?TSIZE = 0
?TALIGN = 1
calminstruction sizeof_ 		; AV = code -> TSIZE, TALIGN
	local	a
	compute TSIZE, 4
	check	AV < 3
	jyes	same
	compute TSIZE, LW
	check	AV = 3
	jyes	same
	compute TSIZE, 8
	check	AV = 4
	jyes	same
	compute TSIZE, 1
	check	AV = 5
	jyes	same
	compute a, AV - 16
	arrange TSIZE, TYP.a.=size
	compute TSIZE, TSIZE
	arrange TALIGN, TYP.a.=align
	compute TALIGN, TALIGN
	exit
  same: compute TALIGN, TSIZE
end calminstruction

calminstruction layout_types
	local	t, i, n, a, o, m
	compute t, 1
  type: check	t <= NTYP
	jno	done
	arrange i, TYP.t.=first
	compute i, i
	arrange n, TYP.t.=count
	compute n, i + n
	compute o, 0
	compute m, 1
 field: check	i < n
	jno	close
	arrange a, FLD.i.=code
	compute AV, a
	call	sizeof_
	compute o, (o + TALIGN - 1) and not (TALIGN - 1)
	arrange a, FLD.i.=offset
	publish a, o
	compute o, o + TSIZE
	check	TALIGN > m
	jno	fnext
	compute m, TALIGN
 fnext: compute i, i+1
	jump	field
 close: compute o, (o + m - 1) and not (m - 1)
	arrange a, TYP.t.=size
	publish a, o
	arrange a, TYP.t.=align
	publish a, m
	compute t, t+1
	jump	type
  done:
end calminstruction

; bytes of the variable VID -> TSIZE, its type's alignment -> TALIGN
calminstruction symsize
	local	a
	arrange a, SYM.VID.=type
	transform a
	match	=p, a
	jyes	pointer
	arrange a, SYM.VID.=code
	compute AV, a
	call	sizeof_
	arrange a, SYM.VID.=array
	compute a, a
	check	a
	jno	done
	compute TSIZE, TSIZE * a
	exit
  pointer: compute TSIZE, LW
	compute TALIGN, LW
  done:
end calminstruction

; ---- replay ---------------------------------------------------------------------------

define TGT
?LIVE = 1

; the recorded program as a constant list, replayable any number of times
?NIR = 0
?irl = 0
define IRL irl

calminstruction freeze
	local	t, a, r
	; main program first, then its END, then the procedures
  main: take	t, QMAIN
	jyes	main
  mput: take	, r
	take	r, t
	jno	fin
	arrange a, IRL.NIR
	publish a:, r
	compute NIR, NIR+1
	jump	mput
   fin: arrange r, =x.=end
	arrange a, IRL.NIR
	publish a:, r
	compute NIR, NIR+1
  proc: take	t, QPROC
	jyes	proc
  pput: take	, r
	take	r, t
	jno	done
	arrange a, IRL.NIR
	publish a:, r
	compute NIR, NIR+1
	jump	pput
  done:
end calminstruction

calminstruction replay			; every recorded operation -> TGT
	local	i, a, op, r
	compute LIVE, 1
	compute i, 0
  loop: check	i < NIR
	jno	done
	arrange op, IRL.i
	transform op
	compute i, i+1
	match	=x.=line r, op
	jyes	line
	match	=x.=label r, op
	jyes	wake
	match	=x.=proc r, op
	jyes	wake
	match	=x.=endproc r, op
	jyes	wake
	match	=x.=epilog r, op
	jyes	wake
	match	=x.=asm r, op
	jyes	wake
	check	LIVE
	jno	loop
	match	=x.=jump r, op
	jyes	stop
	match	=x.=leave r, op
	jyes	stop
	match	=x.=ret, op
	jyes	stop
	match	=x.=end, op
	jyes	stop
	match	=x.=nop, op
	jyes	loop
	jump	send
  line: check	LIVE
	jno	loop
	jump	send
  stop: compute LIVE, 0
	jump	send
  wake: compute LIVE, 1
  send: arrange a, TGT.op
	assemble a
	jump	loop
  done:
end calminstruction

calminstruction close
	local	k, r, a, first
	compute first, 1
	check	RAW
	jyes	inraw
	check	SCOPE
	jyes	inproc
	check	INTYPE
	jyes	intype
	call	top
	match	=none, FRAME
	jno	open
	call	check_labels
	jump	go
	; projections still run, on an empty program, so that this is the only error shown
 inraw: err	'gBASIC: unclosed COMMENT or ASM block at end of program'
	jump	empty
inproc: err	'gBASIC: unclosed SUB or FUNCTION at end of program'
	jump	empty
intype: err	'gBASIC: unclosed TYPE at end of program'
	jump	empty
  open: match	k r, FRAME
	stringify k
	err	'gBASIC: unclosed ' bappend k bappend ' at end of program'
 empty: take	, QMAIN
	jyes	empty
 lose:	take	, QPROC
	jyes	lose
	compute NPROC, 0
	compute NDATA, 0
    go: gbasm	addon_ready
	call	freeze
	; first registered projection owns the output file
  rev:	take	TSTK, TARGETS
	jyes	rev
  each: take	, TGT
	take	TGT, TSTK
	jno	done
	check	first
	jyes	main
	arrange a, TGT.=ext
	transform a
	gbout	=virtual =at 0 =as a
	arrange a, TGT.=begin
	assemble a
	call	replay
	arrange a, TGT.=finish
	assemble a
	gbasm	end virtual
	jump	each
  main: compute first, 0
	arrange a, TGT.=ext
	transform a
	match	'exe', a
	jyes	named
	gbout	=format =binary =as a
 named:
	arrange a, TGT.=begin
	assemble a
	call	replay
	arrange a, TGT.=finish
	assemble a
	jump	each
  done:
end calminstruction

; add-ons finish what the replay needs: they redefine this and call the previous one
macro addon_ready
end macro

; the name must not occur in these files: it is replaced there as well
irpv addon_file_name, ADDONS
	include addon_file_name
end irpv

; the definitions above only gave the instructions something to bind to:
; every value stack starts out empty
restore QMAIN,QPROC,EC,ET,EV,EP,ER,OPS,OPP,ARGC,TSTK,BLK,FSTK,NMSTK,TYSTK,RSTK

; the added CALM commands have done their work
purge calminstruction?.gbir?, calminstruction?.gboops?
purge calminstruction?.gbinitsym?, calminstruction?.gbasm?, calminstruction?.gbout?

end namespace

postpone
	BASIC.finish
end postpone

mvmacro ?, BASIC.intercept
