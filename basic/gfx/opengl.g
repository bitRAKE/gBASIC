; opengl.g -- graphics back-end: OpenGL 4.6 core, direct state access, SPIR-V shaders; the
;	window is FP16 where WGL_ARB_pixel_format_float offers that; GBASIC_GL_SDR=1 uses 8 bits
;
;	fasm2 -i "include 'basic/x64.g'" -i "include 'basic/gfx/opengl.g'" -i "include 'basic/basic.g'" prog.gbas

include '../core.g'

namespace BASIC
namespace native

?gfx_api = 0

macro gfx_api.libraries do
	do OPENGL32, 'OPENGL32.DLL', wglCreateContext,wglMakeCurrent,wglDeleteContext,wglGetProcAddress,glViewport,glEnable,glDisable,glFinish,glGetString
	do GDI32, 'GDI32.DLL', ChoosePixelFormat,SetPixelFormat,SwapBuffers
	do GLUSER, 'USER32.DLL', DestroyWindow,ReleaseDC
end macro

macro gfx_api.wgl_functions do
	do wglCreateContextAttribsARB,wglChoosePixelFormatARB,wglSwapIntervalEXT
end macro

macro gfx_api.functions do
	do glGetNamedFramebufferAttachmentParameteriv,	\
		glCreateFramebuffers,glNamedFramebufferTexture,glCheckNamedFramebufferStatus,glCreateTextures,glTextureStorage2D,	\
		glCreateBuffers,glNamedBufferStorage,glMapNamedBufferRange,glBindBufferRange,glBindBufferBase,glCreateShader,glShaderBinary,	\
		glSpecializeShader,glGetShaderiv,glCreateProgram,glAttachShader,glLinkProgram,glGetProgramiv,glProgramUniform4fv,glUseProgram,	\
		glCreateVertexArrays,glBindVertexArray,glBindFramebuffer,glDrawArraysInstanced,glBlendFuncSeparate,glBindTextureUnit,		\
		glTextureSubImage2D,glClearTexImage,glGetTextureImage,glFenceSync,glClientWaitSync,glDeleteSync,glDebugMessageCallback
end macro

macro gl function*, args&
	match any, args
		acall qword [gl.function], args
	else
		call qword [gl.function]
	end match
end macro

macro must_win32 text*			; Win32 BOOL or integer result in EAX
	local	ok
	test	eax,eax
	jnz	ok
	fail	text
	ok:
end macro

macro gfx_api.code

	gfx.api_init:
		bigframe 128
		; A window gets its pixel format once, and the function that knows about the better
		; ones needs a context first: that one belongs to a window that is thrown away.
		api	CreateWindowExW, 0, addr gl.static, addr gl.static, 80000000h, 0, 0, 1, 1, 0, 0, [gfx.instance], 0
		must_have 'OpenGL: cannot create a window'
		mov	[gl.other],rax
		api	GetDC, [gl.other]
		must_have 'OpenGL: cannot get the temporary window DC'
		mov	[gl.other_dc],rax
		api	ChoosePixelFormat, [gl.other_dc], addr gl.pixels
		must_win32 'OpenGL: no temporary pixel format'
		mov	rdx,rax
		api	SetPixelFormat, [gl.other_dc], rdx, addr gl.pixels
		must_win32 'OpenGL: cannot set the temporary pixel format'
		api	wglCreateContext, [gl.other_dc]
		must_have 'No OpenGL here'
		mov	[gl.rc],rax
		api	wglMakeCurrent, [gl.other_dc], [gl.rc]
		must_win32 'OpenGL: cannot activate the temporary context'
		; only the functions for choosing a format and creating the real context are needed here
		lea	rcx,[gl.name_wglCreateContextAttribsARB]
		call	gfx.gl_proc
		must_have 'OpenGL: cannot create a modern context'
		mov	[gl.wglCreateContextAttribsARB],rax
		lea	rcx,[gl.name_wglChoosePixelFormatARB]
		call	gfx.gl_proc
		mov	[gl.wglChoosePixelFormatARB],rax
		; FP16, which the desktop takes for scRGB on any display (WGL_ARB_pixel_format_float)
		api	GetDC, [gfx.hwnd]
		must_have 'OpenGL: cannot get the window DC'
		mov	[gl.dc],rax
		api	GetEnvironmentVariableA, addr gl.env_sdr, addr gfx.text_buffer, 8
		cmp	eax,1
		jne	.try_float
		cmp	byte [gfx.text_buffer],'1'
		je	.plain
	.try_float:
		cmp	qword [gl.wglChoosePixelFormatARB],0
		je	.plain
		mov	dword [gl.count],0
		gl	wglChoosePixelFormatARB, [gl.dc], addr gl.deep, 0, 1, addr gl.format, addr gl.count
		test	eax,eax
		jz	.plain
		cmp	dword [gl.count],0
		je	.plain
		mov	edx,[gl.format]
		api	SetPixelFormat, [gl.dc], rdx, addr gl.pixels
		test	eax,eax
		jnz	.formatted
	.plain: api	ChoosePixelFormat, [gl.dc], addr gl.pixels
		must_win32 'OpenGL: no window pixel format'
		mov	rdx,rax
		api	SetPixelFormat, [gl.dc], rdx, addr gl.pixels
		must_win32 'OpenGL: cannot set the window pixel format'
	.formatted:
		gl	wglCreateContextAttribsARB, [gl.dc], 0, addr gl.attributes
		must_have 'OpenGL 4.6 is not available'
		mov	rbx,rax
		api	wglMakeCurrent, [gl.dc], rbx
		must_win32 'OpenGL: cannot activate the window context'
		api	wglDeleteContext, [gl.rc]
		mov	[gl.rc],rbx
		api	ReleaseDC, [gl.other], [gl.other_dc]
		api	DestroyWindow, [gl.other]
		; the real context can have a different pixel format or even a different driver
		call	gfx.gl_load
		if GFX.DEBUG
			gl	glDebugMessageCallback, addr gfx.gl_message, 0
			api	glEnable, 92E0h
			api	glEnable, 8242h
		end if
		; what the window really has is what counts
		mov	dword [gl.status],0
		gl	glGetNamedFramebufferAttachmentParameteriv, 0, 402h, 8211h, addr gl.status
		mov	byte [gfx.hdr],1
		cmp	dword [gl.status],1406h 	; GL_FLOAT
		je	@f
		mov	byte [gfx.hdr],0
		mov	dword [gl.encode],512
	@@:
		lea	rcx,[gl.name_wglSwapIntervalEXT]
		call	gfx.gl_proc
		test	rax,rax
		jz	@f
		mov	[gl.wglSwapIntervalEXT],rax
		gl	wglSwapIntervalEXT, 1
	@@:
		lea	rdx,[gl.title]
		call	gfx.append
		api	glGetString, 1F01h
		mov	rdx,rax
		call	gfx.append

		; program
		gl	glCreateProgram
		mov	[gl.program],rax
		iterate <stage,type>, vert,8B31h, frag,8B30h
			gl	glCreateShader, type
			mov	[gl.shader],rax
			gl	glShaderBinary, 1, addr gl.shader, 9551h, addr gl.stage, gl.stage.size
			gl	glSpecializeShader, [gl.shader], addr gl.main, 0, 0, 0
			gl	glGetShaderiv, [gl.shader], 8B81h, addr gl.status
			cmp	dword [gl.status],0
			jne	@f
			fail	'OpenGL: the SPIR-V shader was not accepted'
		@@:	gl	glAttachShader, [gl.program], [gl.shader]
		end iterate
		gl	glLinkProgram, [gl.program]
		gl	glGetProgramiv, [gl.program], 8B82h, addr gl.status
		cmp	dword [gl.status],0
		jne	@f
		fail	'OpenGL: the program does not link'
	@@:	gl	glUseProgram, [gl.program]

		; records: one persistently mapped buffer; curves: another one that never changes
		gl	glCreateBuffers, 2, addr gl.buffers
		gl	glNamedBufferStorage, [gl.records], GFX.CHUNKS*GFX.MAX*GFX.SIZE, 0, 0C2h
		gl	glMapNamedBufferRange, [gl.records], 0, GFX.CHUNKS*GFX.MAX*GFX.SIZE, 0C2h
		must_have 'OpenGL: cannot map the record buffer'
		mov	[gl.memory],rax
		mov	[gfx.batch],rax
		mov	rsi,[gfx.font_data]
		mov	edi,[rsi+8]
		shl	edi,3
		mov	eax,[rsi+4]
		add	rsi,rax
		gl	glNamedBufferStorage, [gl.curves], rdi, rsi, 0
		gl	glBindBufferBase, 90D2h, 1, [gl.curves]

		gl	glCreateVertexArrays, 1, addr gl.array
		gl	glBindVertexArray, [gl.array]
		api	glEnable, 0BE2h
		api	glDisable, 0BD0h
		unframe

	gfx.gl_proc:			; RCX = name -> RAX = function address or zero
		frame
		api	wglGetProcAddress, rcx
		cmp	rax,3			; some WGL implementations return small integers on failure
		jbe	.absent
		cmp	rax,-1
		jne	.done
	.absent: xor	eax,eax
	.done:	unframe

	gfx.gl_load:
		frame
		macro load_functions names&
			iterate name, names
				lea	rcx,[gl.name_#name]
				call	gfx.gl_proc
				must_have 'OpenGL: missing function'
				mov	[gl.name],rax
			end iterate
		end macro
		gfx_api.functions load_functions
		purge load_functions
		unframe

	; image ECX, RDX = its pixels or 0
	gfx.api_image:
		bigframe 128
		mov	ebx,ecx
		mov	rsi,rdx
		gl	glCreateTextures, 0DE1h, 1, addr gl.status
		mov	edi,[gl.status]
		lea	rdx,[gl.images]
		mov	[rdx+rbx*4],edi
		lea	rdx,[gfx.iw]
		mov	r12d,[rdx+rbx*4]
		lea	rdx,[gfx.ih]
		mov	r13d,[rdx+rbx*4]
		gl	glTextureStorage2D, rdi, 1, 881Ah, r12, r13
		test	rsi,rsi
		jz	.clear
		gl	glTextureSubImage2D, rdi, 0, 0, 0, r12, r13, 1908h, 140Bh, rsi
		jmp	.target
	.clear: gl	glClearTexImage, rdi, 0, 1908h, 1406h, 0
	.target:
		gl	glCreateFramebuffers, 1, addr gl.status
		mov	esi,[gl.status]
		lea	rdx,[gl.targets]
		mov	[rdx+rbx*4],esi
		gl	glNamedFramebufferTexture, rsi, 8CE0h, rdi, 0
		gl	glCheckNamedFramebufferStatus, rsi, 8D40h
		cmp	eax,8CD5h
		je	@f
		fail	'OpenGL: the image framebuffer is incomplete'
	@@:
		unframe

	; the runs of this chunk
	gfx.gl_draw:
		bigframe 128
		mov	eax,[gl.chunk]
		imul	r9d,eax,GFX.MAX*GFX.SIZE
		gl	glBindBufferRange, 90D2h, 0, [gl.records], r9, GFX.MAX*GFX.SIZE
		xor	ebx,ebx
		mov	dword [gl.bound],-1
	.run:	cmp	ebx,[gfx.nruns]
		jae	.done
		mov	esi,ebx
		shl	esi,4
		lea	rax,[gfx.runs]
		add	rsi,rax
		; first record, 1 or -1, size
		cvtsi2ss xmm0,dword [rsi]
		movss	[gl.view+12],xmm0
		mov	edi,[rsi+4]
		lea	rdx,[gfx.iw]
		cvtsi2ss xmm0,dword [rdx+rdi*4]
		movss	[gl.view],xmm0
		lea	rdx,[gfx.ih]
		cvtsi2ss xmm0,dword [rdx+rdi*4]
		movss	[gl.view+4],xmm0
		mov	dword [gl.view+8],3F800000h
		cmp	edi,GFX.BACK
		jne	@f
		mov	dword [gl.view+8],0BF800000h
	@@:	gl	glProgramUniform4fv, [gl.program], 0, 1, addr gl.view
		cmp	edi,[gl.bound]
		je	.bound
		mov	[gl.bound],edi
		xor	r12d,r12d
		cmp	edi,GFX.BACK
		je	@f
		lea	rdx,[gl.targets]
		mov	r12d,[rdx+rdi*4]
	@@:	gl	glBindFramebuffer, 8D40h, r12
		lea	rdx,[gfx.iw]
		mov	r8d,[rdx+rdi*4]
		lea	rdx,[gfx.ih]
		mov	r9d,[rdx+rdi*4]
		api	glViewport, 0, 0, r8, r9
	.bound: mov	eax,[rsi+8]
		lea	rdx,[gl.images]
		mov	r12d,[rdx+rax*4]
		gl	glBindTextureUnit, 0, r12
		mov	eax,[rsi+12]
		shl	eax,4
		lea	r12,[gl.blends]
		add	r12,rax
		mov	ecx,[r12]
		mov	edx,[r12+4]
		mov	r8d,[r12+8]
		mov	r9d,[r12+12]
		call	qword [gl.glBlendFuncSeparate]
		; up to the next run, or to the last record
		inc	ebx
		mov	eax,[gfx.count]
		cmp	ebx,[gfx.nruns]
		jae	@f
		mov	eax,[rsi+16]
	@@:	sub	eax,[rsi]
		jz	.run
		mov	r12d,eax
		gl	glDrawArraysInstanced, 4, 0, 6, r12
		jmp	.run
	.done:	unframe

	; the next chunk: wait for what used it last
	gfx.gl_turn:
		frame
		gl	glFenceSync, 9117h, 0
		mov	ecx,[gl.chunk]
		lea	rdx,[gl.sync]
		mov	[rdx+rcx*8],rax
		inc	ecx
		and	ecx,GFX.CHUNKS-1
		mov	[gl.chunk],ecx
		mov	rbx,[rdx+rcx*8]
		mov	qword [rdx+rcx*8],0
		test	rbx,rbx
		jz	@f
		gl	glClientWaitSync, rbx, 1, -1
		gl	glDeleteSync, rbx
	@@:	mov	eax,[gl.chunk]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[gl.memory]
		mov	[gfx.batch],rax
		unframe

	gfx.api_submit:
		frame
		call	gfx.gl_draw
		call	gfx.gl_turn
		unframe

	gfx.api_flip:
		frame
		cmp	byte [gfx.hidden],0
		jne	.hidden
		mov	eax,[gfx.client]
		mov	edx,[gfx.client+4]
		mov	ecx,[gl.encode]
		call	gfx.present_record
		call	gfx.gl_draw
		api	SwapBuffers, [gl.dc]
		must_win32 'OpenGL: SwapBuffers failed'
		jmp	.done
	.hidden:
		call	gfx.gl_draw
		api	Sleep, 15
	.done:	call	gfx.gl_turn
		; no more than two pictures ahead
		mov	ecx,[gl.flips]
		xor	ecx,1
		mov	[gl.flips],ecx
		lea	rdx,[gl.flipped]
		mov	rbx,[rdx+rcx*8]
		mov	qword [rdx+rcx*8],0
		test	rbx,rbx
		jz	@f
		gl	glClientWaitSync, rbx, 1, -1
		gl	glDeleteSync, rbx
	@@:	gl	glFenceSync, 9117h, 0
		mov	ecx,[gl.flips]
		lea	rdx,[gl.flipped]
		mov	[rdx+rcx*8],rax
		unframe

	gfx.api_read:			; ECX = image -> RAX, EDX = pitch
		bigframe 128
		mov	ebx,ecx
		lea	rdx,[gfx.iw]
		mov	esi,[rdx+rbx*4]
		lea	rdx,[gfx.ih]
		mov	edi,[rdx+rbx*4]
		imul	rdi,rsi
		shl	rdi,3
		shl	esi,3
		cmp	rdi,[gl.pixels_size]
		jbe	.fits
		mov	[gl.pixels_size],rdi
		mov	rbx,[gl.pixels_at]
		test	rbx,rbx
		jz	@f
		api	VirtualFree, rbx, 0, 8000h
	@@:	api	VirtualAlloc, 0, rdi, 3000h, 4
		must_have 'Out of memory'
		mov	[gl.pixels_at],rax
	.fits:	mov	eax,[gfx.read_id]
		lea	rdx,[gl.images]
		mov	ebx,[rdx+rax*4]
		gl	glGetTextureImage, rbx, 0, 1908h, 140Bh, rdi, [gl.pixels_at]
		mov	rax,[gl.pixels_at]
		mov	edx,esi
		unframe

	gfx.api_idle:
		frame
		api	glFinish
		unframe

	if GFX.DEBUG
		gfx.gl_message: 		; source, type, id, severity, length, text
			cmp	r9d,826Bh	; notification
			je	@f
			mov	r8d,[rsp+40]
			mov	rdx,[rsp+48]
			sub	rsp,56
			mov	rcx,[run.hout]
			lea	r9,[run.written]
			mov	qword [rsp+32],0
			call	[imp.WriteFile]
			mov	rcx,[run.hout]
			lea	rdx,[gl.newline]
			mov	r8d,2
			lea	r9,[run.written]
			mov	qword [rsp+32],0
			call	[imp.WriteFile]
			add	rsp,56
		@@:	retn
	end if
end macro

macro gfx_api.data
	align 8
	gl.pixels:
		dw	40,1
		dd	25h
		db	0,32,18 dup 0
		dd	0,0,0
	align 8
	gl.attributes:
		dd	2091h,4, 2092h,6, 9126h,1, 2094h,GFX.DEBUG, 0,0
	; source and destination factor, the same for alpha: alpha, add, multiply, screen, erase
	gl.blends:
		dd	1,303h,1,303h
		dd	1,1,0,1
		dd	306h,303h,0,1
		dd	1,301h,1,303h
		dd	0,303h,0,303h
	gl.deep:				; window, OpenGL, double buffer, hardware, float, 16 bits each
		dd	2001h,1, 2010h,1, 2011h,1, 2003h,2027h, 2013h,21A0h, 2015h,16, 2017h,16, 2019h,16, 201Bh,16, 0,0
	gl.static dw 'S','T','A','T','I','C',0
	gl.env_sdr db 'GBASIC_GL_SDR',0
	gl.title db 'OpenGL 4.6, ',0
	gl.newline db 13,10
	gl.main db 'main',0
	align 4
	gl.vert: file 'gfx/shaders/prim.vert.spv'
	gl.vert.size = $ - gl.vert
	gl.frag: file 'gfx/shaders/prim.frag.spv'
	gl.frag.size = $ - gl.frag
	macro name_functions names&
		iterate name, names
			gl.name_#name db `name,0
		end iterate
	end macro
	gfx_api.functions name_functions
	gfx_api.wgl_functions name_functions
	purge name_functions
	align 8
	macro slot_functions names&
		iterate name, names
			gl.name: rq 1
		end iterate
	end macro
	gfx_api.functions slot_functions
	gfx_api.wgl_functions slot_functions
	purge slot_functions
	gl.dc: rq 1
	gl.other: rq 1
	gl.other_dc: rq 1
	gl.rc: rq 1
	gl.program: rq 1
	gl.shader: rq 1
	gl.status: rq 1
	gl.buffers:
	gl.records: rd 1
	gl.curves: rd 1
	gl.array: rq 1
	gl.memory: rq 1
	gl.pixels_at: rq 1
	gl.pixels_size: rq 1
	gl.sync: rq GFX.CHUNKS
	gl.flipped: rq 2
	gl.flips: rd 1
	gl.chunk: rd 1
	gl.encode: rd 1
	gl.format: rd 1
	gl.count: rd 1
	gl.bound: rd 1
	gl.view: rd 4
	gl.images: rd GFX.IMAGES
	gl.targets: rd GFX.IMAGES
end macro

end namespace
end namespace

include 'window.g'
