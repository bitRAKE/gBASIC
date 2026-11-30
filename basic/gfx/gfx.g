; gfx.g -- graphics add-on: statements, functions and IR operations
;	Included by basic.g itself, in namespace BASIC, when a graphics back-end
;	(gfx/vulkan.g, gfx/opengl.g, gfx/dx12.g, gfx/webgl.g) has registered it.

; every projection needs a back-end; the listing just gets the operations

irpv target, TARGETS
	match =ir_, target
		if ~ definite ir_.gfx
			?ir_.gfx = 1
			macro gfx_listing t, op, args, res
				calminstruction ir_.t.op
					local	w
					arrange w, =t.=op
					call	ir_.show, w
				end calminstruction
			end macro
			gfx_operations gfx_listing
		end if
	else
		if ~ defined target.gfx
			err 'gBASIC: this target has no graphics back-end: ',`target
		end if
	end match
end irpv

; ---- functions

define fn.POINT?   i i : i : g.point
define fn.KEY?	   i : i : g.key
define fn.MOUSEX?  none : i : g.mousex
define fn.MOUSEY?  none : i : g.mousey
define fn.MOUSEB?  none : i : g.mouseb
define fn.CLOSED?  none : i : g.closed
define fn.GPU$?    none : s : g.gpu

; ---- statements

define GTYPE
define TY_F d
define TY_S s
?GOPT = 0
?G_ONE = 1.0
?G_ZERO = 0.0

; comma separated arguments of the types listed in GTYPE, then one optional double:
; GOPT = 1 when it is there
calminstruction gfx_args
	local	t, r, l
	arrange l, GTYPE
  each: match	t r?, l
	arrange l, r
	call	expr_as, t
	match	, l
	jyes	last
	match	=,, TOK
	jno	comma
	call	next
	jump	each
  last: compute GOPT, 0
	match	=,, TOK
	jno	done
	compute GOPT, 1
	call	next
	call	expr_as, TY_F
	exit
 comma: gboops	'gBASIC: "," expected'
  done:
end calminstruction

calminstruction gfx_default value
	local	a
	check	GOPT
	jyes	done
	arrange a, KON.NKON
	publish a:, value
	gbir	=d.=const NKON
	compute NKON, NKON+1
  done:
end calminstruction

calminstruction gfx_noopt
	check	GOPT
	jno	done
	gboops	'gBASIC: too many arguments'
  done:
end calminstruction

; SCREEN width, height [, title$]
calminstruction stmt.SCREEN?
	local	a
	call	expr_as, TY_I
	match	=,, TOK
	jno	comma
	call	next
	call	expr_as, TY_I
	match	=,, TOK
	jno	untitled
	call	next
	call	expr_as, TY_S
	gbir	=g.=screen
	exit
untitled:
	arrange a, KON.NKON
	compute EMSG, 'gBASIC'
	publish a:, EMSG
	gbir	=s.=const NKON
	compute NKON, NKON+1
	gbir	=g.=screen
	exit
 comma: gboops	'gBASIC: "," expected'
end calminstruction

; COLOR r, g, b [, alpha]	0..1
calminstruction stmt.COLOR?
	arrange GTYPE, =d =d =d
	call	gfx_args
	call	gfx_default, G_ONE
	gbir	=g.=color
end calminstruction

; CLS [r, g, b]
calminstruction stmt.CLS?
	check	KIND = K_EOL
	jyes	black
	match	:, TOK
	jyes	black
	match	=ELSE?, TOK
	jyes	black
	arrange GTYPE, =d =d =d
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=cls
	exit
 black: compute GOPT, 0
	call	gfx_default, G_ZERO
	call	gfx_default, G_ZERO
	call	gfx_default, G_ZERO
	gbir	=g.=cls
end calminstruction

; PSET x, y
calminstruction stmt.PSET?
	arrange GTYPE, =d =d
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=pset
end calminstruction

; LINE x1, y1, x2, y2 [, width]
calminstruction stmt.LINE?
	arrange GTYPE, =d =d =d =d
	call	gfx_args
	call	gfx_default, G_ONE
	gbir	=g.=line
end calminstruction

; RECT x, y, width, height [, corner radius]
calminstruction stmt.RECT?
	arrange GTYPE, =d =d =d =d
	call	gfx_args
	call	gfx_default, G_ZERO
	gbir	=g.=rect
end calminstruction

; DISC x, y, radius
calminstruction stmt.DISC?
	arrange GTYPE, =d =d =d
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=disc
end calminstruction

; CIRCLE x, y, radius [, width]
calminstruction stmt.CIRCLE?
	arrange GTYPE, =d =d =d
	call	gfx_args
	call	gfx_default, G_ONE
	gbir	=g.=ring
end calminstruction

; TRIANGLE x1, y1, x2, y2, x3, y3
calminstruction stmt.TRIANGLE?
	arrange GTYPE, =d =d =d =d =d =d
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=triangle
end calminstruction

; FLIP: show what was drawn, wait for the display, process events
calminstruction stmt.FLIP?
	gbir	=g.=flip
end calminstruction
