// Vulkan 1.1. Fixed light-space depth, shaded world, then contact shading and UI.
#include "spirv.h"
#include "art_pixels.h"
static_assert(sizeof(artPixels)==paintWidth*paintHeight*4);
// Glyphs occupy the front of the staging buffer. The fixed RGBA atlas follows.
constexpr VkDeviceSize paintOffset=ui_font::width*ui_font::width;
struct Texture {
    VkImage image;
    VkDeviceMemory mem;
    VkImageView view;
    void make(int w,int h,VkFormat format,VkImageUsageFlags usage) {
        VkImageCreateInfo t{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
        t.imageType=VK_IMAGE_TYPE_2D; t.extent={uint32_t(w),uint32_t(h),1};
        t.mipLevels=1; t.arrayLayers=1; t.format=format;
        t.tiling=VK_IMAGE_TILING_OPTIMAL; t.usage=usage; t.samples=VK_SAMPLE_COUNT_1_BIT;
        VK(vkCreateImage(vk.dev,&t,nullptr,&image));
        VkMemoryRequirements req;
        vkGetImageMemoryRequirements(vk.dev,image,&req);
        mem=allocate(req,VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        VK(vkBindImageMemory(vk.dev,image,mem,0));
        VkImageViewCreateInfo v{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
        v.image=image; v.viewType=VK_IMAGE_VIEW_TYPE_2D; v.format=format; v.subresourceRange=colorRange;
        if(format==VK_FORMAT_D32_SFLOAT) v.subresourceRange.aspectMask=VK_IMAGE_ASPECT_DEPTH_BIT;
        VK(vkCreateImageView(vk.dev,&v,nullptr,&view));
    }
    void destroy() {
        vkDestroyImageView(vk.dev,view,nullptr); vkDestroyImage(vk.dev,image,nullptr); vkFreeMemory(vk.dev,mem,nullptr);
    }
};
struct Attachments {
    Texture scene,depth,sunDepth,finalImage,font,paint;
    Buffer atlas;
    bool paintPending;
    VkSampler sampler;
    VkPipelineLayout layout;
    VkDescriptorSetLayout dsl;
    VkDescriptorPool descriptors;
    VkDescriptorSet set;
} targets;
constexpr VkFormat rgba=VK_FORMAT_R8G8B8A8_UNORM;
template<size_t N> VkShaderModule module(const uint32_t (&bytes)[N]) {
    VkShaderModuleCreateInfo ci{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
    ci.codeSize=N*sizeof(uint32_t); ci.pCode=bytes;
    VkShaderModule m;
    VK(vkCreateShaderModule(vk.dev,&ci,nullptr,&m)); return m;
}
constexpr VkExtent2D shadowSize{1536,1280};
enum class Stage { Shadow, World, UI };
struct Pass {
    VkRenderPass render;
    VkFramebuffer fb;
    VkPipeline pipeline;
    VkPipeline meshPipeline=VK_NULL_HANDLE;
    VkPipeline meshFlipPipeline=VK_NULL_HANDLE;
    VkPipeline latePipeline=VK_NULL_HANDLE;
    VkExtent2D extent;
    Stage stage;
    void init(Stage kind,VkShaderModule vs,VkShaderModule fs,VkShaderModule meshVS=VK_NULL_HANDLE) {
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
        VkPipelineStageFlags attachments=0;
        VkAccessFlags writes=0,reads=0;
        if(!shadow){
            attachments|=VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
            writes|=VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
            reads|=VK_ACCESS_COLOR_ATTACHMENT_READ_BIT;
        }
        if(stage!=Stage::UI){
            attachments|=VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT|VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT;
            writes|=VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT;
            reads|=VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT;
        }
        // The same offscreen targets are reused every frame. Finish the
        // previous sample/blit before clearing, then publish this pass's writes.
        const auto consumer=stage==Stage::UI?VK_PIPELINE_STAGE_TRANSFER_BIT:VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;
        const auto read=stage==Stage::UI?VK_ACCESS_TRANSFER_READ_BIT:VK_ACCESS_SHADER_READ_BIT;
        const VkSubpassDependency deps[]={
            {VK_SUBPASS_EXTERNAL,0,consumer,attachments,read,reads|writes,0},
            {0,VK_SUBPASS_EXTERNAL,attachments,consumer,writes,read,0},
        };
        VkRenderPassCreateInfo ri{VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO};
        ri.attachmentCount=world?2:1; ri.pAttachments=a;
        ri.subpassCount=1;ri.pSubpasses=&sub;ri.dependencyCount=2;ri.pDependencies=deps;
        VK(vkCreateRenderPass(vk.dev,&ri,nullptr,&render));
        VkImageView views[]={shadow?targets.sunDepth.view:world?targets.scene.view:targets.finalImage.view,targets.depth.view};
        VkFramebufferCreateInfo fi{VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO};
        fi.renderPass=render; fi.attachmentCount=ri.attachmentCount; fi.pAttachments=views;
        fi.width=extent.width; fi.height=extent.height; fi.layers=1;
        VK(vkCreateFramebuffer(vk.dev,&fi,nullptr,&fb));
        VkPipelineShaderStageCreateInfo stages[2]{};
        stages[0].sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[0].stage=VK_SHADER_STAGE_VERTEX_BIT;stages[0].module=vs;stages[0].pName="main";
        stages[1]=stages[0];stages[1].stage=VK_SHADER_STAGE_FRAGMENT_BIT;stages[1].module=fs;
        VkVertexInputBindingDescription bindings[]={
            {0,sizeof(Vertex),VK_VERTEX_INPUT_RATE_VERTEX},
            {1,sizeof(Instance),VK_VERTEX_INPUT_RATE_INSTANCE}};
        VkVertexInputAttributeDescription attr[]={
            {0,0,VK_FORMAT_R32G32B32_SFLOAT,offsetof(Vertex,p)},{1,0,VK_FORMAT_R32G32B32_SFLOAT,offsetof(Vertex,n)},
            {2,0,VK_FORMAT_R8G8B8A8_UNORM,offsetof(Vertex,rgba)},{3,0,VK_FORMAT_R32_SFLOAT,offsetof(Vertex,kind)},
            {4,0,VK_FORMAT_R16G16_UNORM,offsetof(Vertex,uv)},
            {5,1,VK_FORMAT_R32G32B32_SFLOAT,offsetof(Instance,x)},
            {6,1,VK_FORMAT_R32G32B32_SFLOAT,offsetof(Instance,y)},
            {7,1,VK_FORMAT_R32G32B32_SFLOAT,offsetof(Instance,z)},
            {8,1,VK_FORMAT_R32G32B32_SFLOAT,offsetof(Instance,p)},
            {9,1,VK_FORMAT_R8G8B8A8_UNORM,offsetof(Instance,rgba)},
            {10,1,VK_FORMAT_R32G32B32A32_SFLOAT,offsetof(Instance,blend)},
            {11,1,VK_FORMAT_R32G32B32A32_SFLOAT,offsetof(Instance,dx)},
            {12,1,VK_FORMAT_R32G32B32A32_SFLOAT,offsetof(Instance,dy)},
            {13,1,VK_FORMAT_R32G32B32A32_SFLOAT,offsetof(Instance,dz)}};
        VkPipelineVertexInputStateCreateInfo vi{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
        vi.vertexBindingDescriptionCount=1;vi.pVertexBindingDescriptions=bindings;
        vi.vertexAttributeDescriptionCount=world?5:4;vi.pVertexAttributeDescriptions=attr;
        VkPipelineInputAssemblyStateCreateInfo ia{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
        ia.topology=VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
        VkViewport vp{0,0,float(extent.width),float(extent.height),0,1};
        VkRect2D scissor{{0,0},extent};
        VkPipelineViewportStateCreateInfo viewport{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
        viewport.viewportCount=1;viewport.pViewports=&vp;viewport.scissorCount=1;viewport.pScissors=&scissor;
        VkPipelineRasterizationStateCreateInfo raster{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
        // Quads and banners are intentionally two-sided. Box faces are
        // culled against the union of the viewer and light in draw.zig.
        raster.cullMode=VK_CULL_MODE_NONE;
        raster.frontFace=VK_FRONT_FACE_COUNTER_CLOCKWISE;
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
        pi.pDepthStencilState=&ds;pi.pColorBlendState=&cb;pi.layout=targets.layout;pi.renderPass=render;
        VK(vkCreateGraphicsPipelines(vk.dev,VK_NULL_HANDLE,1,&pi,nullptr,&pipeline));
        if(meshVS) {
            stages[0].module=meshVS;
            vi.vertexBindingDescriptionCount=2;
            vi.vertexAttributeDescriptionCount=sizeof(attr)/sizeof(*attr);
            raster.frontFace=VK_FRONT_FACE_COUNTER_CLOCKWISE;
            raster.cullMode=VK_CULL_MODE_BACK_BIT;
            VK(vkCreateGraphicsPipelines(vk.dev,VK_NULL_HANDLE,1,&pi,nullptr,&meshPipeline));
            raster.cullMode=VK_CULL_MODE_FRONT_BIT;
            VK(vkCreateGraphicsPipelines(vk.dev,VK_NULL_HANDLE,1,&pi,nullptr,&meshFlipPipeline));
            if(world) {
                raster.cullMode=VK_CULL_MODE_BACK_BIT;
                ds.depthWriteEnable=VK_FALSE;
                blend.srcAlphaBlendFactor=VK_BLEND_FACTOR_ZERO;
                blend.dstAlphaBlendFactor=VK_BLEND_FACTOR_ONE;
                const VkBool32 blocker=VK_TRUE;
                const VkSpecializationMapEntry entry{0,0,sizeof(blocker)};
                const VkSpecializationInfo spec{1,&entry,sizeof(blocker),&blocker};
                stages[1].pSpecializationInfo=&spec;
                VK(vkCreateGraphicsPipelines(vk.dev,VK_NULL_HANDLE,1,&pi,nullptr,&latePipeline));
                stages[1].pSpecializationInfo=nullptr;
            }
            vkDestroyShaderModule(vk.dev,meshVS,nullptr);
        }
        vkDestroyShaderModule(vk.dev,vs,nullptr);vkDestroyShaderModule(vk.dev,fs,nullptr);
    }
    void run(const Frame &f) {
        VkClearValue clear[2]{};
        clear[0].color={{.10f,.084f,.15f,1}};
        clear[stage==Stage::Shadow?0:1].depthStencil={1,0};
        VkRenderPassBeginInfo info{VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO};
        info.renderPass=render;info.framebuffer=fb;info.renderArea.extent=extent;
        info.clearValueCount=stage==Stage::World?2:1;info.pClearValues=clear;
        vkCmdBeginRenderPass(vk.cmd,&info,VK_SUBPASS_CONTENTS_INLINE);
        if(stage!=Stage::Shadow){
            vkCmdPushConstants(vk.cmd,targets.layout,VK_SHADER_STAGE_VERTEX_BIT|VK_SHADER_STAGE_FRAGMENT_BIT,0,sizeof(Camera),&f.camera);
            vkCmdBindDescriptorSets(vk.cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,targets.layout,0,1,&targets.set,0,nullptr);
        }
        const bool ui=stage==Stage::UI;
        if(!ui) meshes.draw(f,meshPipeline,stage==Stage::Shadow?MeshBuffers::Shadow:MeshBuffers::Color,meshFlipPipeline);
        vkCmdBindPipeline(vk.cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,pipeline);
        VkDeviceSize offset=0;
        vkCmdBindVertexBuffers(vk.cmd,0,1,&streams.vertex.buf,&offset);
        vkCmdDraw(vk.cmd,ui?f.count-f.split:f.split,1,ui?f.split:0,0);
        // Transparent blockers blend over both the playing pieces and the aim guide.
        if(stage==Stage::World) meshes.draw(f,latePipeline,MeshBuffers::Late);
        vkCmdEndRenderPass(vk.cmd);
    }
    void destroy() {
        vkDestroyPipeline(vk.dev,latePipeline,nullptr);
        vkDestroyPipeline(vk.dev,meshFlipPipeline,nullptr);
        vkDestroyPipeline(vk.dev,meshPipeline,nullptr);
        vkDestroyPipeline(vk.dev,pipeline,nullptr); vkDestroyFramebuffer(vk.dev,fb,nullptr); vkDestroyRenderPass(vk.dev,render,nullptr);
    }
};
struct Passes {
    Pass shadowPass,geometry,composite;
} passes;
void setupPasses() {
    const auto sampleDepth=VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT|VK_IMAGE_USAGE_SAMPLED_BIT;
    targets.sunDepth.make(shadowSize.width,shadowSize.height,VK_FORMAT_D32_SFLOAT,sampleDepth);
    targets.scene.make(W,H,rgba,VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|VK_IMAGE_USAGE_SAMPLED_BIT);
    targets.depth.make(W,H,VK_FORMAT_D32_SFLOAT,sampleDepth);
    targets.finalImage.make(W,H,rgba,VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|VK_IMAGE_USAGE_TRANSFER_SRC_BIT);
    constexpr auto width=ui_font::width;
    targets.font.make(width,width,VK_FORMAT_R8_UNORM,VK_IMAGE_USAGE_TRANSFER_DST_BIT|VK_IMAGE_USAGE_SAMPLED_BIT);
    targets.paint.make(paintWidth,paintHeight,rgba,VK_IMAGE_USAGE_TRANSFER_DST_BIT|VK_IMAGE_USAGE_SAMPLED_BIT);
    targets.atlas.make(paintOffset+sizeof(artPixels),VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
    ui_font::open(targets.atlas.data);
    memcpy(static_cast<uint8_t*>(targets.atlas.data)+paintOffset,artPixels,sizeof(artPixels));
    targets.paintPending=true;
    VkSamplerCreateInfo s{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
    s.magFilter=s.minFilter=VK_FILTER_NEAREST;
    s.addressModeU=s.addressModeV=s.addressModeW=VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    VK(vkCreateSampler(vk.dev,&s,nullptr,&targets.sampler));
    const VkDescriptorImageInfo sources[]={
        {targets.sampler,targets.scene.view,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL},
        {targets.sampler,targets.font.view,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL},
        {targets.sampler,targets.sunDepth.view,VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL},
        {targets.sampler,targets.depth.view,VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL},
        {targets.sampler,targets.paint.view,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL},
    };
    constexpr uint32_t count=sizeof(sources)/sizeof(*sources);
    VkDescriptorSetLayoutBinding bindings[count]{};
    for(uint32_t i=0;i<count;i++) bindings[i]={i,VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,1,VK_SHADER_STAGE_FRAGMENT_BIT,nullptr};
    VkDescriptorSetLayoutCreateInfo d{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
    d.bindingCount=count;d.pBindings=bindings;
    VK(vkCreateDescriptorSetLayout(vk.dev,&d,nullptr,&targets.dsl));
    VkDescriptorPoolSize ps{VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,count};
    VkDescriptorPoolCreateInfo dp{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
    dp.maxSets=1;dp.poolSizeCount=1;dp.pPoolSizes=&ps;
    VK(vkCreateDescriptorPool(vk.dev,&dp,nullptr,&targets.descriptors));
    VkDescriptorSetAllocateInfo sa{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
    sa.descriptorPool=targets.descriptors;sa.descriptorSetCount=1;sa.pSetLayouts=&targets.dsl;
    VK(vkAllocateDescriptorSets(vk.dev,&sa,&targets.set));
    for(uint32_t i=0;i<count;i++){
        VkWriteDescriptorSet write{VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET};
        write.dstSet=targets.set;write.dstBinding=i;write.descriptorCount=1;
        write.descriptorType=VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;write.pImageInfo=&sources[i];
        vkUpdateDescriptorSets(vk.dev,1,&write,0,nullptr);
    }
    VkPushConstantRange range{VK_SHADER_STAGE_VERTEX_BIT|VK_SHADER_STAGE_FRAGMENT_BIT,0,sizeof(Camera)};
    VkPipelineLayoutCreateInfo li{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
    li.setLayoutCount=1;li.pSetLayouts=&targets.dsl;li.pushConstantRangeCount=1;li.pPushConstantRanges=&range;
    VK(vkCreatePipelineLayout(vk.dev,&li,nullptr,&targets.layout));
    passes.shadowPass.init(Stage::Shadow,module(shadow_vert),VK_NULL_HANDLE,module(mesh_shadow_vert));
    passes.geometry.init(Stage::World,module(world_vert),module(world_frag),module(mesh_world_vert));
    passes.composite.init(Stage::UI,module(ui_vert),module(ui_frag));
}
// A following tile copy or blit can overlap this clear.
void clearBeforeCopy(VkImage image,VkClearColorValue color) {
    vkCmdClearColorImage(vk.cmd,image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,&color,1,&colorRange);
    barrier(image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
            VK_ACCESS_TRANSFER_WRITE_BIT,VK_ACCESS_TRANSFER_WRITE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT);
}
void drawPasses(const Frame &f,VkImage image,bool capture) {
    if(f.split>f.count || f.count>maxVertices)throw std::runtime_error("Invalid frame vertex ranges");
    meshes.update(f);
    if(targets.paintPending) {
        barrier(targets.paint.image,VK_IMAGE_LAYOUT_UNDEFINED,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                0,VK_ACCESS_TRANSFER_WRITE_BIT,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT);
        VkBufferImageCopy cp{};
        cp.bufferOffset=paintOffset;
        cp.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};
        cp.imageExtent={paintWidth,paintHeight,1};
        vkCmdCopyBufferToImage(vk.cmd,targets.atlas.buf,targets.paint.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,&cp);
        barrier(targets.paint.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                VK_ACCESS_TRANSFER_WRITE_BIT,VK_ACCESS_SHADER_READ_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
        targets.paintPending=false;
    }
    auto &tiles=ui_font::atlas;
    if(tiles.uploaded!=tiles.used) {
        const bool initial=tiles.uploaded==0;
        barrier(targets.font.image,initial?VK_IMAGE_LAYOUT_UNDEFINED:VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,initial?0:VK_ACCESS_SHADER_READ_BIT,VK_ACCESS_TRANSFER_WRITE_BIT,
                initial?VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT:VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT);
        // Keep unused glyphs transparent without uploading a full atlas.
        if(initial)clearBeforeCopy(targets.font.image,{});
        tiles.upload([&](uint32_t x,uint32_t y,uint32_t width){
            VkBufferImageCopy cp{};
            cp.bufferOffset=y*ui_font::width+x;
            cp.bufferRowLength=ui_font::width;
            cp.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};
            cp.imageOffset={int(x),int(y),0};
            cp.imageExtent={width,ui_font::side,1};
            vkCmdCopyBufferToImage(vk.cmd,targets.atlas.buf,targets.font.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,&cp);
        });
        barrier(targets.font.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,VK_ACCESS_TRANSFER_WRITE_BIT,
                VK_ACCESS_SHADER_READ_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
    }
#ifdef SHARDS_TEST
    gpuClock.begin(f);
#endif
    passes.shadowPass.run(f);
#ifdef SHARDS_TEST
    gpuClock.shadowEnd();
#endif
    passes.geometry.run(f);
    passes.composite.run(f);
#ifdef SHARDS_TEST
    gpuClock.end();
#endif
    const auto &[w,h,cropW,cropH,dw,dh,x,y]=vk.display;
    VkImageBlit blit{};
    blit.srcSubresource=blit.dstSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};
    blit.srcOffsets[0]={(W-cropW)/2,(H-cropH)/2,0};
    blit.srcOffsets[1]={(W+cropW)/2,(H+cropH)/2,1};
    if(dw!=w||dh!=h)clearBeforeCopy(image,{{0.033f,0.022f,0.041f,1}});
    blit.dstOffsets[0]={x,y,0};blit.dstOffsets[1]={x+dw,y+dh,1};
    vkCmdBlitImage(vk.cmd,targets.finalImage.image,VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,&blit,VK_FILTER_NEAREST);
    if(capture) {
        VkBufferImageCopy copy{}; copy.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1}; copy.imageOffset=blit.srcOffsets[0]; copy.imageExtent={uint32_t(cropW),uint32_t(cropH),1};
        vkCmdCopyImageToBuffer(vk.cmd,targets.finalImage.image,VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,streams.readback.buf,1,&copy);
    }
}
void freePasses(){
    passes.shadowPass.destroy();passes.geometry.destroy();passes.composite.destroy();
    vkDestroyPipelineLayout(vk.dev,targets.layout,nullptr); vkDestroyDescriptorPool(vk.dev,targets.descriptors,nullptr);
    vkDestroyDescriptorSetLayout(vk.dev,targets.dsl,nullptr); vkDestroySampler(vk.dev,targets.sampler,nullptr);
    ui_font::close();
    targets.atlas.destroy();targets.paint.destroy();targets.font.destroy();targets.sunDepth.destroy();targets.depth.destroy();targets.scene.destroy();targets.finalImage.destroy();
}
