; native-rt.g -- runtime library of the native projections (included in namespace BASIC)
;	A routine is assembled only when something refers to it.
;	Float routines: argument and result in ST0, see ops-x87.md for the sequences.
;	Runtime code may use every register except WBP/WSP.

macro native.routine name
	if used run.name
	run.name:
end macro

macro native.endr!
	end if
end macro

macro native.frame			; locals at [wbp-32..wbp-1]
	push	wbp
	mov	wbp,wsp
	if BITS = 64
		and	wsp,-16
		sub	wsp,112
	else
		sub	wsp,40
	end if
end macro

macro native.unframe
	mov	wsp,wbp
	pop	wbp
	retn
end macro

; api Function, arguments -- each a machine word register, a number, [memory] or "addr address"
; acall [pointer], arguments -- the same through any pointer (x64)
macro native.api func*, args&
	match any, args
		native.acall [imp.func], args
	else
		call	[imp.func]
	end match
end macro

macro native.acall target*, args&
	if BITS = 64
		match any, args
			iterate arg, args
				match =addr a, arg
					if % = 1
						lea rcx,[a]
					else if % = 2
						lea rdx,[a]
					else if % = 3
						lea r8,[a]
					else if % = 4
						lea r9,[a]
					else
						lea rax,[a]
						mov [rsp+8*(%-1)],rax
					end if
				else
					if % = 1
						mov rcx,arg
					else if % = 2
						mov rdx,arg
					else if % = 3
						mov r8,arg
					else if % = 4
						mov r9,arg
					else
						match [m], arg
							mov rax,arg
							mov [rsp+8*(%-1)],rax
						else
							mov qword [rsp+8*(%-1)],arg
						end match
					end if
				end match
			end iterate
		end match
	else
		match any, args
			iterate arg, args
				indx %%-%+1
				match =addr a, arg
					lea eax,[a]
					push eax
				else match [m], arg
					push dword arg
				else
					push arg
				end match
			end iterate
		end match
	end if
	call	target
end macro

macro native.program_start
 namespace BASIC.native
	section '.text' code readable executable
	entry $
	if BITS = 64
		and	wsp,-16
	end if
	frame
	api	GetStdHandle, -11
	mov	[run.hout],wax
	api	SetConsoleOutputCP, 65001
	fninit
	fldcw	[run.cw53]
	if used run.timer
		api	QueryPerformanceFrequency, addr run.frequency
		api	QueryPerformanceCounter, addr run.start
	end if
	if used run.dptr
		lea	wax,[run.data]
		mov	[run.dptr],wax
	end if
	lea	wax,[run.err_return]
	push	wax
 end namespace
end macro

; do symbol, file, functions -- an add-on redefines this and calls the previous one
macro native.libraries do
	do KERNEL32, 'KERNEL32.DLL', GetStdHandle,WriteFile,ReadFile,ExitProcess,GetTickCount,QueryPerformanceCounter,QueryPerformanceFrequency,SetConsoleOutputCP,WideCharToMultiByte,MultiByteToWideChar
	do USER32, 'USER32.DLL', MessageBoxW
	do OLEAUT32, 'OLEAUT32.DLL', SysAllocStringLen,SysFreeString,VarBstrCat,VarBstrFromR4,VarBstrFromR8,VarBstrFromI4,VarR8FromStr
end macro

macro native.imports
 namespace BASIC.native
	section '.idata' import data readable
	macro thunks lib, file, names&
		local any
		any = 0
		iterate n, names
			if used imp.n
				any = 1
			end if
		end iterate
		if any
			dd 0,0,0,RVA imp.lib.name,RVA imp.lib.table
		end if
	end macro
	macro tables lib, file, names&
		local any
		any = 0
		iterate n, names
			if used imp.n
				any = 1
			end if
		end iterate
		if any
			align 8
			imp.lib.table:
			iterate n, names
				if used imp.n
					if BITS = 64
						imp.n dq RVA imp.lib.n
					else
						imp.n dd RVA imp.lib.n
					end if
				end if
			end iterate
			dq 0
			iterate n, names
				if used imp.n
					align 2
					imp.lib.n db 0,0,`n,0
				end if
			end iterate
			imp.lib.name db file,0
		end if
	end macro
	libraries thunks
	dd 0,0,0,0,0
	libraries tables
 end namespace
end macro

macro native.data_fixed
 namespace BASIC.native
	run.seed dd 327680
	run.outn dd 0
 end namespace
end macro

macro native.data_space
 namespace BASIC.native
	align 8
	run.written: rb 8
	run.hout: rb 8
	run.hin: rb 8
	run.dptr: rb 8
	if used run.timer
		run.frequency: rb 8
		run.start: rb 8
	end if
	run.outbuf rb 8192
	if used run.inbuf
		run.inbuf rb 4096
		run.inwide rw 4096
	end if
 end namespace
end macro

macro native.runtime
 namespace BASIC.native

	; ---- errors
	iterate <name,text>, \
		bounds,'Subscript out of range', zero,'Division by zero', overflow,'Overflow', \
		illegal,'Illegal function call', return,'RETURN without GOSUB', data,'Out of DATA', \
		type,'Type mismatch in DATA', eof,'Input past end'
		routine err_#name
			lea	wbx,[run.msg_#name]
			jmp	run.fatal
		endr
		if used run.msg_#name
			align 4
			dd 2*(lengthof text)
			run.msg_#name:
			repeat lengthof text
				dw ((text) shr (8*(%-1))) and 0FFh
			end repeat
			dw 0
		end if
	end iterate

	routine fatal			; WBX = message
		frame
		lea	wax,[run.msg_head]
		call	run.print_l
		mov	wax,wbx
		call	run.print_l
		call	run.newline
		call	run.flush
		addon_fatal
		if defined BASIC.gui
			api	MessageBoxW, 0, wbx, addr run.msg_title, 10h
		end if
		api	ExitProcess, 1
		if defined BASIC.gui
			run.msg_title: dw 'R','u','n','t','i','m','e',' ','e','r','r','o','r',0
		end if
		align 4
		dd 2*15
		run.msg_head:
		iterate c, 'R','u','n','t','i','m','e',' ','e','r','r','o','r',':',' '
			dw c
		end iterate
		dw 0
	endr

	run.finish:
		frame
		call	run.flush
		addon_exit
		api	ExitProcess, 0

	; ---- output
	run.flush:
		frame
		mov	edi,[run.outn]
		test	edi,edi
		jz	.empty
		mov	wsi,[run.hout]
		api	WriteFile, wsi, addr run.outbuf, wdi, addr run.written, 0
		mov	dword [run.outn],0
	.empty: unframe

	run.newline:
		cmp	dword [run.outn],8192-2
		jbe	.room
		call	run.flush
	.room:	mov	ecx,[run.outn]
		lea	wdx,[run.outbuf]
		mov	word [wdx+wcx],0A0Dh
		add	dword [run.outn],2
		retn

	routine print_l 		; WAX = string, not consumed; keeps WBX
		test	wax,wax
		jz	.nil
		frame
		mov	[wbp-8],wbx
		mov	wsi,wax
		mov	ebx,[wax-4]
		shr	ebx,1
	.chunk: test	ebx,ebx
		jz	.done
		cmp	dword [run.outn],8192-3072
		jbe	.room
		mov	[wbp-16],wsi
		mov	[wbp-24],wbx
		call	run.flush
		mov	wsi,[wbp-16]
		mov	wbx,[wbp-24]
	.room:	mov	edi,ebx
		cmp	edi,1000
		jbe	.fits
		mov	edi,1000
		; do not cut a surrogate pair
		movzx	eax,word [wsi+wdi*2-2]
		and	eax,0FC00h
		cmp	eax,0D800h
		jne	.fits
		dec	edi
	.fits:	mov	eax,[run.outn]
		lea	wcx,[run.outbuf]
		add	wcx,wax
		mov	[wbp-32],wcx
		mov	wdx,wcx
		api	WideCharToMultiByte, 65001, 0, wsi, wdi, [wbp-32], 3072, 0, 0
		add	[run.outn],eax
		lea	wsi,[wsi+wdi*2]
		sub	ebx,edi
		jmp	.chunk
	.done:	mov	wbx,[wbp-8]
		unframe
	.nil:	retn
	endr

	routine print_s 		; WAX = string, consumed
		push	wax
		call	run.print_l
		pop	wax
		jmp	run.free
	endr

	routine print_i
		call	run.istr
		jmp	run.print_s
	endr

	routine print_f
		call	run.fstr
		jmp	run.print_s
	endr

	routine print_d
		call	run.dstr
		jmp	run.print_s
	endr

	; ---- strings (BSTR; nil = empty)
	routine free
		test	wax,wax
		jz	.nil
		frame
		api	SysFreeString, wax
		unframe
	.nil:	retn
	endr

	routine dup
		test	wax,wax
		jz	.nil
		mov	ecx,[wax-4]
		shr	ecx,1
		jz	.empty
		frame
		mov	edx,ecx
		api	SysAllocStringLen, wax, wdx
		unframe
	.empty: xor	eax,eax
	.nil:	retn
	endr

	routine cat			; WCX + WAX
		test	wcx,wcx
		jz	.nil
		test	wax,wax
		jz	.left
		frame
		mov	wbx,wcx
		mov	wsi,wax
		api	VarBstrCat, wbx, wsi, addr wbp-8
		mov	wax,wbx
		call	run.free
		mov	wax,wsi
		call	run.free
		mov	wax,[wbp-8]
		unframe
	.left:	mov	wax,wcx
	.nil:	retn
	endr

	routine scmp			; WCX ? WAX -> EAX = -1, 0, 1
		push	wcx
		push	wax
		mov	wsi,wcx
		mov	wdi,wax
		xor	ecx,ecx
		test	wsi,wsi
		jz	.nil1
		mov	ecx,[wsi-4]
	.nil1:	xor	edx,edx
		test	wdi,wdi
		jz	.nil2
		mov	edx,[wdi-4]
	.nil2:	shr	ecx,1
		shr	edx,1
		mov	ebx,ecx
		sub	ebx,edx 	; decides when one is a prefix of the other
		cmp	ecx,edx
		jbe	.min
		mov	ecx,edx
	.min:	jecxz	.end
	.unit:	movzx	eax,word [wsi]
		movzx	edx,word [wdi]
		add	wsi,2
		add	wdi,2
		cmp	eax,edx
		jne	.diff
		dec	ecx
		jnz	.unit
		jmp	.end
	.diff:	sub	eax,edx
		mov	ebx,eax
	.end:	sar	ebx,1		; sign survives, zero handled below
		jnz	.sign
		adc	ebx,ebx
	.sign:	pop	wax
		push	wbx
		call	run.free
		pop	wbx
		pop	wax
		push	wbx
		call	run.free
		pop	wax
		retn
	endr

	routine len
		xor	ebx,ebx
		test	wax,wax
		jz	.nil
		mov	ebx,[wax-4]
		shr	ebx,1
		call	run.free
	.nil:	mov	eax,ebx
		retn
	endr

	routine asc
		test	wax,wax
		jz	run.err_illegal
		cmp	dword [wax-4],0
		je	run.err_illegal
		movzx	ebx,word [wax]
		call	run.free
		mov	eax,ebx
		retn
	endr

	routine chr
		cmp	eax,0FFFFh
		ja	run.err_illegal
		frame
		mov	[wbp-8],eax
		api	SysAllocStringLen, addr wbp-8, 1
		unframe
	endr

	; part of a string: WCX = string (consumed), EDX = first unit, EAX = count (both valid)
	routine part
		test	eax,eax
		jz	.none
		frame
		mov	wbx,wcx
		lea	wcx,[wbx+wdx*2]
		mov	edx,eax
		api	SysAllocStringLen, wcx, wdx
		mov	[wbp-8],wax
		mov	wax,wbx
		call	run.free
		mov	wax,[wbp-8]
		unframe
	.none:	mov	wax,wcx
		call	run.free
		xor	eax,eax
		retn
	endr

	routine slen			; WCX = string -> EBX = units
		xor	ebx,ebx
		test	wcx,wcx
		jz	.nil
		mov	ebx,[wcx-4]
		shr	ebx,1
	.nil:	retn
	endr

	routine left			; WCX = string, EAX = count
		test	eax,eax
		js	run.err_illegal
		call	run.slen
		xor	edx,edx
		cmp	eax,ebx
		jbe	run.part
		mov	eax,ebx
		jmp	run.part
	endr

	routine right
		test	eax,eax
		js	run.err_illegal
		call	run.slen
		cmp	eax,ebx
		jbe	.ok
		mov	eax,ebx
	.ok:	mov	edx,ebx
		sub	edx,eax
		jmp	run.part
	endr

	routine mid			; WCX = string, EDX = start from 1, EAX = count
		test	eax,eax
		js	run.err_illegal
		dec	edx
		js	run.err_illegal
		call	run.slen
		sub	ebx,edx
		ja	.some
		xor	eax,eax
		jmp	run.part
	.some:	cmp	eax,ebx
		jbe	run.part
		mov	eax,ebx
		jmp	run.part
	endr

	routine instr			; position of WAX in WCX
		push	wcx
		push	wax
		call	run.slen
		mov	wsi,wcx
		mov	wdi,wax
		xor	edx,edx
		test	wdi,wdi
		jz	.nil
		mov	edx,[wdi-4]
		shr	edx,1
	.nil:	xor	eax,eax 	; candidate position
	.try:	lea	ecx,[eax+edx]
		cmp	ecx,ebx
		ja	.none
		push	wdx
		push	wbx
		push	wsi
		push	wdi
		lea	wsi,[wsi+wax*2]
		mov	ecx,edx
		cmp	eax,eax 	; nothing to compare = equal
		repe	cmpsw
		pop	wdi
		pop	wsi
		pop	wbx
		pop	wdx
		je	.found
		inc	eax
		jmp	.try
	.found: inc	eax
		jmp	.end
	.none:	xor	eax,eax
	.end:	pop	wcx
		push	wax
		mov	wax,wcx
		call	run.free
		pop	wbx
		pop	wax
		push	wbx
		call	run.free
		pop	wax
		retn
	endr

	iterate <name,first,last>, ucase,'a','z', lcase,'A','Z'
		routine name		; ASCII letters, in place: the string is owned
			test	wax,wax
			jz	.nil
			mov	ecx,[wax-4]
			shr	ecx,1
			jecxz	.nil
			mov	wdx,wax
		.unit:	movzx	ebx,word [wdx]
			sub	ebx,first
			cmp	ebx,last-first
			ja	.skip
			xor	word [wdx],20h
		.skip:	add	wdx,2
			dec	ecx
			jnz	.unit
		.nil:	retn
		endr
	end iterate

	; ---- numbers <-> strings: the Automation conversions, locale fixed to en-US
	routine istr
		frame
		movsxd_ wcx,eax
		api	VarBstrFromI4, wcx, 409h, 80000000h, addr wbp-8
		mov	wax,[wbp-8]
		unframe
	endr

	routine fstr
		frame
		fldz
		faddp	st1,st0
		fstp	dword [wbp-16]
		mov	eax,[wbp-16]
		mov	ecx,eax
		and	ecx,7F800000h
		cmp	ecx,7F800000h
		je	run.err_overflow
		if BITS = 64
			db	66h,0Fh,6Eh,0C0h	; movd xmm0,eax
			mov	edx,409h
			mov	r8d,80000000h
			lea	r9,[rbp-8]
			call	[imp.VarBstrFromR4]
		else
			lea	edx,[ebp-8]
			push	edx
			push	80000000h
			push	409h
			push	eax
			call	[imp.VarBstrFromR4]
		end if
		mov	wax,[wbp-8]
		unframe
	endr

	routine dstr
		frame
		fldz			; -0 + 0 = 0: the two versions of OLEAUT32 disagree about -0
		faddp	st1,st0
		fstp	qword [wbp-16]
		mov	eax,[wbp-12]
		and	eax,7FF00000h
		cmp	eax,7FF00000h
		je	run.err_overflow
		if BITS = 64
			mov	rax,[wbp-16]
			db	66h,48h,0Fh,6Eh,0C0h	; movq xmm0,rax: no SSE2 include needed
			mov	edx,409h
			mov	r8d,80000000h
			lea	r9,[rbp-8]
			call	[imp.VarBstrFromR8]
		else
			lea	eax,[ebp-8]
			push	eax
			push	80000000h
			push	409h
			push	dword [ebp-12]
			push	dword [ebp-16]
			call	[imp.VarBstrFromR8]
		end if
		mov	wax,[wbp-8]
		unframe
	endr

	; VAL: longest numeric prefix, copied to a buffer the conversion accepts whole
	routine val
		push	wax
		sub	wsp,160
		mov	wsi,wax
		mov	wdi,wsp
		xor	ebx,ebx 	; digits seen
		test	wsi,wsi
		jz	.done
	.space: movzx	eax,word [wsi]
		cmp	eax,' '
		je	.skip
		cmp	eax,9
		jne	.sign
	.skip:	add	wsi,2
		jmp	.space
	.sign:	cmp	eax,'-'
		je	.signed
		cmp	eax,'+'
		jne	.int
	.signed:
		call	.copy
	.int:	call	.digits
		cmp	word [wsi],'.'
		jne	.exp
		mov	eax,'.'
		call	.copy
		call	.digits
	.exp:	test	ebx,ebx
		jz	.done
		movzx	eax,word [wsi]
		or	eax,20h
		cmp	eax,'e'
		jne	.done
		; only with at least one digit after it
		mov	wcx,wsi
		add	wcx,2
		movzx	eax,word [wcx]
		cmp	eax,'+'
		je	.esign
		cmp	eax,'-'
		jne	.edigit
	.esign: add	wcx,2
	.edigit:
		movzx	eax,word [wcx]
		sub	eax,'0'
		cmp	eax,9
		ja	.done
		mov	eax,'e'
		call	.copy
		movzx	eax,word [wsi]
		cmp	eax,'9'
		ja	.more
		cmp	eax,'0'
		jae	.more
		call	.copy
	.more:	call	.digits
	.done:	mov	word [wdi],0
		test	ebx,ebx
		jz	.zero
		mov	wsi,wsp
		frame
		api	VarR8FromStr, wsi, 409h, 80000000h, addr wbp-8
		fld	qword [wbp-8]
		mov	wsp,wbp
		pop	wbp
		test	eax,eax
		jns	.free
		fstp	st0
	.zero:	fldz
	.free:	add	wsp,160
		pop	wax
		jmp	run.free
	.digits:
		movzx	eax,word [wsi]
		lea	ecx,[eax-'0']
		cmp	ecx,9
		ja	.no
		inc	ebx
		call	.copy
		jmp	.digits
	.copy:	add	wsi,2
		lea	wcx,[wsp+W+150]
		cmp	wdi,wcx
		jae	.no
		mov	[wdi],ax
		add	wdi,2
	.no:	retn
	endr

	; ---- input: one line per variable
	routine input_s
		frame
		call	run.flush
		if BITS = 64
			cmp	qword [run.hin],0
		else
			cmp	dword [run.hin],0
		end if
		jne	.open
		api	GetStdHandle, -10
		mov	[run.hin],wax
	.open:	xor	ebx,ebx
	.byte:	lea	wdx,[run.inbuf]
		add	wdx,wbx
		mov	wsi,[run.hin]
		mov	[wbp-16],wdx
		api	ReadFile, wsi, [wbp-16], 1, addr run.written, 0
		test	eax,eax
		jz	.eof
		cmp	dword [run.written],0
		je	.eof
		lea	wdx,[run.inbuf]
		mov	al,[wdx+wbx]
		cmp	al,10
		je	.line
		cmp	al,13
		je	.byte
		cmp	ebx,4000
		jae	.byte
		inc	ebx
		jmp	.byte
	.eof:	test	ebx,ebx
		jz	run.err_eof
	.line:	api	MultiByteToWideChar, 65001, 0, addr run.inbuf, wbx, addr run.inwide, 4096
		mov	edx,eax
		test	edx,edx
		jz	.none
		api	SysAllocStringLen, addr run.inwide, wdx
		unframe
	.none:	xor	eax,eax
		unframe
	endr

	routine input_d
		call	run.input_s
		jmp	run.val
	endr

	routine input_i
		call	run.input_s
		call	run.val
		jmp	run.d2i
	endr

	; ---- DATA
	routine read_d
		mov	wcx,[run.dptr]
		cmp	dword [wcx],1
		je	run.err_type
		ja	run.err_data
		add	wcx,16
		mov	[run.dptr],wcx
		fld	qword [wcx-8]
		retn
	endr

	routine read_s
		mov	wcx,[run.dptr]
		cmp	dword [wcx],1
		jb	run.err_type
		ja	run.err_data
		add	wcx,16
		mov	[run.dptr],wcx
		mov	wax,[wcx-8]
		jmp	run.dup
	endr

	; ---- integer division: EAX by ECX
	routine idiv
		test	ecx,ecx
		jz	run.err_zero
		cmp	ecx,-1
		je	.neg
		cdq
		idiv	ecx
		retn
	.neg:	neg	eax
		retn
	endr

	routine mod
		test	ecx,ecx
		jz	run.err_zero
		cmp	ecx,-1
		je	.zero
		cdq
		idiv	ecx
		mov	eax,edx
		retn
	.zero:	xor	eax,eax
		retn
	endr

	; ---- floating point
	align 8
	run.k31 dq 4.656612873077392578125e-10	; 2^-31
	run.k24 dd 5.9604644775390625e-8	; 2^-24
	run.cw53 dw 027Fh		; 53-bit precision: results agree with stored doubles
	run.cw64 dw 037Fh		; 64-bit precision inside EXP and **
	run.cwfloor dw 067Fh
	run.cwtrunc dw 0E7Fh

	routine d2i			; round to even, range checked
		sub	wsp,8
		fistp	qword [wsp]
		mov	eax,[wsp]
		mov	edx,[wsp+4]
		add	wsp,8
		mov	ecx,eax
		sar	ecx,31
		cmp	ecx,edx
		jne	run.err_overflow
		retn
	endr

	routine nonzero
		ftst
		fnstsw	ax
		sahf
		je	run.err_zero
		retn
	endr

	routine sgn
		ftst
		fnstsw	ax
		sahf
		fstp	st0
		mov	eax,0
		je	.done
		mov	eax,1
		ja	.done
		mov	eax,-1
	.done:	retn
	endr

	routine int
		fldcw	[run.cwfloor]
		frndint
		fldcw	[run.cw53]
		retn
	endr

	routine fix
		fldcw	[run.cwtrunc]
		frndint
		fldcw	[run.cw53]
		retn
	endr

	; the precision control does not reach the transcendental instructions: without this
	; X = SIN(1) : X = SIN(1) compares 53 bits with 64
	routine double
		sub	wsp,8
		fstp	qword [wsp]
		fld	qword [wsp]
		add	wsp,8
		retn
	endr

	routine atn
		fld1
		fpatan
		jmp	run.double
	endr

	routine sqr
		ftst
		fnstsw	ax
		sahf
		jb	run.err_illegal
		fsqrt
		retn
	endr

	routine log
		ftst
		fnstsw	ax
		sahf
		jbe	run.err_illegal
		fldln2
		fxch
		fyl2x
		jmp	run.double
	endr

	iterate <name,op>, sin,fsin, cos,fcos
		routine name
			op
			fnstsw	ax
			test	ah,4		; C2: |x| >= 2^63
			jnz	run.err_illegal
			jmp	run.double
		endr
	end iterate

	routine tan
		fptan
		fnstsw	ax
		test	ah,4
		jnz	run.err_illegal
		fstp	st0
		jmp	run.double
	endr

	routine exp
		fldcw	[run.cw64]
		fldl2e
		fmulp	st1,st0
		call	run.exp2
		fldcw	[run.cw53]
		jmp	run.double
	endr

	routine exp2			; 2^ST0, |fraction| <= 1/2
		fld	st0
		frndint
		fsub	st1,st0
		fxch
		f2xm1
		fld1
		faddp	st1,st0
		fscale
		fstp	st1
		retn
	endr

	routine pow			; ST0 ** ST1
		; integer exponents by repeated squaring, so that 3 ** 5 is exact
		fld	st1
		frndint
		fcomp	st2
		fnstsw	ax
		sahf
		jne	.real
		fld	st1
		sub	wsp,8
		fistp	qword [wsp]
		mov	eax,[wsp]
		mov	edx,[wsp+4]
		add	wsp,8
		mov	ecx,eax
		sar	ecx,31
		cmp	ecx,edx
		jne	.real
		fstp	st1		; ST0 = base
		mov	ecx,eax
		test	ecx,ecx
		jns	.abs
		push	wax
		call	run.nonzero
		pop	wax
		neg	ecx
	.abs:	fld1			; result, base
	.loop:	shr	ecx,1
		jnc	.even
		fmul	st0,st1
	.even:	test	ecx,ecx
		jz	.end
		fxch
		fmul	st0,st0
		fxch
		jmp	.loop
	.end:	fstp	st1
		test	eax,eax
		jns	.done
		fld1
		fdivrp	st1,st0
	.done:	retn
	.real:	ftst
		fnstsw	ax
		sahf
		jb	run.err_illegal
		je	.zero
		fldcw	[run.cw64]
		fyl2x			; ST1 * log2(ST0)
		call	run.exp2
		fldcw	[run.cw53]
		jmp	run.double
	.zero:	fstp	st0
		ftst
		fnstsw	ax
		sahf
		jb	run.err_zero
		fstp	st0
		fldz
		retn
	endr

	routine rnd
		imul	eax,[run.seed],1664525
		add	eax,1013904223
		mov	[run.seed],eax
		retn
	endr

	routine rnd_d
		call	run.rnd
		shr	eax,1
		push	wax
		fild	dword [wsp]
		fmul	qword [run.k31]
		pop	wax
		retn
	endr

	routine rnd_f			; the same number, cut off after 24 bits: never 1
		call	run.rnd
		shr	eax,8
		push	wax
		fild	dword [wsp]
		fmul	dword [run.k24]
		pop	wax
		retn
	endr

	routine timer			; seconds since the program was started
		frame
		api	QueryPerformanceCounter, addr wbp-8
		fild	qword [wbp-8]
		fild	qword [run.start]
		fsubp	st1,st0
		fild	qword [run.frequency]
		fdivp	st1,st0
		unframe
	endr

	routine clock
		frame
		api	GetTickCount
		unframe
	endr

 end namespace
end macro
