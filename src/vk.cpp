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
#include <stdexcept>
#include <string>

extern unsigned char *letters;
extern bool dirtyLetters;

namespace {
void check(VkResult result,const char *name,int line) {
    if (result != VK_SUCCESS && result != VK_SUBOPTIMAL_KHR) {
        fprintf(stderr,"Vulkan error %d in %s (line %d)\n",result,name,line);
        exit(2);
    }
}
#define VK(x) check((x),#x,__LINE__)
// Render a little beyond the 1280 x 720 safe area. Crop to the drawable
// aspect at the final blit, so phone notches never cover interactive elements.
constexpr int W=1600,H=864;
int cropW=1280,cropH=720;
constexpr uint32_t maxVertices=1200000;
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
VkDeviceMemory allocate(VkMemoryRequirements req, VkMemoryPropertyFlags flags) {
    for(uint32_t i=0;i<props.memoryTypeCount;i++)
        if((req.memoryTypeBits & (1u<<i)) && (props.memoryTypes[i].propertyFlags & flags)==flags) {
            VkMemoryAllocateInfo info{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
            info.allocationSize=req.size; info.memoryTypeIndex=i;
            VkDeviceMemory memory;
            VK(vkAllocateMemory(dev,&info,nullptr,&memory));
            return memory;
        }
    throw std::runtime_error("No suitable Vulkan memory");
}
struct Buffer {
    VkBuffer buf;
    VkDeviceMemory mem;
    void *data;
    void make(size_t n,VkBufferUsageFlags flags) {
        VkBufferCreateInfo b{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
        b.size=n; b.usage=flags;
        VK(vkCreateBuffer(dev,&b,nullptr,&buf));
        VkMemoryRequirements req;
        vkGetBufferMemoryRequirements(dev,buf,&req);
        mem=allocate(req,VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT|VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
        VK(vkBindBufferMemory(dev,buf,mem,0));
        VK(vkMapMemory(dev,mem,0,n,0,&data));
    }
    void destroy() {
        vkUnmapMemory(dev,mem); vkDestroyBuffer(dev,buf,nullptr); vkFreeMemory(dev,mem,nullptr);
    }
} vertex,readback;
VkImageSubresourceRange colorRange{VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
void barrier(VkImage image,VkImageLayout from,VkImageLayout to,VkAccessFlags src,VkAccessFlags dst,
             VkPipelineStageFlags before,VkPipelineStageFlags after) {
    VkImageMemoryBarrier b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
    b.image=image; b.oldLayout=from; b.newLayout=to;
    b.srcAccessMask=src; b.dstAccessMask=dst;
    b.srcQueueFamilyIndex=b.dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED;
    b.subresourceRange=colorRange;
    vkCmdPipelineBarrier(cmd,before,after,0,0,nullptr,0,nullptr,1,&b);
}
void startCommands() {
    VK(vkResetCommandPool(dev,pool,0));
    VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    begin.flags=VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    VK(vkBeginCommandBuffer(cmd,&begin));
}
void makeSwap() {
    VkSurfaceCapabilitiesKHR caps;
    VK(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(gpu,surface,&caps));
    if(!(caps.supportedUsageFlags & VK_IMAGE_USAGE_TRANSFER_DST_BIT))
        throw std::runtime_error("Need presentable transfer destination");
    uint32_t n;
    VK(vkGetPhysicalDeviceSurfaceFormatsKHR(gpu,surface,&n,nullptr));
    std::vector<VkSurfaceFormatKHR> formats(n);
    VK(vkGetPhysicalDeviceSurfaceFormatsKHR(gpu,surface,&n,formats.data()));
    auto it=std::find_if(formats.begin(),formats.end(),[](auto f){return f.format==VK_FORMAT_B8G8R8A8_UNORM;});
    if(it==formats.end()) throw std::runtime_error("No BGRA8 UNORM surface");
    SDL_Vulkan_GetDrawableSize(window,&drawableW,&drawableH);
    size=caps.currentExtent;
    if(size.width==UINT32_MAX) {
        size.width=std::clamp(uint32_t(drawableW),caps.minImageExtent.width,caps.maxImageExtent.width);
        size.height=std::clamp(uint32_t(drawableH),caps.minImageExtent.height,caps.maxImageExtent.height);
    }
    resizePending=false;
    const double ratio=double(size.width)/size.height;
    cropW=std::clamp(int(720*ratio+1)&~1,1280,W);
    cropH=std::clamp(int(1280/ratio+1)&~1,720,H);
    VkSwapchainCreateInfoKHR s{VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR};
    s.surface=surface;
    s.minImageCount=std::max(3u,caps.minImageCount);
    if(caps.maxImageCount) s.minImageCount=std::min(s.minImageCount,caps.maxImageCount);
    s.imageFormat=it->format; s.imageColorSpace=it->colorSpace;
    s.imageExtent=size; s.imageArrayLayers=1;
    s.imageUsage=VK_IMAGE_USAGE_TRANSFER_DST_BIT|VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    s.preTransform=caps.currentTransform;
    s.compositeAlpha=VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
    s.presentMode=VK_PRESENT_MODE_FIFO_KHR; s.clipped=VK_TRUE;
    VK(vkCreateSwapchainKHR(dev,&s,nullptr,&swap));
    VK(vkGetSwapchainImagesKHR(dev,swap,&n,nullptr)); images.resize(n);
    VK(vkGetSwapchainImagesKHR(dev,swap,&n,images.data()));
    VkSemaphoreCreateInfo sem{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    ready.resize(n);
    for(auto &r:ready) VK(vkCreateSemaphore(dev,&sem,nullptr,&r));
    printf("surface=SDL_Vulkan_CreateSurface swapchain=%ux%u BGRA8 images=%u FIFO\n",size.width,size.height,n);
}
void dropSwap() {
    vkDeviceWaitIdle(dev);
    for(auto r:ready) vkDestroySemaphore(dev,r,nullptr);
    vkDestroySwapchainKHR(dev,swap,nullptr);
}
#ifndef PROBE
#include "passes.inl"
#endif
}
void vk_start(SDL_Window *win) {
    window=win;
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
    VK(vkCreateInstance(&create,nullptr,&instance));
    if(!SDL_Vulkan_CreateSurface(win,instance,&surface)) throw std::runtime_error(SDL_GetError());
    VK(vkEnumeratePhysicalDevices(instance,&n,nullptr));
    std::vector<VkPhysicalDevice> devices(n);
    VK(vkEnumeratePhysicalDevices(instance,&n,devices.data()));
    for(auto d:devices) {
        vkGetPhysicalDeviceQueueFamilyProperties(d,&n,nullptr);
        std::vector<VkQueueFamilyProperties> q(n);
        vkGetPhysicalDeviceQueueFamilyProperties(d,&n,q.data());
        for(uint32_t i=0;i<n;i++) {
            VkBool32 present;
            VK(vkGetPhysicalDeviceSurfaceSupportKHR(d,i,surface,&present));
            if(present && (q[i].queueFlags&VK_QUEUE_GRAPHICS_BIT)) { family=i; gpu=d; break; }
        }
        if(gpu) break;
    }
    if(!gpu) throw std::runtime_error("No Vulkan graphics/presentation queue");
    VkPhysicalDeviceProperties p; vkGetPhysicalDeviceProperties(gpu,&p);
    printf("Vulkan device=%s API=%u.%u.%u driver=0x%x queue=%u\n",p.deviceName,
        VK_VERSION_MAJOR(p.apiVersion),VK_VERSION_MINOR(p.apiVersion),VK_VERSION_PATCH(p.apiVersion),p.driverVersion,family);
    vkGetPhysicalDeviceMemoryProperties(gpu,&props);
    VK(vkEnumerateDeviceExtensionProperties(gpu,nullptr,&n,nullptr));
    ext.resize(n);
    VK(vkEnumerateDeviceExtensionProperties(gpu,nullptr,&n,ext.data()));
    exts={"VK_KHR_swapchain"};
    for(auto &e:ext) if(!strcmp(e.extensionName,"VK_KHR_portability_subset")) exts.push_back("VK_KHR_portability_subset");
    float priority=1;
    VkDeviceQueueCreateInfo q{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
    q.queueFamilyIndex=family; q.queueCount=1; q.pQueuePriorities=&priority;
    VkDeviceCreateInfo dc{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
    dc.queueCreateInfoCount=1; dc.pQueueCreateInfos=&q;
    dc.enabledExtensionCount=uint32_t(exts.size()); dc.ppEnabledExtensionNames=exts.data();
    VK(vkCreateDevice(gpu,&dc,nullptr,&dev));
    vkGetDeviceQueue(dev,family,0,&queue);
    makeSwap();
    VkCommandPoolCreateInfo pi{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
    pi.queueFamilyIndex=family;
    VK(vkCreateCommandPool(dev,&pi,nullptr,&pool));
    VkCommandBufferAllocateInfo ci{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
    ci.commandPool=pool; ci.commandBufferCount=1;
    VK(vkAllocateCommandBuffers(dev,&ci,&cmd));
    VkSemaphoreCreateInfo sem{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    VK(vkCreateSemaphore(dev,&sem,nullptr,&acquired));
    VkFenceCreateInfo fi{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    fi.flags=VK_FENCE_CREATE_SIGNALED_BIT;
    VK(vkCreateFence(dev,&fi,nullptr,&fence));
    vertex.make(maxVertices*sizeof(Vertex),VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    readback.make(W*H*4,VK_BUFFER_USAGE_TRANSFER_DST_BIT);
#ifndef PROBE
    setupPasses();
#endif
}
Vertex *vk_begin() {
    VK(vkWaitForFences(dev,1,&fence,VK_TRUE,UINT64_MAX));
    int w,h;
    SDL_Vulkan_GetDrawableSize(window,&w,&h);
    if(w>0 && h>0 && (w!=drawableW || h!=drawableH || resizePending)) {
        // Cocoa may deliver the drawable resize after the SDL event. Check
        // capabilities again on subsequent frames until the new size lands.
        VkSurfaceCapabilitiesKHR caps;
        VK(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(gpu,surface,&caps));
        if(caps.currentExtent.width && caps.currentExtent.height &&
           (caps.currentExtent.width!=size.width || caps.currentExtent.height!=size.height)) {
            dropSwap();makeSwap();
        }
    }
    VK(vkResetFences(dev,1,&fence));
    while(true) {
        auto r=vkAcquireNextImageKHR(dev,swap,UINT64_MAX,acquired,nullptr,&indexNow);
        if(r==VK_ERROR_OUT_OF_DATE_KHR){dropSwap();makeSwap();continue;}
        if(r==VK_SUBOPTIMAL_KHR)resizePending=true;
        VK(r); break;
    }
    startCommands();
    return static_cast<Vertex*>(vertex.data);
}
void vk_frame(const Frame &f,const char* capture) {
    auto image=images[indexNow];
    barrier(image,VK_IMAGE_LAYOUT_UNDEFINED,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,0,VK_ACCESS_TRANSFER_WRITE_BIT,
            VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT);
#ifdef PROBE
    VkClearColorValue c{{0.17f,0.32f,0.44f,1}};
    vkCmdClearColorImage(cmd,image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,&c,1,&colorRange);
#else
    drawPasses(f,image,capture!=nullptr);
#endif
    barrier(image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,VK_ACCESS_TRANSFER_WRITE_BIT,0,
            VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);
    VK(vkEndCommandBuffer(cmd));
    VkPipelineStageFlags wait=VK_PIPELINE_STAGE_TRANSFER_BIT;
    VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
    si.waitSemaphoreCount=1; si.pWaitSemaphores=&acquired; si.pWaitDstStageMask=&wait;
    si.commandBufferCount=1; si.pCommandBuffers=&cmd;
    si.signalSemaphoreCount=1; si.pSignalSemaphores=&ready[indexNow];
    VK(vkQueueSubmit(queue,1,&si,fence));
    VkPresentInfoKHR pi{VK_STRUCTURE_TYPE_PRESENT_INFO_KHR};
    pi.waitSemaphoreCount=1; pi.pWaitSemaphores=&ready[indexNow];
    pi.swapchainCount=1; pi.pSwapchains=&swap; pi.pImageIndices=&indexNow;
    auto r=vkQueuePresentKHR(queue,&pi);
    if(r==VK_SUBOPTIMAL_KHR)resizePending=true;
    if(r==VK_ERROR_OUT_OF_DATE_KHR) {dropSwap();makeSwap();}
    else {VK(r); if(!presents++) printf("vkQueuePresentKHR=%d vertices=%u\n",r,f.count);}
    if(capture) {
        VK(vkWaitForFences(dev,1,&fence,VK_TRUE,UINT64_MAX));
        auto file=fopen(capture,"wb");
        if(!file) throw std::runtime_error("Cannot save readback");
        fprintf(file,"P6\n%d %d\n255\n",cropW,cropH);
        auto rgba=static_cast<const unsigned char*>(readback.data);
        std::vector<unsigned char> rgb(cropW*cropH*3);
        for(int i=0;i<cropW*cropH;i++) memcpy(&rgb[i*3],rgba+4*i,3);
        fwrite(rgb.data(),1,rgb.size(),file); fclose(file);
        printf("vkCmdCopyImageToBuffer %s vertices=%u world=%u\n",strrchr(capture,'/')?strrchr(capture,'/')+1:capture,f.count,f.split);
    }
}
void vk_stop() {
    dropSwap();
#ifndef PROBE
    freePasses();
#endif
    vertex.destroy(); readback.destroy();
    vkDestroyFence(dev,fence,nullptr); vkDestroySemaphore(dev,acquired,nullptr);
    vkDestroyCommandPool(dev,pool,nullptr); vkDestroyDevice(dev,nullptr);
    vkDestroySurfaceKHR(instance,surface,nullptr); vkDestroyInstance(instance,nullptr);
    printf("Presented %d frames.\n",presents);
}
