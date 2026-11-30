; dx12.g -- graphics back-end: Direct3D 12
;	enhanced barriers, root descriptors and one table, shader model 6.6, flip model swapchain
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
	.chunk: lea	rsi,[dx.allocators+rbx*8]
		com	[dx.device], 9, 0, addr dx.IID_CommandAllocator, rsi
		must	'D3D12: cannot create an allocator'
		inc	ebx
		cmp	ebx,GFX.CHUNKS+1		; the last one is for what is done at once
		jb	.chunk
		com	[dx.device], 51, 0, 0, 0, addr dx.IID_GraphicsCommandList7, addr dx.list
		must	'D3D12: cannot create the command list'

		; root signature: three constants, two buffers, a table with one texture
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
		; pipelines: one for each blend mode, one for an 8-bit window
		xor	ebx,ebx
	.blend: lea	rsi,[dx.blends]
		mov	eax,ebx
		shl	eax,4
		cmp	ebx,GFX.BLENDS
		jb	@f
		xor	eax,eax
		mov	dword [dx.pipeline_format],28
	@@:	add	rsi,rax
		mov	rax,[rsi]
		mov	[dx.pipeline_desc+136],rax
		mov	rax,[rsi+8]
		mov	[dx.pipeline_desc+148],rax
		lea	rsi,[dx.pipelines+rbx*8]
		com	[dx.device], 10, addr dx.pipeline_desc, addr dx.IID_PipelineState, rsi
		must	'D3D12: cannot create a pipeline (shader model 6.6 is needed)'
		inc	ebx
		cmp	ebx,GFX.BLENDS
		jbe	.blend

		; descriptors
		com	[dx.device], 14, addr dx.heap_targets, addr dx.IID_DescriptorHeap, addr dx.targets
		must	'D3D12: cannot create a descriptor heap'
		com	[dx.device], 14, addr dx.heap_textures, addr dx.IID_DescriptorHeap, addr dx.textures
		must	'D3D12: cannot create a descriptor heap'
		com	[dx.targets], 9, addr dx.targets_at
		com	[dx.textures], 9, addr dx.textures_at
		com	[dx.textures], 10, addr dx.textures_gpu
		com	[dx.device], 15, 2
		mov	[dx.target_step],eax
		com	[dx.device], 15, 0
		mov	[dx.texture_step],eax

		; records, and the curves of the fonts
		mov	edx,GFX.CHUNKS*GFX.MAX*GFX.SIZE
		lea	r8,[dx.heap_upload]
		call	gfx.dx_buffer
		mov	[dx.memory],rax
		mov	[gfx.batch],rax
		com	[dx.buffer], 11
		mov	[dx.address],rax
		mov	rsi,[gfx.font_data]
		mov	edx,[rsi+8]
		shl	edx,3
		lea	r8,[dx.heap_upload]
		call	gfx.dx_buffer
		mov	rdi,rax
		mov	rsi,[gfx.font_data]
		mov	ecx,[rsi+8]
		shl	ecx,1
		mov	eax,[rsi+4]
		add	rsi,rax
		rep	movsd
		com	[dx.buffer], 11
		mov	[dx.curves],rax

		; the window's image has the size of the canvas, DXGI scales it
		mov	eax,dword [gfx.w]
		mov	[dx.swapchain_desc],eax
		mov	eax,dword [gfx.h]
		mov	[dx.swapchain_desc+4],eax
		mov	byte [gfx.hdr],1
		unframe

	; RDX = size, R8 -> heap properties -> RAX = address, [dx.buffer]
	gfx.dx_buffer:
		bigframe 160
		mov	[dx.buffer_desc+16],rdx
		mov	rsi,r8
		com	[dx.device], 76, rsi, 0, addr dx.buffer_desc, -1, 0, 0, 0, 0, addr dx.IID_Resource, addr dx.buffer
		must	'D3D12: cannot create a buffer'
		com	[dx.buffer], 8, 0, 0, addr dx.mapped
		must	'D3D12: cannot map a buffer'
		mov	rax,[dx.mapped]
		unframe

	; EBX = image -> RAX = its render target view
	gfx.dx_target:
		mov	eax,[dx.target_step]
		imul	eax,ebx
		add	rax,[dx.targets_at]
		retn

	; image ECX, RDX = its pixels or 0
	gfx.api_image:
		bigframe 160
		mov	[rbp-8],ecx
		mov	[rbp-16],rdx
		mov	ebx,ecx
		lea	rdx,[gfx.iw]
		mov	esi,[rdx+rbx*4]
		lea	rdx,[gfx.ih]
		mov	edi,[rdx+rbx*4]
		mov	[dx.image_desc+16],rsi
		mov	[dx.image_desc+24],edi
		lea	r12,[dx.images+rbx*8]
		mov	ebx,2				; layout: render target, to be cleared
		cmp	qword [rbp-16],0
		je	@f
		mov	ebx,8				; copy destination
	@@:	com	[dx.device], 76, addr dx.heap_default, 0, addr dx.image_desc, rbx, addr dx.clear_value, 0, 0, 0, addr dx.IID_Resource, r12
		must	'D3D12: cannot create an image'
		mov	ebx,[rbp-8]
		call	gfx.dx_target
		mov	[rbp-24],rax
		com	[dx.device], 20, [r12], 0, [rbp-24]
		mov	eax,[dx.texture_step]
		imul	eax,ebx
		add	rax,[dx.textures_at]
		mov	[rbp-32],rax
		com	[dx.device], 18, [r12], 0, [rbp-32]
		cmp	qword [rbp-16],0
		jne	.upload
		mov	ecx,GFX.CHUNKS
		call	gfx.dx_begin
		com	[dx.list], 48, [rbp-24], addr dx.nothing, 0, 0
		mov	rcx,[r12]
		lea	rdx,[dx.target_to_texture]
		call	gfx.dx_barrier
		call	gfx.dx_end_once
		jmp	.done

	.upload:
		lea	eax,[rsi*8+255]
		and	eax,not 255
		mov	[rbp-40],eax
		mov	[dx.footprint+40],eax
		mov	[dx.footprint+28],esi
		mov	[dx.footprint+32],edi
		imul	rax,rdi
		mov	rdx,rax
		lea	r8,[dx.heap_upload]
		call	gfx.dx_buffer
		mov	rdi,rax
		mov	rax,[dx.buffer]
		mov	[dx.footprint],rax
		mov	ebx,[rbp-8]
		lea	rdx,[gfx.ih]
		mov	r13d,[rdx+rbx*4]
		mov	rdx,[rbp-16]
		lea	rcx,[gfx.iw]
		mov	ebx,[rcx+rbx*4]
	.row:	mov	rsi,rdx
		mov	ecx,ebx
		mov	r8,rdi
		rep	movsq
		mov	rdx,rsi
		mov	ecx,[rbp-40]
		lea	rdi,[r8+rcx]
		dec	r13d
		jnz	.row
		mov	ecx,GFX.CHUNKS
		call	gfx.dx_begin
		mov	ebx,[rbp-8]
		lea	rdx,[dx.images]
		mov	rax,[rdx+rbx*8]
		mov	[dx.copy_image],rax
		com	[dx.list], 16, addr dx.copy_image, 0, 0, 0, addr dx.footprint, 0
		mov	rcx,[dx.copy_image]
		lea	rdx,[dx.copied_to_texture]
		call	gfx.dx_barrier
		call	gfx.dx_end_once
		com	[dx.buffer], 2
	.done:	unframe

	; RCX = resource, RDX -> barrier
	gfx.dx_barrier:
		frame
		mov	[rdx+24],rcx
		mov	[dx.group+8],rdx
		com	[dx.list], 80, 1, addr dx.group
		unframe

	gfx.dx_begin:				; commands of chunk ECX
		frame
		mov	[rbp-8],ecx
		mov	ebx,ecx
		lea	rsi,[dx.allocators]
		com	[rsi+rbx*8], 8
		lea	rsi,[dx.allocators]
		com	[dx.list], 10, [rsi+rbx*8], 0
		must	'D3D12: cannot reset the command list'
		unframe

	gfx.dx_end_once:
		frame
		mov	ecx,GFX.CHUNKS
		call	gfx.dx_submit
		mov	ecx,GFX.CHUNKS
		call	gfx.dx_wait
		unframe

	; the runs of this chunk
	gfx.dx_draw:
		bigframe 160
		cmp	dword [gfx.nruns],0
		je	.done
		com	[dx.list], 28, 1, addr dx.textures
		com	[dx.list], 30, [dx.root]
		com	[dx.list], 20, 4
		mov	eax,[dx.chunk]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[dx.address]
		mov	rbx,rax
		com	[dx.list], 40, 1, rbx
		com	[dx.list], 40, 2, [dx.curves]
		mov	dword [dx.target],-1
		mov	dword [dx.bound_pipeline],-1
		mov	dword [dx.bound_texture],-1
		xor	r12d,r12d
	.run:	mov	esi,r12d
		shl	esi,4
		lea	rax,[gfx.runs]
		add	rsi,rax
		mov	edi,[rsi+4]
		cmp	edi,[dx.target]
		je	.same_target
		call	gfx.dx_leave
		mov	[dx.target],edi
		lea	rdx,[dx.images]
		mov	rcx,[rdx+rdi*8]
		lea	rdx,[dx.texture_to_target]
		cmp	edi,GFX.BACK
		jne	@f
		lea	rdx,[dx.back_to_target]
	@@:	call	gfx.dx_barrier
		mov	ebx,[dx.target]
		mov	esi,r12d
		shl	esi,4
		lea	rax,[gfx.runs]
		add	rsi,rax
		lea	rdx,[gfx.iw]
		mov	eax,[rdx+rbx*4]
		mov	[dx.scissor+8],eax
		cvtsi2ss xmm0,eax
		movss	[dx.viewport+8],xmm0
		movss	[dx.constants],xmm0
		lea	rdx,[gfx.ih]
		mov	eax,[rdx+rbx*4]
		mov	[dx.scissor+12],eax
		cvtsi2ss xmm0,eax
		movss	[dx.viewport+12],xmm0
		movss	[dx.constants+4],xmm0
		call	gfx.dx_target
		mov	[dx.target_view],rax
		com	[dx.list], 46, 1, addr dx.target_view, 0, 0
		com	[dx.list], 21, 1, addr dx.viewport
		com	[dx.list], 22, 1, addr dx.scissor
	.same_target:
		mov	ebx,[rsi+12]
		cmp	dword [dx.target],GFX.BACK
		jne	@f
		add	ebx,[dx.back_pipeline]
	@@:	cmp	ebx,[dx.bound_pipeline]
		je	.texture
		mov	[dx.bound_pipeline],ebx
		lea	rdi,[dx.pipelines]
		com	[dx.list], 25, [rdi+rbx*8]
	.texture:
		mov	eax,[rsi+8]
		cmp	eax,[dx.bound_texture]
		je	.draw
		mov	[dx.bound_texture],eax
		imul	eax,[dx.texture_step]
		add	rax,[dx.textures_gpu]
		mov	rbx,rax
		com	[dx.list], 32, 3, rbx
	.draw:	mov	eax,[rsi]
		mov	[dx.constants+8],eax
		com	[dx.list], 36, 0, 3, addr dx.constants, 0
		inc	r12d
		mov	eax,[gfx.count]
		cmp	r12d,[gfx.nruns]
		jae	@f
		mov	eax,[rsi+16]
	@@:	sub	eax,[rsi]
		jz	.next
		mov	ebx,eax
		com	[dx.list], 12, 6, rbx, 0, 0
	.next:	cmp	r12d,[gfx.nruns]
		jb	.run
		call	gfx.dx_leave
	.done:	unframe

	gfx.dx_leave:				; the target becomes a texture again, or the window's picture
		frame
		mov	eax,[dx.target]
		cmp	eax,-1
		je	.done
		lea	rdx,[dx.images]
		mov	rcx,[rdx+rax*8]
		lea	rdx,[dx.target_to_texture]
		cmp	eax,GFX.BACK
		jne	@f
		lea	rdx,[dx.back_to_present]
	@@:	call	gfx.dx_barrier
		mov	dword [dx.bound_texture],-1
	.done:	unframe

	gfx.dx_submit:				; for chunk ECX
		frame
		mov	[rbp-8],ecx
		com	[dx.list], 9
		must	'D3D12: bad commands'
		com	[dx.queue], 10, 1, addr dx.list
		inc	qword [dx.time]
		mov	rax,[dx.time]
		mov	ecx,[rbp-8]
		lea	rdx,[dx.times]
		mov	[rdx+rcx*8],rax
		com	[dx.queue], 14, [dx.fence], [dx.time]
		must	'D3D12: the device was lost'
		unframe

	gfx.dx_wait:				; for the work of chunk ECX
		lea	rdx,[dx.times]
		mov	rax,[rdx+rcx*8]
	gfx.dx_wait_time:			; until RAX
		frame
		mov	rbx,rax
		com	[dx.fence], 8
		cmp	rax,rbx
		jae	.done
		com	[dx.fence], 9, rbx, 0
		must	'D3D12: the device was lost'
	.done:	unframe

	gfx.dx_turn:				; the next chunk, when it is free
		frame
		mov	ecx,[dx.chunk]
		inc	ecx
		and	ecx,GFX.CHUNKS-1
		mov	[dx.chunk],ecx
		call	gfx.dx_wait
		mov	eax,[dx.chunk]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[dx.memory]
		mov	[gfx.batch],rax
		unframe

	gfx.api_submit:
		frame
		mov	ecx,[dx.chunk]
		call	gfx.dx_begin
		call	gfx.dx_draw
		mov	ecx,[dx.chunk]
		call	gfx.dx_submit
		call	gfx.dx_turn
		unframe

	gfx.api_read:				; ECX = image -> RAX, EDX = pitch
		bigframe 160
		mov	ebx,ecx
		mov	[rbp-8],ecx
		lea	rdx,[gfx.iw]
		mov	esi,[rdx+rbx*4]
		lea	rdx,[gfx.ih]
		mov	edi,[rdx+rbx*4]
		mov	[dx.footprint+28],esi
		mov	[dx.footprint+32],edi
		lea	eax,[rsi*8+255]
		and	eax,not 255
		mov	[dx.footprint+40],eax
		mov	[rbp-16],eax
		imul	rax,rdi
		cmp	rax,[dx.read_size]
		jbe	.fits
		mov	[dx.read_size],rax
		cmp	qword [dx.readback],0
		je	@f
		com	[dx.readback], 2
	@@:	mov	rdx,[dx.read_size]
		lea	r8,[dx.heap_readback]
		call	gfx.dx_buffer
		mov	[dx.pixels],rax
		mov	rax,[dx.buffer]
		mov	[dx.readback],rax
	.fits:	mov	rax,[dx.readback]
		mov	[dx.footprint],rax
		mov	ecx,GFX.CHUNKS
		call	gfx.dx_begin
		mov	ebx,[rbp-8]
		lea	rdx,[dx.images]
		mov	rcx,[rdx+rbx*8]
		mov	[dx.copy_image],rcx
		lea	rdx,[dx.texture_to_copy]
		call	gfx.dx_barrier
		com	[dx.list], 16, addr dx.footprint, 0, 0, 0, addr dx.copy_image, 0
		mov	rcx,[dx.copy_image]
		lea	rdx,[dx.copy_to_texture]
		call	gfx.dx_barrier
		call	gfx.dx_end_once
		mov	rax,[dx.pixels]
		mov	edx,[rbp-16]
		unframe

	; the window's images: FP16 scRGB when the display is in HDR mode, else 8 bits,
	; sRGB-encoded by the shader
	gfx.dx_swapchain:
		bigframe 160
		mov	eax,10
		cmp	byte [gfx.hdr_out],0
		jne	@f
		mov	eax,28
	@@:	mov	[dx.swapchain_desc+8],eax
		cmp	qword [dx.swapchain],0
		jne	.again
		com	[dx.factory], 15, [dx.queue], [gfx.hwnd], addr dx.swapchain_desc, 0, 0, addr dx.swapchain1
		must	'D3D12: cannot create the swapchain'
		com	[dx.swapchain1], 0, addr dx.IID_SwapChain3, addr dx.swapchain
		must	'D3D12: DXGI is too old'
		com	[dx.factory], 8, [gfx.hwnd], 2
		jmp	.created
	.again: call	gfx.dx_finish
		com	[dx.buffers], 2
		com	[dx.buffers+8], 2
		mov	ebx,[dx.swapchain_desc+8]
		com	[dx.swapchain], 13, 2, 0, 0, rbx, 0
		must	'D3D12: cannot change the swapchain'
	.created:
		cmp	dword [dx.swapchain_desc+8],10
		jne	.plain
		; ask, set, and believe only what worked
		mov	dword [dx.support],0
		com	[dx.swapchain], 37, 1, addr dx.support
		test	dword [dx.support],1
		jz	.refused
		com	[dx.swapchain], 38, 1
		test	eax,eax
		js	.refused
		mov	byte [gfx.hdr],1
		mov	dword [dx.encode],0
		mov	dword [dx.back_pipeline],0
		jmp	.buffers
	.refused:
		mov	dword [dx.swapchain_desc+8],28
		com	[dx.swapchain], 13, 2, 0, 0, 28, 0
		must	'D3D12: cannot change the swapchain'
	.plain: com	[dx.swapchain], 38, 0
		mov	byte [gfx.hdr],0
		mov	dword [dx.encode],512
		mov	dword [dx.back_pipeline],GFX.BLENDS
	.buffers:
		com	[dx.swapchain], 9, 0, addr dx.IID_Resource, addr dx.buffers
		must	'D3D12: no back buffer'
		com	[dx.swapchain], 9, 1, addr dx.IID_Resource, addr dx.buffers+8
		must	'D3D12: no back buffer'
		mov	al,[gfx.hdr_out]
		mov	[dx.made_for],al
		unframe

	gfx.api_flip:
		bigframe 160
		cmp	qword [dx.swapchain],0
		je	.create
		mov	al,[gfx.hdr_out]
		cmp	al,[dx.made_for]
		je	.ready
	.create:
		call	gfx.dx_swapchain
	.ready: mov	eax,dword [gfx.w]
		mov	edx,dword [gfx.h]
		mov	ecx,[dx.encode]
		call	gfx.present_record
		com	[dx.swapchain], 36
		lea	rdx,[dx.buffers]
		mov	rax,[rdx+rax*8]
		mov	[dx.images+8*GFX.BACK],rax
		mov	rsi,rax
		mov	ebx,GFX.BACK
		call	gfx.dx_target
		mov	[rbp-8],rax
		com	[dx.device], 20, rsi, 0, [rbp-8]
		mov	ecx,[dx.chunk]
		call	gfx.dx_begin
		call	gfx.dx_draw
		mov	ecx,[dx.chunk]
		call	gfx.dx_submit
		com	[dx.swapchain], 8, 1, 0
		must	'D3D12: cannot present'
		; no more than two pictures ahead
		mov	ecx,[dx.flips]
		lea	rdx,[dx.flipped]
		mov	r8,[dx.time]
		mov	[rdx+rcx*8],r8
		xor	ecx,1
		mov	[dx.flips],ecx
		mov	rax,[rdx+rcx*8]
		call	gfx.dx_wait_time
		call	gfx.dx_turn
		cmp	byte [gfx.hidden],0
		je	@f
		api	Sleep, 15
	@@:	unframe

	gfx.dx_finish:				; everything, the last Present too, which no signal follows
		frame
		inc	qword [dx.time]
		com	[dx.queue], 14, [dx.fence], [dx.time]
		must	'D3D12: the device was lost'
		mov	rax,[dx.time]
		call	gfx.dx_wait_time
		unframe

	gfx.api_idle:
		frame
		cmp	qword [dx.fence],0
		je	.done
		call	gfx.dx_finish
		if GFX.DEBUG
			call	gfx.dx_report
		end if
	.done:	unframe

	if GFX.DEBUG
		gfx.dx_report:			; everything the debug layer had to say
			bigframe 160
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

macro gfx_api.data
	align 8
	guid dx.IID_Factory6, 0xc1b6694f,0xff09,0x44a9,0xb0,0x3c,0x77,0x90,0x0a,0x0a,0x1d,0x17
	guid dx.IID_Adapter1, 0x29038f61,0x3839,0x4626,0x91,0xfd,0x08,0x68,0x79,0x01,0x1a,0x05
	guid dx.IID_SwapChain3, 0x94d99bdb,0xf1f8,0x4ab0,0xb2,0x36,0x7d,0xa0,0x17,0x0e,0xda,0xb1
	guid dx.IID_Device10, 0x517f8718,0xaa66,0x49f9,0xb0,0x2b,0xa7,0xab,0x89,0xc0,0x60,0x31
	guid dx.IID_CommandQueue, 0x0ec870a6,0x5d7e,0x4c22,0x8c,0xfc,0x5b,0xaa,0xe0,0x76,0x16,0xed
	guid dx.IID_CommandAllocator, 0x6102dee4,0xaf59,0x4b09,0xb9,0x99,0xb4,0x4d,0x73,0xf0,0x9b,0x24
	guid dx.IID_GraphicsCommandList7, 0xdd171223,0x8b61,0x4769,0x90,0xe3,0x16,0x0c,0xcd,0xe4,0xe2,0xc1
	guid dx.IID_Fence, 0x0a753dcf,0xc4d8,0x4b91,0xad,0xf6,0xbe,0x5a,0x60,0xd9,0x5a,0x76
	guid dx.IID_RootSignature, 0xc54a6b66,0x72df,0x4ee8,0x8b,0xe5,0xa9,0x46,0xa1,0x42,0x92,0x14
	guid dx.IID_PipelineState, 0x765a30f3,0xf624,0x4c6f,0xa8,0x28,0xac,0xe9,0x48,0x62,0x24,0x45
	guid dx.IID_Resource, 0x696442be,0xa72e,0x4059,0xbc,0x79,0x5b,0x5c,0x98,0x04,0x0f,0xad
	guid dx.IID_DescriptorHeap, 0x8efb471d,0x616c,0x4f49,0x90,0xf7,0x12,0x7b,0xb7,0x63,0xfa,0x51
	if GFX.DEBUG
		guid dx.IID_Debug, 0x344488b7,0x6846,0x474b,0xb9,0x89,0xf0,0x27,0x44,0x82,0x45,0xe0
		guid dx.IID_InfoQueue, 0x0742a90b,0xc387,0x483f,0xb9,0x46,0x30,0xa7,0xe4,0xe6,0x14,0x58
		dx.newline db 13,10
	end if
	align 8
	dx.queue_desc:
		dd	0,0,0,0
	dx.root_range:
		dd	0,1,2,0,3,0			; SRV t2, the contents and the descriptor may change
	align 8
	dx.root_parameters:
		dd	1,0, 0,0,3,0, 0,0		; constants b0, three of them
		dd	3,0, 0,0,2,0, 0,0		; SRV t0
		dd	3,0, 1,0,0,0, 0,0		; SRV t1
		dd	0,0, 1,0
		dq	dx.root_range
		dd	5,0				; table, for the pixel shader
	dx.root_desc:
		dd	2,0				; version 1.1
		dd	4,0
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
		dd	1,0, 2,6,1, 2,6,1, 0, 15
		dd	7*10 dup 0
		dd	-1				; sample mask
		dd	3,1,0,0,0,0,1,0,0,0,0		; solid, not culled, depth clip
		db	52 dup 0			; depth and stencil
		dd	0				; alignment
		dq	2 dup 0 			; input layout
		dd	0,3, 1
	dx.pipeline_format:
		dd	10,7 dup 0, 0, 1,0
		dd	0,0
		dq	2 dup 0
		dd	0,0
	; source and destination factor, the same for alpha: alpha, add, multiply, screen, erase
	dx.blends:
		dd	2,6,2,6
		dd	2,2,1,2
		dd	9,6,1,2
		dd	2,4,2,6
		dd	1,6,1,6
	dx.heap_default:
		dd	1,0,0,0,0
	dx.heap_upload:
		dd	2,0,0,0,0
	dx.heap_readback:
		dd	3,0,0,0,0
	align 8
	dx.image_desc:
		dd	3,0
		dq	0,0
		dd	0
		dw	1,1
		dd	10, 1,0, 0, 1, 0,0,0		; RGBA16F, render target
	dx.buffer_desc:
		dd	1,0
		dq	0,0
		dd	1
		dw	1,1
		dd	0, 1,0, 1, 0, 0,0,0		; row major
	dx.heap_targets:
		dd	2,GFX.IMAGES,0,0
	dx.heap_textures:
		dd	0,GFX.IMAGES,1,0		; seen by the shader
	dx.clear_value:
		dd	10
	dx.nothing:
		dd	0,0,0,0
	dx.viewport:
		dd	0,0,0,0,0,1.0
	dx.scissor:
		dd	0,0,0,0
	; sync before, after, access before, after, layout before, after, resource, subresource
	align 8
	iterate <name,sb,sa,ab,aa,lb,la>, texture_to_target, 10h,40h,80h,8,6,2,		target_to_texture, 40h,10h,8,80h,2,6,	\
			texture_to_copy, 10h,200h,80h,800h,6,7, 			copy_to_texture, 200h,10h,800h,80h,7,6, \
			copied_to_texture, 200h,10h,400h,80h,8,6,			\
			back_to_target, 0,40h,80000000h,8,0,2,				back_to_present, 40h,0,8,80000000h,2,0
		dx.name:
		dd	sb,sa,ab,aa,lb,la
		dq	0
		dd	0,0,0,0,0,0
		dd	0,0
	end iterate
	dx.group:
		dd	1,1
		dq	0
	dx.copy_image:
		dq	0
		dd	0,0
		dq	4 dup 0
	dx.footprint:				; D3D12_TEXTURE_COPY_LOCATION, placed
		dq	0
		dd	1,0				; placed footprint
		dq	0				; offset
		dd	10, 0,0,1, 0, 0 		; RGBA16F, width, height, depth, pitch
	dx.swapchain_desc:
		dd	0,0,28,0, 1,0, 20h,2, 0,4,3,0	; stretch, flip discard, ignore alpha
	dx.title db 'Direct3D 12, ',0
	align 8
	dx.vertex: file 'gfx/shaders/prim.vs.dxil'
	dx.vertex.size = $ - dx.vertex
	align 8
	dx.pixel: file 'gfx/shaders/prim.ps.dxil'
	dx.pixel.size = $ - dx.pixel
	align 8
	iterate name, debug,messages,factory,adapter,device,queue,fence,list,blob,root,targets,textures,targets_at,textures_at,textures_gpu,	\
			memory,address,curves,buffer,mapped,readback,read_size,pixels,swapchain1,swapchain,time,left,next,length,target_view
		dx.name: rq 1
	end iterate
	dx.pipelines: rq GFX.BLENDS+1
	dx.allocators: rq GFX.CHUNKS+1
	dx.times: rq GFX.CHUNKS+1
	dx.flipped: rq 2
	dx.buffers: rq 2
	dx.images: rq GFX.IMAGES
	iterate name, chunk,flips,target,bound_pipeline,bound_texture,back_pipeline,encode,support,target_step,texture_step
		dx.name: rd 1
	end iterate
	dx.constants: rd 3
	dx.made_for: rb 1
	align 4
	dx.options12: rd 4
	dx.description: rb 312
	dx.text: rb 256
	align 8
	dx.message: rb 4096
end macro

end namespace
end namespace

include 'window.g'
