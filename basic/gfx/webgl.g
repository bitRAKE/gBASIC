; webgl.g -- graphics back-end of the WebAssembly projection; the host part is gfx.js
;
;	fasm2 -i "include 'basic/wasm.g'" -i "include 'basic/gfx/webgl.g'" -i "include 'basic/basic.g'" prog.gbas

include 'table.g'

namespace BASIC
namespace wasm

if ~ definite NIMPORTS
	err 'gBASIC: include the target (basic/wasm.g) before its graphics back-end'
	?NIMPORTS = 0
end if

?gfx = 1

; every operation is a function of the host
?NIMP = NIMPORTS
gfx_operations number
?NIMPORTS = NIMP
gfx_operations imported

macro all_tables def
	BASIC.wasm.all_tables def
	BASIC.gfx_operations def
end macro

end namespace
end namespace
