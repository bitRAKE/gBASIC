; basic-x64.g -- projection: PE32+ console program for x86-64 Windows
;	needs fasmg's examples\x86\include on the INCLUDE path

include 'core.g'

irpv other, BASIC.TARGETS
	err 'gBASIC: an executable has to be the first projection'
end irpv

include 'format/format.inc'
format PE64 console
include 'ext/sse2.inc'

BASIC.BITS = 64

macro BASIC.native.movsxd_ dest,src
	movsxd	dest,src
end macro

include 'native.g'
