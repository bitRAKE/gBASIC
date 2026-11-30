; core.g -- shared by the language and every projection

if ~ defined gBASIC.core
restore gBASIC.core			; no forward references
gBASIC.core = 1

include 'calm.g'

define BASIC BASIC
?gb = 0					; gb.name: module variables, for ASM blocks

namespace BASIC

; stack of registered projection namespaces, the first one owns the output file
define TARGETS
restore TARGETS

; stack of add-ons: files with their language part, included at the end of basic.g
define ADDONS
restore ADDONS

; sizes of the program database
?NSYM = 0
?NKON = 0
?NLAB = 0
?NPROC = 0
?NDATA = 0

; The plain operations of the IR, those that only map stack operands to a result:
;	def type, name, argument types (deepest first), result type or "none"
; Projections that treat them uniformly instantiate this list.
macro operations def*
	iterate t, i,f,d
		iterate op, add,sub,mul
			def t,op, <t t>, t
		end iterate
		def t,neg, t, t
		def t,abs, t, t
		def t,str, t, s
		def t,drop, t, none
		def t,print, t, none
	end iterate
	iterate t, i,f,d,s
		iterate op, eq,ne,lt,le,gt,ge
			def t,op, <t t>, i
		end iterate
	end iterate
	iterate t, i,d,s
		def t,input, , t
	end iterate
	iterate op, idiv,mod,and,or,xor
		def i,op, <i i>, i
	end iterate
	def i,not, i, i
	def i,chr, i, s
	def i,sgn, i, i
	def f,div, <f f>, f
	def f,rnd, , f
	def d,sgn, d, i
	def d,div, <d d>, d
	def d,pow, <d d>, d
	def d,rnd, , d
	iterate op, int,fix,atn,cos,exp,log,sin,sqr,tan
		def d,op, d, d
	end iterate
	def s,add, <s s>, s
	def s,len, s, i
	def s,asc, s, i
	def s,val, s, d
	def s,ucase, s, s
	def s,lcase, s, s
	def s,left, <s i>, s
	def s,right, <s i>, s
	def s,mid, <s i i>, s
	def s,instr, <s s>, i
	def s,print, s, none
	def s,drop, s, none
	def x,nl, , none
	def x,i2d, i, d
	def x,d2i, d, i
	def x,f2d, f, d
	def x,d2f, d, f
	def x,timer, , d
	def x,clock, , i
	def x,randomize, i, none
	def x,check, <i i>, i
	def x,end, , none
end macro

end namespace

end if
