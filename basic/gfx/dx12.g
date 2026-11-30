; dx12.g -- graphics back-end: Direct3D 12
;	enhanced barriers, root descriptors only, shader model 6.6, flip model swapchain
;
;	fasm2 -i "include 'basic/x64.g'" -i "include 'basic/gfx/dx12.g'" -i "include 'basic/basic.g'" prog.gbas

include '../core.g'

namespace BASIC
namespace native

?gfx_api = 0

macro gfx_api.libraries do
	do D3D12, 'D3D12.DLL', D3D12CreateDevice,D3D12SerializeVersionedRootSignature,D3D12GetDebugInterface
	do DXGI, 'DXGI.DLL', CreateDXGIFactory2
end macro

macro gfx_api.code

	gfx.api_init:
		bigframe 160
		if GFX.DEBUG
			api	D3D12GetDebugInterface, addr dx.IID_Debug, addr dx.debug
			must	'D3D12: the debug layer is not installed'
			com	[dx.debug], 3
		end if
		api	CreateDXGIFactory2, GFX.DEBUG, addr dx.IID_Factory6, addr dx.factory
		must	'D3D12: no DXGI'
		mov	edx,[gfx.adapter]
		cmp	edx,-1
		jne	.numbered
		com	[dx.factory], 29, 0, 2, addr dx.IID_Adapter1, addr dx.adapter
		jmp	.adapter
	.numbered:
		mov	ebx,edx
		com	[dx.factory], 12, rbx, addr dx.adapter
	.adapter:
		must	'D3D12: no such adapter'
		com	[dx.adapter], 10, addr dx.description
		lea	rdx,[dx.title]
		call	gfx.append
		api	WideCharToMultiByte, 65001, 0, addr dx.description, -1, addr dx.text, 250, 0, 0
		lea	rdx,[dx.text]
		call	gfx.append
		api	D3D12CreateDevice, [dx.adapter], 0C000h, addr dx.IID_Device10, addr dx.device
		must	'D3D12: the device or Windows is too old'
		if GFX.DEBUG
			com	[dx.device], 0, addr dx.IID_InfoQueue, addr dx.messages
		end if
		com	[dx.device], 13, 41, addr dx.options12, 12
		must	'D3D12: enhanced barriers are not available'
		cmp	dword [dx.options12+4],0
		jne	@f
		fail	'D3D12: enhanced barriers are not available'
	@@:	com	[dx.device], 8, addr dx.queue_desc, addr dx.IID_CommandQueue, addr dx.queue
		must	'D3D12: cannot create the queue'
		com	[dx.device], 36, 0, 0, addr dx.IID_Fence, addr dx.fence
		must	'D3D12: cannot create the fence'
		xor	ebx,ebx
	.frame: lea	rsi,[dx.allocators+rbx*8]
		com	[dx.device], 9, 0, addr dx.IID_CommandAllocator, rsi
		must	'D3D12: cannot create an allocator'
		inc	ebx
		cmp	ebx,GFX.FRAMES
		jb	.frame
		com	[dx.device], 51, 0, 0, 0, addr dx.IID_GraphicsCommandList7, addr dx.list
		must	'D3D12: cannot create the command list'

		; root signature: two constants, one buffer
		api	D3D12SerializeVersionedRootSignature, addr dx.root_desc, addr dx.blob, 0
		must	'D3D12: bad root signature'
		com	[dx.blob], 3
		mov	rbx,rax
		com	[dx.blob], 4
		mov	rsi,rax
		com	[dx.device], 16, 0, rbx, rsi, addr dx.IID_RootSignature, addr dx.root
		must	'D3D12: cannot create the root signature'
		mov	rax,[dx.root]
		mov	[dx.pipeline_desc],rax
		com	[dx.device], 10, addr dx.pipeline_desc, addr dx.IID_PipelineState, addr dx.pipeline
		must	'D3D12: cannot create the pipeline (shader model 6.6 is needed)'

		; canvas
		mov	rax,[gfx.w]
		mov	[dx.canvas_desc+16],rax
		mov	[dx.footprint+28],eax
		mov	[dx.swapchain_desc],eax
		mov	ecx,dword [gfx.h]
		mov	[dx.canvas_desc+24],ecx
		mov	[dx.footprint+32],ecx
		mov	[dx.swapchain_desc+4],ecx
		mov	[dx.scissor+8],eax
		mov	[dx.scissor+12],ecx
		mov	rdx,qword [gfx.fsize]
		mov	[dx.viewport+8],rdx
		lea	eax,[rax*4+255]
		and	eax,not 255
		mov	[dx.footprint+40],eax
		mov	[dx.pitch],eax
		imul	eax,ecx
		mov	[dx.readback_size],rax
		com	[dx.device], 76, addr dx.heap_default, 0, addr dx.canvas_desc, 2, 0, 0, 0, 0, addr dx.IID_Resource, addr dx.canvas
		must	'D3D12: cannot create the canvas'
		mov	rax,[dx.canvas]
		mov	[dx.barrier_canvas+24],rax
		mov	[dx.copy_source],rax
		com	[dx.device], 14, addr dx.heap_desc, addr dx.IID_DescriptorHeap, addr dx.heap
		must	'D3D12: cannot create the descriptor heap'
		com	[dx.heap], 9, addr dx.target
		com	[dx.device], 20, [dx.canvas], 0, [dx.target]

		; records and readback
		mov	qword [dx.buffer_desc+16],GFX.FRAMES*GFX.MAX*GFX.SIZE
		com	[dx.device], 76, addr dx.heap_upload, 0, addr dx.buffer_desc, -1, 0, 0, 0, 0, addr dx.IID_Resource, addr dx.records
		must	'D3D12: cannot create the record buffer'
		com	[dx.records], 8, 0, addr dx.nothing, addr dx.memory
		must	'D3D12: cannot map the record buffer'
		mov	rax,[dx.memory]
		mov	[gfx.batch],rax
		com	[dx.records], 11
		mov	[dx.address],rax
		mov	rax,[dx.readback_size]
		mov	[dx.buffer_desc+16],rax
		com	[dx.device], 76, addr dx.heap_readback, 0, addr dx.buffer_desc, -1, 0, 0, 0, 0, addr dx.IID_Resource, addr dx.readback
		must	'D3D12: cannot create the readback buffer'
		com	[dx.readback], 8, 0, 0, addr dx.pixels
		must	'D3D12: cannot map the readback buffer'
		mov	rax,[dx.readback]
		mov	[dx.footprint],rax
		unframe

	gfx.dx_begin:
		frame
		mov	ebx,[dx.frame]
		lea	rsi,[dx.allocators]
		com	[rsi+rbx*8], 8
		lea	rsi,[dx.allocators]
		com	[dx.list], 10, [rsi+rbx*8], [dx.pipeline]
		must	'D3D12: cannot reset the command list'
		unframe

	gfx.dx_draw:
		frame
		cmp	dword [gfx.count],0
		je	.done
		com	[dx.list], 30, [dx.root]
		com	[dx.list], 46, 1, addr dx.target, 0, 0
		com	[dx.list], 21, 1, addr dx.viewport
		com	[dx.list], 22, 1, addr dx.scissor
		com	[dx.list], 20, 4
		com	[dx.list], 36, 0, 2, addr gfx.fsize, 0
		mov	eax,[dx.frame]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[dx.address]
		mov	rbx,rax
		com	[dx.list], 40, 1, rbx
		mov	ebx,[gfx.count]
		com	[dx.list], 12, 6, rbx, 0, 0
	.done:	unframe

	gfx.dx_submit:
		frame
		com	[dx.list], 9
		must	'D3D12: bad commands'
		com	[dx.queue], 10, 1, addr dx.list
		inc	qword [dx.time]
		mov	rax,[dx.time]
		mov	ecx,[dx.frame]
		lea	rdx,[dx.times]
		mov	[rdx+rcx*8],rax
		com	[dx.queue], 14, [dx.fence], [dx.time]
		must	'D3D12: the device was lost'
		unframe

	gfx.dx_wait:				; for the work of this frame
		frame
		mov	ecx,[dx.frame]
		lea	rdx,[dx.times]
		mov	rbx,[rdx+rcx*8]
		com	[dx.fence], 8
		cmp	rax,rbx
		jae	.done
		com	[dx.fence], 9, rbx, 0
		must	'D3D12: the device was lost'
	.done:	unframe

	gfx.api_flush:
		frame
		call	gfx.dx_begin
		call	gfx.dx_draw
		call	gfx.dx_submit
		call	gfx.dx_wait
		mov	byte [gfx.dirty],1
		unframe

	; canvas: render target -> copy source and back
	gfx.dx_to_copy:
		frame
		com	[dx.list], 80, 1, addr dx.group_to_copy
		unframe
	gfx.dx_to_target:
		frame
		com	[dx.list], 80, 1, addr dx.group_to_target
		unframe

	gfx.api_read:
		frame
		mov	[rbp-8],ecx
		mov	[rbp-16],edx
		cmp	byte [gfx.dirty],0
		je	.have
		mov	byte [gfx.dirty],0
		call	gfx.dx_begin
		mov	rax,[dx.canvas]
		mov	[dx.barrier_canvas+64+24],rax
		call	gfx.dx_to_copy
		com	[dx.list], 16, addr dx.footprint, 0, 0, 0, addr dx.copy_source, 0
		call	gfx.dx_to_target
		call	gfx.dx_submit
		call	gfx.dx_wait
	.have:	mov	eax,[rbp-16]
		imul	eax,[dx.pitch]
		mov	ecx,[rbp-8]
		lea	rax,[rax+rcx*4]
		add	rax,[dx.pixels]
		mov	eax,[rax]
		unframe

	gfx.dx_swapchain:
		frame
		com	[dx.factory], 15, [dx.queue], [gfx.hwnd], addr dx.swapchain_desc, 0, 0, addr dx.swapchain1
		must	'D3D12: cannot create the swapchain'
		com	[dx.swapchain1], 0, addr dx.IID_SwapChain3, addr dx.swapchain
		must	'D3D12: DXGI is too old'
		com	[dx.factory], 8, [gfx.hwnd], 2
		com	[dx.swapchain], 9, 0, addr dx.IID_Resource, addr dx.buffers
		must	'D3D12: no back buffer'
		com	[dx.swapchain], 9, 1, addr dx.IID_Resource, addr dx.buffers+8
		must	'D3D12: no back buffer'
		unframe

	; the back buffers have the size of the canvas, DXGI scales them to the window
	gfx.api_flip:
		frame
		cmp	qword [dx.swapchain],0
		jne	@f
		call	gfx.dx_swapchain
	@@:	call	gfx.dx_begin
		call	gfx.dx_draw
		com	[dx.swapchain], 36
		lea	rdx,[dx.buffers]
		mov	rbx,[rdx+rax*8]
		mov	[dx.barrier_back+24],rbx
		mov	[dx.barrier_back+64+24],rbx
		mov	rax,[dx.canvas]
		mov	[dx.barrier_canvas+64+24],rax
		call	gfx.dx_to_copy
		com	[dx.list], 80, 1, addr dx.group_back_to_copy
		com	[dx.list], 17, rbx, [dx.canvas]
		com	[dx.list], 80, 1, addr dx.group_back_to_present
		call	gfx.dx_to_target
		call	gfx.dx_submit
		com	[dx.swapchain], 8, 1, 0
		must	'D3D12: cannot present'
		xor	dword [dx.frame],1
		call	gfx.dx_wait
		mov	eax,[dx.frame]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[dx.memory]
		mov	[gfx.batch],rax
		cmp	byte [gfx.hidden],0
		je	@f
		api	Sleep, 15
	@@:	unframe

	gfx.api_idle:
		frame
		cmp	qword [dx.fence],0
		je	.done
	@@:	call	gfx.dx_wait
		xor	dword [dx.frame],1
		dec	dword [dx.idle]
		jnz	@b
		if GFX.DEBUG
			call	gfx.dx_report
		end if
	.done:	unframe

	if GFX.DEBUG
		gfx.dx_report:			; everything the debug layer had to say
			frame
			cmp	qword [dx.messages],0
			je	.done
			com	[dx.messages], 8
			mov	[dx.left],rax
			mov	qword [dx.next],0
		.next:	mov	rax,[dx.next]
			cmp	rax,[dx.left]
			jae	.done
			mov	qword [dx.length],4096
			com	[dx.messages], 5, [dx.next], addr dx.message, addr dx.length
			inc	qword [dx.next]
			test	eax,eax
			js	.next
			cmp	dword [dx.message+4],2	; corruption, error, warning
			ja	.next
			mov	rsi,[dx.message+16]
			mov	rdi,[dx.message+24]
			mov	rbx,[run.hout]
			api	WriteFile, rbx, rsi, rdi, addr run.written, 0
			api	WriteFile, rbx, addr dx.newline, 2, addr run.written, 0
			jmp	.next
		.done:	unframe
	end if
end macro

macro addon_fatal
	addon_fatal
	if GFX.DEBUG & USED
		call	gfx.dx_report
	end if
end macro

macro guid name*, a*, b*, c*, d&
	dx.IID_#name:
	dd	a
	dw	b,c
	db	d
end macro

macro gfx_api.data
	align 8
	guid Factory6, 0xc1b6694f,0xff09,0x44a9,0xb0,0x3c,0x77,0x90,0x0a,0x0a,0x1d,0x17
	guid Adapter1, 0x29038f61,0x3839,0x4626,0x91,0xfd,0x08,0x68,0x79,0x01,0x1a,0x05
	guid SwapChain3, 0x94d99bdb,0xf1f8,0x4ab0,0xb2,0x36,0x7d,0xa0,0x17,0x0e,0xda,0xb1
	guid Device10, 0x517f8718,0xaa66,0x49f9,0xb0,0x2b,0xa7,0xab,0x89,0xc0,0x60,0x31
	guid CommandQueue, 0x0ec870a6,0x5d7e,0x4c22,0x8c,0xfc,0x5b,0xaa,0xe0,0x76,0x16,0xed
	guid CommandAllocator, 0x6102dee4,0xaf59,0x4b09,0xb9,0x99,0xb4,0x4d,0x73,0xf0,0x9b,0x24
	guid GraphicsCommandList7, 0xdd171223,0x8b61,0x4769,0x90,0xe3,0x16,0x0c,0xcd,0xe4,0xe2,0xc1
	guid Fence, 0x0a753dcf,0xc4d8,0x4b91,0xad,0xf6,0xbe,0x5a,0x60,0xd9,0x5a,0x76
	guid RootSignature, 0xc54a6b66,0x72df,0x4ee8,0x8b,0xe5,0xa9,0x46,0xa1,0x42,0x92,0x14
	guid PipelineState, 0x765a30f3,0xf624,0x4c6f,0xa8,0x28,0xac,0xe9,0x48,0x62,0x24,0x45
	guid Resource, 0x696442be,0xa72e,0x4059,0xbc,0x79,0x5b,0x5c,0x98,0x04,0x0f,0xad
	guid DescriptorHeap, 0x8efb471d,0x616c,0x4f49,0x90,0xf7,0x12,0x7b,0xb7,0x63,0xfa,0x51
	if GFX.DEBUG
		guid Debug, 0x344488b7,0x6846,0x474b,0xb9,0x89,0xf0,0x27,0x44,0x82,0x45,0xe0
		guid InfoQueue, 0x0742a90b,0xc387,0x483f,0xb9,0x46,0x30,0xa7,0xe4,0xe6,0x14,0x58
		dx.newline db 13,10
	end if
	align 8
	dx.queue_desc:
		dd	0,0,0,0
	dx.root_parameters:
		dd	1,0, 0,0,2,0, 0,0		; constants b0, two of them
		dd	3,0, 0,0,0,0, 0,0		; SRV t0
	dx.root_desc:
		dd	2,0				; version 1.1
		dd	2,0
		dq	dx.root_parameters
		dd	0,0
		dq	0
		dd	0,0
	dx.pipeline_desc:
		dq	0
		dq	dx.vertex,dx.vertex.size
		dq	dx.pixel,dx.pixel.size
		dq	6 dup 0
		dq	4 dup 0 			; stream output
		dd	0,0				; blending
		dd	1,0, 5,6,1, 2,6,1, 0, 15
		dd	7*10 dup 0
		dd	-1				; sample mask
		dd	3,1,0,0,0,0,1,0,0,0,0		; solid, not culled, depth clip
		db	52 dup 0			; depth and stencil
		dd	0				; alignment
		dq	2 dup 0 			; input layout
		dd	0,3, 1, 28,7 dup 0, 0, 1,0
		dd	0,0
		dq	2 dup 0
		dd	0,0
	dx.heap_default:
		dd	1,0,0,0,0
	dx.heap_upload:
		dd	2,0,0,0,0
	dx.heap_readback:
		dd	3,0,0,0,0
	align 8
	dx.canvas_desc:
		dd	3,0
		dq	0,0
		dd	0
		dw	1,1
		dd	28, 1,0, 0, 1, 0,0,0		; RGBA8, render target
	dx.buffer_desc:
		dd	1,0
		dq	0,0
		dd	1
		dw	1,1
		dd	0, 1,0, 1, 0, 0,0,0		; row major
	dx.heap_desc:
		dd	2,1,0,0 			; one render target view
	dx.nothing:
		dq	0,0
	dx.viewport:
		dd	0,0,0,0,0,1.0
	dx.scissor:
		dd	0,0,0,0
	; sync before, after, access before, after, layout before, after, resource, subresource
	macro texture_barrier sb,sa,ab,aa,lb,la
		dd	sb,sa,ab,aa,lb,la
		dq	0
		dd	0,0,0,0,0,0
		dd	0,0
	end macro
	dx.barrier_canvas:
		texture_barrier 40h,200h, 8,800h, 2,7
		texture_barrier 200h,40h, 800h,8, 7,2
	dx.barrier_back:
		texture_barrier 0,200h, 80000000h,400h, 0,8
		texture_barrier 200h,0, 400h,80000000h, 8,0
	purge texture_barrier
	iterate <name,at>, to_copy,dx.barrier_canvas, to_target,dx.barrier_canvas+64, back_to_copy,dx.barrier_back, back_to_present,dx.barrier_back+64
		dx.group_#name:
		dd	1,1
		dq	at
	end iterate
	dx.copy_source:
		dq	0
		dd	0,0
		dq	4 dup 0
	dx.footprint:				; D3D12_TEXTURE_COPY_LOCATION, placed
		dq	0
		dd	1,0				; placed footprint
		dq	0				; offset
		dd	28, 0,0,1, 0, 0 		; RGBA8, width, height, depth, pitch
	dx.swapchain_desc:
		dd	0,0,28,0, 1,0, 20h,2, 0,4,3,0	; RGBA8, stretch, flip discard, ignore alpha
	dx.title db 'Direct3D 12, ',0
	align 8
	dx.vertex: file 'gfx/shaders/prim.vs.dxil'
	dx.vertex.size = $ - dx.vertex
	align 8
	dx.pixel: file 'gfx/shaders/prim.ps.dxil'
	dx.pixel.size = $ - dx.pixel
	align 8
	dx.idle dd GFX.FRAMES,0
	iterate name, debug,messages,factory,adapter,device,queue,fence,list,blob,root,pipeline,canvas,heap,target,records,memory,address,	\
			readback,readback_size,pixels,swapchain1,swapchain,time,left,next,length
		dx.name: rq 1
	end iterate
	dx.allocators: rq GFX.FRAMES
	dx.times: rq GFX.FRAMES
	dx.buffers: rq 2
	dx.frame: rd 1
	dx.pitch: rd 1
	dx.options12: rd 4
	dx.description: rb 312
	dx.text: rb 256
	align 8
	dx.message: rb 4096
end macro

end namespace
end namespace

include 'window.g'
