; basic/x86.g -- projection: PE32 console program for 32-bit x86 Windows
;
;	fasm2 -i "include 'basic/x86.g'" -i "include 'basic/basic.g'" prog.gbas
;
; Plain fasmg needs the instruction set first:
;	fasmg -i "include 'format/format.inc'" -i "include 'basic/x86.g'" ...

include 'core.g'

irpv other, BASIC.TARGETS
	err 'gBASIC: an executable has to be the first projection'
end irpv

if defined BASIC.gui
	format PE GUI
else
	format PE console
end if
stack 1000000h,10000h

BASIC.BITS = 32

macro BASIC.native.movsxd_ dest,src
	mov	dest,src
end macro

include 'native.g'
