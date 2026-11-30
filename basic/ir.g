; basic/ir.g -- projection: readable listing of the IR
;	alone it is the output file, after another projection it is a side file (.ir)

include 'core.g'

namespace BASIC
	define ir_ ir_
	namespace ir_
		define ext 'ir'
		define SYMS BASIC.sym
		define KONS BASIC.kon
		define FLDS BASIC.fld
		define TYPS BASIC.typ

		calminstruction text line
			emit	lengthof line, line
			emit	1, 10
		end calminstruction

		calminstruction show op*, arg&	; operation with numeric operands
			local	s, a
			arrange s, op
			stringify s
			compute s, 9 bappend s
			match	, arg
			jyes	done
			arrange a, arg
			stringify a
			compute s, s bappend ' ' bappend a
		  done: call	text, s
		end calminstruction

		calminstruction onsym op*, id*	; operation on a symbol
			local	s, a
			arrange s, op
			stringify s
			arrange a, SYMS.id.=name
			transform a
			match	, a
			jno	named
			arrange a, =tmp.id
		 named: stringify a
			compute s, 9 bappend s bappend ' ' bappend a
			call	text, s
		end calminstruction

		calminstruction onconst op*, id*
			local	s, v, a, n, d
			arrange s, op
			stringify s
			compute s, 9 bappend s bappend ' '
			arrange v, KONS.id
			compute v, v
			check	v eqtype ''
			jyes	str
			check	v < 0
			jno	pos
			compute v, -v
			compute s, s bappend '-'
		   pos: check	v eqtype 1.0
			jyes	flt
			arrange a, v
			stringify a
			compute s, s bappend a
			call	text, s
			exit
		   str: compute s, s bappend '"' bappend v bappend '"'
			call	text, s
			exit
		   flt: ; six decimals are enough for a listing
			compute n, trunc v
			compute d, 1000000 + trunc ((v - n) * 1000000 + 0.5)
			arrange a, n
			stringify a
			compute s, s bappend a bappend '.'
			arrange a, d
			stringify a
			compute a, a shr 8
			compute a, string a
			compute s, s bappend a
			call	text, s
		end calminstruction

		calminstruction begin
			local	s
			compute s, '; gBASIC IR'
			call	text, s
		end calminstruction

		calminstruction finish
		end calminstruction

		calminstruction x.line n
			local	s
			arrange s, n
			stringify s
			compute s, '; line ' bappend s
			call	text, s
		end calminstruction

		calminstruction x.label n
			local	s
			arrange s, n
			stringify s
			compute s, 'L' bappend s bappend ':'
			call	text, s
		end calminstruction

		iterate op, proc,epilog,endproc
			calminstruction x.op n
				local	s, t
				arrange s, =op n
				stringify s
				call	text, s
			end calminstruction
		end iterate

		iterate op, jump,jz,jnz,gosub,restore_at
			calminstruction x.op n
				local	s
				arrange s, =op =L#n
				call	show, s
			end calminstruction
		end iterate

		iterate op, ret,end,leave,call,bound,check,nl,i2d,d2i,f2d,d2f,randomize,timer,clock,restore,asm
			calminstruction x.op args&
				local	s
				arrange s, =op
				call	show, s, args
			end calminstruction
		end iterate

		iterate op, addr,load,store
			calminstruction p.op id
				local	w
				arrange w, =p.=op
				call	onsym, w, id
			end calminstruction
		end iterate

		iterate t, p,i
			calminstruction t.blob id
				local	w
				arrange w, =t.=blob
				call	show, w, id
			end calminstruction
		end iterate

		calminstruction p.field id
			local	s, a
			arrange a, FLDS.id.=name
			transform a
			stringify a
			compute s, 9 bappend 'p.field ' bappend a
			call	text, s
		end calminstruction

		calminstruction p.index code
			local	s, a
			check	code >= 16
			jyes	record
			compute BASIC.AV, code
			call	BASIC.codetype
			arrange a, =BASIC=.=VT
			transform a
			jump	go
		record: compute a, code - 16
			arrange a, TYPS.a.=name
			transform a
		    go: stringify a
			compute s, 9 bappend 'p.index ' bappend a
			call	text, s
		end calminstruction

		iterate t, i,f,d,s,b
			iterate op, get,put
				calminstruction t.op
					local	w
					arrange w, =t.=op
					call	show, w
				end calminstruction
			end iterate
		end iterate

		iterate t, i,f,d,s
			iterate op, load,store,aload,astore
				calminstruction t.op id
					local	w
					arrange w, =t.=op
					call	onsym, w, id
				end calminstruction
			end iterate
			calminstruction t.const id
				local	w
				arrange w, =t.=const
				call	onconst, w, id
			end calminstruction
			iterate op, add,sub,mul,div,idiv,mod,and,or,xor,not,neg,pow,eq,ne,lt,le,gt,ge,  \
				    abs,sgn,int,fix,atn,cos,exp,log,sin,sqr,tan,                         \
				    len,asc,chr,str,val,left,right,mid,instr,ucase,lcase,                \
				    print,input,read,drop,rnd
				calminstruction t.op
					local	w
					arrange w, =t.=op
					call	show, w
				end calminstruction
			end iterate
		end iterate
	end namespace
	define TARGETS ir_
end namespace
