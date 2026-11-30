; vulkan.g -- graphics back-end: Vulkan 1.4
;	dynamic rendering, synchronization2, one timeline semaphore, buffer addresses in push
;	constants, push descriptors, shader code given with the pipeline (maintenance5)
;
;	fasm2 -i "include 'basic/x64.g'" -i "include 'basic/gfx/vulkan.g'" -i "include 'basic/basic.g'" prog.gbas

include '../core.g'

namespace BASIC
namespace native

?gfx_api = 0

macro gfx_api.libraries do
	do VULKAN1, 'VULKAN-1.DLL', vkGetInstanceProcAddr
end macro

macro gfx_api.functions do
	do vkEnumeratePhysicalDevices,vkGetPhysicalDeviceProperties,vkGetPhysicalDeviceQueueFamilyProperties,vkGetPhysicalDeviceSurfaceSupportKHR,	\
		vkGetPhysicalDeviceMemoryProperties,vkCreateWin32SurfaceKHR,vkCreateDevice,vkGetPhysicalDeviceSurfaceCapabilitiesKHR,			\
		vkGetPhysicalDeviceSurfaceFormatsKHR,vkGetDeviceQueue,vkCreateBuffer,vkDestroyBuffer,vkGetBufferMemoryRequirements,			\
		vkAllocateMemory,vkFreeMemory,vkBindBufferMemory,vkMapMemory,vkGetBufferDeviceAddress,vkCreateImage,vkGetImageMemoryRequirements,	\
		vkBindImageMemory,vkCreateImageView,vkDestroyImageView,vkCreateDescriptorSetLayout,vkCreatePipelineLayout,				\
		vkCreateGraphicsPipelines,vkCreateCommandPool,vkAllocateCommandBuffers,vkResetCommandPool,vkBeginCommandBuffer,vkEndCommandBuffer,	\
		vkCmdPipelineBarrier2,vkCmdBeginRendering,vkCmdEndRendering,vkCmdBindPipeline,vkCmdSetViewportWithCount,vkCmdSetScissorWithCount,	\
		vkCmdPushConstants,vkCmdPushDescriptorSet,vkCmdDraw,vkCmdCopyImageToBuffer2,vkCmdCopyBufferToImage2,vkCmdClearColorImage,		\
		vkQueueSubmit2,vkQueuePresentKHR,vkCreateSemaphore,vkWaitSemaphores,vkCreateSwapchainKHR,vkDestroySwapchainKHR,				\
		vkGetSwapchainImagesKHR,vkAcquireNextImageKHR,vkDeviceWaitIdle
end macro

macro vk function*, args&
	acall qword [vk.function], args
end macro

macro gfx_api.code

	gfx.api_init:
		bigframe 160
		api	vkGetInstanceProcAddr, 0, addr vk.name_vkCreateInstance
		must_have 'Vulkan is not available'
		mov	[vk.vkCreateInstance],rax
		vk	vkCreateInstance, addr vk.instance_info, 0, addr vk.instance
		test	eax,eax
		jns	@f
		; without the colour spaces of HDR, then
		mov	dword [vk.instance_info+48],2
		vk	vkCreateInstance, addr vk.instance_info, 0, addr vk.instance
		must	'Vulkan: cannot create an instance'
	@@:
		macro load_functions names&
			iterate name, names
				api	vkGetInstanceProcAddr, [vk.instance], addr vk.name_#name
				must_have 'Vulkan 1.4 is not available'
				mov	[vk.name],rax
			end iterate
		end macro
		gfx_api.functions load_functions
		purge load_functions

		mov	rax,[gfx.instance]
		mov	[vk.surface_info+24],rax
		mov	rax,[gfx.hwnd]
		mov	[vk.surface_info+32],rax
		vk	vkCreateWin32SurfaceKHR, [vk.instance], addr vk.surface_info, 0, addr vk.surface
		must	'Vulkan: cannot use the window'

		; adapter: the one asked for, else the first discrete one, else the first
		mov	dword [vk.count],8
		vk	vkEnumeratePhysicalDevices, [vk.instance], addr vk.count, addr vk.devices
		must	'Vulkan: no device'
		xor	ebx,ebx
		or	r12d,-1 		; chosen
		xor	r13d,r13d		; its rank
		xor	r14d,r14d		; its queue family
	.device:
		cmp	ebx,[vk.count]
		jae	.chosen
		mov	esi,[gfx.adapter]
		cmp	esi,-1
		je	@f
		cmp	esi,ebx
		jne	.next
	@@:	lea	rdi,[vk.devices]
		mov	rdi,[rdi+rbx*8]
		vk	vkGetPhysicalDeviceProperties, rdi, addr vk.properties
		cmp	dword [vk.properties],404000h	; 1.4
		jb	.next
		mov	dword [vk.families],16
		vk	vkGetPhysicalDeviceQueueFamilyProperties, rdi, addr vk.families, addr vk.family_properties
		xor	r15d,r15d
	.family:
		cmp	r15d,[vk.families]
		jae	.next
		imul	eax,r15d,24
		lea	rdx,[vk.family_properties]
		test	dword [rdx+rax],1
		jz	.other
		vk	vkGetPhysicalDeviceSurfaceSupportKHR, rdi, r15, [vk.surface], addr vk.result
		cmp	dword [vk.result],0
		jne	.suitable
	.other: inc	r15d
		jmp	.family
	.suitable:
		mov	eax,1
		cmp	dword [vk.properties+16],2	; discrete
		jne	@f
		inc	eax
	@@:	cmp	eax,r13d
		jbe	.next
		mov	r13d,eax
		mov	r12d,ebx
		mov	r14d,r15d
	.next:	inc	ebx
		jmp	.device
	.chosen:
		cmp	r12d,-1
		jne	@f
		fail	'Vulkan 1.4: no suitable device'
	@@:	lea	rdi,[vk.devices]
		mov	rdi,[rdi+r12*8]
		mov	[vk.physical],rdi
		mov	[vk.queue_info+20],r14d
		mov	[vk.pool_info+20],r14d
		mov	[vk.family],r14
		vk	vkGetPhysicalDeviceProperties, rdi, addr vk.properties
		lea	rdx,[vk.title]
		call	gfx.append
		lea	rdx,[vk.properties+20]
		call	gfx.append
		vk	vkGetPhysicalDeviceMemoryProperties, rdi, addr vk.memory_properties
		vk	vkCreateDevice, [vk.physical], addr vk.device_info, 0, addr vk.device
		must	'Vulkan: cannot create the device'
		vk	vkGetDeviceQueue, [vk.device], [vk.family], 0, addr vk.queue
		call	gfx.vk_format

		; records, and the curves of the fonts
		mov	edx,GFX.CHUNKS*GFX.MAX*GFX.SIZE
		mov	r8d,20020h			; storage, device address
		mov	r9d,7
		call	gfx.vk_buffer
		mov	[vk.memory],rax
		mov	[gfx.batch],rax
		mov	rax,[vk.buffer]
		mov	[vk.address_info+16],rax
		vk	vkGetBufferDeviceAddress, [vk.device], addr vk.address_info
		mov	[vk.address],rax
		mov	rsi,[gfx.font_data]
		mov	edx,[rsi+8]
		shl	edx,3
		mov	r8d,20020h
		mov	r9d,7
		call	gfx.vk_buffer
		mov	rdi,rax
		mov	rsi,[gfx.font_data]
		mov	ecx,[rsi+8]
		shl	ecx,1
		mov	eax,[rsi+4]
		add	rsi,rax
		rep	movsd
		mov	rax,[vk.buffer]
		mov	[vk.address_info+16],rax
		vk	vkGetBufferDeviceAddress, [vk.device], addr vk.address_info
		mov	[vk.push+8],rax

		; pipelines: one for each blend mode
		vk	vkCreateDescriptorSetLayout, [vk.device], addr vk.set_info, 0, addr vk.set_layout
		must	'Vulkan: cannot create the descriptor layout'
		vk	vkCreatePipelineLayout, [vk.device], addr vk.layout_info, 0, addr vk.layout
		must	'Vulkan: cannot create the pipeline layout'
		mov	rax,[vk.layout]
		mov	[vk.pipeline_info+104],rax
		mov	dword [vk.color_format],97
		xor	ebx,ebx
	.blend: lea	rsi,[vk.blends]
		mov	eax,ebx
		shl	eax,4
		add	rsi,rax
		call	gfx.vk_pipeline
		inc	ebx
		cmp	ebx,GFX.BLENDS
		jb	.blend

		; commands and synchronization
		xor	ebx,ebx
	.chunk: lea	rsi,[vk.pools+rbx*8]
		vk	vkCreateCommandPool, [vk.device], addr vk.pool_info, 0, rsi
		must	'Vulkan: cannot create a command pool'
		mov	rax,[rsi]
		mov	[vk.commands_info+16],rax
		lea	rsi,[vk.commands+rbx*8]
		vk	vkAllocateCommandBuffers, [vk.device], addr vk.commands_info, rsi
		must	'Vulkan: cannot create a command buffer'
		lea	rsi,[vk.acquired+rbx*8]
		vk	vkCreateSemaphore, [vk.device], addr vk.semaphore_info, 0, rsi
		must	'Vulkan: cannot create a semaphore'
		inc	ebx
		cmp	ebx,GFX.CHUNKS+1		; the last one is for what is done at once
		jb	.chunk
		xor	ebx,ebx
	.image: lea	rsi,[vk.rendered+rbx*8]
		vk	vkCreateSemaphore, [vk.device], addr vk.semaphore_info, 0, rsi
		must	'Vulkan: cannot create a semaphore'
		inc	ebx
		cmp	ebx,16
		jb	.image
		vk	vkCreateSemaphore, [vk.device], addr vk.timeline_info, 0, addr vk.timeline
		must	'Vulkan: cannot create the timeline'
		mov	rax,[vk.timeline]
		mov	[vk.signals+16],rax
		unframe

	; EBX = index, RSI -> its blend factors: pipeline for [vk.color_format]
	gfx.vk_pipeline:
		frame
		mov	eax,[rsi]
		mov	[vk.blend_attachment+4],eax
		mov	eax,[rsi+4]
		mov	[vk.blend_attachment+8],eax
		mov	eax,[rsi+8]
		mov	[vk.blend_attachment+16],eax
		mov	eax,[rsi+12]
		mov	[vk.blend_attachment+20],eax
		lea	rsi,[vk.pipelines+rbx*8]
		vk	vkCreateGraphicsPipelines, [vk.device], 0, 1, addr vk.pipeline_info, 0, rsi
		must	'Vulkan: cannot create a pipeline'
		unframe

	; ECX = allowed types, EDX = wanted properties -> EAX = type, -1 if there is none
	gfx.vk_memory_type:
		xor	eax,eax
		lea	r8,[vk.memory_properties]
	.type:	cmp	eax,[r8]
		jae	.none
		bt	ecx,eax
		jnc	.next
		mov	r9d,[r8+rax*8+4]
		and	r9d,edx
		cmp	r9d,edx
		je	.found
	.next:	inc	eax
		jmp	.type
	.none:	or	eax,-1
	.found: retn

	; RDX = size, R8 = usage, R9 = wanted properties -> RAX = address, [vk.buffer], [vk.allocated]
	gfx.vk_buffer:
		frame
		mov	esi,r9d
		mov	[vk.buffer_info+24],rdx
		mov	[vk.buffer_info+32],r8d
		xor	eax,eax
		test	r8d,20000h
		jz	@f
		lea	rax,[vk.allocate_flags]
	@@:	mov	[vk.allocate_info+8],rax
		vk	vkCreateBuffer, [vk.device], addr vk.buffer_info, 0, addr vk.buffer
		must	'Vulkan: cannot create a buffer'
		vk	vkGetBufferMemoryRequirements, [vk.device], [vk.buffer], addr vk.requirements
		mov	ecx,[vk.requirements+16]
		mov	edx,esi
		call	gfx.vk_memory_type
		test	eax,eax
		jns	@f
		mov	ecx,[vk.requirements+16]
		mov	edx,6				; visible and coherent always exists
		call	gfx.vk_memory_type
	@@:	mov	[vk.allocate_info+24],eax
		mov	rax,[vk.requirements]
		mov	[vk.allocate_info+16],rax
		vk	vkAllocateMemory, [vk.device], addr vk.allocate_info, 0, addr vk.allocated
		must	'Vulkan: out of memory'
		vk	vkBindBufferMemory, [vk.device], [vk.buffer], [vk.allocated], 0
		vk	vkMapMemory, [vk.device], [vk.allocated], 0, -1, 0, addr vk.mapped
		must	'Vulkan: cannot map a buffer'
		mov	rax,[vk.mapped]
		unframe

	; image ECX, RDX = its pixels or 0
	gfx.api_image:
		bigframe 160
		mov	[rbp-8],ecx
		mov	[rbp-16],rdx
		mov	ebx,ecx
		lea	rdx,[gfx.iw]
		mov	eax,[rdx+rbx*4]
		lea	rdx,[gfx.ih]
		mov	edx,[rdx+rbx*4]
		mov	[vk.image_info+28],eax
		mov	[vk.image_info+32],edx
		mov	[vk.copy+60],eax
		mov	[vk.copy+64],edx
		imul	rax,rdx
		shl	rax,3
		mov	[rbp-24],rax
		lea	rsi,[vk.images+rbx*8]
		vk	vkCreateImage, [vk.device], addr vk.image_info, 0, rsi
		must	'Vulkan: cannot create an image'
		vk	vkGetImageMemoryRequirements, [vk.device], [rsi], addr vk.requirements
		mov	ecx,[vk.requirements+16]
		mov	edx,1
		call	gfx.vk_memory_type
		mov	[vk.allocate_info+24],eax
		mov	rax,[vk.requirements]
		mov	[vk.allocate_info+16],rax
		mov	qword [vk.allocate_info+8],0
		vk	vkAllocateMemory, [vk.device], addr vk.allocate_info, 0, addr vk.result
		must	'Vulkan: out of memory'
		mov	ebx,[rbp-8]
		lea	rsi,[vk.images+rbx*8]
		vk	vkBindImageMemory, [vk.device], [rsi], [vk.result], 0
		mov	rax,[rsi]
		mov	[vk.view_info+24],rax
		mov	[vk.barrier_image+64],rax
		mov	[vk.upload_info+24],rax
		mov	dword [vk.view_info+36],97
		lea	rsi,[vk.views+rbx*8]
		vk	vkCreateImageView, [vk.device], addr vk.view_info, 0, rsi
		must	'Vulkan: cannot create a view'

		; its first contents, done at once
		cmp	qword [rbp-16],0
		je	@f
		mov	rdx,[rbp-24]
		mov	r8d,1				; transfer source
		mov	r9d,6
		call	gfx.vk_buffer
		mov	rdi,rax
		mov	rsi,[rbp-16]
		mov	rcx,[rbp-24]
		shr	rcx,3
		rep	movsq
		mov	rax,[vk.buffer]
		mov	[vk.upload_info+16],rax
	@@:	call	gfx.vk_begin_once
		vk	vkCmdPipelineBarrier2, [vk.cb], addr vk.depend_image
		cmp	qword [rbp-16],0
		je	.clear
		vk	vkCmdCopyBufferToImage2, [vk.cb], addr vk.upload_info
		call	gfx.vk_end_once
		vk	vkDestroyBuffer, [vk.device], [vk.buffer], 0
		vk	vkFreeMemory, [vk.device], [vk.allocated], 0
		jmp	.done
	.clear: mov	ebx,[rbp-8]
		lea	rsi,[vk.images+rbx*8]
		vk	vkCmdClearColorImage, [vk.cb], [rsi], 1, addr vk.nothing, 1, addr vk.whole
		call	gfx.vk_end_once
	.done:	unframe

	; commands that are executed, and waited for, right now
	gfx.vk_begin_once:
		frame
		vk	vkResetCommandPool, [vk.device], [vk.pools+8*GFX.CHUNKS], 0
		mov	rax,[vk.commands+8*GFX.CHUNKS]
		mov	[vk.cb],rax
		vk	vkBeginCommandBuffer, [vk.cb], addr vk.begin_info
		unframe

	gfx.vk_end_once:
		frame
		call	gfx.vk_barrier
		xor	ebx,ebx
		mov	ecx,GFX.CHUNKS
		call	gfx.vk_submit
		mov	ecx,GFX.CHUNKS
		call	gfx.vk_wait
		unframe

	; start the commands of this chunk
	gfx.vk_begin:
		frame
		mov	ebx,[vk.chunk]
		lea	rsi,[vk.pools]
		vk	vkResetCommandPool, [vk.device], [rsi+rbx*8], 0
		lea	rsi,[vk.commands]
		mov	rax,[rsi+rbx*8]
		mov	[vk.cb],rax
		vk	vkBeginCommandBuffer, [vk.cb], addr vk.begin_info
		unframe

	; everything before happens before everything after
	gfx.vk_barrier:
		frame
		vk	vkCmdPipelineBarrier2, [vk.cb], addr vk.depend_all
		unframe

	; the runs of this chunk
	gfx.vk_draw:
		bigframe 160
		cmp	dword [gfx.nruns],0
		je	.done
		mov	eax,[vk.chunk]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[vk.address]
		mov	[vk.push],rax
		mov	dword [vk.target],-1
		xor	ebx,ebx
	.run:	mov	esi,ebx
		shl	esi,4
		lea	rax,[gfx.runs]
		add	rsi,rax
		mov	edi,[rsi+4]
		cmp	edi,[vk.target]
		je	.same_target
		cmp	dword [vk.target],-1
		je	@f
		vk	vkCmdEndRendering, [vk.cb]
	@@:	mov	[vk.target],edi
		call	gfx.vk_barrier
		mov	dword [vk.attachment+24],1	; GENERAL
		mov	dword [vk.attachment+44],0	; load
		cmp	edi,GFX.BACK
		jne	@f
		mov	dword [vk.attachment+24],2
		mov	dword [vk.attachment+44],2
	@@:	lea	rax,[vk.views]
		mov	rax,[rax+rdi*8]
		mov	[vk.attachment+16],rax
		lea	rdx,[gfx.iw]
		mov	eax,[rdx+rdi*4]
		lea	rdx,[gfx.ih]
		mov	edx,[rdx+rdi*4]
		mov	[vk.render_info+28],eax
		mov	[vk.render_info+32],edx
		mov	[vk.scissor+8],eax
		mov	[vk.scissor+12],edx
		cvtsi2ss xmm0,eax
		movss	[vk.viewport+8],xmm0
		movss	[vk.push+16],xmm0
		cvtsi2ss xmm0,edx
		movss	[vk.viewport+12],xmm0
		movss	[vk.push+20],xmm0
		vk	vkCmdBeginRendering, [vk.cb], addr vk.render_info
		mov	dword [vk.bound_pipeline],-1
		mov	dword [vk.bound_texture],-1
	.same_target:
		mov	r12d,[rsi+12]
		cmp	edi,GFX.BACK
		jne	@f
		add	r12d,[vk.back_pipeline]
	@@:	cmp	r12d,[vk.bound_pipeline]
		je	.texture
		mov	[vk.bound_pipeline],r12d
		lea	rax,[vk.pipelines]
		mov	r8,[rax+r12*8]
		vk	vkCmdBindPipeline, [vk.cb], 0, r8
		vk	vkCmdSetViewportWithCount, [vk.cb], 1, addr vk.viewport
		vk	vkCmdSetScissorWithCount, [vk.cb], 1, addr vk.scissor
		vk	vkCmdPushConstants, [vk.cb], [vk.layout], 11h, 0, 24, addr vk.push
	.texture:
		mov	eax,[rsi+8]
		cmp	eax,[vk.bound_texture]
		je	.draw
		mov	[vk.bound_texture],eax
		lea	rdx,[vk.views]
		mov	rax,[rdx+rax*8]
		mov	[vk.texture_info+8],rax
		vk	vkCmdPushDescriptorSet, [vk.cb], 0, [vk.layout], 0, 1, addr vk.write
	.draw:	inc	ebx
		mov	eax,[gfx.count]
		cmp	ebx,[gfx.nruns]
		jae	@f
		mov	eax,[rsi+16]
	@@:	sub	eax,[rsi]
		jz	.next
		mov	r12d,eax
		mov	r13d,[rsi]
		vk	vkCmdDraw, [vk.cb], 6, r12, 0, r13
	.next:	cmp	ebx,[gfx.nruns]
		jb	.run
		vk	vkCmdEndRendering, [vk.cb]
	.done:	unframe

	; end the commands and submit them; ECX = whose they are, the timeline tells when they
	; are done. EBX = 1 with the semaphores of the swapchain
	gfx.vk_submit:
		frame
		mov	[rbp-8],ebx
		mov	[rbp-16],ecx
		vk	vkEndCommandBuffer, [vk.cb]
		must	'Vulkan: bad commands'
		mov	rax,[vk.cb]
		mov	[vk.command_info+16],rax
		mov	eax,[rbp-8]
		mov	[vk.submit_info+20],eax 	; waits
		inc	eax
		mov	[vk.submit_info+48],eax 	; signals
		inc	qword [vk.time]
		mov	rax,[vk.time]
		mov	[vk.signals+24],rax
		mov	ecx,[rbp-16]
		lea	rdx,[vk.times]
		mov	[rdx+rcx*8],rax
		vk	vkQueueSubmit2, [vk.queue], 1, addr vk.submit_info, 0
		must	'Vulkan: the device was lost'
		unframe

	gfx.vk_wait:				; for the work of chunk ECX
		lea	rdx,[vk.times]
		mov	rax,[rdx+rcx*8]
	gfx.vk_wait_time:			; until RAX
		frame
		mov	[vk.wait_value],rax
		vk	vkWaitSemaphores, [vk.device], addr vk.wait_info, -1
		must	'Vulkan: the device was lost'
		unframe

	gfx.vk_turn:				; the next chunk, when it is free
		frame
		mov	ecx,[vk.chunk]
		inc	ecx
		and	ecx,GFX.CHUNKS-1
		mov	[vk.chunk],ecx
		call	gfx.vk_wait
		mov	eax,[vk.chunk]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[vk.memory]
		mov	[gfx.batch],rax
		unframe

	gfx.api_submit:
		frame
		call	gfx.vk_begin
		call	gfx.vk_draw
		xor	ebx,ebx
		mov	ecx,[vk.chunk]
		call	gfx.vk_submit
		call	gfx.vk_turn
		unframe

	gfx.api_read:				; ECX = image -> RAX, EDX = pitch
		bigframe 160
		mov	ebx,ecx
		mov	[rbp-8],ecx
		lea	rdx,[gfx.iw]
		mov	esi,[rdx+rbx*4]
		lea	rdx,[gfx.ih]
		mov	edi,[rdx+rbx*4]
		mov	[vk.copy+60],esi
		mov	[vk.copy+64],edi
		mov	eax,esi
		shl	eax,3
		mov	[rbp-16],eax
		imul	rax,rdi
		cmp	rax,[vk.read_size]
		jbe	.fits
		mov	[vk.read_size],rax
		mov	[rbp-24],rax
		cmp	qword [vk.readback],0
		je	@f
		vk	vkDestroyBuffer, [vk.device], [vk.readback], 0
		vk	vkFreeMemory, [vk.device], [vk.readback_memory], 0
	@@:	mov	rdx,[rbp-24]
		mov	r8d,2				; transfer destination
		mov	r9d,14
		call	gfx.vk_buffer
		mov	[vk.read_at],rax
		mov	rax,[vk.buffer]
		mov	[vk.readback],rax
		mov	rax,[vk.allocated]
		mov	[vk.readback_memory],rax
	.fits:	mov	rax,[vk.readback]
		mov	[vk.copy_info+32],rax
		mov	ebx,[rbp-8]
		lea	rdx,[vk.images]
		mov	rax,[rdx+rbx*8]
		mov	[vk.copy_info+16],rax
		call	gfx.vk_begin_once
		call	gfx.vk_barrier
		vk	vkCmdCopyImageToBuffer2, [vk.cb], addr vk.copy_info
		vk	vkCmdPipelineBarrier2, [vk.cb], addr vk.depend_host
		call	gfx.vk_end_once
		mov	rax,[vk.read_at]
		mov	edx,[rbp-16]
		unframe

	; format of the window's images: FP16 scRGB when the display is in HDR mode and the driver
	; offers it, else 8 bits, sRGB-encoded by the shader
	gfx.vk_format:
		frame
		mov	dword [vk.count],32
		vk	vkGetPhysicalDeviceSurfaceFormatsKHR, [vk.physical], [vk.surface], addr vk.count, addr vk.formats
		lea	rdx,[vk.formats]
		xor	ecx,ecx
		mov	byte [gfx.hdr],0
	.deep:	cmp	ecx,[vk.count]
		jae	.plain
		mov	rax,[rdx+rcx*8]
		cmp	rax,qword [vk.scrgb]
		je	.offered
		inc	ecx
		jmp	.deep
	.offered:
		mov	byte [gfx.hdr],1
		cmp	byte [gfx.hdr_out],0
		jne	.picked
	.plain: xor	ecx,ecx
	.format:
		cmp	ecx,[vk.count]
		jae	.first
		mov	rax,[rdx+rcx*8]
		cmp	eax,44
		je	.picked
		cmp	eax,37
		je	.picked
		inc	ecx
		jmp	.format
	.first: mov	rax,[rdx]
	.picked:
		mov	[vk.swapchain_info+36],rax
		unframe

	; swapchain for the present size of the window; gfx.hidden when there is none
	gfx.vk_swapchain:
		bigframe 160
		mov	byte [gfx.resized],0
		vk	vkDeviceWaitIdle, [vk.device]
		vk	vkGetPhysicalDeviceSurfaceCapabilitiesKHR, [vk.physical], [vk.surface], addr vk.capabilities
		must	'Vulkan: no surface capabilities'
		mov	eax,[vk.capabilities+8]
		mov	edx,[vk.capabilities+12]
		cmp	eax,-1
		jne	@f
		mov	eax,[gfx.client]
		mov	edx,[gfx.client+4]
	@@:	mov	byte [gfx.hidden],1
		test	eax,eax
		jz	.done
		test	edx,edx
		jz	.done
		mov	byte [gfx.hidden],0
		mov	[vk.swapchain_info+44],eax
		mov	[vk.swapchain_info+48],edx
		mov	eax,[vk.capabilities]
		inc	eax
		mov	ecx,[vk.capabilities+4]
		test	ecx,ecx
		jz	@f
		cmp	eax,ecx
		jbe	@f
		mov	eax,ecx
	@@:	mov	[vk.swapchain_info+32],eax
		mov	eax,[vk.capabilities+40]
		mov	[vk.swapchain_info+80],eax
		mov	rax,[vk.surface]
		mov	[vk.swapchain_info+24],rax
		call	gfx.vk_format
		; what is drawn into the window: as it is, or encoded, which takes another pipeline
		mov	dword [vk.encode],0
		mov	dword [vk.back_pipeline],0
		mov	eax,[vk.swapchain_info+36]
		cmp	eax,97
		je	.format_done
		mov	byte [gfx.hdr],0
		mov	dword [vk.encode],512
		mov	dword [vk.back_pipeline],GFX.BLENDS
		cmp	eax,[vk.back_format]
		je	.format_done
		mov	[vk.back_format],eax
		mov	[vk.color_format],eax
		mov	ebx,GFX.BLENDS
		lea	rsi,[vk.blends]
		call	gfx.vk_pipeline
	.format_done:
		mov	rax,[vk.swapchain]
		mov	[vk.swapchain_info+96],rax
		vk	vkCreateSwapchainKHR, [vk.device], addr vk.swapchain_info, 0, addr vk.result
		must	'Vulkan: cannot create the swapchain'
		xor	ebx,ebx
	.old:	cmp	ebx,[vk.nviews]
		jae	.replaced
		lea	rsi,[vk.swap_views+rbx*8]
		vk	vkDestroyImageView, [vk.device], [rsi], 0
		inc	ebx
		jmp	.old
	.replaced:
		mov	rbx,[vk.swapchain]
		mov	rax,[vk.result]
		mov	[vk.swapchain],rax
		test	rbx,rbx
		jz	@f
		vk	vkDestroySwapchainKHR, [vk.device], rbx, 0
	@@:	mov	dword [vk.count],16
		vk	vkGetSwapchainImagesKHR, [vk.device], [vk.swapchain], addr vk.count, addr vk.swap_images
		mov	eax,[vk.count]
		mov	[vk.nviews],eax
		mov	eax,[vk.swapchain_info+36]
		mov	[vk.view_info+36],eax
		xor	ebx,ebx
	.view:	lea	rsi,[vk.swap_images+rbx*8]
		mov	rax,[rsi]
		mov	[vk.view_info+24],rax
		lea	rsi,[vk.swap_views+rbx*8]
		vk	vkCreateImageView, [vk.device], addr vk.view_info, 0, rsi
		must	'Vulkan: cannot create a view'
		inc	ebx
		cmp	ebx,[vk.nviews]
		jb	.view
	.done:	unframe

	gfx.api_flip:
		frame
		cmp	byte [gfx.resized],0
		jne	.create
		cmp	qword [vk.swapchain],0
		jne	.acquire
	.create:
		call	gfx.vk_swapchain
	.acquire:
		cmp	byte [gfx.hidden],0
		jne	.hidden
		mov	ecx,[vk.flips]
		lea	rdx,[vk.acquired]
		mov	r9,[rdx+rcx*8]
		mov	[vk.waits+16],r9
		vk	vkAcquireNextImageKHR, [vk.device], [vk.swapchain], -1, r9, 0, addr vk.index
		cmp	eax,-1000001004 		; out of date
		je	.create
		must	'Vulkan: cannot acquire an image'
		mov	eax,[vk.swapchain_info+44]
		mov	edx,[vk.swapchain_info+48]
		mov	ecx,[vk.encode]
		call	gfx.present_record
		mov	ecx,[vk.index]
		lea	rdx,[vk.swap_images]
		mov	rax,[rdx+rcx*8]
		mov	[vk.barrier_swap+64],rax
		lea	rdx,[vk.swap_views]
		mov	rax,[rdx+rcx*8]
		mov	[vk.views+8*GFX.BACK],rax
		lea	rdx,[vk.rendered]
		mov	rax,[rdx+rcx*8]
		mov	[vk.signals+48+16],rax
		mov	[vk.present_wait],rax

		call	gfx.vk_begin
		; undefined -> attachment
		mov	qword [vk.barrier_swap+16],400h
		mov	qword [vk.barrier_swap+24],0
		mov	qword [vk.barrier_swap+32],400h
		mov	qword [vk.barrier_swap+40],100h
		mov	dword [vk.barrier_swap+48],0
		mov	dword [vk.barrier_swap+52],2
		vk	vkCmdPipelineBarrier2, [vk.cb], addr vk.depend_swap
		call	gfx.vk_draw
		; attachment -> present
		mov	qword [vk.barrier_swap+24],100h
		mov	qword [vk.barrier_swap+32],0
		mov	qword [vk.barrier_swap+40],0
		mov	dword [vk.barrier_swap+48],2
		mov	dword [vk.barrier_swap+52],1000001002
		vk	vkCmdPipelineBarrier2, [vk.cb], addr vk.depend_swap
		mov	ebx,1
		mov	ecx,[vk.chunk]
		call	gfx.vk_submit
		vk	vkQueuePresentKHR, [vk.queue], addr vk.present_info
		cmp	eax,-1000001004
		je	@f
		cmp	eax,1000001003			; suboptimal
		je	@f
		must	'Vulkan: cannot present'
		jmp	.turn
	@@:	mov	byte [gfx.resized],1
	.turn:	; no more than two pictures ahead
		mov	ecx,[vk.flips]
		lea	rdx,[vk.flipped]
		mov	r8,[vk.time]
		mov	[rdx+rcx*8],r8
		xor	ecx,1
		mov	[vk.flips],ecx
		mov	rax,[rdx+rcx*8]
		call	gfx.vk_wait_time
		call	gfx.vk_turn
		unframe
	.hidden:
		call	gfx.submit
		api	Sleep, 15
		unframe

	gfx.api_idle:
		frame
		vk	vkDeviceWaitIdle, [vk.device]
		unframe
end macro

macro gfx_api.data
	?CHUNKS = GFX.CHUNKS
	align 8
	vk.app_info:
		dd	0,0
		dq	0,vk.app_name
		dd	1,0
		dq	vk.app_name
		dd	1,404000h
	vk.instance_info:
		dd	1,0
		dq	0
		dd	0,0
		dq	vk.app_info
		dd	0,0
		dq	0
		dd	3,0
		dq	vk.instance_extensions
	vk.instance_extensions:
		dq	vk.ext_surface,vk.ext_win32,vk.ext_colorspace
	vk.surface_info:
		dd	1000009000,0
		dq	0
		dd	0,0
		dq	0,0
	vk.priority dd 1.0,0
	vk.queue_info:
		dd	2,0
		dq	0
		dd	0,0,1,0
		dq	vk.priority
	vk.device_info:
		dd	3,0
		dq	vk.features12
		dd	0,1
		dq	vk.queue_info
		dd	0,0
		dq	0
		dd	1,0
		dq	vk.device_extensions
		dq	0
	vk.device_extensions:
		dq	vk.ext_swapchain
	vk.features12:
		dd	51,0
		dq	vk.features13
		db	164-16 dup 0
		dd	1,1				; timelineSemaphore, bufferDeviceAddress
		db	208-172 dup 0
	vk.features13:
		dd	53,0
		dq	vk.features14
		db	52-16 dup 0
		dd	1				; synchronization2
		db	64-56 dup 0
		dd	1				; dynamicRendering
		db	80-68 dup 0
	vk.features14:
		dd	55,0
		dq	0
		db	76-16 dup 0
		dd	1				; maintenance5
		db	96-80 dup 0
		dd	1,0				; pushDescriptor
	vk.buffer_info:
		dd	12,0
		dq	0
		dd	0,0
		dq	0
		dd	0,0,0,0
		dq	0
	vk.address_info:
		dd	1000244001,0
		dq	0,0
	vk.allocate_flags:
		dd	1000060000,0
		dq	0
		dd	2,0
	vk.allocate_info:
		dd	5,0
		dq	0,0
		dd	0,0
	vk.image_info:
		dd	14,0
		dq	0
		dd	0,1,97				; flags, 2D, RGBA16F
		dd	0,0,1, 1,1,1,0			; extent, mips, layers, samples, optimal
		dd	17h,0,0,0			; attachment, sampled, copied from and to
		dq	0
		dd	0,0
	vk.view_info:
		dd	15,0
		dq	0
		dd	0,0
		dq	0
		dd	1,97, 0,0,0,0, 1,0,1,0,1,0
	vk.push_range:
		dd	11h,0,24
	align 8
	vk.set_binding:
		dd	0,2,1,10h			; sampled image, for the fragment shader
		dq	0
	vk.set_info:
		dd	32,0
		dq	0
		dd	1,1				; push descriptors
		dq	vk.set_binding
	vk.layout_info:
		dd	30,0
		dq	0
		dd	0,1
		dq	vk.set_layout
		dd	1,0
		dq	vk.push_range
	vk.shader_info:
		dd	16,0
		dq	0
		dd	0,0
		dq	vk.shader.size,vk.shader
	vk.stages:
	iterate <bit,entry>, 1,vertex, 10h,fragment
		dd	18,0
		dq	vk.shader_info
		dd	0,bit
		dq	0,vk.entry_#entry,0
	end iterate
	vk.vertex_input:
		dd	19,0
		dq	0
		dd	0,0
		dq	0
		dd	0,0
		dq	0
	vk.assembly:
		dd	20,0
		dq	0
		dd	0,3,0,0
	vk.viewport_state:
		dd	22,0
		dq	0
		dd	0,0
		dq	0
		dd	0,0
		dq	0
	vk.rasterization:
		dd	23,0
		dq	0
		dd	0,0,0,0,0,0,0,0,0,0
		dd	1.0,0
	vk.multisample:
		dd	24,0
		dq	0
		dd	0,1,0,0
		dq	0
		dd	0,0
	vk.blend_attachment:
		dd	1, 1,7,0, 1,7,0, 15
	vk.blend_state:
		dd	26,0
		dq	0
		dd	0,0,0,1
		dq	vk.blend_attachment
		dd	0,0,0,0
	vk.dynamic_states:
		dd	1000267003,1000267004
	vk.dynamic:
		dd	27,0
		dq	0
		dd	0,2
		dq	vk.dynamic_states
	vk.color_format dd 97,0
	vk.rendering_info:
		dd	1000044002,0
		dq	0
		dd	0,1
		dq	vk.color_format
		dd	0,0
	vk.pipeline_info:
		dd	28,0
		dq	vk.rendering_info
		dd	0,2
		dq	vk.stages,vk.vertex_input,vk.assembly,0,vk.viewport_state
		dq	vk.rasterization,vk.multisample,0,vk.blend_state,vk.dynamic
		dq	0,0
		dd	0,0
		dq	0
		dd	-1,0
	vk.pool_info:
		dd	39,0
		dq	0
		dd	1,0
	vk.commands_info:
		dd	40,0
		dq	0,0
		dd	0,1
	vk.semaphore_info:
		dd	9,0
		dq	0
		dd	0,0
	vk.timeline_type:
		dd	1000207002,0
		dq	0
		dd	1,0
		dq	0
	vk.timeline_info:
		dd	9,0
		dq	vk.timeline_type
		dd	0,0
	vk.begin_info:
		dd	42,0
		dq	0
		dd	1,0
		dq	0
	vk.barrier_all:
		dd	1000314000,0
		dq	0
		dq	10000h,10000h,10000h,18000h	; all commands, memory writes -> all
	vk.depend_all:
		dd	1000314003,0
		dq	0
		dd	0,1
		dq	vk.barrier_all
		dd	0,0
		dq	0
		dd	0,0
		dq	0
	vk.barrier_image:			; a new one
		dd	1000314002,0
		dq	0
		dq	0,0,10000h,18000h
		dd	0,1,-1,-1
		dq	0
		dd	1,0,1,0,1,0
	vk.depend_image:
		dd	1000314003,0
		dq	0
		dd	0,0
		dq	0
		dd	0,0
		dq	0
		dd	1,0
		dq	vk.barrier_image
	vk.barrier_swap:
		dd	1000314002,0
		dq	0
		dq	0,0,0,0
		dd	0,0,-1,-1
		dq	0
		dd	1,0,1,0,1,0
	vk.depend_swap:
		dd	1000314003,0
		dq	0
		dd	0,0
		dq	0
		dd	0,0
		dq	0
		dd	1,0
		dq	vk.barrier_swap
	vk.barrier_host:			; transfer writes -> host reads
		dd	1000314000,0
		dq	0
		dq	1000h,1000h,4000h,2000h
	vk.depend_host:
		dd	1000314003,0
		dq	0
		dd	0,1
		dq	vk.barrier_host
		dd	0,0
		dq	0
		dd	0,0
		dq	0
	vk.attachment:
		dd	1000044001,0
		dq	0,0
		dd	1,0
		dq	0
		dd	0,0,0				; load, store
		dd	0,0,0,0
		dd	0
	vk.render_info:
		dd	1000044000,0
		dq	0
		dd	0, 0,0,0,0, 1,0,1
		dq	vk.attachment,0,0
	vk.viewport:
		dd	0,0,0,0,0,1.0
	vk.scissor:
		dd	0,0,0,0
	vk.push:				; records, curves, size of the target
		dq	0,0,0
	vk.copy:
		dd	1000337009,0
		dq	0,0
		dd	0,0, 1,0,0,1, 0,0,0, 0,0,1
	vk.copy_info:
		dd	1000337003,0
		dq	0,0
		dd	1,0
		dq	0
		dd	1,0
		dq	vk.copy
	vk.upload_info:
		dd	1000337002,0
		dq	0,0,0
		dd	1,1
		dq	vk.copy
	vk.whole:
		dd	1,0,1,0,1,0
	vk.nothing:
		dd	0,0,0,0
	vk.texture_info:
		dq	0,0
		dd	1,0
	vk.write:
		dd	35,0
		dq	0,0
		dd	0,0,1,2
		dq	vk.texture_info,0,0
	; source and destination factor, the same for alpha: alpha, add, multiply, screen, erase
	vk.blends:
		dd	1,7,1,7
		dd	1,1,0,1
		dd	4,7,0,1
		dd	1,3,1,7
		dd	0,7,0,7
	vk.scrgb:
		dd	97,1000104002
	vk.command_info:
		dd	1000314006,0
		dq	0,0
		dd	0,0
	vk.waits:
		dd	1000314005,0
		dq	0,0,0,400h
		dd	0,0
	vk.signals:
		dd	1000314005,0
		dq	0,0,0,10000h
		dd	0,0
		dd	1000314005,0
		dq	0,0,0,10000h
		dd	0,0
	vk.submit_info:
		dd	1000314004,0
		dq	0
		dd	0,0
		dq	vk.waits
		dd	1,0
		dq	vk.command_info
		dd	0,0
		dq	vk.signals
	vk.wait_info:
		dd	1000207004,0
		dq	0
		dd	0,1
		dq	vk.timeline,vk.wait_value
	vk.swapchain_info:
		dd	1000001000,0
		dq	0
		dd	0,0
		dq	0
		dd	0,0,0, 0,0, 1,10h,0,0,0 	; count, format, space, extent, layers, attachment
		dq	0
		dd	1,1,2,1 			; transform, opaque, FIFO, clipped
		dq	0
	vk.present_info:
		dd	1000001001,0
		dq	0
		dd	1,0
		dq	vk.present_wait
		dd	1,0
		dq	vk.swapchain,vk.index,0
	vk.app_name db 'gBASIC',0
	vk.title db 'Vulkan 1.4, ',0
	vk.ext_surface db 'VK_KHR_surface',0
	vk.ext_win32 db 'VK_KHR_win32_surface',0
	vk.ext_colorspace db 'VK_EXT_swapchain_colorspace',0
	vk.ext_swapchain db 'VK_KHR_swapchain',0
	vk.entry_vertex db 'vertexMain',0
	vk.entry_fragment db 'fragmentMain',0
	vk.name_vkCreateInstance db 'vkCreateInstance',0
	macro name_functions names&
		iterate name, names
			vk.name_#name db `name,0
		end iterate
	end macro
	gfx_api.functions name_functions
	purge name_functions
	align 4
	vk.shader: file 'gfx/shaders/prim.vk.spv'
	vk.shader.size = $ - vk.shader
	align 8
	vk.vkCreateInstance: rq 1
	macro slot_functions names&
		iterate name, names
			vk.name: rq 1
		end iterate
	end macro
	gfx_api.functions slot_functions
	purge slot_functions
	iterate name, instance,surface,physical,device,queue,family,buffer,allocated,memory,mapped,address,readback,readback_memory,	\
			read_at,read_size,set_layout,layout,cb,timeline,time,wait_value,present_wait,swapchain,result
		vk.name: rq 1
	end iterate
	vk.devices: rq 8
	vk.pipelines: rq GFX.BLENDS+1
	vk.pools: rq CHUNKS+1
	vk.commands: rq CHUNKS+1
	vk.acquired: rq CHUNKS+1
	vk.times: rq CHUNKS+1
	vk.flipped: rq 2
	vk.images: rq GFX.IMAGES
	vk.views: rq GFX.IMAGES
	vk.swap_images: rq 16
	vk.swap_views: rq 16
	vk.rendered: rq 16
	vk.formats: rq 32
	vk.requirements: rq 3
	vk.capabilities: rd 14
	vk.families: rd 1
	vk.family_properties: rd 16*6
	vk.count: rd 1
	vk.index: rd 1
	iterate name, chunk,flips,target,bound_pipeline,bound_texture,back_pipeline,back_format,encode,nviews
		vk.name: rd 1
	end iterate
	align 8
	vk.properties: rb 824
	vk.memory_properties: rb 520
end macro

end namespace
end namespace

include 'window.g'
