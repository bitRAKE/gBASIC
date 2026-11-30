; table.g -- registers the graphics add-on and lists its IR operations
;	same form as BASIC.operations in core.g: def type, name, arguments, result

include '../core.g'

namespace BASIC

if ~ defined gfx_table
restore gfx_table
?gfx_table = 1

define ADDONS 'gfx/gfx.g'

macro gfx_operations def*
	def g,screen, <i i s>, none
	def g,color, <d d d d>, none
	def g,cls, <d d d>, none
	def g,pset, <d d>, none
	def g,line, <d d d d d>, none
	def g,rect, <d d d d d>, none
	def g,disc, <d d d>, none
	def g,ring, <d d d d>, none
	def g,triangle, <d d d d d d>, none
	def g,flip, , none
	def g,point, <i i>, i
	def g,key, i, i
	def g,mousex, , i
	def g,mousey, , i
	def g,mouseb, , i
	def g,closed, , i
	def g,gpu, , s
end macro

end if

end namespace
