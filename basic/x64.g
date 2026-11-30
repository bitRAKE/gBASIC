; basic/x64.g -- projection: PE32+ console program for x86-64 Windows
;
;	fasm2 -i "include 'basic/x64.g'" -i "include 'basic/basic.g'" prog.gbas
;
; Plain fasmg needs the instruction set first:
;	fasmg -i "include 'format/format.inc'" -i "include 'basic/x64.g'" ...

include 'core.g'

irpv other, BASIC.TARGETS
	err 'gBASIC: an executable has to be the first projection'
end irpv

if defined BASIC.gui
	format PE64 GUI
else
	format PE64 console
end if
stack 1000000h,10000h

BASIC.BITS = 64

macro BASIC.native.movsxd_ dest,src
	movsxd	dest,src
end macro

include 'native.g'
