#include "vk.h"
#include <vulkan/vulkan.h>
#include <SDL.h>
#include <SDL_vulkan.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <algorithm>
#include <vector>
#include <array>
#include <fstream>
#include <stdexcept>
#include <string>

#include "font.h"

namespace {
void check(VkResult result,const char *name,int line) {
    if (result != VK_SUCCESS && result != VK_SUBOPTIMAL_KHR) {
        throw std::runtime_error("Vulkan "+std::to_string(result)+" in "+name+" at line "+std::to_string(line));
    }
}
#define VK(x) check((x),#x,__LINE__)
// Render a little beyond the 1280 x 720 safe area. Crop to the drawable
// aspect at the final blit, so phone notches never cover interactive elements.
constexpr int W=Presentation::width,H=Presentation::height;
#include "scene_limits.h"
struct Device {
    Presentation display;
    VkInstance instance;
    VkPhysicalDevice gpu;
    VkDevice dev;
    uint32_t family;
    VkQueue queue;
    VkSurfaceKHR surface;
    SDL_Window *window;
    int drawableW=0,drawableH=0;
    bool resizePending=false;
    VkSwapchainKHR swap;
    VkExtent2D size;
    std::vector<VkImage> images;
    std::vector<VkSemaphore> ready;
    VkCommandPool pool;
    VkCommandBuffer cmd;
    VkSemaphore acquired;
    VkFence fence;
    uint32_t indexNow;
    int presents;
    VkPhysicalDeviceMemoryProperties props;
} vk;
VkDeviceMemory allocate(VkMemoryRequirements req, VkMemoryPropertyFlags flags) {
    for(uint32_t i=0;i<vk.props.memoryTypeCount;i++)
        if((req.memoryTypeBits & (1u<<i)) && (vk.props.memoryTypes[i].propertyFlags & flags)==flags) {
            VkMemoryAllocateInfo info{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
            info.allocationSize=req.size; info.memoryTypeIndex=i;
            VkDeviceMemory memory;
            VK(vkAllocateMemory(vk.dev,&info,nullptr,&memory));
            return memory;
        }
    throw std::runtime_error("No suitable Vulkan memory");
}
struct Buffer {
    VkBuffer buf;
    VkDeviceMemory mem;
    void *data;
    void make(size_t n,VkBufferUsageFlags flags,VkMemoryPropertyFlags storage=VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) {
        VkBufferCreateInfo b{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
        b.size=n; b.usage=flags;
        VK(vkCreateBuffer(vk.dev,&b,nullptr,&buf));
        VkMemoryRequirements req;
        vkGetBufferMemoryRequirements(vk.dev,buf,&req);
        mem=allocate(req,storage);
        VK(vkBindBufferMemory(vk.dev,buf,mem,0));
        data=nullptr;
        if(storage&VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) VK(vkMapMemory(vk.dev,mem,0,n,0,&data));
    }
    void destroy() {
        if(data) vkUnmapMemory(vk.dev,mem);
        vkDestroyBuffer(vk.dev,buf,nullptr); vkFreeMemory(vk.dev,mem,nullptr);
    }
};
struct Streams {
    Buffer vertex,readback;
} streams;
constexpr VkImageSubresourceRange colorRange{VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
void barrier(VkImage image,VkImageLayout from,VkImageLayout to,VkAccessFlags src,VkAccessFlags dst,
             VkPipelineStageFlags before,VkPipelineStageFlags after) {
    VkImageMemoryBarrier b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
    b.image=image; b.oldLayout=from; b.newLayout=to;
    b.srcAccessMask=src; b.dstAccessMask=dst;
    b.srcQueueFamilyIndex=b.dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED;
    b.subresourceRange=colorRange;
    vkCmdPipelineBarrier(vk.cmd,before,after,0,0,nullptr,0,nullptr,1,&b);
}
void startCommands() {
    VK(vkResetCommandPool(vk.dev,vk.pool,0));
    VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    begin.flags=VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    VK(vkBeginCommandBuffer(vk.cmd,&begin));
}
void dropSwap() {
    VK(vkDeviceWaitIdle(vk.dev));
    for(auto r:vk.ready)vkDestroySemaphore(vk.dev,r,nullptr);
    vk.ready.clear();
    vk.images.clear();
    vkDestroySwapchainKHR(vk.dev,vk.swap,nullptr);
    vk.swap=VK_NULL_HANDLE;
}
bool makeSwap(int w,int h) {
    VkSurfaceCapabilitiesKHR caps;
    const auto result=vkGetPhysicalDeviceSurfaceCapabilitiesKHR(vk.gpu,vk.surface,&caps);
    if(result==VK_ERROR_OUT_OF_DATE_KHR)return false;
    VK(result);
    auto extent=caps.currentExtent;
    if(extent.width==UINT32_MAX) {
        extent.width=std::clamp(uint32_t(w),caps.minImageExtent.width,caps.maxImageExtent.width);
        extent.height=std::clamp(uint32_t(h),caps.minImageExtent.height,caps.maxImageExtent.height);
    }
    if(!extent.width || !extent.height)return false;
    // On Cocoa the window can change one event ahead of the surface.
    if(vk.swap && !vk.resizePending && extent.width==vk.size.width && extent.height==vk.size.height)return true;
    if(!(caps.supportedUsageFlags & VK_IMAGE_USAGE_TRANSFER_DST_BIT))
        throw std::runtime_error("Need presentable transfer destination");
    uint32_t n;
    VK(vkGetPhysicalDeviceSurfaceFormatsKHR(vk.gpu,vk.surface,&n,nullptr));
    std::vector<VkSurfaceFormatKHR> formats(n);
    VK(vkGetPhysicalDeviceSurfaceFormatsKHR(vk.gpu,vk.surface,&n,formats.data()));
    auto it=std::find_if(formats.begin(),formats.end(),[](auto f){return f.format==VK_FORMAT_B8G8R8A8_UNORM;});
    if(it==formats.end()) throw std::runtime_error("No BGRA8 UNORM surface");
    vk.size=extent;
    VkSwapchainCreateInfoKHR s{VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR};
    s.surface=vk.surface;
    s.minImageCount=std::max(3u,caps.minImageCount);
    if(caps.maxImageCount) s.minImageCount=std::min(s.minImageCount,caps.maxImageCount);
    s.imageFormat=it->format; s.imageColorSpace=it->colorSpace;
    s.imageExtent=vk.size; s.imageArrayLayers=1;
    // The passes render offscreen. Only the border clear and final blit
    // write to the presentable image.
    s.imageUsage=VK_IMAGE_USAGE_TRANSFER_DST_BIT;
    s.preTransform=caps.currentTransform;
    for(auto mode:{VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR,
                   VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT_KHR,VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR}){
        if(caps.supportedCompositeAlpha&mode){s.compositeAlpha=mode;break;}
    }
    if(!s.compositeAlpha)throw std::runtime_error("No supported composite alpha mode");
    s.presentMode=VK_PRESENT_MODE_FIFO_KHR; s.clipped=VK_TRUE;
    if(vk.swap)dropSwap();
    VkSwapchainKHR next;
    const auto created=vkCreateSwapchainKHR(vk.dev,&s,nullptr,&next);
    if(created==VK_ERROR_OUT_OF_DATE_KHR)return false;
    VK(created);
    vk.swap=next;
    vk.display={int(extent.width),int(extent.height)};
    vk.drawableW=w;vk.drawableH=h;
    vk.resizePending=false;
    VK(vkGetSwapchainImagesKHR(vk.dev,vk.swap,&n,nullptr)); vk.images.resize(n);
    VK(vkGetSwapchainImagesKHR(vk.dev,vk.swap,&n,vk.images.data()));
    VkSemaphoreCreateInfo sem{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    vk.ready.resize(n);
    for(auto &r:vk.ready) VK(vkCreateSemaphore(vk.dev,&sem,nullptr,&r));
    printf("surface=SDL_Vulkan_CreateSurface swapchain=%ux%u BGRA8 images=%u FIFO\n",vk.size.width,vk.size.height,n);
    return true;
}
#include "meshes.inl"
#ifdef SHARDS_TEST
#include "gpu_clock.inl"
#endif
#include "passes.inl"
}
const Presentation& vk_presentation() { return vk.display; }
void vk_start(SDL_Window *win) {
    vk.window=win;
    uint32_t n;
    if(!SDL_Vulkan_GetInstanceExtensions(win,&n,nullptr)) throw std::runtime_error(SDL_GetError());
    std::vector<const char*> exts(n);
    if(!SDL_Vulkan_GetInstanceExtensions(win,&n,exts.data())) throw std::runtime_error(SDL_GetError());
    for(auto e:exts) printf("WSI %s\n",e);
    VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
    app.pApplicationName="Shards & Silver"; app.apiVersion=VK_API_VERSION_1_1;
    VkInstanceCreateInfo create{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
    create.pApplicationInfo=&app;
    VK(vkEnumerateInstanceExtensionProperties(nullptr,&n,nullptr));
    std::vector<VkExtensionProperties> ext(n);
    VK(vkEnumerateInstanceExtensionProperties(nullptr,&n,ext.data()));
    for(auto &e:ext) if(!strcmp(e.extensionName,"VK_KHR_portability_enumeration")) {
        exts.push_back("VK_KHR_portability_enumeration");
        create.flags|=VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR;
    }
    create.enabledExtensionCount=uint32_t(exts.size()); create.ppEnabledExtensionNames=exts.data();
    VK(vkCreateInstance(&create,nullptr,&vk.instance));
    if(!SDL_Vulkan_CreateSurface(win,vk.instance,&vk.surface)) throw std::runtime_error(SDL_GetError());
    VK(vkEnumeratePhysicalDevices(vk.instance,&n,nullptr));
    std::vector<VkPhysicalDevice> devices(n);
    VK(vkEnumeratePhysicalDevices(vk.instance,&n,devices.data()));
    for(auto d:devices) {
        vkGetPhysicalDeviceQueueFamilyProperties(d,&n,nullptr);
        std::vector<VkQueueFamilyProperties> q(n);
        vkGetPhysicalDeviceQueueFamilyProperties(d,&n,q.data());
        for(uint32_t i=0;i<n;i++) {
            VkBool32 present;
            VK(vkGetPhysicalDeviceSurfaceSupportKHR(d,i,vk.surface,&present));
            if(present && (q[i].queueFlags&VK_QUEUE_GRAPHICS_BIT)) {
                vk.family=i; vk.gpu=d;
#ifdef SHARDS_TEST
                gpuClock.bits=q[i].timestampValidBits;
#endif
                break;
            }
        }
        if(vk.gpu) break;
    }
    if(!vk.gpu) throw std::runtime_error("No Vulkan graphics/presentation queue");
    VkPhysicalDeviceProperties p; vkGetPhysicalDeviceProperties(vk.gpu,&p);
    printf("Vulkan device=%s API=%u.%u.%u driver=0x%x queue=%u\n",p.deviceName,
        VK_VERSION_MAJOR(p.apiVersion),VK_VERSION_MINOR(p.apiVersion),VK_VERSION_PATCH(p.apiVersion),p.driverVersion,vk.family);
    vkGetPhysicalDeviceMemoryProperties(vk.gpu,&vk.props);
    VK(vkEnumerateDeviceExtensionProperties(vk.gpu,nullptr,&n,nullptr));
    ext.resize(n);
    VK(vkEnumerateDeviceExtensionProperties(vk.gpu,nullptr,&n,ext.data()));
    exts={"VK_KHR_swapchain"};
    for(auto &e:ext) if(!strcmp(e.extensionName,"VK_KHR_portability_subset")) exts.push_back("VK_KHR_portability_subset");
    float priority=1;
    VkDeviceQueueCreateInfo q{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
    q.queueFamilyIndex=vk.family; q.queueCount=1; q.pQueuePriorities=&priority;
    VkDeviceCreateInfo dc{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
    dc.queueCreateInfoCount=1; dc.pQueueCreateInfos=&q;
    dc.enabledExtensionCount=uint32_t(exts.size()); dc.ppEnabledExtensionNames=exts.data();
    VK(vkCreateDevice(vk.gpu,&dc,nullptr,&vk.dev));
    vkGetDeviceQueue(vk.dev,vk.family,0,&vk.queue);
    VkCommandPoolCreateInfo pi{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
    pi.queueFamilyIndex=vk.family;
    VK(vkCreateCommandPool(vk.dev,&pi,nullptr,&vk.pool));
    VkCommandBufferAllocateInfo ci{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    ci.commandPool=vk.pool; ci.commandBufferCount=1;
    VK(vkAllocateCommandBuffers(vk.dev,&ci,&vk.cmd));
    VkSemaphoreCreateInfo sem{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    VK(vkCreateSemaphore(vk.dev,&sem,nullptr,&vk.acquired));
    VkFenceCreateInfo fi{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    fi.flags=VK_FENCE_CREATE_SIGNALED_BIT;
    VK(vkCreateFence(vk.dev,&fi,nullptr,&vk.fence));
    streams.vertex.make(maxVertices*sizeof(Vertex),VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    streams.readback.make(W*H*4,VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    meshes.init();
    setupPasses();
#ifdef SHARDS_TEST
    gpuClock.init(p.limits.timestampPeriod);
#endif
}
// One acquisition per event-loop turn. A skipped frame never owns a
// semaphore or an unsignalled fence, even during a prolonged resize.
static Vertex *beginFrame(int w,int h,PFN_vkAcquireNextImageKHR acquire) {
    if(w<=0 || h<=0)return nullptr;
    VK(vkWaitForFences(vk.dev,1,&vk.fence,VK_TRUE,UINT64_MAX));
#ifdef SHARDS_TEST
    gpuClock.collect();
#endif
    if((!vk.swap || vk.resizePending || w!=vk.drawableW || h!=vk.drawableH) && !makeSwap(w,h))return nullptr;
    auto result=acquire(vk.dev,vk.swap,100000000,vk.acquired,nullptr,&vk.indexNow);
    if(result==VK_NOT_READY || result==VK_TIMEOUT)return nullptr;
    if(result==VK_ERROR_OUT_OF_DATE_KHR){vk.resizePending=true;return nullptr;}
    VK(result);
    vk.resizePending=result==VK_SUBOPTIMAL_KHR;
    startCommands();
    return static_cast<Vertex*>(streams.vertex.data);
}
Vertex *vk_begin() {
    int w,h;
    SDL_Vulkan_GetDrawableSize(vk.window,&w,&h);
    return beginFrame(w,h,vkAcquireNextImageKHR);
}
#ifdef SHARDS_TEST
void vk_test_recovery() {
    int w,h;
    SDL_Vulkan_GetDrawableSize(vk.window,&w,&h);
    auto expired=[](VkDevice,VkSwapchainKHR,uint64_t,VkSemaphore,VkFence,uint32_t*){return VK_ERROR_OUT_OF_DATE_KHR;};
    if(beginFrame(0,0,expired) || vk.resizePending)throw std::runtime_error("Acquired empty surface");
    for(int i=0;i<2;i++)
        if(beginFrame(w,h,expired) || !vk.resizePending || vkGetFenceStatus(vk.dev,vk.fence)!=VK_SUCCESS)
            throw std::runtime_error("Swapchain recovery lost its fence");
    puts("PASS injected 0x0 and two expired acquisitions, event loop resumed and fence signalled");
}
#endif
void vk_frame(const Frame &f,const char* capture) {
    auto image=vk.images[vk.indexNow];
    // The swapchain is first touched by the transfer. Its layout transition
    // must wait at the same stage as the image-acquired semaphore.
    const VkPipelineStageFlags wait=VK_PIPELINE_STAGE_TRANSFER_BIT;
    barrier(image,VK_IMAGE_LAYOUT_UNDEFINED,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,0,VK_ACCESS_TRANSFER_WRITE_BIT,
            wait,wait);
    drawPasses(f,image,capture!=nullptr);
    barrier(image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,VK_ACCESS_TRANSFER_WRITE_BIT,0,
            VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);
    VK(vkEndCommandBuffer(vk.cmd));
    VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
    si.waitSemaphoreCount=1; si.pWaitSemaphores=&vk.acquired; si.pWaitDstStageMask=&wait;
    si.commandBufferCount=1; si.pCommandBuffers=&vk.cmd;
    si.signalSemaphoreCount=1; si.pSignalSemaphores=&vk.ready[vk.indexNow];
    VK(vkResetFences(vk.dev,1,&vk.fence));
    VK(vkQueueSubmit(vk.queue,1,&si,vk.fence));
#ifdef SHARDS_TEST
    gpuClock.markSubmitted();
#endif
    VkPresentInfoKHR pi{VK_STRUCTURE_TYPE_PRESENT_INFO_KHR};
    pi.waitSemaphoreCount=1; pi.pWaitSemaphores=&vk.ready[vk.indexNow];
    pi.swapchainCount=1; pi.pSwapchains=&vk.swap; pi.pImageIndices=&vk.indexNow;
    auto r=vkQueuePresentKHR(vk.queue,&pi);
    if(r==VK_SUBOPTIMAL_KHR)vk.resizePending=true;
    if(r==VK_ERROR_OUT_OF_DATE_KHR)vk.resizePending=true;
    else {VK(r); if(!vk.presents++) printf("vkQueuePresentKHR=%d vertices=%u\n",r,f.count);}
    if(capture) {
        VK(vkWaitForFences(vk.dev,1,&vk.fence,VK_TRUE,UINT64_MAX));
        std::ofstream file(capture,std::ios::binary);
        file<<"P6\n"<<vk.display.cropW<<' '<<vk.display.cropH<<"\n255\n";
        auto rgba=static_cast<const unsigned char*>(streams.readback.data);
        std::array<char,W*3> row;
        for(int y=0;y<vk.display.cropH;y++){
            for(int x=0;x<vk.display.cropW;x++,rgba+=4) memcpy(&row[x*3],rgba,3);
            file.write(row.data(),vk.display.cropW*3);
        }
        file.close();
        if(!file) throw std::runtime_error(std::string("Cannot save readback ")+capture);
        printf("vkCmdCopyImageToBuffer %s vertices=%u world=%u\n",strrchr(capture,'/')?strrchr(capture,'/')+1:capture,f.count,f.split);
    }
}
void vk_stop() {
    if(vk.dev) vkDeviceWaitIdle(vk.dev);
    if(vk.swap)dropSwap();
#ifdef SHARDS_TEST
    try { gpuClock.finish(); } catch(...) {}
#endif
    freePasses();
    meshes.destroy();
    streams.vertex.destroy(); streams.readback.destroy();
    vkDestroyFence(vk.dev,vk.fence,nullptr); vkDestroySemaphore(vk.dev,vk.acquired,nullptr);
    vkDestroyCommandPool(vk.dev,vk.pool,nullptr); vkDestroyDevice(vk.dev,nullptr);
    vkDestroySurfaceKHR(vk.instance,vk.surface,nullptr); vkDestroyInstance(vk.instance,nullptr);
    printf("Presented %d frames.\n",vk.presents);
}
