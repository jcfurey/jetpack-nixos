// GPU-only, offscreen Vulkan graphics test. No display or swapchain required.
#include <vulkan/vulkan.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { SIZE = 64, BYTES = SIZE * SIZE * 4 };
#define CHECK(call) do { VkResult r = (call); if (r != VK_SUCCESS) { \
    fprintf(stderr, "%s failed: %d\n", #call, r); return 1; } } while (0)
#define REQUIRE(cond, msg) do { if (!(cond)) { fprintf(stderr, "%s\n", msg); return 1; } } while (0)

static uint32_t memory_type(VkPhysicalDeviceMemoryProperties *mem, uint32_t bits,
                            VkMemoryPropertyFlags wanted) {
    for (uint32_t i = 0; i < mem->memoryTypeCount; ++i)
        if ((bits & (1u << i)) && (mem->memoryTypes[i].propertyFlags & wanted) == wanted)
            return i;
    return UINT32_MAX;
}

static VkResult shader(VkDevice device, const char *path, VkShaderModule *out) {
    FILE *file = fopen(path, "rb");
    if (!file) return VK_ERROR_INITIALIZATION_FAILED;
    if (fseek(file, 0, SEEK_END) != 0) { fclose(file); return VK_ERROR_INITIALIZATION_FAILED; }
    long bytes = ftell(file);
    if (bytes <= 0 || bytes % 4 || fseek(file, 0, SEEK_SET) != 0) {
        fclose(file); return VK_ERROR_INITIALIZATION_FAILED;
    }
    uint32_t *code = malloc((size_t)bytes);
    if (!code) { fclose(file); return VK_ERROR_OUT_OF_HOST_MEMORY; }
    if (fread(code, 1, (size_t)bytes, file) != (size_t)bytes) {
        free(code); fclose(file); return VK_ERROR_INITIALIZATION_FAILED;
    }
    fclose(file);
    VkShaderModuleCreateInfo ci = { .sType=VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
        .codeSize=(size_t)bytes, .pCode=code };
    VkResult r = vkCreateShaderModule(device, &ci, NULL, out);
    free(code);
    return r;
}

int main(int argc, char **argv) {
    REQUIRE(argc == 3, "Usage: vk_render_check VERT.spv FRAG.spv");
    VkApplicationInfo app = { .sType=VK_STRUCTURE_TYPE_APPLICATION_INFO,
        .pApplicationName="nano-vulkan-render-check", .apiVersion=VK_API_VERSION_1_1 };
    VkInstanceCreateInfo ici = { .sType=VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo=&app };
    VkInstance instance;
    CHECK(vkCreateInstance(&ici,NULL,&instance));
    uint32_t count=0;
    CHECK(vkEnumeratePhysicalDevices(instance,&count,NULL));
    REQUIRE(count>0 && count<128,"No reasonable physical-device count");
    VkPhysicalDevice *phys=calloc(count,sizeof(*phys));
    REQUIRE(phys,"Out of memory");
    CHECK(vkEnumeratePhysicalDevices(instance,&count,phys));
    VkPhysicalDevice gpu=VK_NULL_HANDLE;
    VkPhysicalDeviceProperties props;
    for(uint32_t i=0;i<count;i++){
        vkGetPhysicalDeviceProperties(phys[i],&props);
        if(props.vendorID==0x10de && props.deviceType==VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU){
            gpu=phys[i]; break;
        }
    }
    free(phys);
    REQUIRE(gpu!=VK_NULL_HANDLE,"No NVIDIA integrated GPU");
    printf("VK_RENDER_GPU=%s api=%u.%u.%u\n",props.deviceName,
        VK_VERSION_MAJOR(props.apiVersion),VK_VERSION_MINOR(props.apiVersion),VK_VERSION_PATCH(props.apiVersion));
    uint32_t families=0;
    vkGetPhysicalDeviceQueueFamilyProperties(gpu,&families,NULL);
    REQUIRE(families>0 && families<128,"No graphics queue families");
    VkQueueFamilyProperties *queues=calloc(families,sizeof(*queues));
    REQUIRE(queues,"Out of memory");
    vkGetPhysicalDeviceQueueFamilyProperties(gpu,&families,queues);
    uint32_t family=UINT32_MAX;
    for(uint32_t i=0;i<families;i++) if(queues[i].queueCount && (queues[i].queueFlags&VK_QUEUE_GRAPHICS_BIT)){family=i;break;}
    free(queues);
    REQUIRE(family!=UINT32_MAX,"No graphics queue");
    float priority=1.0f;
    VkDeviceQueueCreateInfo qci={.sType=VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
        .queueFamilyIndex=family,.queueCount=1,.pQueuePriorities=&priority};
    VkDeviceCreateInfo dci={.sType=VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
        .queueCreateInfoCount=1,.pQueueCreateInfos=&qci};
    VkDevice device;
    CHECK(vkCreateDevice(gpu,&dci,NULL,&device));
    VkQueue queue; vkGetDeviceQueue(device,family,0,&queue);
    VkPhysicalDeviceMemoryProperties mem; vkGetPhysicalDeviceMemoryProperties(gpu,&mem);
    VkFormatProperties fmt; vkGetPhysicalDeviceFormatProperties(gpu,VK_FORMAT_R8G8B8A8_UNORM,&fmt);
    REQUIRE(fmt.optimalTilingFeatures & VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT,"RGBA8 not renderable");

    VkImageCreateInfo imci={.sType=VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .imageType=VK_IMAGE_TYPE_2D,.format=VK_FORMAT_R8G8B8A8_UNORM,
        .extent={SIZE,SIZE,1},.mipLevels=1,.arrayLayers=1,.samples=VK_SAMPLE_COUNT_1_BIT,
        .tiling=VK_IMAGE_TILING_OPTIMAL,.usage=VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
        .sharingMode=VK_SHARING_MODE_EXCLUSIVE,.initialLayout=VK_IMAGE_LAYOUT_UNDEFINED};
    VkImage image; CHECK(vkCreateImage(device,&imci,NULL,&image));
    VkMemoryRequirements req; vkGetImageMemoryRequirements(device,image,&req);
    uint32_t type=memory_type(&mem,req.memoryTypeBits,VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    REQUIRE(type!=UINT32_MAX,"No device-local image memory");
    VkMemoryAllocateInfo mai={.sType=VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
        .allocationSize=req.size,.memoryTypeIndex=type};
    VkDeviceMemory image_mem; CHECK(vkAllocateMemory(device,&mai,NULL,&image_mem));
    CHECK(vkBindImageMemory(device,image,image_mem,0));
    VkImageViewCreateInfo ivci={.sType=VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
        .image=image,.viewType=VK_IMAGE_VIEW_TYPE_2D,.format=VK_FORMAT_R8G8B8A8_UNORM,
        .subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1}};
    VkImageView view; CHECK(vkCreateImageView(device,&ivci,NULL,&view));

    VkBufferCreateInfo bci={.sType=VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
        .size=BYTES,.usage=VK_BUFFER_USAGE_TRANSFER_DST_BIT,.sharingMode=VK_SHARING_MODE_EXCLUSIVE};
    VkBuffer buffer; CHECK(vkCreateBuffer(device,&bci,NULL,&buffer));
    vkGetBufferMemoryRequirements(device,buffer,&req);
    type=memory_type(&mem,req.memoryTypeBits,VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    REQUIRE(type!=UINT32_MAX,"No host-coherent readback memory");
    mai.allocationSize=req.size; mai.memoryTypeIndex=type;
    VkDeviceMemory buffer_mem; CHECK(vkAllocateMemory(device,&mai,NULL,&buffer_mem));
    CHECK(vkBindBufferMemory(device,buffer,buffer_mem,0));

    VkAttachmentDescription attachment={.format=VK_FORMAT_R8G8B8A8_UNORM,.samples=VK_SAMPLE_COUNT_1_BIT,
        .loadOp=VK_ATTACHMENT_LOAD_OP_CLEAR,.storeOp=VK_ATTACHMENT_STORE_OP_STORE,
        .stencilLoadOp=VK_ATTACHMENT_LOAD_OP_DONT_CARE,.stencilStoreOp=VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .initialLayout=VK_IMAGE_LAYOUT_UNDEFINED,.finalLayout=VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL};
    VkAttachmentReference color={.attachment=0,.layout=VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
    VkSubpassDescription subpass={.pipelineBindPoint=VK_PIPELINE_BIND_POINT_GRAPHICS,
        .colorAttachmentCount=1,.pColorAttachments=&color};
    VkSubpassDependency deps[2]={
        {.srcSubpass=VK_SUBPASS_EXTERNAL,.dstSubpass=0,.srcStageMask=VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
         .dstStageMask=VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,.dstAccessMask=VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT},
        {.srcSubpass=0,.dstSubpass=VK_SUBPASS_EXTERNAL,.srcStageMask=VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
         .dstStageMask=VK_PIPELINE_STAGE_TRANSFER_BIT,.srcAccessMask=VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
         .dstAccessMask=VK_ACCESS_TRANSFER_READ_BIT}};
    VkRenderPassCreateInfo rpci={.sType=VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
        .attachmentCount=1,.pAttachments=&attachment,.subpassCount=1,.pSubpasses=&subpass,
        .dependencyCount=2,.pDependencies=deps};
    VkRenderPass renderpass; CHECK(vkCreateRenderPass(device,&rpci,NULL,&renderpass));
    VkFramebufferCreateInfo fbci={.sType=VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
        .renderPass=renderpass,.attachmentCount=1,.pAttachments=&view,.width=SIZE,.height=SIZE,.layers=1};
    VkFramebuffer framebuffer; CHECK(vkCreateFramebuffer(device,&fbci,NULL,&framebuffer));

    VkShaderModule vert,frag;
    CHECK(shader(device,argv[1],&vert)); CHECK(shader(device,argv[2],&frag));
    VkPipelineShaderStageCreateInfo stages[2]={
        {.sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,.stage=VK_SHADER_STAGE_VERTEX_BIT,
         .module=vert,.pName="main"},
        {.sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,.stage=VK_SHADER_STAGE_FRAGMENT_BIT,
         .module=frag,.pName="main"}};
    VkPipelineVertexInputStateCreateInfo vi={.sType=VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
    VkPipelineInputAssemblyStateCreateInfo ia={.sType=VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
        .topology=VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST};
    VkViewport viewport={0,0,SIZE,SIZE,0,1};
    VkRect2D scissor={{0,0},{SIZE,SIZE}};
    VkPipelineViewportStateCreateInfo vp={.sType=VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
        .viewportCount=1,.pViewports=&viewport,.scissorCount=1,.pScissors=&scissor};
    VkPipelineRasterizationStateCreateInfo rs={.sType=VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
        .polygonMode=VK_POLYGON_MODE_FILL,.cullMode=VK_CULL_MODE_NONE,.frontFace=VK_FRONT_FACE_COUNTER_CLOCKWISE,.lineWidth=1.0f};
    VkPipelineMultisampleStateCreateInfo ms={.sType=VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
        .rasterizationSamples=VK_SAMPLE_COUNT_1_BIT};
    VkPipelineColorBlendAttachmentState ba={.colorWriteMask=VK_COLOR_COMPONENT_R_BIT|VK_COLOR_COMPONENT_G_BIT|
        VK_COLOR_COMPONENT_B_BIT|VK_COLOR_COMPONENT_A_BIT};
    VkPipelineColorBlendStateCreateInfo cb={.sType=VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
        .attachmentCount=1,.pAttachments=&ba};
    VkPipelineLayoutCreateInfo plci={.sType=VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
    VkPipelineLayout layout; CHECK(vkCreatePipelineLayout(device,&plci,NULL,&layout));
    VkGraphicsPipelineCreateInfo gpci={.sType=VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
        .stageCount=2,.pStages=stages,.pVertexInputState=&vi,.pInputAssemblyState=&ia,
        .pViewportState=&vp,.pRasterizationState=&rs,.pMultisampleState=&ms,.pColorBlendState=&cb,
        .layout=layout,.renderPass=renderpass,.subpass=0};
    VkPipeline pipeline; CHECK(vkCreateGraphicsPipelines(device,VK_NULL_HANDLE,1,&gpci,NULL,&pipeline));
    puts("VK_GRAPHICS_PIPELINE=PASS");

    VkCommandPoolCreateInfo cpci={.sType=VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,.queueFamilyIndex=family};
    VkCommandPool pool; CHECK(vkCreateCommandPool(device,&cpci,NULL,&pool));
    VkCommandBufferAllocateInfo cai={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,.commandPool=pool,
        .level=VK_COMMAND_BUFFER_LEVEL_PRIMARY,.commandBufferCount=1};
    VkCommandBuffer cmd; CHECK(vkAllocateCommandBuffers(device,&cai,&cmd));
    VkCommandBufferBeginInfo begin={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
        .flags=VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    CHECK(vkBeginCommandBuffer(cmd,&begin));
    VkClearValue clear={.color={{0,0,0,0}}};
    VkRenderPassBeginInfo rpbi={.sType=VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,.renderPass=renderpass,
        .framebuffer=framebuffer,.renderArea={{0,0},{SIZE,SIZE}},.clearValueCount=1,.pClearValues=&clear};
    vkCmdBeginRenderPass(cmd,&rpbi,VK_SUBPASS_CONTENTS_INLINE);
    vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,pipeline);
    vkCmdDraw(cmd,3,1,0,0);
    vkCmdEndRenderPass(cmd);
    VkBufferImageCopy region={.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1},.imageExtent={SIZE,SIZE,1}};
    vkCmdCopyImageToBuffer(cmd,image,VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,buffer,1,&region);
    VkBufferMemoryBarrier barrier={.sType=VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER,
        .srcAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT,.dstAccessMask=VK_ACCESS_HOST_READ_BIT,
        .srcQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,.dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,
        .buffer=buffer,.offset=0,.size=VK_WHOLE_SIZE};
    vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_HOST_BIT,0,0,NULL,1,&barrier,0,NULL);
    CHECK(vkEndCommandBuffer(cmd));
    VkFenceCreateInfo fci={.sType=VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    VkFence fence; CHECK(vkCreateFence(device,&fci,NULL,&fence));
    VkSubmitInfo submit={.sType=VK_STRUCTURE_TYPE_SUBMIT_INFO,.commandBufferCount=1,.pCommandBuffers=&cmd};
    CHECK(vkQueueSubmit(queue,1,&submit,fence));
    CHECK(vkWaitForFences(device,1,&fence,VK_TRUE,UINT64_C(10000000000)));
    void *mapped=NULL; CHECK(vkMapMemory(device,buffer_mem,0,BYTES,0,&mapped));
    const uint8_t *rgba=mapped; unsigned bad=0;
    for(int y=0;y<SIZE;y++) for(int x=0;x<SIZE;x++){
        // Ideal UNORM conversion is round(255 * (x + 0.5) / SIZE).
        int r=(255*(2*x+1)+SIZE)/(2*SIZE),g=(255*(2*y+1)+SIZE)/(2*SIZE);
        const uint8_t *p=rgba+4*(y*SIZE+x);
        if(abs(p[0]-r)>1 || abs(p[1]-g)>1 || abs(p[2]-128)>1 || p[3]!=255) bad++;
    }
    vkUnmapMemory(device,buffer_mem);
    printf("VK_RENDER_PIXELS=%u mismatches=%u\n",SIZE*SIZE,bad);
    vkDestroyFence(device,fence,NULL); vkDestroyCommandPool(device,pool,NULL);
    vkDestroyPipeline(device,pipeline,NULL); vkDestroyPipelineLayout(device,layout,NULL);
    vkDestroyShaderModule(device,frag,NULL); vkDestroyShaderModule(device,vert,NULL);
    vkDestroyFramebuffer(device,framebuffer,NULL); vkDestroyRenderPass(device,renderpass,NULL);
    vkDestroyImageView(device,view,NULL); vkDestroyImage(device,image,NULL);
    vkFreeMemory(device,image_mem,NULL); vkDestroyBuffer(device,buffer,NULL);
    vkFreeMemory(device,buffer_mem,NULL); vkDestroyDevice(device,NULL); vkDestroyInstance(instance,NULL);
    puts(bad?"VK_RENDER_CHECK=FAIL":"VK_RENDER_CHECK=PASS");
    return bad?1:0;
}
