; window.g -- graphics for the x64 projection: window, input, primitive records
;
; A back-end (vulkan.g, opengl.g, dx12.g) is included before this file and provides
;	gfx.api_init	canvas of [gfx.w] x [gfx.h] pixels for the window [gfx.hwnd]
;	gfx.api_flush	draw the [gfx.count] records at [gfx.batch] into the canvas, wait
;	gfx.api_flip	draw them and show the canvas; [gfx.batch] may move
;	gfx.api_read	ECX, EDX = pixel -> EAX = RGBA8, nothing is pending
;	gfx.api_idle	wait for the GPU
; as the macros BACKEND.code, BACKEND.data and BACKEND.libraries, where BACKEND is gfx_api.
;
; Records are 40 bytes, see shaders/prim.slang. Pixel (x,y) covers x..x+1, y..y+1.

include 'table.g'

namespace BASIC

if ~ definite BITS
	err 'gBASIC: include the target (basic-x64.g) before its graphics back-end'
	?BITS = 64
else if BITS <> 64
	err 'gBASIC: native graphics need basic-x64.g'
end if

namespace native

?gfx = 1

GFX.FRAMES = 2
GFX.MAX = 16384 			; records per frame; more are drawn in several steps
GFX.SIZE = 40
; -i "GFX_DEBUG = 1" in front turns the debug layers on
if definite GFX_DEBUG
	GFX.DEBUG = GFX_DEBUG
else
	GFX.DEBUG = 0
end if

; ---- operations: arguments on the machine stack, removed by the callee

?USED = 0 				; does the program draw at all?

macro gfx_op t, op, args, res
	calminstruction t.op
		local	r
		gbinitsym r, res
		compute USED, 1
		call	flush_all
		gbasm	call gfx.op
		compute R, 0
		match	=none, r
		jyes	done
		compute R, R_INT
		match	=i, r
		jyes	done
		compute R, R_STR
	  done:
	end calminstruction
end macro
gfx_operations gfx_op

; ---- helpers

macro com object*, slot*, args& 	; call a COM method: com [pointer], index, arguments
	match any, args
		comargs object, args
	else
		mov	rcx,object
	end match
	mov	rax,[rcx]
	call	qword [rax+8*(slot)]
end macro

macro comargs object, args&
	iterate arg, args
		match =addr a, arg
			if % = 1
				lea	rdx,[a]
			else if % = 2
				lea	r8,[a]
			else if % = 3
				lea	r9,[a]
			else
				lea	rax,[a]
				mov	[rsp+8*%],rax
			end if
		else if % = 1
			mov	rdx,arg
		else if % = 2
			mov	r8,arg
		else if % = 3
			mov	r9,arg
		else
			match [m], arg
				mov	rax,arg
				mov	[rsp+8*%],rax
			else
				mov	qword [rsp+8*%],arg
			end match
		end if
	end iterate
	mov	rcx,object
end macro

macro bigframe size*
	push	rbp
	mov	rbp,rsp
	and	rsp,-16
	sub	rsp,(size+15) and not 15
end macro

macro fail text*			; end the program with a message
	local	m, skip
	lea	rbx,[m]
	jmp	run.fatal
	align	4
	dd	2*(lengthof text)
	m:
	repeat lengthof text
		dw ((text) shr (8*(%-1))) and 0FFh
	end repeat
	dw	0
	skip:
end macro

macro must text*			; EAX < 0 is a failure
	local	ok
	test	eax,eax
	jns	ok
	fail	text
	ok:
end macro

macro must_have text*			; RAX = 0 is a failure
	local	ok
	test	rax,rax
	jnz	ok
	fail	text
	ok:
end macro

; a double argument as a float: at distance N from RBP, scaled and shifted
macro single reg*, n*
	cvtsd2ss reg,qword [rbp+n]
end macro

macro libraries do
	libraries do
	gfx_api.libraries do
	do USER32, 'USER32.DLL', RegisterClassExW,CreateWindowExW,DefWindowProcW,PeekMessageW,TranslateMessage,DispatchMessageW,	\
		ShowWindow,AdjustWindowRectEx,LoadCursorW,GetAsyncKeyState,GetForegroundWindow,GetClientRect,SetProcessDpiAwarenessContext,GetDC
	do GFXKERNEL, 'KERNEL32.DLL', GetModuleHandleW,GetEnvironmentVariableA,Sleep
end macro

macro addon_exit
	addon_exit
	if USED
		cmp	qword [gfx.hwnd],0
		je	@f
		call	gfx.api_idle
	@@:
	end if
end macro

macro addon_code
 BASIC.native.addon_code
 namespace BASIC.native
 if USED

	gfx.need_screen:
		cmp	qword [gfx.hwnd],0
		je	run.err_illegal
		retn

	; SCREEN width, height, title$
	gfx.screen:
		bigframe 160
		cmp	qword [gfx.hwnd],0
		jne	run.err_illegal
		mov	eax,[rbp+32]
		lea	ecx,[rax-1]
		cmp	ecx,16384-1
		ja	run.err_illegal
		mov	[gfx.w],rax
		mov	edx,[rbp+24]
		lea	ecx,[rdx-1]
		cmp	ecx,16384-1
		ja	run.err_illegal
		mov	[gfx.h],rdx
		mov	[gfx.client],eax
		mov	[gfx.client+4],edx
		cvtsi2ss xmm0,eax
		movss	[gfx.fsize],xmm0
		cvtsi2ss xmm0,edx
		movss	[gfx.fsize+4],xmm0
		api	SetProcessDpiAwarenessContext, -4
		api	GetModuleHandleW, 0
		mov	[gfx.class+24],rax
		mov	[gfx.instance],rax
		api	LoadCursorW, 0, 32512
		mov	[gfx.class+40],rax
		api	RegisterClassExW, addr gfx.class
		mov	eax,dword [gfx.w]
		mov	[gfx.bounds+8],eax
		mov	eax,dword [gfx.h]
		mov	[gfx.bounds+12],eax
		api	AdjustWindowRectEx, addr gfx.bounds, 0CF0000h, 0, 0
		mov	esi,[gfx.bounds+8]
		sub	esi,[gfx.bounds]
		mov	edi,[gfx.bounds+12]
		sub	edi,[gfx.bounds+4]
		mov	rbx,[rbp+16]
		test	rbx,rbx
		jnz	@f
		lea	rbx,[gfx.class_name]
	@@:	api	CreateWindowExW, 0, addr gfx.class_name, rbx, 0CF0000h, -80000000h, -80000000h, rsi, rdi, 0, 0, [gfx.instance], 0
		must_have 'Cannot create the window'
		mov	[gfx.hwnd],rax
		mov	rax,[rbp+16]
		call	run.free
		mov	dword [gfx.colour],-1
		; GBASIC_GPU=n selects an adapter
		mov	dword [gfx.adapter],-1
		api	GetEnvironmentVariableA, addr gfx.env_gpu, addr gfx.text, 8
		cmp	eax,1
		jne	@f
		movzx	eax,byte [gfx.text]
		sub	eax,'0'
		mov	[gfx.adapter],eax
	@@:	call	gfx.api_init
		mov	dword [gfx.count],0
		call	gfx.clear_black
		mov	rsp,rbp
		pop	rbp
		retn	24

	gfx.clear_black:
		call	gfx.new
		mov	ecx,0FF000000h
	gfx.cover:			; RAX = record, ECX = colour: the whole canvas
		mov	qword [rax],0
		movss	xmm0,[gfx.fsize]
		movss	[rax+8],xmm0
		movss	xmm0,[gfx.fsize+4]
		movss	[rax+12],xmm0
		mov	dword [rax+24],0
		mov	dword [rax+28],0
		mov	[rax+32],ecx
		retn

	gfx.new:			; -> RAX = next record, in the current colour
		call	gfx.need_screen
		mov	eax,[gfx.count]
		cmp	eax,GFX.MAX
		jb	@f
		call	gfx.flush
		xor	eax,eax
	@@:	inc	dword [gfx.count]
		lea	eax,[rax*5]
		shl	eax,3
		add	rax,[gfx.batch]
		mov	ecx,[gfx.colour]
		mov	[rax+32],ecx
		mov	byte [gfx.dirty],1
		retn

	gfx.flush:			; draw what is recorded, wait until it is done
		cmp	dword [gfx.count],0
		je	@f
		call	gfx.api_flush
		mov	dword [gfx.count],0
	@@:	retn

	gfx.pack:			; XMM0..XMM3 = r g b a (double) -> ECX = RGBA8
		xor	ecx,ecx
		movq	rax,xmm3
		call	gfx.byte
		movq	rax,xmm2
		call	gfx.byte
		movq	rax,xmm1
		call	gfx.byte
		movq	rax,xmm0
	gfx.byte:
		movq	xmm4,rax
		maxsd	xmm4,[gfx.zero]
		minsd	xmm4,[gfx.one]
		mulsd	xmm4,[gfx.c255]
		cvtsd2si eax,xmm4
		shl	ecx,8
		or	ecx,eax
		retn

	; COLOR r, g, b, a
	gfx.color:
		push	rbp
		mov	rbp,rsp
		call	gfx.need_screen
		movsd	xmm0,[rbp+40]
		movsd	xmm1,[rbp+32]
		movsd	xmm2,[rbp+24]
		movsd	xmm3,[rbp+16]
		call	gfx.pack
		mov	[gfx.colour],ecx
		pop	rbp
		retn	32

	; CLS r, g, b: nothing recorded so far can be seen any more
	gfx.cls:
		push	rbp
		mov	rbp,rsp
		mov	dword [gfx.count],0
		call	gfx.new
		mov	rbx,rax
		movsd	xmm0,[rbp+32]
		movsd	xmm1,[rbp+24]
		movsd	xmm2,[rbp+16]
		movsd	xmm3,[gfx.one]
		call	gfx.pack
		mov	rax,rbx
		call	gfx.cover
		pop	rbp
		retn	24

	; PSET x, y
	gfx.pset:
		push	rbp
		mov	rbp,rsp
		call	gfx.new
		single	xmm0,24
		single	xmm1,16
		roundss xmm0,xmm0,1
		roundss xmm1,xmm1,1
		movss	[rax],xmm0
		movss	[rax+4],xmm1
		addss	xmm0,[gfx.fone]
		addss	xmm1,[gfx.fone]
		movss	[rax+8],xmm0
		movss	[rax+12],xmm1
		mov	dword [rax+24],0
		mov	dword [rax+28],0
		pop	rbp
		retn	16

	; LINE x1, y1, x2, y2, width: from pixel centre to pixel centre
	gfx.line:
		push	rbp
		mov	rbp,rsp
		call	gfx.new
		repeat 4, n:0
			single	xmm0,48-8*n
			addss	xmm0,[gfx.fhalf]
			movss	[rax+4*n],xmm0
		end repeat
		single	xmm0,16
		mulss	xmm0,[gfx.fhalf]
		movss	[rax+24],xmm0
		mov	dword [rax+28],1
		pop	rbp
		retn	40

	; RECT x, y, width, height, radius
	gfx.rect:
		push	rbp
		mov	rbp,rsp
		call	gfx.new
		single	xmm0,48
		single	xmm1,40
		single	xmm2,32
		single	xmm3,24
		addss	xmm2,xmm0
		addss	xmm3,xmm1
		movss	[rax],xmm0
		movss	[rax+4],xmm1
		movss	[rax+8],xmm2
		movss	[rax+12],xmm3
		single	xmm0,16
		movss	[rax+24],xmm0
		mov	dword [rax+28],0
		pop	rbp
		retn	40

	; DISC x, y, radius: the pixel at that distance belongs to it
	gfx.disc:
		push	rbp
		mov	rbp,rsp
		call	gfx.new
		single	xmm0,32
		single	xmm1,24
		single	xmm2,16
		addss	xmm0,[gfx.fhalf]
		addss	xmm1,[gfx.fhalf]
		addss	xmm2,[gfx.fhalf]
		movss	[rax],xmm0
		movss	[rax+4],xmm1
		movss	[rax+24],xmm2
		mov	dword [rax+28],2
		pop	rbp
		retn	24

	; CIRCLE x, y, radius, width
	gfx.ring:
		push	rbp
		mov	rbp,rsp
		call	gfx.new
		single	xmm0,40
		single	xmm1,32
		single	xmm2,24
		single	xmm3,16
		addss	xmm0,[gfx.fhalf]
		addss	xmm1,[gfx.fhalf]
		mulss	xmm3,[gfx.fhalf]
		movss	[rax],xmm0
		movss	[rax+4],xmm1
		movss	[rax+8],xmm3
		mov	dword [rax+12],0
		movss	[rax+24],xmm2
		mov	dword [rax+28],3
		pop	rbp
		retn	32

	; TRIANGLE x1, y1, x2, y2, x3, y3
	gfx.triangle:
		push	rbp
		mov	rbp,rsp
		call	gfx.new
		repeat 6, n:0
			single	xmm0,56-8*n
			movss	[rax+4*n],xmm0
		end repeat
		mov	dword [rax+24],0
		mov	dword [rax+28],4
		pop	rbp
		retn	48

	; FLIP
	gfx.flip:
		frame
		call	gfx.need_screen
		cmp	byte [gfx.shown],0
		jne	@f
		mov	byte [gfx.shown],1
		call	run.flush
		api	ShowWindow, [gfx.hwnd], 5
		call	gfx.pump
	@@:	mov	byte [gfx.dirty],1
		call	gfx.api_flip
		mov	dword [gfx.count],0
		call	gfx.pump
		unframe

	gfx.pump:
		frame
	.next:	api	PeekMessageW, addr gfx.message, 0, 0, 0, 1
		test	eax,eax
		jz	.done
		api	TranslateMessage, addr gfx.message
		api	DispatchMessageW, addr gfx.message
		jmp	.next
	.done:	unframe

	; POINT(x, y) -> RRGGBB, -1 outside
	gfx.point:
		frame
		call	gfx.need_screen
		mov	ecx,[rbp+24]
		mov	edx,[rbp+16]
		cmp	ecx,dword [gfx.w]
		jae	.outside
		cmp	edx,dword [gfx.h]
		jae	.outside
		call	gfx.flush
		mov	ecx,[rbp+24]
		mov	edx,[rbp+16]
		call	gfx.api_read
		bswap	eax
		shr	eax,8
		jmp	.done
	.outside:
		or	eax,-1
	.done:	mov	rsp,rbp
		pop	rbp
		retn	16

	; KEY(virtual key code), only while the window has the focus
	gfx.key:
		frame
		call	gfx.need_screen
		api	GetForegroundWindow
		xor	ebx,ebx
		cmp	rax,[gfx.hwnd]
		jne	.done
		mov	ecx,[rbp+16]
		api	GetAsyncKeyState, rcx
		test	eax,8000h
		jz	.done
		dec	ebx
	.done:	mov	eax,ebx
		mov	rsp,rbp
		pop	rbp
		retn	8

	gfx.mousex:
		mov	eax,[gfx.mouse]
		imul	eax,dword [gfx.w]
		cdq
		idiv	dword [gfx.client]
		retn

	gfx.mousey:
		mov	eax,[gfx.mouse+4]
		imul	eax,dword [gfx.h]
		cdq
		idiv	dword [gfx.client+4]
		retn

	gfx.mouseb:
		mov	eax,[gfx.buttons]
		retn

	gfx.closed:
		movsx	eax,byte [gfx.close]
		retn

	; GPU$ -> name of the back-end and of the device
	gfx.gpu:
		frame
		call	gfx.need_screen
		lea	rdx,[gfx.name]
		xor	ebx,ebx
	.length:
		cmp	byte [rdx+rbx],0
		je	.known
		inc	ebx
		jmp	.length
	.known: api	MultiByteToWideChar, 65001, 0, addr gfx.name, rbx, addr gfx.wide, 256
		mov	edx,eax
		api	SysAllocStringLen, addr gfx.wide, rdx
		unframe

	; append the ASCII string RDX to gfx.name
	gfx.append:
		lea	rcx,[gfx.name]
	.end:	cmp	byte [rcx],0
		je	.copy
		inc	rcx
		jmp	.end
	.copy:	mov	al,[rdx]
		mov	[rcx],al
		inc	rdx
		inc	rcx
		test	al,al
		jnz	.copy
		retn

	gfx.window_proc:		; only volatile registers here
		cmp	edx,10h 	; WM_CLOSE
		je	.close
		cmp	edx,5		; WM_SIZE
		je	.size
		cmp	edx,200h	; WM_MOUSEMOVE
		jb	.default
		cmp	edx,208h	; ... WM_MBUTTONUP
		jbe	.mouse
	.default:
		jmp	[imp.DefWindowProcW]
	.close: mov	byte [gfx.close],-1
		xor	eax,eax
		retn
	.size:	movzx	eax,r9w
		shr	r9d,16
		mov	byte [gfx.resized],1
		mov	byte [gfx.hidden],1
		test	eax,eax
		jz	.ignore
		test	r9d,r9d
		jz	.ignore
		mov	byte [gfx.hidden],0
		mov	[gfx.client],eax
		mov	[gfx.client+4],r9d
	.ignore:
		xor	eax,eax
		retn
	.mouse: movsx	eax,r9w
		mov	[gfx.mouse],eax
		sar	r9d,16
		mov	[gfx.mouse+4],r9d
		mov	eax,r8d
		and	eax,3
		test	r8d,10h
		jz	@f
		or	eax,4
	@@:	mov	[gfx.buttons],eax
		xor	eax,eax
		retn

	gfx_api.code

 end if
 end namespace
end macro

macro addon_data
 BASIC.native.addon_data
 namespace BASIC.native
 if USED
	align 16
	gfx.class:
		dd	80,23h		; size, CS_OWNDC + redraw
		dq	gfx.window_proc
		dd	0,0
		dq	0,0,0,0,0,gfx.class_name,0
	gfx.zero dq 0.0
	gfx.one dq 1.0
	gfx.c255 dq 255.0
	gfx.fone dd 1.0
	gfx.fhalf dd 0.5
	gfx.bounds dd 0,0,0,0
	gfx.class_name:
		iterate c, 'g','B','A','S','I','C'
			dw c
		end iterate
		dw 0
	gfx.env_gpu db 'GBASIC_GPU',0
	align 16
	gfx.hwnd: dq 0
	gfx.instance: dq 0
	gfx.w: dq 0
	gfx.h: dq 0
	gfx.batch: dq 0
	gfx.fsize: dd 0,0
	gfx.count: dd 0
	gfx.colour: dd 0
	gfx.adapter: dd 0
	gfx.client: dd 0,0
	gfx.mouse: dd 0,0
	gfx.buttons: dd 0
	gfx.shown: db 0
	gfx.resized: db 0
	gfx.hidden: db 0
	gfx.close: db 0
	gfx.dirty: db 0
	gfx_api.data
	align 16
	gfx.message: rb 48
	gfx.text: rb 16
	gfx.name: rb 256
	gfx.wide: rw 256
 end if
 end namespace
end macro

end namespace

end namespace
