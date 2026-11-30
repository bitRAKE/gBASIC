; window.g -- graphics for the x64 projection: window, input, state, primitive records
;
; A back-end (vulkan.g, opengl.g, dx12.g) is included before this file and provides
;	gfx.api_init	for the window [gfx.hwnd]
;	gfx.api_image	image ECX of gfx.iw[ECX] x gfx.ih[ECX] pixels; RDX = its pixels (FP16,
;			linear, premultiplied), 0 = transparent
;	gfx.api_submit	draw the [gfx.nruns] runs of records at [gfx.batch], without waiting;
;			move [gfx.batch] to a piece of memory that is free
;	gfx.api_flip	call gfx.present_record with the size of the window's image, draw
;			everything as above and show it
;	gfx.api_read	ECX = image, nothing is pending -> RAX = its pixels, EDX = bytes per row
;	gfx.api_idle	wait for the GPU
;	gfx.hdr 	1 if the window's image is (or would be) FP16 on a display in HDR mode
; as the macros BACKEND.code, BACKEND.data and BACKEND.libraries, where BACKEND is gfx_api.
;
; Images: 0 the canvas, 1.. those of the program, GFX.NONE a dummy for shapes. Each is FP16,
; linear, premultiplied, and can be drawn to and from. GFX.BACK means the window itself.
;
; A run is a piece of the batch that is drawn with the same settings, four dwords:
; first record, target, texture, blend mode. Records are 112 bytes, see shaders/core.glsl.

include 'table.g'

namespace BASIC

if ~ definite BITS
	err 'gBASIC: include the target (basic/x64.g) before its graphics back-end'
	?BITS = 64
else if BITS <> 64
	err 'gBASIC: native graphics need basic/x64.g'
end if

namespace native

?gfx = 1

GFX.CHUNKS = 4				; pieces of record memory, in turn
GFX.MAX = 16384 			; records in each
GFX.SIZE = 112
GFX.RUNS = 2048
GFX.IMAGES = 1024
GFX.NONE = GFX.IMAGES-1
GFX.BACK = GFX.IMAGES-2
GFX.BLENDS = 5
GFX.DEPTH = 64				; PUSH
; -i "GFX_DEBUG = 1" in front turns the debug layers on
if definite GFX_DEBUG
	GFX.DEBUG = GFX_DEBUG
else
	GFX.DEBUG = 0
end if

; ---- operations: arguments on the machine stack, eight bytes each, removed by the callee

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
		compute R, R_SNG
		compute UNR, 0
		match	=f, r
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

macro leave_ bytes*			; end of an operation that has a frame
	mov	rsp,rbp
	pop	rbp
	retn	bytes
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

macro single reg*, n*			; the argument at distance N from RBP
	movss	reg,dword [rbp+n]
end macro

macro libraries do
	libraries do
	gfx_api.libraries do
	do GFXUSER, 'USER32.DLL', RegisterClassExW,CreateWindowExW,DefWindowProcW,PeekMessageW,TranslateMessage,DispatchMessageW,	\
		ShowWindow,AdjustWindowRectEx,LoadCursorW,GetAsyncKeyState,GetForegroundWindow,GetClientRect,SetProcessDpiAwarenessContext,GetDC,	\
		MonitorFromWindow,GetDisplayConfigBufferSizes,QueryDisplayConfig,DisplayConfigGetDeviceInfo
	do GFXKERNEL, 'KERNEL32.DLL', GetModuleHandleW,GetEnvironmentVariableA,Sleep,VirtualAlloc,VirtualFree
	do GFXOLE, 'OLE32.DLL', CoInitializeEx,CoCreateInstance
	do GFXDXGI, 'DXGI.DLL', CreateDXGIFactory1
end macro

macro addon_exit
	addon_exit
	if USED
		cmp	qword [gfx.hwnd],0
		je	@f
		call	gfx.submit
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

	; fonts of the program: address, size
	gfx.fonts:
		mov	rax,[rsp+16]
		mov	[gfx.font_data],rax
		retn	16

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
		mov	[gfx.iw],eax
		mov	[gfx.ih],edx
		mov	dword [gfx.iw+4*GFX.NONE],1
		mov	dword [gfx.ih+4*GFX.NONE],1
		; the values of 8-bit sRGB
		xor	ebx,ebx
	.byte:	mov	[rbp-8],ebx
		fild	dword [rbp-8]
		fdiv	dword [gfx.c255]
		call	gfx.to_linear
		lea	rdx,[gfx.linear]
		fstp	dword [rdx+rbx*4]
		inc	ebx
		cmp	ebx,256
		jb	.byte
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
		; GBASIC_GPU=n selects an adapter
		mov	dword [gfx.adapter],-1
		api	GetEnvironmentVariableA, addr gfx.env_gpu, addr gfx.text_buffer, 8
		cmp	eax,1
		jne	@f
		movzx	eax,byte [gfx.text_buffer]
		sub	eax,'0'
		mov	[gfx.adapter],eax
	@@:	call	gfx.display
		call	gfx.api_init
		mov	ecx,GFX.NONE
		xor	edx,edx
		call	gfx.api_image
		xor	ecx,ecx
		xor	edx,edx
		call	gfx.api_image
		call	gfx.paint_black
		leave_	24

	; ---- runs and records

	gfx.submit:			; draw what is recorded; only volatile registers change
		cmp	dword [gfx.count],0
		je	.done
		iterate r, rbx,rsi,rdi,r12,r13,r14,r15
			push	r
		end iterate
		call	gfx.api_submit
		iterate r, r15,r14,r13,r12,rdi,rsi,rbx
			pop	r
		end iterate
		mov	dword [gfx.count],0
		mov	dword [gfx.nruns],0
	.done:	retn

	gfx.new_run:			; -> R8 = it
		mov	ecx,[gfx.nruns]
		inc	dword [gfx.nruns]
		shl	ecx,4
		lea	r8,[gfx.runs]
		add	r8,rcx
		mov	eax,[gfx.count]
		mov	[r8],eax
		mov	eax,[gfx.target_]
		mov	[r8+4],eax
		mov	dword [r8+8],GFX.NONE
		mov	eax,[gfx.blend_]
		mov	[r8+12],eax
		retn

	gfx.new:			; EDX = kind -> RAX = next record, in the present state; R8 = its run
		call	gfx.need_screen
		cmp	dword [gfx.count],GFX.MAX
		jae	.full
		cmp	dword [gfx.nruns],GFX.RUNS-2
		jb	.room
	.full:	push	rdx
		call	gfx.submit
		pop	rdx
	.room:	mov	ecx,[gfx.nruns]
		sub	ecx,1
		jc	.run
		shl	ecx,4
		lea	r8,[gfx.runs]
		add	r8,rcx
		mov	eax,[gfx.target_]
		cmp	eax,[r8+4]
		jne	.run
		mov	eax,[gfx.blend_]
		cmp	eax,[r8+12]
		je	.same
	.run:	call	gfx.new_run
	.same:	mov	eax,[gfx.count]
		inc	dword [gfx.count]
		imul	eax,eax,GFX.SIZE
		add	rax,[gfx.batch]
		movups	xmm0,xword [gfx.ink]
		movups	xword [rax+32],xmm0
		movups	xmm0,xword [gfx.m]
		movups	xword [rax+64],xmm0
		movsd	xmm0,qword [gfx.t]
		movsd	qword [rax+80],xmm0
		mov	[rax+88],edx
		mov	dword [rax+92],0
		movups	xmm0,xword [gfx.clip_]
		movups	xword [rax+96],xmm0
		mov	ecx,[gfx.target_]
		lea	rdx,[gfx.dirty]
		mov	byte [rdx+rcx],1
		retn

	gfx.texture:			; the record RAX of run R8 reads image ECX; keeps RAX
		cmp	dword [r8+8],ecx
		je	.done
		cmp	dword [r8+8],GFX.NONE
		je	.set
		; another one is in use: the record starts a new run
		push	rax
		push	rcx
		call	gfx.new_run
		dec	dword [r8]
		pop	rcx
		pop	rax
	.set:	mov	[r8+8],ecx
	.done:	retn

	; the whole target in the colour [gfx.ink], whatever the state is; EDX = blend mode
	gfx.cover:
		push	rdx
		call	gfx.keep
		pop	rdx
		mov	[gfx.blend_],edx
		call	gfx.plain
		xor	edx,edx
		call	gfx.new
		xorps	xmm0,xmm0
		movups	xword [rax],xmm0
		movups	xword [rax+16],xmm0
		mov	ecx,[gfx.target_]
		lea	rdx,[gfx.iw]
		cvtsi2ss xmm0,dword [rdx+rcx*4]
		movss	[rax+8],xmm0
		lea	rdx,[gfx.ih]
		cvtsi2ss xmm0,dword [rdx+rcx*4]
		movss	[rax+12],xmm0
	gfx.restore:
		lea	rsi,[gfx.kept]
		lea	rdi,[gfx.state]
		mov	ecx,GFX.STATE/4
		rep	movsd
		retn
	gfx.keep:
		lea	rdi,[gfx.kept]
		lea	rsi,[gfx.state]
		mov	ecx,GFX.STATE/4
		rep	movsd
		retn
	gfx.plain:			; no transformation, no clipping
		movups	xmm0,xword [gfx.identity]
		movups	xword [gfx.m],xmm0
		mov	qword [gfx.t],0
	gfx.unclip:
		movups	xmm0,xword [gfx.unlimited]
		movups	xword [gfx.clip_],xmm0
		retn

	gfx.paint_black:
		mov	rax,qword [gfx.black]
		mov	rdx,qword [gfx.black+8]
	gfx.paint:			; RDX:RAX = colour, opaque
		mov	rcx,qword [gfx.ink]
		mov	r8,qword [gfx.ink+8]
		push	rcx
		push	r8
		mov	qword [gfx.ink],rax
		mov	qword [gfx.ink+8],rdx
		call	gfx.useless
		xor	edx,edx
		call	gfx.cover
		pop	r8
		pop	rcx
		mov	qword [gfx.ink],rcx
		mov	qword [gfx.ink+8],r8
		retn

	gfx.useless:			; what is recorded for this target alone will not be seen
		mov	ecx,[gfx.nruns]
		lea	rdx,[gfx.runs]
		mov	eax,[gfx.target_]
	.run:	sub	ecx,1
		jc	.all
		cmp	[rdx+4],eax
		jne	.no
		add	rdx,16
		jmp	.run
	.all:	mov	dword [gfx.count],0
		mov	dword [gfx.nruns],0
	.no:	retn

	; ---- state

	; ST0 = sRGB value -> linear; beyond 0..1 the curve goes on, negative ones are mirrored
	gfx.to_linear:
		ftst
		fnstsw	ax
		sahf
		jb	.negative
		fcom	dword [gfx.knee]
		fnstsw	ax
		sahf
		ja	.curve
		fdiv	dword [gfx.c12]
		retn
	.curve: fadd	dword [gfx.c055]
		fdiv	dword [gfx.c1055]
		fld	dword [gfx.c24]
		fxch
	gfx.power:			; ST0 ** ST1
		fyl2x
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
	gfx.to_linear.negative:
		fchs
		call	gfx.to_linear
		fchs
		retn

	; RAX -> four arguments (r g b a), deepest first -> gfx.ink
	gfx.take_color:
		lea	rdx,[rax+24]
		lea	rdi,[gfx.ink]
		lea	rsi,[gfx.last_in]
		mov	ecx,3
	.next:	mov	eax,[rdx]
		cmp	eax,[rsi]
		jne	.other
		mov	eax,[rsi+12]
		jmp	.have
	.other: mov	[rsi],eax
		fld	dword [rdx]
		call	gfx.to_linear
		fstp	dword [rsi+12]
		mov	eax,[rsi+12]
	.have:	mov	[rdi],eax
		sub	rdx,8
		add	rsi,4
		add	rdi,4
		dec	ecx
		jnz	.next
		movss	xmm0,[rdx]
		maxss	xmm0,[gfx.zero]
		minss	xmm0,[gfx.one]
		movss	[rdi],xmm0
		retn

	; COLOR r, g, b, a
	gfx.color:
		call	gfx.need_screen
		lea	rax,[rsp+8]
		call	gfx.take_color
		retn	32

	; CLEAR r, g, b, a
	gfx.clear:
		push	rbp
		mov	rbp,rsp
		call	gfx.need_screen
		mov	rbx,qword [gfx.ink]
		mov	r12,qword [gfx.ink+8]
		lea	rax,[rbp+16]
		call	gfx.take_color
		mov	r13,qword [gfx.ink]
		mov	r14,qword [gfx.ink+8]
		mov	qword [gfx.ink],rbx
		mov	qword [gfx.ink+8],r12
		mov	rax,r14
		shr	rax,32
		cmp	eax,3F800000h
		je	.opaque
		mov	rax,qword [gfx.black]
		mov	rdx,qword [gfx.black+8]
		push	r13
		push	r14
		call	gfx.empty
		pop	r14
		pop	r13
		mov	rbx,qword [gfx.ink]
		mov	r12,qword [gfx.ink+8]
		mov	qword [gfx.ink],r13
		mov	qword [gfx.ink+8],r14
		xor	edx,edx
		call	gfx.cover
		mov	qword [gfx.ink],rbx
		mov	qword [gfx.ink+8],r12
		jmp	.done
	.opaque:
		mov	rax,r13
		mov	rdx,r14
		call	gfx.paint
	.done:	leave_	32

	; CLEAR: the canvas becomes black, an image transparent
	gfx.erase:
		call	gfx.need_screen
		cmp	dword [gfx.target_],0
		je	gfx.paint_black
	gfx.empty:
		mov	rbx,qword [gfx.ink]
		mov	r12,qword [gfx.ink+8]
		mov	rax,qword [gfx.black]
		mov	qword [gfx.ink],rax
		mov	rax,qword [gfx.black+8]
		mov	qword [gfx.ink+8],rax
		call	gfx.useless
		mov	edx,4
		call	gfx.cover
		mov	qword [gfx.ink],rbx
		mov	qword [gfx.ink+8],r12
		retn

	gfx.blend:
		call	gfx.need_screen
		mov	eax,[rsp+8]
		mov	[gfx.blend_],eax
		retn	8

	gfx.smooth:
		call	gfx.need_screen
		mov	eax,[rsp+8]
		shl	eax,8
		mov	[gfx.smooth_],eax
		retn	8

	; FONT number, size; size 0 keeps it
	gfx.font:
		call	gfx.need_screen
		mov	eax,[rsp+16]
		mov	rdx,[gfx.font_data]
		cmp	eax,[rdx]
		jae	run.err_illegal
		mov	[gfx.font_],eax
		movss	xmm0,dword [rsp+8]
		comiss	xmm0,[gfx.zero]
		jbe	@f
		movss	[gfx.size_],xmm0
	@@:	retn	16

	; TARGET image, -1 = the canvas
	gfx.target:
		call	gfx.need_screen
		mov	eax,[rsp+8]
		cmp	eax,-1
		jne	@f
		xor	eax,eax
	@@:	cmp	eax,[gfx.images]
		ja	run.err_illegal
		mov	[gfx.target_],eax
		retn	8

	; CLIP x, y, width, height: in pixels of the target, within what is set already
	gfx.clip:
		push	rbp
		mov	rbp,rsp
		call	gfx.need_screen
		single	xmm0,40
		single	xmm1,32
		single	xmm2,24
		single	xmm3,16
		addss	xmm2,xmm0
		addss	xmm3,xmm1
		maxss	xmm0,[gfx.clip_]
		maxss	xmm1,[gfx.clip_+4]
		minss	xmm2,[gfx.clip_+8]
		minss	xmm3,[gfx.clip_+12]
		movss	[gfx.clip_],xmm0
		movss	[gfx.clip_+4],xmm1
		movss	[gfx.clip_+8],xmm2
		movss	[gfx.clip_+12],xmm3
		leave_	32

	gfx.noclip:
		call	gfx.need_screen
		jmp	gfx.unclip

	gfx.push:
		call	gfx.need_screen
		mov	eax,[gfx.depth]
		cmp	eax,GFX.DEPTH
		jae	run.err_illegal
		inc	dword [gfx.depth]
		imul	eax,eax,GFX.STATE
		lea	rdi,[gfx.stack]
		add	rdi,rax
		lea	rsi,[gfx.state]
		mov	ecx,GFX.STATE/4
		rep	movsd
		retn

	gfx.pop:
		call	gfx.need_screen
		mov	eax,[gfx.depth]
		test	eax,eax
		jz	run.err_illegal
		dec	eax
		mov	[gfx.depth],eax
		imul	eax,eax,GFX.STATE
		lea	rsi,[gfx.stack]
		add	rsi,rax
		lea	rdi,[gfx.state]
		mov	ecx,GFX.STATE/4
		rep	movsd
		retn

	; TRANSLATE x, y
	gfx.translate:
		call	gfx.need_screen
		movss	xmm0,dword [rsp+16]
		movss	xmm1,dword [rsp+8]
		movss	xmm2,[gfx.m]
		movss	xmm3,[gfx.m+4]
		movss	xmm4,[gfx.m+8]
		movss	xmm5,[gfx.m+12]
		mulss	xmm2,xmm0
		mulss	xmm3,xmm0
		mulss	xmm4,xmm1
		mulss	xmm5,xmm1
		addss	xmm2,xmm4
		addss	xmm3,xmm5
		addss	xmm2,[gfx.t]
		addss	xmm3,[gfx.t+4]
		movss	[gfx.t],xmm2
		movss	[gfx.t+4],xmm3
		retn	16

	; ROTATE angle: radians, clockwise
	gfx.rotate:
		call	gfx.need_screen
		fld	dword [rsp+8]
		fsincos
		fstp	dword [rsp+8]			; cosine
		movss	xmm0,dword [rsp+8]
		fstp	dword [rsp+8]
		movss	xmm1,dword [rsp+8]
		repeat 2, i:0
			movss	xmm2,[gfx.m+4*i]
			movss	xmm3,[gfx.m+8+4*i]
			movaps	xmm4,xmm2
			movaps	xmm5,xmm3
			mulss	xmm2,xmm0
			mulss	xmm3,xmm1
			addss	xmm2,xmm3
			movss	[gfx.m+4*i],xmm2
			mulss	xmm4,xmm1
			mulss	xmm5,xmm0
			subss	xmm5,xmm4
			movss	[gfx.m+8+4*i],xmm5
		end repeat
		retn	8

	; SCALE x, y
	gfx.scale:
		call	gfx.need_screen
		movss	xmm0,dword [rsp+16]
		movss	xmm1,dword [rsp+8]
		repeat 2, i:0
			movss	xmm2,[gfx.m+4*i]
			mulss	xmm2,xmm0
			movss	[gfx.m+4*i],xmm2
			movss	xmm2,[gfx.m+8+4*i]
			mulss	xmm2,xmm1
			movss	[gfx.m+8+4*i],xmm2
		end repeat
		retn	16

	; ---- shapes

	; PSET x, y
	gfx.pset:
		push	rbp
		mov	rbp,rsp
		xor	edx,edx
		call	gfx.new
		single	xmm0,24
		single	xmm1,16
		roundss xmm0,xmm0,1
		roundss xmm1,xmm1,1
		movss	[rax],xmm0
		movss	[rax+4],xmm1
		addss	xmm0,[gfx.one]
		addss	xmm1,[gfx.one]
		movss	[rax+8],xmm0
		movss	[rax+12],xmm1
		xorps	xmm0,xmm0
		movups	xword [rax+16],xmm0
		leave_	16

	; LINE x1, y1, x2, y2, width: from pixel centre to pixel centre
	gfx.line:
		push	rbp
		mov	rbp,rsp
		mov	edx,1
		call	gfx.new
		repeat 4, n:0
			single	xmm0,48-8*n
			addss	xmm0,[gfx.half]
			movss	[rax+4*n],xmm0
		end repeat
		xorps	xmm1,xmm1
		movups	xword [rax+16],xmm1
		single	xmm0,16
		mulss	xmm0,[gfx.half]
		movss	[rax+24],xmm0
		leave_	40

	; RECT x, y, width, height, radius
	gfx.rect:
		push	rbp
		mov	rbp,rsp
		xor	edx,edx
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
		xorps	xmm1,xmm1
		movups	xword [rax+16],xmm1
		single	xmm0,16
		movss	[rax+24],xmm0
		leave_	40

	; DISC x, y, radius: the pixel at that distance belongs to it
	gfx.disc:
		push	rbp
		mov	rbp,rsp
		mov	edx,2
		call	gfx.new
		single	xmm0,32
		single	xmm1,24
		single	xmm2,16
		addss	xmm0,[gfx.half]
		addss	xmm1,[gfx.half]
		addss	xmm2,[gfx.half]
		movss	[rax],xmm0
		movss	[rax+4],xmm1
		mov	qword [rax+8],0
		xorps	xmm1,xmm1
		movups	xword [rax+16],xmm1
		movss	[rax+24],xmm2
		leave_	24

	; CIRCLE x, y, radius, width
	gfx.ring:
		push	rbp
		mov	rbp,rsp
		mov	edx,3
		call	gfx.new
		single	xmm0,40
		single	xmm1,32
		single	xmm2,24
		single	xmm3,16
		addss	xmm0,[gfx.half]
		addss	xmm1,[gfx.half]
		mulss	xmm3,[gfx.half]
		movss	[rax],xmm0
		movss	[rax+4],xmm1
		mov	qword [rax+8],0
		mov	qword [rax+16],0
		movss	[rax+24],xmm2
		movss	[rax+28],xmm3
		leave_	32

	; TRIANGLE x1, y1, x2, y2, x3, y3
	gfx.triangle:
		push	rbp
		mov	rbp,rsp
		mov	edx,4
		call	gfx.new
		repeat 6, n:0
			single	xmm0,56-8*n
			movss	[rax+4*n],xmm0
		end repeat
		mov	qword [rax+24],0
		leave_	48

	; ---- text

	; the present font -> R12 = its header, XMM8 = size of a unit, XMM9 = half width of the
	; pen, XMM10 = height of a line
	gfx.font_info:
		mov	eax,[gfx.font_]
		imul	eax,eax,32+352*16
		mov	r12,[gfx.font_data]
		lea	r12,[r12+rax+16]
		movss	xmm8,[gfx.size_]
		cvtsi2ss xmm0,dword [r12+4]
		divss	xmm8,xmm0
		xorps	xmm9,xmm9
		cmp	dword [r12],6
		jne	@f
		cvtsi2ss xmm9,dword [r12+20]
		mulss	xmm9,xmm8
		maxss	xmm9,[gfx.thinnest]
	@@:	mov	eax,[r12+8]
		add	eax,[r12+12]
		add	eax,[r12+16]
		cvtsi2ss xmm10,eax
		mulss	xmm10,xmm8
		retn

	; EAX = character -> RDX = its entry
	gfx.entry:
		sub	eax,32
		cmp	eax,352
		jb	@f
		mov	eax,127-32
	@@:	shl	eax,4
		lea	rdx,[r12+rax+32]
		retn

	; TEXT x, y, string$: x, y is the upper left corner of the first line
	gfx.text:
		push	rbp
		mov	rbp,rsp
		call	gfx.need_screen
		mov	rsi,[rbp+16]
		test	rsi,rsi
		jz	.done
		call	gfx.font_info
		single	xmm6,32 			; pen position
		single	xmm7,24
		cvtsi2ss xmm0,dword [r12+8]
		mulss	xmm0,xmm8
		addss	xmm7,xmm0			; baseline
		mov	ebx,[rsi-4]
		shr	ebx,1
	.next:	sub	ebx,1
		jc	.free
		movzx	eax,word [rsi]
		add	rsi,2
		cmp	eax,10
		je	.line
		cmp	eax,13
		je	.next
		call	gfx.entry
		mov	rdi,rdx
		cmp	word [rdi+4],0
		je	.advance
		mov	edx,[r12]
		call	gfx.new
		movss	[rax+48],xmm6
		movss	[rax+52],xmm7
		mov	qword [rax+56],0
		repeat 4, n:0
			movsx	ecx,word [rdi+8+2*n]
			cvtsi2ss xmm0,ecx
			mulss	xmm0,xmm8
			if n < 2
				subss	xmm0,xmm9
			else
				addss	xmm0,xmm9
			end if
			if n and 1
				addss	xmm0,xmm7
			else
				addss	xmm0,xmm6
			end if
			movss	[rax+4*n],xmm0
		end repeat
		cvtsi2ss xmm0,dword [rdi]
		movss	[rax+16],xmm0
		movzx	ecx,word [rdi+4]
		cvtsi2ss xmm0,ecx
		movss	[rax+20],xmm0
		movss	[rax+24],xmm9
		movss	[rax+28],xmm8
	.advance:
		movsx	ecx,word [rdi+6]
		cvtsi2ss xmm0,ecx
		mulss	xmm0,xmm8
		addss	xmm6,xmm0
		jmp	.next
	.line:	single	xmm6,32
		addss	xmm7,xmm10
		jmp	.next
	.free:	mov	rax,[rbp+16]
		call	run.free
	.done:	leave_	24

	; TEXTWIDTH(string$): of its longest line
	gfx.textw:
		push	rbp
		mov	rbp,rsp
		call	gfx.need_screen
		call	gfx.font_info
		xorps	xmm6,xmm6
		xorps	xmm7,xmm7
		mov	rsi,[rbp+16]
		test	rsi,rsi
		jz	.done
		mov	ebx,[rsi-4]
		shr	ebx,1
	.next:	sub	ebx,1
		jc	.free
		movzx	eax,word [rsi]
		add	rsi,2
		cmp	eax,10
		je	.line
		cmp	eax,13
		je	.next
		call	gfx.entry
		movsx	ecx,word [rdx+6]
		cvtsi2ss xmm0,ecx
		mulss	xmm0,xmm8
		addss	xmm6,xmm0
		maxss	xmm7,xmm6
		jmp	.next
	.line:	xorps	xmm6,xmm6
		jmp	.next
	.free:	mov	rax,[rbp+16]
		call	run.free
	.done:	movss	dword [rbp+16],xmm7
		fld	dword [rbp+16]
		leave_	8

	gfx.texth:
		call	gfx.need_screen
		call	gfx.font_info
		sub	rsp,8
		movss	dword [rsp],xmm10
		fld	dword [rsp]
		add	rsp,8
		retn

	; ---- images

	gfx.check_image:		; ECX = one of the program's images
		call	gfx.need_screen
		lea	eax,[rcx-1]
		cmp	eax,[gfx.images]
		jae	run.err_illegal
		retn

	; DRAW image, x, y / , width, height / , sx, sy, swidth, sheight
	gfx.draw:
		push	rbp
		mov	rbp,rsp
		mov	ecx,[rbp+32]
		call	gfx.check_image
		lea	rdx,[gfx.iw]
		cvtsi2ss xmm8,dword [rdx+rcx*4]
		lea	rdx,[gfx.ih]
		cvtsi2ss xmm9,dword [rdx+rcx*4]
		single	xmm6,24
		single	xmm7,16
		xorps	xmm10,xmm10
		xorps	xmm11,xmm11
		movaps	xmm12,xmm8
		movaps	xmm13,xmm9
		call	gfx.draw_record
		leave_	24

	gfx.drawto:
		push	rbp
		mov	rbp,rsp
		mov	ecx,[rbp+48]
		call	gfx.check_image
		single	xmm6,40
		single	xmm7,32
		single	xmm8,24
		single	xmm9,16
		lea	rdx,[gfx.iw]
		cvtsi2ss xmm12,dword [rdx+rcx*4]
		lea	rdx,[gfx.ih]
		cvtsi2ss xmm13,dword [rdx+rcx*4]
		xorps	xmm10,xmm10
		xorps	xmm11,xmm11
		call	gfx.draw_record
		leave_	40

	gfx.drawfrom:
		push	rbp
		mov	rbp,rsp
		mov	ecx,[rbp+80]
		call	gfx.check_image
		single	xmm6,72
		single	xmm7,64
		single	xmm8,56
		single	xmm9,48
		single	xmm10,40
		single	xmm11,32
		single	xmm12,24
		single	xmm13,16
		call	gfx.draw_record
		leave_	72

	; image ECX to XMM6, XMM7 with the size XMM8, XMM9 from XMM10, XMM11, size XMM12, XMM13
	gfx.draw_record:
		cmp	ecx,[gfx.target_]
		je	run.err_illegal
		comiss	xmm8,[gfx.zero]
		je	.nothing
		comiss	xmm9,[gfx.zero]
		je	.nothing
		mov	r15d,ecx
		mov	edx,5
		or	edx,[gfx.smooth_]
		call	gfx.new
		mov	ecx,r15d
		call	gfx.texture
		addss	xmm8,xmm6
		addss	xmm9,xmm7
		addss	xmm12,xmm10
		addss	xmm13,xmm11
		movss	[rax],xmm6
		movss	[rax+4],xmm7
		movss	[rax+8],xmm8
		movss	[rax+12],xmm9
		xorps	xmm0,xmm0
		movups	xword [rax+16],xmm0
		movss	[rax+48],xmm10
		movss	[rax+52],xmm11
		movss	[rax+56],xmm12
		movss	[rax+60],xmm13
		; only the alpha of the colour counts
		mov	ecx,3F800000h
		mov	[rax+32],ecx
		mov	[rax+36],ecx
		mov	[rax+40],ecx
	.nothing:
		retn

	; IMAGEWIDTH(image) IMAGEHEIGHT(image)
	gfx.imagew:
		mov	ecx,[rsp+8]
		call	gfx.check_image
		lea	rdx,[gfx.iw]
		mov	eax,[rdx+rcx*4]
		retn	8
	gfx.imageh:
		mov	ecx,[rsp+8]
		call	gfx.check_image
		lea	rdx,[gfx.ih]
		mov	eax,[rdx+rcx*4]
		retn	8

	; IMAGE(width, height)
	gfx.image:
		push	rbp
		mov	rbp,rsp
		mov	ecx,[rbp+24]
		mov	edx,[rbp+16]
		xor	r8d,r8d
		call	gfx.new_image
		leave_	16

	; ECX, EDX = size, R8 = pixels or 0 -> EAX = its number
	gfx.new_image:
		call	gfx.need_screen
		lea	eax,[rcx-1]
		cmp	eax,16384-1
		ja	run.err_illegal
		lea	eax,[rdx-1]
		cmp	eax,16384-1
		ja	run.err_illegal
		mov	eax,[gfx.images]
		inc	eax
		cmp	eax,GFX.BACK
		jae	run.err_illegal
		mov	[gfx.images],eax
		lea	r9,[gfx.iw]
		mov	[r9+rax*4],ecx
		lea	r9,[gfx.ih]
		mov	[r9+rax*4],edx
		lea	r9,[gfx.dirty]
		mov	byte [r9+rax],1
		mov	ecx,eax
		mov	rdx,r8
		call	gfx.api_image
		mov	eax,[gfx.images]
		retn

	; IMAGE("file"): address and size of what became part of the program
	gfx.embed:
		bigframe 160
		call	gfx.need_wic
		com	[gfx.wic], 14, addr gfx.stream
		must	'Windows Imaging does not work'
		mov	rdx,[rbp+24]
		mov	r8d,[rbp+16]
		mov	[rbp-8],rdx
		mov	[rbp-16],r8
		com	[gfx.stream], 16, [rbp-8], [rbp-16]
		must	'Windows Imaging does not work'
		com	[gfx.wic], 4, [gfx.stream], 0, 0, addr gfx.decoder
		must	'IMAGE: the file is not an image that Windows can read'
		call	gfx.decode
		mov	[rbp-8],eax
		com	[gfx.stream], 2
		mov	eax,[rbp-8]
		leave_	16

	; LOADIMAGE(file$)
	gfx.load:
		bigframe 160
		call	gfx.need_wic
		mov	rax,[rbp+16]
		test	rax,rax
		jz	run.err_illegal
		mov	[rbp-8],rax
		com	[gfx.wic], 3, [rbp-8], 0, 80000000h, 0, addr gfx.decoder
		must	'LOADIMAGE: cannot read this file as an image'
		call	gfx.decode
		mov	[rbp-8],eax
		mov	rax,[rbp+16]
		call	run.free
		mov	eax,[rbp-8]
		leave_	8

	gfx.need_wic:
		frame
		call	gfx.need_screen
		cmp	qword [gfx.wic],0
		jne	.have
		api	CoInitializeEx, 0, 0
		api	CoCreateInstance, addr gfx.CLSID_WIC, 0, 1, addr gfx.IID_WIC, addr gfx.wic
		must	'Windows Imaging is not available'
	.have:	unframe

	; the picture of [gfx.decoder] -> EAX = new image
	gfx.decode:
		bigframe 160
		com	[gfx.decoder], 13, 0, addr gfx.picture
		must	'the image has no picture'
		com	[gfx.wic], 10, addr gfx.converter
		must	'Windows Imaging does not work'
		mov	qword [rsp+32],0
		mov	qword [rsp+40],0
		mov	qword [rsp+48],0
		mov	rcx,[gfx.converter]
		mov	rdx,[gfx.picture]
		lea	r8,[gfx.PF_RGBA]
		xor	r9d,r9d
		mov	rax,[rcx]
		call	qword [rax+8*8]
		must	'Windows Imaging cannot convert this image'
		com	[gfx.converter], 3, addr gfx.pw, addr gfx.ph
		mov	esi,[gfx.pw]
		mov	edi,[gfx.ph]
		cmp	esi,16384
		ja	run.err_illegal
		cmp	edi,16384
		ja	run.err_illegal
		imul	rdi,rsi 			; number of pixels
		lea	rdx,[rdi*8]
		lea	rdx,[rdx+rdi*4]
		api	VirtualAlloc, 0, rdx, 3000h, 4
		must_have 'Out of memory'
		mov	rbx,rax
		; the bytes go behind the place of the converted pixels
		lea	r12,[rbx+rdi*8]
		mov	r8d,[gfx.pw]
		shl	r8d,2
		mov	[rbp-8],r8
		lea	r9,[rdi*4]
		mov	[rbp-16],r9
		com	[gfx.converter], 7, 0, [rbp-8], [rbp-16], r12
		must	'cannot decode the image'
		; sRGB, straight alpha -> linear, premultiplied, FP16
		mov	rcx,rdi
		mov	rdx,rbx
		lea	r10,[gfx.linear]
	.pixel: movzx	eax,byte [r12+3]
		cvtsi2ss xmm1,eax
		mulss	xmm1,[gfx.per255]
		repeat 3, n:0
			movzx	eax,byte [r12+n]
			movss	xmm0,[r10+rax*4]
			mulss	xmm0,xmm1
			mulss	xmm0,[gfx.to_half]
			movd	eax,xmm0
			add	eax,1000h
			shr	eax,13
			mov	[rdx+2*n],ax
		end repeat
		mulss	xmm1,[gfx.to_half]
		movd	eax,xmm1
		add	eax,1000h
		shr	eax,13
		mov	[rdx+6],ax
		add	r12,4
		add	rdx,8
		dec	rcx
		jnz	.pixel
		mov	ecx,[gfx.pw]
		mov	edx,[gfx.ph]
		mov	r8,rbx
		mov	[rbp-24],rbx
		call	gfx.new_image
		mov	[rbp-8],eax
		mov	rbx,[rbp-24]
		api	VirtualFree, rbx, 0, 8000h
		com	[gfx.converter], 2
		com	[gfx.picture], 2
		com	[gfx.decoder], 2
		mov	eax,[rbp-8]
		unframe

	; POINT(x, y) -> RRGGBB of the target, -1 outside
	gfx.point:
		bigframe 64
		call	gfx.need_screen
		mov	ebx,[gfx.target_]
		mov	ecx,[rbp+24]
		lea	rdx,[gfx.iw]
		cmp	ecx,[rdx+rbx*4]
		jae	.outside
		mov	ecx,[rbp+16]
		lea	rdx,[gfx.ih]
		cmp	ecx,[rdx+rbx*4]
		jae	.outside
		lea	rdx,[gfx.dirty]
		cmp	byte [rdx+rbx],0
		jne	.read
		cmp	ebx,[gfx.read_id]
		je	.have
	.read:	mov	[gfx.read_id],ebx
		mov	byte [rdx+rbx],0
		call	gfx.submit
		mov	ecx,[gfx.target_]
		call	gfx.api_read
		mov	[gfx.read_at],rax
		mov	[gfx.read_pitch],edx
	.have:	mov	eax,[rbp+16]
		imul	eax,[gfx.read_pitch]
		add	rax,[gfx.read_at]
		mov	ecx,[rbp+24]
		lea	rsi,[rax+rcx*8]
		; alpha; of the canvas it does not count, FLIP ignores it too
		movss	xmm0,[gfx.one]
		cmp	dword [gfx.target_],0
		je	@f
		movzx	eax,word [rsi+6]
		call	gfx.from_half
	@@:
		movss	[rbp-8],xmm0
		xor	edi,edi
		xor	ebx,ebx
	.next:	movzx	eax,word [rsi+rbx*2]
		call	gfx.from_half
		movss	xmm1,[rbp-8]
		comiss	xmm1,[gfx.zero]
		jbe	.sure
		comiss	xmm1,[gfx.one]
		jae	.sure
		divss	xmm0,xmm1
	.sure:	minss	xmm0,[gfx.one]
		movss	[rbp-16],xmm0
		fld	dword [rbp-16]
		fcom	dword [gfx.knee_back]
		fnstsw	ax
		sahf
		ja	.curve
		fmul	dword [gfx.c12]
		jmp	.encoded
	.curve: fld	qword [gfx.back24]
		fxch
		call	gfx.power
		fmul	dword [gfx.c1055]
		fsub	dword [gfx.c055]
	.encoded:
		fmul	dword [gfx.c255]
		fistp	dword [rbp-16]
		mov	eax,[rbp-16]
		test	eax,eax
		jns	@f
		xor	eax,eax
	@@:	cmp	eax,255
		jbe	@f
		mov	eax,255
	@@:	shl	edi,8
		or	edi,eax
		inc	ebx
		cmp	ebx,3
		jb	.next
		mov	eax,edi
		jmp	.done
	.outside:
		or	eax,-1
	.done:	leave_	16

	gfx.from_half:			; EAX = FP16 -> XMM0, negative becomes 0
		test	eax,8000h
		jz	@f
		xor	eax,eax
	@@:	shl	eax,13
		movd	xmm0,eax
		mulss	xmm0,[gfx.of_half]
		retn

	; ---- window

	; the canvas as a picture for the window's image of EAX x EDX pixels; ECX = flags
	gfx.present_record:
		push	rbp
		mov	rbp,rsp
		sub	rsp,32
		mov	[rbp-8],eax
		mov	[rbp-16],edx
		mov	[rbp-24],ecx
		lea	rcx,[gfx.iw]
		mov	[rcx+4*GFX.BACK],eax
		lea	rcx,[gfx.ih]
		mov	[rcx+4*GFX.BACK],edx
		call	gfx.keep
		call	gfx.plain
		mov	dword [gfx.target_],GFX.BACK
		mov	dword [gfx.blend_],0
		mov	edx,[rbp-24]
		or	edx,5+1024
		mov	eax,[rbp-8]
		cmp	eax,dword [gfx.w]
		jne	.scaled
		mov	eax,[rbp-16]
		cmp	eax,dword [gfx.h]
		je	.same
	.scaled:
		or	edx,256
	.same:	call	gfx.new
		xor	ecx,ecx
		call	gfx.texture
		xorps	xmm0,xmm0
		movups	xword [rax],xmm0
		movups	xword [rax+16],xmm0
		movups	xword [rax+48],xmm0
		cvtsi2ss xmm0,dword [rbp-8]
		movss	[rax+8],xmm0
		cvtsi2ss xmm0,dword [rbp-16]
		movss	[rax+12],xmm0
		cvtsi2ss xmm0,dword [gfx.w]
		movss	[rax+56],xmm0
		cvtsi2ss xmm0,dword [gfx.h]
		movss	[rax+60],xmm0
		; in an 8-bit image 1 is white, in FP16 it is 80 nits
		movss	xmm0,[gfx.one]
		test	dword [rbp-24],512
		jnz	@f
		movss	xmm0,[gfx.white]
	@@:	movss	[rax+32],xmm0
		movss	[rax+36],xmm0
		movss	[rax+40],xmm0
		mov	dword [rax+44],3F800000h
		call	gfx.restore
		mov	rsp,rbp
		pop	rbp
		retn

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
	@@:	call	gfx.display
		call	gfx.api_flip
		mov	dword [gfx.count],0
		mov	dword [gfx.nruns],0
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

	; what the display of the window can do: gfx.white = how bright white has to be, in units
	; of 80 nits, gfx.head = how much brighter than that it can get. Looked up again when the
	; window has been moved or the display changed.
	gfx.display:
		bigframe 160
		cmp	byte [gfx.look],0
		je	.done
		mov	byte [gfx.look],0
		mov	dword [gfx.white],3F800000h
		mov	dword [gfx.head],3F800000h
		mov	al,[gfx.hdr_out]
		mov	[gfx.hdr_was],al
		mov	byte [gfx.hdr_out],0
		api	MonitorFromWindow, [gfx.hwnd], 2
		mov	[gfx.monitor],rax
		api	CreateDXGIFactory1, addr gfx.IID_DXGIFactory1, addr gfx.dxgi
		test	eax,eax
		js	.compare
		mov	dword [gfx.nadapter],0
	.adapter:
		mov	edx,[gfx.nadapter]
		mov	[rbp-8],rdx
		com	[gfx.dxgi], 12, [rbp-8], addr gfx.dxgi_adapter
		test	eax,eax
		js	.release
		inc	dword [gfx.nadapter]
		mov	dword [gfx.noutput],0
	.output:
		mov	edx,[gfx.noutput]
		mov	[rbp-8],rdx
		com	[gfx.dxgi_adapter], 7, [rbp-8], addr gfx.dxgi_output
		test	eax,eax
		js	.next
		inc	dword [gfx.noutput]
		com	[gfx.dxgi_output], 0, addr gfx.IID_DXGIOutput6, addr gfx.dxgi_output6
		mov	[rbp-16],eax
		com	[gfx.dxgi_output], 2
		cmp	dword [rbp-16],0
		jl	.output
		com	[gfx.dxgi_output6], 27, addr gfx.output_desc
		com	[gfx.dxgi_output6], 2
		mov	rax,[gfx.monitor]
		cmp	rax,qword [gfx.output_desc+88]
		jne	.output
		cmp	dword [gfx.output_desc+100],12	; HDR is on: G2084, BT.2020
		jne	.found
		mov	byte [gfx.hdr_out],1
		call	gfx.sdr_white
		movss	xmm0,dword [gfx.output_desc+140]
		movss	xmm1,[gfx.white]
		mulss	xmm1,[gfx.nits80]
		divss	xmm0,xmm1
		maxss	xmm0,[gfx.one]
		movss	[gfx.head],xmm0
	.found: com	[gfx.dxgi_adapter], 2
		jmp	.release
	.next:	com	[gfx.dxgi_adapter], 2
		jmp	.adapter
	.release:
		com	[gfx.dxgi], 2
	.compare:			; a change of mode asks for another kind of surface
		mov	al,[gfx.hdr_out]
		cmp	al,[gfx.hdr_was]
		je	.done
		mov	byte [gfx.resized],1
	.done:	unframe

	gfx.sdr_white:			; how bright Windows shows SDR white on the display named in output_desc
		bigframe 160
		api	GetDisplayConfigBufferSizes, 2, addr gfx.npaths, addr gfx.nmodes
		cmp	dword [gfx.npaths],16
		jbe	@f
		mov	dword [gfx.npaths],16
	@@:	cmp	dword [gfx.nmodes],64
		jbe	@f
		mov	dword [gfx.nmodes],64
	@@:	api	QueryDisplayConfig, 2, addr gfx.npaths, addr gfx.paths, addr gfx.nmodes, addr gfx.modes, 0
		test	eax,eax
		jnz	.done
		xor	ebx,ebx
	.path:	cmp	ebx,[gfx.npaths]
		jae	.done
		imul	esi,ebx,72
		lea	rax,[gfx.paths]
		add	rsi,rax
		inc	ebx
		mov	dword [gfx.source_name],1
		mov	dword [gfx.source_name+4],84
		mov	rax,[rsi]
		mov	[gfx.source_name+8],rax
		mov	eax,[rsi+8]
		mov	[gfx.source_name+16],eax
		api	DisplayConfigGetDeviceInfo, addr gfx.source_name
		test	eax,eax
		jnz	.path
		push	rsi
		lea	rsi,[gfx.source_name+20]
		lea	rdi,[gfx.output_desc]
		mov	ecx,8
		repe	cmpsd
		pop	rsi
		jne	.path
		mov	dword [gfx.white_level],11
		mov	dword [gfx.white_level+4],24
		mov	rax,[rsi+20]
		mov	[gfx.white_level+8],rax
		mov	eax,[rsi+28]
		mov	[gfx.white_level+16],eax
		api	DisplayConfigGetDeviceInfo, addr gfx.white_level
		test	eax,eax
		jnz	.done
		cvtsi2ss xmm0,dword [gfx.white_level+20]
		divss	xmm0,[gfx.c1000]
		comiss	xmm0,[gfx.zero]
		jbe	.done
		movss	[gfx.white],xmm0
	.done:	unframe

	; HEADROOM: the brightest value the display can show, where 1 is white
	gfx.headroom:
		call	gfx.need_screen
		call	gfx.display
		cmp	byte [gfx.hdr],0	; only what really reaches the display counts
		je	@f
		fld	dword [gfx.head]
		retn
	@@:	fld1
		retn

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
		leave_	8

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
		cmp	edx,3		; WM_MOVE
		je	.look
		cmp	edx,7Eh 	; WM_DISPLAYCHANGE
		je	.look
		cmp	edx,200h	; WM_MOUSEMOVE
		jb	.default
		cmp	edx,208h	; ... WM_MBUTTONUP
		jbe	.mouse
	.default:
		jmp	[imp.DefWindowProcW]
	.look:	mov	byte [gfx.look],1
		jmp	[imp.DefWindowProcW]
	.close: mov	byte [gfx.close],-1
		xor	eax,eax
		retn
	.size:	movzx	eax,r9w
		shr	r9d,16
		mov	byte [gfx.resized],1
		mov	byte [gfx.look],1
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

macro guid name*, a*, b*, c*, d&
	name:
	dd	a
	dw	b,c
	db	d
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
	guid gfx.CLSID_WIC, 0xcacaf262,0x9370,0x4615,0xa1,0x3b,0x9f,0x55,0x39,0xda,0x4c,0x0a
	guid gfx.IID_WIC, 0xec5ec8a9,0xc395,0x4314,0x9c,0x77,0x54,0xd7,0xa9,0x35,0xff,0x70
	guid gfx.PF_RGBA, 0xf5c7ad2d,0x6a8d,0x43dd,0xa7,0xa8,0xa2,0x99,0x35,0x26,0x1a,0xe9
	guid gfx.IID_DXGIFactory1, 0x770aae78,0xf26f,0x4dba,0xa8,0x29,0x25,0x3c,0x83,0xd1,0xb3,0x87
	guid gfx.IID_DXGIOutput6, 0x068346e8,0xaaec,0x4b84,0xad,0xd7,0x13,0x7f,0x51,0x3f,0x77,0xa1
	gfx.back24 dq 0.41666666666666666666
	gfx.zero dd 0.0
	gfx.one dd 1.0
	gfx.half dd 0.5
	gfx.thinnest dd 0.55
	gfx.c255 dd 255.0
	gfx.per255 dd 0.0039215686274509803
	gfx.c12 dd 12.92
	gfx.c055 dd 0.055
	gfx.c1055 dd 1.055
	gfx.c24 dd 2.4
	gfx.knee dd 0.04045
	gfx.knee_back dd 0.0031308
	gfx.c1000 dd 1000.0
	gfx.nits80 dd 80.0
	gfx.to_half dd 07800000h		; 2 ** -112
	gfx.of_half dd 77800000h		; 2 ** 112
	gfx.black dd 0,0,0,1.0
	gfx.identity dd 1.0,0,0,1.0
	gfx.unlimited dd -1e9,-1e9,1e9,1e9
	gfx.bounds dd 0,0,0,0
	gfx.class_name:
		iterate c, 'g','B','A','S','I','C'
			dw c
		end iterate
		dw 0
	gfx.env_gpu db 'GBASIC_GPU',0
	; what PUSH keeps
	align 16
	gfx.state:
	gfx.ink dd 1.0,1.0,1.0,1.0
	gfx.m dd 1.0,0,0,1.0
	gfx.t dd 0,0
	gfx.clip_ dd -1e9,-1e9,1e9,1e9
	gfx.font_ dd 0
	gfx.size_ dd 16.0
	gfx.blend_ dd 0
	gfx.smooth_ dd 256
	gfx.target_ dd 0
	GFX.STATE = $ - gfx.state
	gfx.last_in dd 0,0,0, 0,0,0		; arguments of COLOR and their linear values
	gfx.look db 1
	gfx.read_id dd -1
	gfx_api.data
	align 16
	iterate name, hwnd,instance,w,h,batch,font_data,wic,stream,decoder,picture,converter,monitor,dxgi,dxgi_adapter,dxgi_output,dxgi_output6,read_at
		gfx.name: rq 1
	end iterate
	iterate name, count,nruns,images,depth,adapter,buttons,pw,ph,read_pitch,white,head,nadapter,noutput,npaths,nmodes
		gfx.name: rd 1
	end iterate
	gfx.client: rd 2
	gfx.mouse: rd 2
	iterate name, shown,resized,hidden,close,hdr,hdr_out,hdr_was
		gfx.name: rb 1
	end iterate
	align 16
	gfx.kept: rb GFX.STATE
	gfx.stack: rb GFX.DEPTH*GFX.STATE
	align 16
	gfx.runs: rd 4*GFX.RUNS
	gfx.iw: rd GFX.IMAGES
	gfx.ih: rd GFX.IMAGES
	gfx.dirty: rb GFX.IMAGES
	gfx.linear: rd 256
	gfx.message: rb 48
	gfx.text_buffer: rb 16
	gfx.name: rb 256
	gfx.wide: rw 256
	align 8
	gfx.output_desc: rb 160
	gfx.source_name: rb 88
	gfx.white_level: rb 24
	gfx.paths: rb 16*72
	gfx.modes: rb 64*64
 end if
 end namespace
end macro

end namespace

end namespace
