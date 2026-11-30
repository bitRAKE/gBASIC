; vulkan.g -- graphics back-end: Vulkan 1.4
;	dynamic rendering, synchronization2, timeline semaphore, buffer addresses in push
;	constants (no descriptor sets), shader code given with the pipeline (maintenance5)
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
		vkGetPhysicalDeviceSurfaceFormatsKHR,vkGetDeviceQueue,vkCreateBuffer,vkGetBufferMemoryRequirements,vkAllocateMemory,			\
		vkBindBufferMemory,vkMapMemory,vkGetBufferDeviceAddress,vkCreateImage,vkGetImageMemoryRequirements,vkBindImageMemory,			\
		vkCreateImageView,vkCreatePipelineLayout,vkCreateGraphicsPipelines,vkCreateCommandPool,vkAllocateCommandBuffers,vkResetCommandPool,	\
		vkBeginCommandBuffer,vkEndCommandBuffer,vkCmdPipelineBarrier2,vkCmdBeginRendering,vkCmdEndRendering,vkCmdBindPipeline,			\
		vkCmdSetViewportWithCount,vkCmdSetScissorWithCount,vkCmdPushConstants,vkCmdDraw,vkCmdBlitImage2,vkCmdCopyImageToBuffer2,		\
		vkQueueSubmit2,vkQueuePresentKHR,vkCreateSemaphore,vkWaitSemaphores,vkCreateSwapchainKHR,vkDestroySwapchainKHR,			\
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
		must	'Vulkan: cannot create an instance'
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

		; records and readback
		lea	rcx,[vk.records]
		mov	edx,GFX.FRAMES*GFX.MAX*GFX.SIZE
		mov	r8d,20020h			; storage, device address
		mov	r9d,7
		call	gfx.vk_buffer
		mov	[vk.memory],rax
		mov	[gfx.batch],rax
		mov	rax,[vk.records]
		mov	[vk.address_info+16],rax
		vk	vkGetBufferDeviceAddress, [vk.device], addr vk.address_info
		mov	[vk.address],rax
		lea	rcx,[vk.readback]
		mov	edx,dword [gfx.w]
		imul	edx,dword [gfx.h]
		shl	edx,2
		mov	r8d,2				; transfer destination
		mov	r9d,14
		call	gfx.vk_buffer
		mov	[vk.pixels],rax

		; canvas
		mov	eax,dword [gfx.w]
		mov	edx,dword [gfx.h]
		iterate place, image_info+28,render_info+28,copy+60,scissor+8,blit+44
			mov	[vk.place],eax
			mov	[vk.place+4],edx
		end iterate
		mov	rax,qword [gfx.fsize]
		mov	[vk.viewport+8],rax
		mov	[vk.push+8],rax
		vk	vkCreateImage, [vk.device], addr vk.image_info, 0, addr vk.canvas
		must	'Vulkan: cannot create the canvas'
		vk	vkGetImageMemoryRequirements, [vk.device], [vk.canvas], addr vk.requirements
		mov	ecx,[vk.requirements+16]
		mov	edx,1
		call	gfx.vk_memory_type
		mov	[vk.allocate_info+24],eax
		mov	rax,[vk.requirements]
		mov	[vk.allocate_info+16],rax
		mov	qword [vk.allocate_info+8],0
		vk	vkAllocateMemory, [vk.device], addr vk.allocate_info, 0, addr vk.result
		must	'Vulkan: out of memory'
		vk	vkBindImageMemory, [vk.device], [vk.canvas], [vk.result], 0
		mov	rax,[vk.canvas]
		mov	[vk.view_info+24],rax
		mov	[vk.barrier_canvas+64],rax
		mov	[vk.blit_info+16],rax
		mov	[vk.copy_info+16],rax
		vk	vkCreateImageView, [vk.device], addr vk.view_info, 0, addr vk.attachment+16
		must	'Vulkan: cannot create the view'
		mov	rax,[vk.readback]
		mov	[vk.copy_info+32],rax

		; pipeline
		vk	vkCreatePipelineLayout, [vk.device], addr vk.layout_info, 0, addr vk.layout
		must	'Vulkan: cannot create the pipeline layout'
		mov	rax,[vk.layout]
		mov	[vk.pipeline_info+104],rax
		vk	vkCreateGraphicsPipelines, [vk.device], 0, 1, addr vk.pipeline_info, 0, addr vk.pipeline
		must	'Vulkan: cannot create the pipeline'

		; commands and synchronization, per frame
		xor	ebx,ebx
	.frame: lea	rsi,[vk.pools+rbx*8]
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
		cmp	ebx,GFX.FRAMES
		jb	.frame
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

	; RCX -> handle, RDX = size, R8 = usage, R9 = wanted properties -> RAX = its memory
	gfx.vk_buffer:
		frame
		mov	rbx,rcx
		mov	esi,r9d
		mov	[vk.buffer_info+24],rdx
		mov	[vk.buffer_info+32],r8d
		xor	eax,eax
		test	r8d,20000h
		jz	@f
		lea	rax,[vk.allocate_flags]
	@@:	mov	[vk.allocate_info+8],rax
		vk	vkCreateBuffer, [vk.device], addr vk.buffer_info, 0, rbx
		must	'Vulkan: cannot create a buffer'
		vk	vkGetBufferMemoryRequirements, [vk.device], [rbx], addr vk.requirements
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
		vk	vkAllocateMemory, [vk.device], addr vk.allocate_info, 0, addr vk.result
		must	'Vulkan: out of memory'
		vk	vkBindBufferMemory, [vk.device], [rbx], [vk.result], 0
		vk	vkMapMemory, [vk.device], [vk.result], 0, -1, 0, addr vk.mapped
		must	'Vulkan: cannot map a buffer'
		mov	rax,[vk.mapped]
		unframe

	; start the commands of this frame
	gfx.vk_begin:
		frame
		mov	ebx,[vk.frame]
		lea	rsi,[vk.pools]
		vk	vkResetCommandPool, [vk.device], [rsi+rbx*8], 0
		lea	rsi,[vk.commands]
		mov	rax,[rsi+rbx*8]
		mov	[vk.cb],rax
		vk	vkBeginCommandBuffer, [vk.cb], addr vk.begin_info
		unframe

	; everything before on the canvas happens before everything after
	gfx.vk_canvas_barrier:
		frame
		vk	vkCmdPipelineBarrier2, [vk.cb], addr vk.depend_canvas
		mov	dword [vk.barrier_canvas+48],1	; stays in GENERAL
		unframe

	gfx.vk_draw:
		frame
		cmp	dword [gfx.count],0
		je	.done
		call	gfx.vk_canvas_barrier
		vk	vkCmdBeginRendering, [vk.cb], addr vk.render_info
		vk	vkCmdBindPipeline, [vk.cb], 0, [vk.pipeline]
		vk	vkCmdSetViewportWithCount, [vk.cb], 1, addr vk.viewport
		vk	vkCmdSetScissorWithCount, [vk.cb], 1, addr vk.scissor
		mov	eax,[vk.frame]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[vk.address]
		mov	[vk.push],rax
		vk	vkCmdPushConstants, [vk.cb], [vk.layout], 11h, 0, 16, addr vk.push
		mov	r8d,[gfx.count]
		vk	vkCmdDraw, [vk.cb], 6, r8, 0, 0
		vk	vkCmdEndRendering, [vk.cb]
	.done:	unframe

	; end the commands and submit them; the timeline tells when they are done
	; EBX = 1 with the semaphores of the swapchain
	gfx.vk_submit:
		frame
		mov	[rbp-8],ebx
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
		mov	ecx,[vk.frame]
		lea	rdx,[vk.times]
		mov	[rdx+rcx*8],rax
		vk	vkQueueSubmit2, [vk.queue], 1, addr vk.submit_info, 0
		must	'Vulkan: the device was lost'
		unframe

	gfx.vk_wait:				; for the work of this frame
		frame
		mov	ecx,[vk.frame]
		lea	rdx,[vk.times]
		mov	rax,[rdx+rcx*8]
		mov	[vk.wait_value],rax
		vk	vkWaitSemaphores, [vk.device], addr vk.wait_info, -1
		must	'Vulkan: the device was lost'
		unframe

	gfx.api_flush:
		frame
		call	gfx.vk_begin
		call	gfx.vk_draw
		xor	ebx,ebx
		call	gfx.vk_submit
		call	gfx.vk_wait
		mov	byte [gfx.dirty],1
		unframe

	gfx.api_read:
		frame
		mov	[rbp-8],ecx
		mov	[rbp-16],edx
		cmp	byte [gfx.dirty],0
		je	.have
		mov	byte [gfx.dirty],0
		call	gfx.vk_begin
		call	gfx.vk_canvas_barrier
		vk	vkCmdCopyImageToBuffer2, [vk.cb], addr vk.copy_info
		vk	vkCmdPipelineBarrier2, [vk.cb], addr vk.depend_host
		xor	ebx,ebx
		call	gfx.vk_submit
		call	gfx.vk_wait
	.have:	mov	eax,[rbp-16]
		imul	eax,dword [gfx.w]
		mov	ecx,[rbp-8]
		add	eax,ecx
		mov	rdx,[vk.pixels]
		mov	eax,[rdx+rax*4]
		unframe

	; swapchain for the present size of the window; gfx.hidden when there is none
	gfx.vk_swapchain:
		frame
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
		mov	[vk.blit+84],eax
		mov	[vk.blit+88],edx
		xor	ecx,ecx 			; nearest, unless it has to be scaled
		cmp	eax,dword [gfx.w]
		setne	cl
		cmp	edx,dword [gfx.h]
		setne	dl
		or	cl,dl
		mov	[vk.blit_info+56],ecx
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
		; format: BGRA8 or RGBA8 without conversion, else whatever comes first
		mov	dword [vk.count],32
		vk	vkGetPhysicalDeviceSurfaceFormatsKHR, [vk.physical], [vk.surface], addr vk.count, addr vk.formats
		lea	rdx,[vk.formats]
		xor	ecx,ecx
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
		mov	rax,[vk.swapchain]
		mov	[vk.swapchain_info+96],rax
		vk	vkCreateSwapchainKHR, [vk.device], addr vk.swapchain_info, 0, addr vk.result
		must	'Vulkan: cannot create the swapchain'
		mov	rbx,[vk.swapchain]
		mov	rax,[vk.result]
		mov	[vk.swapchain],rax
		test	rbx,rbx
		jz	@f
		vk	vkDestroySwapchainKHR, [vk.device], rbx, 0
	@@:	mov	dword [vk.count],16
		vk	vkGetSwapchainImagesKHR, [vk.device], [vk.swapchain], addr vk.count, addr vk.images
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
		mov	ecx,[vk.frame]
		lea	rdx,[vk.acquired]
		mov	r9,[rdx+rcx*8]
		mov	[vk.waits+16],r9
		vk	vkAcquireNextImageKHR, [vk.device], [vk.swapchain], -1, r9, 0, addr vk.index
		cmp	eax,-1000001004 		; out of date
		je	.create
		must	'Vulkan: cannot acquire an image'
		mov	ecx,[vk.index]
		lea	rdx,[vk.images]
		mov	rax,[rdx+rcx*8]
		mov	[vk.barrier_swap+64],rax
		mov	[vk.blit_info+32],rax
		lea	rdx,[vk.rendered]
		mov	rax,[rdx+rcx*8]
		mov	[vk.signals+48+16],rax
		mov	[vk.present_wait],rax

		call	gfx.vk_begin
		call	gfx.vk_draw
		call	gfx.vk_canvas_barrier
		; undefined -> transfer destination
		mov	qword [vk.barrier_swap+16],1000h
		mov	qword [vk.barrier_swap+24],0
		mov	qword [vk.barrier_swap+32],1000h
		mov	qword [vk.barrier_swap+40],1000h
		mov	dword [vk.barrier_swap+48],0
		mov	dword [vk.barrier_swap+52],7
		vk	vkCmdPipelineBarrier2, [vk.cb], addr vk.depend_swap
		vk	vkCmdBlitImage2, [vk.cb], addr vk.blit_info
		; transfer destination -> present
		mov	qword [vk.barrier_swap+24],1000h
		mov	qword [vk.barrier_swap+32],0
		mov	qword [vk.barrier_swap+40],0
		mov	dword [vk.barrier_swap+48],7
		mov	dword [vk.barrier_swap+52],1000001002
		vk	vkCmdPipelineBarrier2, [vk.cb], addr vk.depend_swap
		mov	ebx,1
		call	gfx.vk_submit
		vk	vkQueuePresentKHR, [vk.queue], addr vk.present_info
		cmp	eax,-1000001004
		je	@f
		cmp	eax,1000001003			; suboptimal
		je	@f
		must	'Vulkan: cannot present'
		jmp	.turn
	@@:	mov	byte [gfx.resized],1
	.turn:	xor	dword [vk.frame],1
		call	gfx.vk_wait
		mov	eax,[vk.frame]
		imul	eax,eax,GFX.MAX*GFX.SIZE
		add	rax,[vk.memory]
		mov	[gfx.batch],rax
		unframe
	.hidden:
		cmp	dword [gfx.count],0
		je	@f
		call	gfx.api_flush
	@@:	api	Sleep, 15
		unframe

	gfx.api_idle:
		frame
		vk	vkDeviceWaitIdle, [vk.device]
		unframe
end macro

macro gfx_api.data
	?FRAMES = GFX.FRAMES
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
		dd	2,0
		dq	vk.instance_extensions
	vk.instance_extensions:
		dq	vk.ext_surface,vk.ext_win32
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
		db	104-80 dup 0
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
		dd	0,1,37				; flags, 2D, RGBA8
		dd	0,0,1, 1,1,1,0			; extent, mips, layers, samples, optimal
		dd	11h,0,0,0			; color attachment, transfer source
		dq	0
		dd	0,0
	vk.view_info:
		dd	15,0
		dq	0
		dd	0,0
		dq	0
		dd	1,37, 0,0,0,0, 1,0,1,0,1,0
	vk.push_range:
		dd	11h,0,16
	align 8
	vk.layout_info:
		dd	30,0
		dq	0
		dd	0,0
		dq	0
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
		dd	1, 6,7,0, 1,7,0, 15		; source alpha, its complement; one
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
	vk.color_format dd 37,0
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
	vk.barrier_canvas:
		dd	1000314002,0
		dq	0
		dq	10000h,10000h,10000h,18000h	; all commands, memory writes -> all
		dd	0,1,-1,-1
		dq	0
		dd	1,0,1,0,1,0
	vk.depend_canvas:
		dd	1000314003,0
		dq	0
		dd	0,0
		dq	0
		dd	0,0
		dq	0
		dd	1,0
		dq	vk.barrier_canvas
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
	vk.push:
		dq	0,0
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
	vk.blit:
		dd	1000337008,0
		dq	0
		dd	1,0,0,1, 0,0,0, 0,0,1
		dd	1,0,0,1, 0,0,0, 0,0,1
	vk.blit_info:
		dd	1000337004,0
		dq	0,0
		dd	1,0
		dq	0
		dd	7,1
		dq	vk.blit
		dd	0,0
	vk.command_info:
		dd	1000314006,0
		dq	0,0
		dd	0,0
	vk.waits:
		dd	1000314005,0
		dq	0,0,0,1000h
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
		dd	0,0,0, 0,0, 1,2,0,0,0		; count, format, space, extent, layers, transfer dst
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
	vk.instance: rq 1
	vk.surface: rq 1
	vk.physical: rq 1
	vk.device: rq 1
	vk.queue: rq 1
	vk.family: rq 1
	vk.devices: rq 8
	vk.records: rq 1
	vk.readback: rq 1
	vk.memory: rq 1
	vk.pixels: rq 1
	vk.mapped: rq 1
	vk.address: rq 1
	vk.canvas: rq 1
	vk.layout: rq 1
	vk.pipeline: rq 1
	vk.cb: rq 1
	vk.pools: rq FRAMES
	vk.commands: rq FRAMES
	vk.acquired: rq FRAMES
	vk.times: rq FRAMES
	vk.timeline: rq 1
	vk.time: rq 1
	vk.wait_value: rq 1
	vk.present_wait: rq 1
	vk.swapchain: rq 1
	vk.result: rq 1
	vk.images: rq 16
	vk.rendered: rq 16
	vk.formats: rq 32
	vk.requirements: rq 3
	vk.capabilities: rd 14
	vk.families: rd 1
	vk.family_properties: rd 16*6
	vk.count: rd 1
	vk.index: rd 1
	vk.frame: rd 1
	align 8
	vk.properties: rb 824
	vk.memory_properties: rb 520
end macro

end namespace
end namespace

include 'window.g'
