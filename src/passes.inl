// Vulkan 1.1. Fixed light-space depth, shaded world, then contact shading and UI.
#include "spirv.h"
struct Texture {
    VkImage image;
    VkDeviceMemory mem;
    VkImageView view;
    void make(int w,int h,VkFormat format,VkImageUsageFlags usage) {
        VkImageCreateInfo t{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
        t.imageType=VK_IMAGE_TYPE_2D; t.extent={uint32_t(w),uint32_t(h),1};
        t.mipLevels=1; t.arrayLayers=1; t.format=format;
        t.tiling=VK_IMAGE_TILING_OPTIMAL; t.usage=usage; t.samples=VK_SAMPLE_COUNT_1_BIT;
        VK(vkCreateImage(dev,&t,nullptr,&image));
        VkMemoryRequirements req;
        vkGetImageMemoryRequirements(dev,image,&req);
        mem=allocate(req,VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        VK(vkBindImageMemory(dev,image,mem,0));
        VkImageViewCreateInfo v{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
        v.image=image; v.viewType=VK_IMAGE_VIEW_TYPE_2D; v.format=format; v.subresourceRange=colorRange;
        if(format==VK_FORMAT_D32_SFLOAT) v.subresourceRange.aspectMask=VK_IMAGE_ASPECT_DEPTH_BIT;
        VK(vkCreateImageView(dev,&v,nullptr,&view));
    }
    void destroy() {
        vkDestroyImageView(dev,view,nullptr); vkDestroyImage(dev,image,nullptr); vkFreeMemory(dev,mem,nullptr);
    }
} scene,depth,sunDepth,finalImage,font;
Buffer atlas;
VkSampler sampler;
VkPipelineLayout layout;
VkDescriptorSetLayout dsl;
VkDescriptorPool descriptors;
VkDescriptorSet set;
constexpr VkFormat rgba=VK_FORMAT_R8G8B8A8_UNORM;
template<size_t N> VkShaderModule module(const uint32_t (&bytes)[N]) {
    VkShaderModuleCreateInfo ci{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
    ci.codeSize=N*sizeof(uint32_t); ci.pCode=bytes;
    VkShaderModule m;
    VK(vkCreateShaderModule(dev,&ci,nullptr,&m)); return m;
}
constexpr VkExtent2D shadowSize{1536,1280};
enum class Stage { Shadow, World, UI };
struct Pass {
    VkRenderPass render;
    VkFramebuffer fb;
    VkPipeline pipeline;
    VkExtent2D extent;
    Stage stage;
    void init(Stage kind,VkShaderModule vs,VkShaderModule fs) {
        stage=kind;
        const bool shadow=stage==Stage::Shadow, world=stage==Stage::World;
        extent=shadow?shadowSize:VkExtent2D{W,H};
        VkAttachmentDescription a[2]{};
        a[0].format=rgba; a[0].samples=VK_SAMPLE_COUNT_1_BIT;
        a[0].loadOp=VK_ATTACHMENT_LOAD_OP_CLEAR; a[0].storeOp=VK_ATTACHMENT_STORE_OP_STORE;
        a[0].stencilLoadOp=VK_ATTACHMENT_LOAD_OP_DONT_CARE; a[0].stencilStoreOp=VK_ATTACHMENT_STORE_OP_DONT_CARE;
        a[0].finalLayout=world?VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL:VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        a[1]=a[0]; a[1].format=VK_FORMAT_D32_SFLOAT;
        a[1].finalLayout=VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL;
        if(shadow) a[0]=a[1];
        VkAttachmentReference color{0,VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
        VkAttachmentReference z{shadow?0u:1u,VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL};
        VkSubpassDescription sub{};
        sub.pipelineBindPoint=VK_PIPELINE_BIND_POINT_GRAPHICS;
        if(!shadow){sub.colorAttachmentCount=1;sub.pColorAttachments=&color;}
        if(stage!=Stage::UI)sub.pDepthStencilAttachment=&z;
        VkSubpassDependency dep{};
        dep.srcSubpass=0;dep.dstSubpass=VK_SUBPASS_EXTERNAL;
        if(!shadow){
            dep.srcStageMask=VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
            dep.srcAccessMask=VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
        }
        if(stage!=Stage::UI){
            dep.srcStageMask|=VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT|VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT;
            dep.srcAccessMask|=VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT;
        }
        dep.dstStageMask=stage==Stage::UI?VK_PIPELINE_STAGE_TRANSFER_BIT:VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;
        dep.dstAccessMask=stage==Stage::UI?VK_ACCESS_TRANSFER_READ_BIT:VK_ACCESS_SHADER_READ_BIT;
        VkRenderPassCreateInfo ri{VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO};
        ri.attachmentCount=world?2:1; ri.pAttachments=a;
        ri.subpassCount=1;ri.pSubpasses=&sub;ri.dependencyCount=1;ri.pDependencies=&dep;
        VK(vkCreateRenderPass(dev,&ri,nullptr,&render));
        VkImageView views[]={shadow?sunDepth.view:world?scene.view:finalImage.view,depth.view};
        VkFramebufferCreateInfo fi{VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO};
        fi.renderPass=render; fi.attachmentCount=ri.attachmentCount; fi.pAttachments=views;
        fi.width=extent.width; fi.height=extent.height; fi.layers=1;
        VK(vkCreateFramebuffer(dev,&fi,nullptr,&fb));
        VkPipelineShaderStageCreateInfo stages[2]{};
        stages[0].sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[0].stage=VK_SHADER_STAGE_VERTEX_BIT;stages[0].module=vs;stages[0].pName="main";
        stages[1]=stages[0];stages[1].stage=VK_SHADER_STAGE_FRAGMENT_BIT;stages[1].module=fs;
        VkVertexInputBindingDescription binding{0,sizeof(Vertex),VK_VERTEX_INPUT_RATE_VERTEX};
        VkVertexInputAttributeDescription attr[]={
            {0,0,VK_FORMAT_R32G32B32_SFLOAT,0},{1,0,VK_FORMAT_R32G32B32_SFLOAT,12},
            {2,0,VK_FORMAT_R8G8B8A8_UNORM,24},{3,0,VK_FORMAT_R32_SFLOAT,28}};
        VkPipelineVertexInputStateCreateInfo vi{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
        vi.vertexBindingDescriptionCount=1;vi.pVertexBindingDescriptions=&binding;
        vi.vertexAttributeDescriptionCount=4;vi.pVertexAttributeDescriptions=attr;
        VkPipelineInputAssemblyStateCreateInfo ia{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
        ia.topology=VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
        VkViewport vp{0,0,float(extent.width),float(extent.height),0,1};
        VkRect2D scissor{{0,0},extent};
        VkPipelineViewportStateCreateInfo viewport{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
        viewport.viewportCount=1;viewport.pViewports=&vp;viewport.scissorCount=1;viewport.pScissors=&scissor;
        VkPipelineRasterizationStateCreateInfo raster{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
        raster.polygonMode=VK_POLYGON_MODE_FILL;raster.lineWidth=1;
        VkPipelineMultisampleStateCreateInfo ms{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
        ms.rasterizationSamples=VK_SAMPLE_COUNT_1_BIT;
        VkPipelineDepthStencilStateCreateInfo ds{VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO};
        ds.depthTestEnable=ds.depthWriteEnable=stage!=Stage::UI;
        ds.depthCompareOp=VK_COMPARE_OP_LESS_OR_EQUAL;
        VkPipelineColorBlendAttachmentState blend{};
        blend.colorWriteMask=15; blend.blendEnable=VK_TRUE;
        blend.srcColorBlendFactor=VK_BLEND_FACTOR_SRC_ALPHA;
        blend.dstColorBlendFactor=VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
        blend.srcAlphaBlendFactor=VK_BLEND_FACTOR_ONE;
        // Preserve the front surface's opacity for contact shading.
        blend.dstAlphaBlendFactor=world?VK_BLEND_FACTOR_ZERO:VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
        VkPipelineColorBlendStateCreateInfo cb{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
        cb.attachmentCount=sub.colorAttachmentCount;cb.pAttachments=&blend;
        VkGraphicsPipelineCreateInfo pi{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO};
        pi.stageCount=shadow?1:2;pi.pStages=stages;pi.pVertexInputState=&vi;pi.pInputAssemblyState=&ia;
        pi.pViewportState=&viewport;pi.pRasterizationState=&raster;pi.pMultisampleState=&ms;
        pi.pDepthStencilState=&ds;pi.pColorBlendState=&cb;pi.layout=layout;pi.renderPass=render;
        VK(vkCreateGraphicsPipelines(dev,VK_NULL_HANDLE,1,&pi,nullptr,&pipeline));
        vkDestroyShaderModule(dev,vs,nullptr);vkDestroyShaderModule(dev,fs,nullptr);
    }
    void run(const Frame &f) {
        VkClearValue clear[2]{};
        clear[0].color={{.10f,.084f,.15f,1}};
        clear[stage==Stage::Shadow?0:1].depthStencil={1,0};
        VkRenderPassBeginInfo info{VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO};
        info.renderPass=render;info.framebuffer=fb;info.renderArea.extent=extent;
        info.clearValueCount=stage==Stage::World?2:1;info.pClearValues=clear;
        vkCmdBeginRenderPass(cmd,&info,VK_SUBPASS_CONTENTS_INLINE);
        vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,pipeline);
        VkDeviceSize offset=0;
        vkCmdBindVertexBuffers(cmd,0,1,&vertex.buf,&offset);
        if(stage!=Stage::Shadow){
            vkCmdPushConstants(cmd,layout,VK_SHADER_STAGE_VERTEX_BIT|VK_SHADER_STAGE_FRAGMENT_BIT,0,sizeof(Camera),&f.camera);
            vkCmdBindDescriptorSets(cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,layout,0,1,&set,0,nullptr);
        }
        const bool ui=stage==Stage::UI;
        vkCmdDraw(cmd,ui?f.count-f.split:f.split,1,ui?f.split:0,0);
        vkCmdEndRenderPass(cmd);
    }
    void destroy() {
        vkDestroyPipeline(dev,pipeline,nullptr); vkDestroyFramebuffer(dev,fb,nullptr); vkDestroyRenderPass(dev,render,nullptr);
    }
} shadowPass,geometry,composite;
void setupPasses() {
    const auto sampleDepth=VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT|VK_IMAGE_USAGE_SAMPLED_BIT;
    sunDepth.make(shadowSize.width,shadowSize.height,VK_FORMAT_D32_SFLOAT,sampleDepth);
    scene.make(W,H,rgba,VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|VK_IMAGE_USAGE_SAMPLED_BIT);
    depth.make(W,H,VK_FORMAT_D32_SFLOAT,sampleDepth);
    finalImage.make(W,H,rgba,VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|VK_IMAGE_USAGE_TRANSFER_SRC_BIT);
    font.make(2000,2000,VK_FORMAT_R8_UNORM,VK_IMAGE_USAGE_TRANSFER_DST_BIT|VK_IMAGE_USAGE_SAMPLED_BIT);
    atlas.make(4000000,VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
    letters=static_cast<unsigned char*>(atlas.data);
    memset(letters,0,4000000); dirtyLetters=true;
    VkSamplerCreateInfo s{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
    s.magFilter=s.minFilter=VK_FILTER_NEAREST;
    s.addressModeU=s.addressModeV=s.addressModeW=VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    VK(vkCreateSampler(dev,&s,nullptr,&sampler));
    VkDescriptorSetLayoutBinding bindings[4]{};
    for(int i=0;i<4;i++) bindings[i]={uint32_t(i),VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,1,VK_SHADER_STAGE_FRAGMENT_BIT,nullptr};
    VkDescriptorSetLayoutCreateInfo d{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
    d.bindingCount=4;d.pBindings=bindings;
    VK(vkCreateDescriptorSetLayout(dev,&d,nullptr,&dsl));
    VkDescriptorPoolSize ps{VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,4};
    VkDescriptorPoolCreateInfo dp{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
    dp.maxSets=1;dp.poolSizeCount=1;dp.pPoolSizes=&ps;
    VK(vkCreateDescriptorPool(dev,&dp,nullptr,&descriptors));
    VkDescriptorSetAllocateInfo sa{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
    sa.descriptorPool=descriptors;sa.descriptorSetCount=1;sa.pSetLayouts=&dsl;
    VK(vkAllocateDescriptorSets(dev,&sa,&set));
    VkImageView sources[]={scene.view,font.view,sunDepth.view,depth.view};
    for(int i=0;i<4;i++){
        VkDescriptorImageInfo img{sampler,sources[i],i<2?VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL:VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL};
        VkWriteDescriptorSet write{VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET};
        write.dstSet=set;write.dstBinding=i;write.descriptorCount=1;
        write.descriptorType=VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;write.pImageInfo=&img;
        vkUpdateDescriptorSets(dev,1,&write,0,nullptr);
    }
    VkPushConstantRange range{VK_SHADER_STAGE_VERTEX_BIT|VK_SHADER_STAGE_FRAGMENT_BIT,0,sizeof(Camera)};
    VkPipelineLayoutCreateInfo li{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
    li.setLayoutCount=1;li.pSetLayouts=&dsl;li.pushConstantRangeCount=1;li.pPushConstantRanges=&range;
    VK(vkCreatePipelineLayout(dev,&li,nullptr,&layout));
    shadowPass.init(Stage::Shadow,module(shadow_vert),VK_NULL_HANDLE);
    geometry.init(Stage::World,module(world_vert),module(world_frag));
    composite.init(Stage::UI,module(ui_vert),module(ui_frag));
}
void drawPasses(const Frame &f,VkImage image,bool capture) {
    if(dirtyLetters) {
        barrier(font.image,VK_IMAGE_LAYOUT_UNDEFINED,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,0,VK_ACCESS_TRANSFER_WRITE_BIT,
                VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT);
        VkBufferImageCopy cp{};cp.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};cp.imageExtent={2000,2000,1};
        vkCmdCopyBufferToImage(cmd,atlas.buf,font.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,&cp);
        barrier(font.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,VK_ACCESS_TRANSFER_WRITE_BIT,
                VK_ACCESS_SHADER_READ_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
        dirtyLetters=false;
    }
    shadowPass.run(f);geometry.run(f);composite.run(f);
    VkImageBlit blit{};
    blit.srcSubresource=blit.dstSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};
    blit.srcOffsets[0]={(W-cropW)/2,(H-cropH)/2,0};
    blit.srcOffsets[1]={(W+cropW)/2,(H+cropH)/2,1};
    const int w=int(size.width),h=int(size.height);
    const int dw=std::min(w,h*W/720),dh=std::min(h,w*H/1280);
    const int x=(w-dw)/2,y=(h-dh)/2;
    if(dw!=w||dh!=h){
        VkClearColorValue c{{0.033f,0.022f,0.041f,1}};
        vkCmdClearColorImage(cmd,image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,&c,1,&colorRange);
        barrier(image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                VK_ACCESS_TRANSFER_WRITE_BIT,VK_ACCESS_TRANSFER_WRITE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT);
    }
    blit.dstOffsets[0]={x,y,0};blit.dstOffsets[1]={x+dw,y+dh,1};
    vkCmdBlitImage(cmd,finalImage.image,VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,&blit,VK_FILTER_NEAREST);
    if(capture) {
        VkBufferImageCopy copy{}; copy.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1}; copy.imageOffset=blit.srcOffsets[0]; copy.imageExtent={uint32_t(cropW),uint32_t(cropH),1};
        vkCmdCopyImageToBuffer(cmd,finalImage.image,VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,readback.buf,1,&copy);
    }
}
void freePasses(){
    shadowPass.destroy();geometry.destroy();composite.destroy();
    vkDestroyPipelineLayout(dev,layout,nullptr); vkDestroyDescriptorPool(dev,descriptors,nullptr);
    vkDestroyDescriptorSetLayout(dev,dsl,nullptr); vkDestroySampler(dev,sampler,nullptr);
    atlas.destroy();font.destroy();sunDepth.destroy();depth.destroy();scene.destroy();finalImage.destroy();
}
