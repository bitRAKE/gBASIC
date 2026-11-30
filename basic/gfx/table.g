; table.g -- registers the graphics add-on and lists its IR operations
;	same form as BASIC.operations in core.g: def type, name, arguments, result

include '../core.g'

namespace BASIC

if ~ defined gfx_table
restore gfx_table
?gfx_table = 1

define ADDONS 'gfx/gfx.g'

macro gfx_operations def*
	; window
	def g,fonts, <p i>, none		; what TEXT needs, right before SCREEN
	def g,screen, <i i s>, none
	def g,flip, , none
	def g,closed, , i
	def g,key, i, i
	def g,mousex, , i
	def g,mousey, , i
	def g,mouseb, , i
	def g,gpu, , s
	def g,headroom, , f
	; state
	def g,color, <f f f f>, none
	def g,blend, i, none
	def g,smooth, i, none
	def g,font, <i f>, none
	def g,target, i, none			; -1 = the canvas
	def g,clip, <f f f f>, none
	def g,noclip, , none
	def g,push, , none
	def g,pop, , none
	def g,translate, <f f>, none
	def g,rotate, f, none
	def g,scale, <f f>, none
	; drawing
	def g,clear, <f f f f>, none
	def g,erase, , none			; CLEAR without a colour
	def g,pset, <f f>, none
	def g,line, <f f f f f>, none
	def g,rect, <f f f f f>, none
	def g,disc, <f f f>, none
	def g,ring, <f f f f>, none
	def g,triangle, <f f f f f f>, none
	def g,text, <f f s>, none
	def g,textw, s, f
	def g,texth, , f
	def g,draw, <i f f>, none
	def g,drawto, <i f f f f>, none
	def g,drawfrom, <i f f f f f f f f>, none
	def g,image, <i i>, i
	def g,embed, <p i>, i
	def g,load, s, i
	def g,imagew, i, i
	def g,imageh, i, i
	def g,point, <i i>, i
end macro

end if

end namespace
