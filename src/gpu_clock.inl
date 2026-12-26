// Test builds only. Reuse the normal frame fence. Timings cover the shadow,
// world and UI passes, excluding the final blit, presentation and capture.
struct GPUClock {
    VkQueryPool pool{};
    uint32_t bits{};
    float period{};
    bool pending{};
    std::vector<double> samples,shadows;
    std::vector<size_t> uploads;

    void init(float nsPerTick) {
        const auto enabled=getenv("SHARDS_GPU_TIMING");
        if(!enabled || strcmp(enabled,"1")) return;
        if(!bits) {
            puts("GPU timestamps unsupported on graphics queue");
            return;
        }
        period=nsPerTick;
        VkQueryPoolCreateInfo info{VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO};
        info.queryType=VK_QUERY_TYPE_TIMESTAMP;
        info.queryCount=3;
        VK(vkCreateQueryPool(vk.dev,&info,nullptr,&pool));
    }

    void begin(const Frame &f) {
        if(!pool)return;
        uploads.push_back(f.count*sizeof(Vertex)+f.instanceCount*sizeof(Instance));
        vkCmdResetQueryPool(vk.cmd,pool,0,3);
        vkCmdWriteTimestamp(vk.cmd,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,pool,0);
    }
    void shadowEnd() {
        if(pool)vkCmdWriteTimestamp(vk.cmd,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,pool,1);
    }
    void end() {
        if(!pool)return;
        vkCmdWriteTimestamp(vk.cmd,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,pool,2);
    }
    void markSubmitted() {
        if(pool)pending=true;
    }
    void collect() {
        if(!pool || !pending)return;
        pending=false;
        uint64_t ticks[3]{};
        if(vkGetQueryPoolResults(vk.dev,pool,0,3,sizeof(ticks),ticks,sizeof(uint64_t),
                                 VK_QUERY_RESULT_64_BIT|VK_QUERY_RESULT_WAIT_BIT)!=VK_SUCCESS) return;
        auto ms=[&](uint64_t end){
            const uint64_t elapsed=(end-ticks[0])&(UINT64_MAX>>(64-bits));
            return double(elapsed)*period/1e6;
        };
        shadows.push_back(ms(ticks[1]));
        samples.push_back(ms(ticks[2]));
    }
    void finish() {
        collect();
        if(!samples.empty()) {
            std::sort(samples.begin(),samples.end());
            const auto n=samples.size();
            printf("GPU passes ms samples=%zu p50=%.3f p95=%.3f p99=%.3f max=%.3f\n",
                   n,samples[(n-1)/2],samples[(95*n-1)/100],samples[(99*n-1)/100],samples.back());
            std::sort(shadows.begin(),shadows.end());
            printf("GPU through shadows ms p50=%.3f p95=%.3f p99=%.3f\n",
                   shadows[(n-1)/2],shadows[(95*n-1)/100],shadows[(99*n-1)/100]);
            if(!uploads.empty()) {
                std::sort(uploads.begin(),uploads.end());
                const auto m=uploads.size();
                printf("Dynamic geometry bytes p50=%zu p95=%zu max=%zu\n",
                       uploads[(m-1)/2],uploads[(95*m-1)/100],uploads.back());
            }
        }
        if(pool) {
            vkDestroyQueryPool(vk.dev,pool,nullptr);
            pool=VK_NULL_HANDLE;
        }
    }
} gpuClock;
