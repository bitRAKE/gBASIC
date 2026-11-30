; opengl.g -- graphics back-end: OpenGL 4.6 core, direct state access, SPIR-V shaders
;
;	fasm2 -i "include 'basic/x64.g'" -i "include 'basic/gfx/opengl.g'" -i "include 'basic/basic.g'" prog.gbas

include '../core.g'

namespace BASIC
namespace native

?gfx_api = 0

macro gfx_api.libraries do
	do OPENGL32, 'OPENGL32.DLL', wglCreateContext,wglMakeCurrent,wglDeleteContext,wglGetProcAddress,glViewport,glEnable,glDisable,glFinish,glGetString
	do GDI32, 'GDI32.DLL', ChoosePixelFormat,SetPixelFormat,SwapBuffers
end macro

macro gfx_api.functions do
	do wglCreateContextAttribsARB,wglSwapIntervalEXT,glCreateFramebuffers,glNamedFramebufferTexture,glCreateTextures,glTextureStorage2D,	\
		glCreateBuffers,glNamedBufferStorage,glMapNamedBufferRange,glBindBufferRange,glCreateShader,glShaderBinary,glSpecializeShader,	\
		glGetShaderiv,glCreateProgram,glAttachShader,glLinkProgram,glGetProgramiv,glProgramUniform2fv,glUseProgram,			\
		glCreateVertexArrays,glBindVertexArray,glBindFramebuffer,glDrawArraysInstanced,glBlitNamedFramebuffer,glBlendFuncSeparate,	\
		glFenceSync,glClientWaitSync,glDeleteSync,glGetTextureSubImage,glDebugMessageCallback
end macro

macro gl function*, args&
	match any, args
		acall qword [gl.function], args
	else
		call qword [gl.function]
	end match
end macro

macro gfx_api.code

	gfx.api_init:
		bigframe 128
		api	GetDC, [gfx.hwnd]
		mov	[gl.dc],rax
		api	ChoosePixelFormat, [gl.dc], addr gl.pixels
		mov	rdx,rax
		api	SetPixelFormat, [gl.dc], rdx, addr gl.pixels
		api	wglCreateContext, [gl.dc]
		must_have 'No OpenGL here'
		mov	[gl.rc],rax
		api	wglMakeCurrent, [gl.dc], [gl.rc]
		; the functions are asked for twice: the first context may be another driver's
		call	gfx.gl_load
		gl	wglCreateContextAttribsARB, [gl.dc], 0, addr gl.attributes
		must_have 'OpenGL 4.6 is not available'
		mov	rbx,rax
		api	wglMakeCurrent, [gl.dc], rbx
		api	wglDeleteContext, [gl.rc]
		mov	[gl.rc],rbx
		call	gfx.gl_load
		gl	wglSwapIntervalEXT, 1
		if GFX.DEBUG
			gl	glDebugMessageCallback, addr gfx.gl_message, 0
			api	glEnable, 92E0h
			api	glEnable, 8242h
		end if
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
	@@:	gl	glProgramUniform2fv, [gl.program], 0, 1, addr gfx.fsize
		gl	glUseProgram, [gl.program]

		; canvas, its top row is row 0
		gl	glCreateTextures, 0DE1h, 1, addr gl.canvas
		gl	glTextureStorage2D, [gl.canvas], 1, 8058h, [gfx.w], [gfx.h]
		gl	glCreateFramebuffers, 1, addr gl.target
		gl	glNamedFramebufferTexture, [gl.target], 8CE0h, [gl.canvas], 0
		gl	glBindFramebuffer, 8D40h, [gl.target]
		api	glViewport, 0, 0, [gfx.w], [gfx.h]

		; records: one persistently mapped buffer
		gl	glCreateBuffers, 1, addr gl.buffer
		gl	glNamedBufferStorage, [gl.buffer], GFX.FRAMES*GFX.MAX*GFX.SIZE, 0, 0C2h
		gl	glMapNamedBufferRange, [gl.buffer], 0, GFX.FRAMES*GFX.MAX*GFX.SIZE, 0C2h
		must_have 'OpenGL: cannot map the record buffer'
		mov	[gl.memory],rax
		mov	[gfx.batch],rax

		gl	glCreateVertexArrays, 1, addr gl.array
		gl	glBindVertexArray, [gl.array]
		api	glEnable, 0BE2h
		api	glDisable, 0BD0h
		gl	glBlendFuncSeparate, 302h, 303h, 1, 303h
		unframe

	gfx.gl_load:
		frame
		macro load_functions names&
			iterate name, names
				api	wglGetProcAddress, addr gl.name_#name
				must_have 'OpenGL: missing function'
				mov	[gl.name],rax
			end iterate
		end macro
		gfx_api.functions load_functions
		purge load_functions
		unframe

	gfx.gl_draw:
		frame
		mov	eax,[gl.frame]
		imul	r9d,eax,GFX.MAX*GFX.SIZE
		gl	glBindBufferRange, 90D2h, 0, [gl.buffer], r9, GFX.MAX*GFX.SIZE
		mov	r9d,[gfx.count]
		test	r9d,r9d
		jz	@f
		gl	glDrawArraysInstanced, 4, 0, 6, r9
	@@:	unframe

	gfx.api_flush:
		frame
		call	gfx.gl_draw
		api	glFinish
		unframe

	gfx.api_flip:
		bigframe 128
		call	gfx.gl_draw
		cmp	byte [gfx.hidden],0
		jne	.hidden
		mov	eax,[gfx.client]
		mov	edx,[gfx.client+4]
		mov	ecx,2601h		; GL_LINEAR
		cmp	eax,dword [gfx.w]
		jne	@f
		cmp	edx,dword [gfx.h]
		jne	@f
		dec	ecx			; GL_NEAREST
	@@:	mov	ebx,eax
		mov	esi,edx
		mov	edi,ecx
		gl	glBlitNamedFramebuffer, [gl.target], 0, 0, 0, [gfx.w], [gfx.h], 0, rsi, rbx, 0, 4000h, rdi
		api	SwapBuffers, [gl.dc]
		jmp	.done
	.hidden:
		api	Sleep, 15
	.done:	gl	glFenceSync, 9117h, 0
		mov	ecx,[gl.frame]
		lea	rdx,[gl.sync]
		mov	[rdx+rcx*8],rax
		; next frame's memory: wait for what used it last
		xor	ecx,1
		mov	[gl.frame],ecx
		mov	rbx,[rdx+rcx*8]
		mov	qword [rdx+rcx*8],0
		test	rbx,rbx
		jz	@f
		gl	glClientWaitSync, rbx, 1, -1
		gl	glDeleteSync, rbx
	@@:	mov	eax,[gl.frame]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[gl.memory]
		mov	[gfx.batch],rax
		unframe

	gfx.api_read:
		bigframe 128
		mov	ebx,ecx
		mov	esi,edx
		gl	glGetTextureSubImage, [gl.canvas], 0, rbx, rsi, 0, 1, 1, 1, 1908h, 1401h, 4, addr gl.status
		mov	eax,[gl.status]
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
	gl.title db 'OpenGL 4.6, ',0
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
	purge name_functions
	align 8
	macro slot_functions names&
		iterate name, names
			gl.name: rq 1
		end iterate
	end macro
	gfx_api.functions slot_functions
	purge slot_functions
	gl.dc: rq 1
	gl.rc: rq 1
	gl.program: rq 1
	gl.shader: rq 1
	gl.status: rq 1
	gl.canvas: rq 1
	gl.target: rq 1
	gl.buffer: rq 1
	gl.array: rq 1
	gl.memory: rq 1
	gl.sync: rq GFX.FRAMES
	gl.frame: rd 1
end macro

end namespace
end namespace

include 'window.g'
