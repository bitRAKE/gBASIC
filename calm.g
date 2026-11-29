; calm.g -- additions to the CALM command set used throughout gBASIC
;	(initsym/asm are the idioms of xcalm.inc; upstream core does not carry them)

if ~ defined gBASIC.calm
restore gBASIC.calm
gBASIC.calm = 1

; initsym var, text -- value given once, when the instruction is defined;
; names in the text keep the context of the instruction being defined
calminstruction calminstruction?.initsym? var*, val&
	publish var, val
end calminstruction

; asm line -- assemble a fixed line, with the context of the definition
calminstruction calminstruction?.asm? line&
	local	name, i
	initsym name, name.0
	match	name.i, name
	compute i, i+1
	arrange name, name.i
	publish name:, line
	arrange line, =assemble name
	assemble line
end calminstruction

; out pattern -- ARRANGE a line and assemble it
calminstruction calminstruction?.out? pattern&
	local	buf, cmd
	initsym buf, buf.text
	arrange cmd, =arrange buf=, pattern
	assemble cmd
	arrange cmd, =assemble buf
	assemble cmd
end calminstruction

end if
