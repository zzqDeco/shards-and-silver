// Local-space vertices and absolute uint32 indices share an immutable allocation.
// Only the instance transforms, dyes and opacity cross the bridge each frame.
struct MeshBuffers {
    Buffer geometry,instances;
    VkDeviceSize indexOffset;
    uint32_t indexCount;

    void init() {
        MeshBank bank{};
        game_meshes(&bank);
        if(!bank.vertices || !bank.indices || !bank.indexCount ||
           std::any_of(bank.indices,bank.indices+bank.indexCount,[&](uint32_t i){return i>=bank.vertexCount;}))
            throw std::runtime_error("Invalid model index bank");
        indexCount=bank.indexCount;
        indexOffset=bank.vertexCount*sizeof(Vertex);
        const VkDeviceSize bytes=indexOffset+bank.indexCount*sizeof(uint32_t);
        geometry.make(bytes,VK_BUFFER_USAGE_TRANSFER_DST_BIT|VK_BUFFER_USAGE_VERTEX_BUFFER_BIT|VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
                      VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        instances.make(maxInstances*sizeof(Instance),VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);

        Buffer staging;
        staging.make(bytes,VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
        memcpy(staging.data,bank.vertices,indexOffset);
        memcpy(static_cast<uint8_t*>(staging.data)+indexOffset,bank.indices,bytes-indexOffset);
        startCommands();
        VkBufferCopy copy{0,0,bytes};
        vkCmdCopyBuffer(vk.cmd,staging.buf,geometry.buf,1,&copy);
        VkMemoryBarrier ready{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
        ready.srcAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;
        ready.dstAccessMask=VK_ACCESS_VERTEX_ATTRIBUTE_READ_BIT|VK_ACCESS_INDEX_READ_BIT;
        vkCmdPipelineBarrier(vk.cmd,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_VERTEX_INPUT_BIT,0,1,&ready,0,nullptr,0,nullptr);
        VK(vkEndCommandBuffer(vk.cmd));
        VkSubmitInfo submit{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        submit.commandBufferCount=1;
        submit.pCommandBuffers=&vk.cmd;
        VK(vkQueueSubmit(vk.queue,1,&submit,VK_NULL_HANDLE));
        VK(vkQueueWaitIdle(vk.queue));
        staging.destroy();
    }

    void update(const Frame &f) {
        if(f.instanceCount>maxInstances || (f.instanceCount&&!f.instances) || (f.batchCount&&!f.batches))
            throw std::runtime_error("Invalid frame model counts");
        for(uint32_t i=0;i<f.batchCount;i++) {
            const auto &b=f.batches[i];
            if(b.firstIndex>indexCount || b.indexCount>indexCount-b.firstIndex ||
               b.firstInstance>f.instanceCount || b.instanceCount>f.instanceCount-b.firstInstance)
                throw std::runtime_error("Invalid frame model range");
        }
        if(f.instanceCount) memcpy(instances.data,f.instances,f.instanceCount*sizeof(Instance));
    }

    enum PassMask : uint32_t { Color=1, Shadow=2, Late=4, Flip=8 };
    void draw(const Frame &f,VkPipeline pipeline,PassMask pass,VkPipeline flipped=VK_NULL_HANDLE) const {
        VkPipeline current=VK_NULL_HANDLE;
        bool bound=false;
        for(uint32_t i=0;i<f.batchCount;i++) {
            const auto &b=f.batches[i];
            if(!(b.passes&pass) || (pass==Color && (b.passes&Late))) continue;
            const VkPipeline want=(b.passes&Flip) && flipped ? flipped : pipeline;
            if(want!=current) {
                vkCmdBindPipeline(vk.cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,want);
                current=want;
            }
            if(!bound) {
                const VkBuffer buffers[]={geometry.buf,instances.buf};
                const VkDeviceSize offsets[]={0,0};
                vkCmdBindVertexBuffers(vk.cmd,0,2,buffers,offsets);
                vkCmdBindIndexBuffer(vk.cmd,geometry.buf,indexOffset,VK_INDEX_TYPE_UINT32);
                bound=true;
            }
            vkCmdDrawIndexed(vk.cmd,b.indexCount,b.instanceCount,b.firstIndex,0,b.firstInstance);
        }
    }

    void destroy() {
        geometry.destroy();
        instances.destroy();
    }
} meshes;
