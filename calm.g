; calm.g -- additions to the CALM command set used throughout gBASIC
;
; The namespace of CALM commands is shared with everything else in the assembly, and an
; instruction defined once is forward-referenced even by text in front of it: a command
; named OUT would turn every label "out:" of x86-2.inc into a call. Hence the prefix;
; basic.g removes the commands again once everything has been defined.

if ~ defined gBASIC.calm
restore gBASIC.calm
gBASIC.calm = 1

; gbinitsym var, text -- value given once, when the instruction is defined;
; names in the text keep the context of the instruction being defined
calminstruction calminstruction?.gbinitsym? var*, val&
	publish var, val
end calminstruction

; gbasm line -- assemble a fixed line, with the context of the definition
calminstruction calminstruction?.gbasm? line&
	local	name, i
	gbinitsym name, name.0
	match	name.i, name
	compute i, i+1
	arrange name, name.i
	publish name:, line
	arrange line, =assemble name
	assemble line
end calminstruction

; gbout pattern -- ARRANGE a line and assemble it
calminstruction calminstruction?.gbout? pattern&
	local	buf, cmd
	gbinitsym buf, buf.text
	arrange cmd, =arrange buf=, pattern
	assemble cmd
	arrange cmd, =assemble buf
	assemble cmd
end calminstruction

end if
