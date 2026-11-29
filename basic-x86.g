; basic-x86.g -- projection: PE32 console program for 32-bit x86 Windows
;
;	fasm2 -i "include 'basic-x86.g'" -i "include 'basic.g'" prog.gbas
;
; Plain fasmg needs the instruction set first:
;	fasmg -i "include 'format/format.inc'" -i "include 'basic-x86.g'" ...

include 'core.g'

irpv other, BASIC.TARGETS
	err 'gBASIC: an executable has to be the first projection'
end irpv

format PE console

BASIC.BITS = 32

macro BASIC.native.movsxd_ dest,src
	mov	dest,src
end macro

include 'native.g'
