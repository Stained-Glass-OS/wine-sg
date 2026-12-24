/* vkkhrname-probe.c [MINOR]: vkGetDeviceBufferMemoryRequirementsKHR on a Vulkan 1.MINOR (2) instance's device with
 * VK_KHR_maintenance4, as Blender 5.x calls it (patches/sg/win32u/8963; test/vkkhrname-gate.sh). By w12apps1. */
#include <windows.h>
#include <stdio.h>
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
int main(int argc, char **argv)
{
    unsigned int minor = argc > 1 ? atoi(argv[1]) : 2; HMODULE m = LoadLibraryA("vulkan-1.dll");
    PFN_vkGetInstanceProcAddr gipa = (void *)GetProcAddress(m, "vkGetInstanceProcAddr"); PFN_vkGetDeviceProcAddr gdpa;
    VkApplicationInfo ai = {VK_STRUCTURE_TYPE_APPLICATION_INFO}; VkInstanceCreateInfo ici = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
    VkInstance inst; VkPhysicalDevice pd[8]; uint32_t n = 8; VkDevice dev; float prio = 1; const char *ext = "VK_KHR_maintenance4";
    VkDeviceQueueCreateInfo qi = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO}; VkPhysicalDeviceMaintenance4Features f = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_4_FEATURES};
    VkDeviceCreateInfo di = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO}; VkBufferCreateInfo bi = {VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
    VkDeviceBufferMemoryRequirements br = {VK_STRUCTURE_TYPE_DEVICE_BUFFER_MEMORY_REQUIREMENTS}; VkMemoryRequirements2 mr = {VK_STRUCTURE_TYPE_MEMORY_REQUIREMENTS_2};
    PFN_vkGetDeviceBufferMemoryRequirementsKHR get; VkPhysicalDeviceProperties p; VkResult r;
    ai.apiVersion = VK_MAKE_API_VERSION(0, 1, minor, 0); ici.pApplicationInfo = &ai;
    if ((r = ((PFN_vkCreateInstance)gipa(0, "vkCreateInstance"))(&ici, 0, &inst))) { printf("SKIP no instance %d\n", r); return 77; }
    ((PFN_vkEnumeratePhysicalDevices)gipa(inst, "vkEnumeratePhysicalDevices"))(inst, &n, pd); if (!n) { printf("SKIP no device\n"); return 77; }
    ((PFN_vkGetPhysicalDeviceProperties)gipa(inst, "vkGetPhysicalDeviceProperties"))(pd[0], &p); printf("device %s, instance 1.%u\n", p.deviceName, minor);
    qi.queueCount = 1; qi.pQueuePriorities = &prio; f.maintenance4 = VK_TRUE; di.pNext = &f; di.queueCreateInfoCount = 1; di.pQueueCreateInfos = &qi; di.enabledExtensionCount = 1; di.ppEnabledExtensionNames = &ext;
    if ((r = ((PFN_vkCreateDevice)gipa(inst, "vkCreateDevice"))(pd[0], &di, 0, &dev))) { printf("SKIP device %d\n", r); return 77; }
    gdpa = (void *)gipa(inst, "vkGetDeviceProcAddr"); get = (void *)gdpa(dev, "vkGetDeviceBufferMemoryRequirementsKHR"); printf("KHR name %s\n", get ? "found" : "missing"); fflush(stdout);
    if (!get) return 1;
    bi.size = 4096; bi.usage = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT; br.pCreateInfo = &bi; get(dev, &br, &mr);
    printf("%s size %u\n", mr.memoryRequirements.size >= 4096 ? "PASS" : "FAIL", (unsigned)mr.memoryRequirements.size); return mr.memoryRequirements.size < 4096;
}
