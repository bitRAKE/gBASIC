; basic-x86.g -- projection: PE32 console program for 32-bit x86 Windows
;	needs fasmg's examples\x86\include on the INCLUDE path

include 'core.g'

irpv other, BASIC.TARGETS
	err 'gBASIC: an executable has to be the first projection'
end irpv

include 'format/format.inc'
format PE console

BASIC.BITS = 32

macro BASIC.native.movsxd_ dest,src
	mov	dest,src
end macro

include 'native.g'
