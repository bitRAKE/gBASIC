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

include 'font.g'

; ---- functions

define fn.POINT?   i i : i : g.point
define fn.KEY?	   i : i : g.key
define fn.MOUSEX?  none : i : g.mousex
define fn.MOUSEY?  none : i : g.mousey
define fn.MOUSEB?  none : i : g.mouseb
define fn.CLOSED?  none : i : g.closed
define fn.GPU$?    none : s : g.gpu
define fn.HEADROOM? none : f : g.headroom
define fn.TEXTWIDTH?  s : f : g.textw
define fn.TEXTHEIGHT? none : f : g.texth
define fn.LOADIMAGE?  s : i : g.load
define fn.IMAGEWIDTH? i : i : g.imagew
define fn.IMAGEHEIGHT? i : i : g.imageh
define fn.IMAGE?   custom : i : x.nop
define fn.FONT?    custom : i : x.nop

; IMAGE("file"), part of the program, or IMAGE(width, height)
calminstruction fnx.IMAGE?
	check	NARGS = 1
	jyes	one
	arrange SIG, =i =i
	call	gather
	arrange AV, CODE | =g.=image
	jump	done
   one: call	popA
	check	AC
	jno	no
	match	=s, AT
	jno	no
	call	newblob
	arrange AV, =p.=blob BLOBID | =i.=blob BLOBID | =g.=embed
  done: compute AC, 0
	arrange AT, =i
	call	pushA
	exit
    no: call	dummy
	gboops	'gBASIC: IMAGE("file") with a constant name, or IMAGE(width, height)'
end calminstruction

; FONT("file.ttf") -> its number
calminstruction fnx.FONT?
	check	NARGS = 1
	jno	no
	call	popA
	check	AC
	jno	no
	match	=s, AT
	jno	no
	call	font_file
	compute AC, 1
	compute AV, NFONT
	compute NFONT, NFONT+1
	arrange AT, =i
	call	pushA
	exit
    no: call	dummy
	gboops	'gBASIC: FONT("file") with a constant name'
end calminstruction

; ---- statements

define GTYPE
define TY_F f
define TY_S s
?GOPT = 0
?G_ONE = 1.0
?G_ZERO = 0.0
?G_ALL = 0

; comma separated arguments of the types listed in GTYPE, then one optional single:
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
	gbir	=f.=const NKON
	compute NKON, NKON+1
  done:
end calminstruction

calminstruction gfx_int value
	local	a
	arrange a, KON.NKON
	publish a:, value
	gbir	=i.=const NKON
	compute NKON, NKON+1
end calminstruction

calminstruction gfx_noopt
	check	GOPT
	jno	done
	gboops	'gBASIC: too many arguments'
  done:
end calminstruction

calminstruction gfx_more		; does an argument follow? -> FOUND
	compute FOUND, 0
	check	KIND = K_EOL
	jyes	done
	match	:, TOK
	jyes	done
	match	=ELSE?, TOK
	jyes	done
	compute FOUND, 1
  done:
end calminstruction

; SCREEN width, height [, title$]
calminstruction stmt.SCREEN?
	local	a
	; the fonts of the program go first
	check	FONTBLOB < 0
	jno	known
	compute FONTBLOB, NBLOB
	compute NBLOB, NBLOB+1
 known: gbir	=p.=blob FONTBLOB
	gbir	=i.=blob FONTBLOB
	gbir	=g.=fonts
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

; COLOR r, g, b [, alpha]
calminstruction stmt.COLOR?
	arrange GTYPE, =f =f =f
	call	gfx_args
	call	gfx_default, G_ONE
	gbir	=g.=color
end calminstruction

; CLEAR [r, g, b [, alpha]]
calminstruction stmt.CLEAR?
	call	gfx_more
	check	FOUND
	jno	plain
	arrange GTYPE, =f =f =f
	call	gfx_args
	call	gfx_default, G_ONE
	gbir	=g.=clear
	exit
 plain: gbir	=g.=erase
end calminstruction

; PSET x, y
calminstruction stmt.PSET?
	arrange GTYPE, =f =f
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=pset
end calminstruction

; LINE x1, y1, x2, y2 [, width]
calminstruction stmt.LINE?
	arrange GTYPE, =f =f =f =f
	call	gfx_args
	call	gfx_default, G_ONE
	gbir	=g.=line
end calminstruction

; RECT x, y, width, height [, corner radius]
calminstruction stmt.RECT?
	arrange GTYPE, =f =f =f =f
	call	gfx_args
	call	gfx_default, G_ZERO
	gbir	=g.=rect
end calminstruction

; DISC x, y, radius
calminstruction stmt.DISC?
	arrange GTYPE, =f =f =f
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=disc
end calminstruction

; CIRCLE x, y, radius [, width]
calminstruction stmt.CIRCLE?
	arrange GTYPE, =f =f =f
	call	gfx_args
	call	gfx_default, G_ONE
	gbir	=g.=ring
end calminstruction

; TRIANGLE x1, y1, x2, y2, x3, y3
calminstruction stmt.TRIANGLE?
	arrange GTYPE, =f =f =f =f =f =f
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=triangle
end calminstruction

; TEXT x, y, string$
calminstruction stmt.TEXT?
	arrange GTYPE, =f =f =s
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=text
end calminstruction

; FONT number [, size]
calminstruction stmt.FONT?
	arrange GTYPE, =i
	call	gfx_args
	call	gfx_default, G_ZERO
	gbir	=g.=font
end calminstruction

; DRAW image, x, y [, width, height [, sx, sy, swidth, sheight]]
calminstruction stmt.DRAW?
	arrange GTYPE, =i =f =f
	call	gfx_args
	check	GOPT
	jyes	size
	gbir	=g.=draw
	exit
  size: match	=,, TOK
	jno	comma
	call	next
	arrange GTYPE, =f
	call	gfx_args
	check	GOPT
	jyes	part
	gbir	=g.=drawto
	exit
  part: match	=,, TOK
	jno	comma
	call	next
	arrange GTYPE, =f =f =f
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=drawfrom
	exit
 comma: gboops	'gBASIC: "," expected: DRAW image, x, y [, width, height [, sx, sy, swidth, sheight]]'
end calminstruction

; SMOOTH, SHARP: how DRAW reads an image
calminstruction stmt.SMOOTH?
	local	v
	compute v, 1
	call	gfx_int, v
	gbir	=g.=smooth
end calminstruction

calminstruction stmt.SHARP?
	local	v
	compute v, 0
	call	gfx_int, v
	gbir	=g.=smooth
end calminstruction

; TARGET [image]: where drawing goes; without an image, the canvas
calminstruction stmt.TARGET?
	local	v
	call	gfx_more
	check	FOUND
	jno	canvas
	call	expr_as, TY_I
	gbir	=g.=target
	exit
canvas: compute v, -1
	call	gfx_int, v
	gbir	=g.=target
end calminstruction

; CLIP [x, y, width, height]
calminstruction stmt.CLIP?
	call	gfx_more
	check	FOUND
	jno	none
	arrange GTYPE, =f =f =f =f
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=clip
	exit
  none: gbir	=g.=noclip
end calminstruction

; PUSH, POP: keep and restore everything that the statements below and above set
calminstruction stmt.PUSH?
	gbir	=g.=push
end calminstruction

calminstruction stmt.POP?
	gbir	=g.=pop
end calminstruction

calminstruction stmt.TRANSLATE?
	arrange GTYPE, =f =f
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=translate
end calminstruction

calminstruction stmt.ROTATE?
	arrange GTYPE, =f
	call	gfx_args
	call	gfx_noopt
	gbir	=g.=rotate
end calminstruction

; SCALE factor   SCALE horizontal, vertical
?GSYM = 0
calminstruction stmt.SCALE?
	call	expr_as, TY_F
	match	=,, TOK
	jyes	two
	arrange VT, =f
	call	hidden
	compute GSYM, VID
	gbir	=f.=store GSYM
	gbir	=f.=load GSYM
	gbir	=f.=load GSYM
	gbir	=g.=scale
	exit
   two: call	next
	call	expr_as, TY_F
	gbir	=g.=scale
end calminstruction

; BLEND ALPHA | ADD | MULTIPLY | SCREEN | ERASE
calminstruction stmt.BLEND?
	local	v
	compute v, 0
	match	=ALPHA?, TOK
	jyes	ok
	compute v, 1
	match	=ADD?, TOK
	jyes	ok
	compute v, 2
	match	=MULTIPLY?, TOK
	jyes	ok
	compute v, 3
	match	=SCREEN?, TOK
	jyes	ok
	compute v, 4
	match	=ERASE?, TOK
	jyes	ok
	gboops	'gBASIC: ALPHA, ADD, MULTIPLY, SCREEN or ERASE expected after BLEND'
    ok: call	next
	call	gfx_int, v
	gbir	=g.=blend
end calminstruction

; FLIP: show what was drawn, wait for the display, process events
calminstruction stmt.FLIP?
	gbir	=g.=flip
end calminstruction
