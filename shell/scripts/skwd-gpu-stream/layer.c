// Vulkan compatibility layer for skwd-paper's GPU transition stream.
//
// skwd-wall-vk exports transition frames as OPAQUE_FD Vulkan images and
// skwd-paper-plasma imports them into an OpenGL texture through
// GL_EXT_memory_object_fd. On Intel Gen20+ GPUs (Arc B-series/Lunar Lake/Panther
// Lake, xe driver) Mesa's Vulkan (ANV) and OpenGL (iris) drivers pick different
// tilings for the same image: VkExternalMemoryImageCreateInfo makes ANV prefer
// 4KB alignment (Tile4), while iris skips that preference for shared memory
// objects and picks the 64KB Tile64_XE2 layout. GL then samples a scrambled
// image.
//
// Dropping VkExternalMemoryImageCreateInfo from OPAQUE_FD images lets ANV
// select the same tiling as iris; the compat wrapper also sets
// INTEL_DEBUG=noccs so ANV keeps color compression off on the shared image.
// vkGetMemoryFdKHR still works because the memory is allocated with
// VkExportMemoryAllocateInfo. This file is intentionally self-contained so it
// builds without Vulkan headers.

#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

#define VKAPI_ATTR
#define VKAPI_CALL
#define VKAPI_PTR
#define EXPORT __attribute__((visibility("default")))

typedef int32_t VkResult;
typedef uint64_t VkImage;
typedef struct VkInstance_T *VkInstance;
typedef struct VkPhysicalDevice_T *VkPhysicalDevice;
typedef struct VkDevice_T *VkDevice;

#define VK_SUCCESS 0
#define VK_ERROR_INITIALIZATION_FAILED (-3)
#define VK_NULL_HANDLE 0

#define VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO 47
#define VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO 48
#define VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_IMAGE_CREATE_INFO 1000072001
#define VK_LAYER_LINK_INFO 0
#define VK_IMAGE_TILING_OPTIMAL 0
#define VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT 0x00000001u
#define VK_VENDOR_ID_INTEL 0x8086

typedef void (*PFN_vkVoidFunction)(void);
typedef PFN_vkVoidFunction (*PFN_vkGetInstanceProcAddr)(VkInstance, const char *);
typedef PFN_vkVoidFunction (*PFN_vkGetDeviceProcAddr)(VkDevice, const char *);

typedef struct VkBaseInStructure {
    int32_t sType;
    const struct VkBaseInStructure *pNext;
} VkBaseInStructure;

typedef struct VkCreateInfoPrefix {
    int32_t sType;
    const void *pNext;
} VkCreateInfoPrefix;

typedef struct VkExtent3D {
    uint32_t width;
    uint32_t height;
    uint32_t depth;
} VkExtent3D;

typedef struct VkImageCreateInfo {
    int32_t sType;
    const void *pNext;
    uint32_t flags;
    int32_t imageType;
    int32_t format;
    VkExtent3D extent;
    uint32_t mipLevels;
    uint32_t arrayLayers;
    int32_t samples;
    int32_t tiling;
    uint32_t usage;
    int32_t sharingMode;
    uint32_t queueFamilyIndexCount;
    const uint32_t *pQueueFamilyIndices;
    int32_t initialLayout;
} VkImageCreateInfo;

typedef struct VkExternalMemoryImageCreateInfo {
    int32_t sType;
    const void *pNext;
    uint32_t handleTypes;
} VkExternalMemoryImageCreateInfo;

typedef struct VkLayerInstanceLink {
    struct VkLayerInstanceLink *pNext;
    PFN_vkGetInstanceProcAddr pfnNextGetInstanceProcAddr;
    PFN_vkVoidFunction pfnNextGetPhysicalDeviceProcAddr;
} VkLayerInstanceLink;

typedef struct VkLayerInstanceCreateInfo {
    int32_t sType;
    const void *pNext;
    int32_t function;
    union {
        VkLayerInstanceLink *pLayerInfo;
        PFN_vkVoidFunction pfnSetInstanceLoaderData;
        struct {
            PFN_vkVoidFunction pfnLayerCreateDevice;
            PFN_vkVoidFunction pfnLayerDestroyDevice;
        } layerDevice;
        uint64_t loaderFeatures;
    } u;
} VkLayerInstanceCreateInfo;

typedef struct VkLayerDeviceLink {
    struct VkLayerDeviceLink *pNext;
    PFN_vkGetInstanceProcAddr pfnNextGetInstanceProcAddr;
    PFN_vkGetDeviceProcAddr pfnNextGetDeviceProcAddr;
} VkLayerDeviceLink;

typedef struct VkLayerDeviceCreateInfo {
    int32_t sType;
    const void *pNext;
    int32_t function;
    union {
        VkLayerDeviceLink *pLayerInfo;
        PFN_vkVoidFunction pfnSetDeviceLoaderData;
    } u;
} VkLayerDeviceCreateInfo;

typedef struct VkChainHeader {
    int32_t type;
    uint32_t version;
    uint32_t size;
} VkChainHeader;

typedef struct VkEnumerateInstanceExtensionPropertiesChain {
    VkChainHeader header;
    VkResult (*pfnNextLayer)(const struct VkEnumerateInstanceExtensionPropertiesChain *,
                             const char *, uint32_t *, void *);
    const struct VkEnumerateInstanceExtensionPropertiesChain *pNextLink;
} VkEnumerateInstanceExtensionPropertiesChain;

typedef struct VkEnumerateInstanceLayerPropertiesChain {
    VkChainHeader header;
    VkResult (*pfnNextLayer)(const struct VkEnumerateInstanceLayerPropertiesChain *,
                             uint32_t *, void *);
    const struct VkEnumerateInstanceLayerPropertiesChain *pNextLink;
} VkEnumerateInstanceLayerPropertiesChain;

typedef struct VkEnumerateInstanceVersionChain {
    VkChainHeader header;
    VkResult (*pfnNextLayer)(const struct VkEnumerateInstanceVersionChain *, uint32_t *);
    const struct VkEnumerateInstanceVersionChain *pNextLink;
} VkEnumerateInstanceVersionChain;

typedef struct VkNegotiateLayerInterface {
    int32_t sType;
    void *pNext;
    uint32_t loaderLayerInterfaceVersion;
    PFN_vkGetInstanceProcAddr pfnGetInstanceProcAddr;
    PFN_vkGetDeviceProcAddr pfnGetDeviceProcAddr;
    PFN_vkVoidFunction pfnGetPhysicalDeviceProcAddr;
} VkNegotiateLayerInterface;

typedef VkResult (*PFN_CreateInstance)(const void *, const void *, VkInstance *);
typedef VkResult (*PFN_CreateDevice)(VkPhysicalDevice, const void *, const void *, VkDevice *);
typedef VkResult (*PFN_CreateImage)(VkDevice, const VkImageCreateInfo *, const void *, VkImage *);
typedef void (*PFN_GetPhysicalDeviceProperties)(VkPhysicalDevice, void *);

typedef struct VkPhysicalDevicePropertiesPrefix {
    uint32_t apiVersion;
    uint32_t driverVersion;
    uint32_t vendorID;
} VkPhysicalDevicePropertiesPrefix;

EXPORT VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL layer_GetDeviceProcAddr(VkDevice device,
        const char *name);
EXPORT VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL layer_GetInstanceProcAddr(VkInstance instance,
        const char *name);
EXPORT VKAPI_ATTR VkResult VKAPI_CALL vkNegotiateLoaderLayerInterfaceVersion(
        VkNegotiateLayerInterface *version);

static PFN_vkGetInstanceProcAddr g_next_gipa = NULL;
static PFN_vkGetDeviceProcAddr g_next_gdpa = NULL;
static PFN_CreateImage g_next_create_image = NULL;
static VkInstance g_instance = VK_NULL_HANDLE;
static int g_intel_device = 0;

static VkLayerInstanceCreateInfo *instance_link(const void *pNext) {
    const VkBaseInStructure *node = (const VkBaseInStructure *)pNext;
    while (node) {
        if (node->sType == VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO) {
            VkLayerInstanceCreateInfo *info = (VkLayerInstanceCreateInfo *)node;
            if (info->function == VK_LAYER_LINK_INFO) {
                return info;
            }
        }
        node = node->pNext;
    }
    return NULL;
}

static VkLayerDeviceCreateInfo *device_link(const void *pNext) {
    const VkBaseInStructure *node = (const VkBaseInStructure *)pNext;
    while (node) {
        if (node->sType == VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO) {
            VkLayerDeviceCreateInfo *info = (VkLayerDeviceCreateInfo *)node;
            if (info->function == VK_LAYER_LINK_INFO) {
                return info;
            }
        }
        node = node->pNext;
    }
    return NULL;
}

static VkResult create_instance(const void *pCreateInfo, const void *pAllocator,
                                VkInstance *pInstance) {
    const VkCreateInfoPrefix *info = (const VkCreateInfoPrefix *)pCreateInfo;
    VkLayerInstanceCreateInfo *link = instance_link(info->pNext);
    if (!link) {
        return VK_ERROR_INITIALIZATION_FAILED;
    }
    g_next_gipa = link->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    link->u.pLayerInfo = link->u.pLayerInfo->pNext;
    PFN_CreateInstance create = (PFN_CreateInstance)g_next_gipa(NULL, "vkCreateInstance");
    if (!create) {
        return VK_ERROR_INITIALIZATION_FAILED;
    }
    VkResult result = create(pCreateInfo, pAllocator, pInstance);
    if (result == VK_SUCCESS) {
        g_instance = *pInstance;
    }
    return result;
}

static VkResult create_device(VkPhysicalDevice gpu, const void *pCreateInfo,
                              const void *pAllocator, VkDevice *pDevice) {
    const VkCreateInfoPrefix *info = (const VkCreateInfoPrefix *)pCreateInfo;
    VkLayerDeviceCreateInfo *link = device_link(info->pNext);
    if (!link) {
        return VK_ERROR_INITIALIZATION_FAILED;
    }
    PFN_vkGetDeviceProcAddr next_gdpa = link->u.pLayerInfo->pfnNextGetDeviceProcAddr;
    PFN_vkGetInstanceProcAddr next_gipa = link->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    link->u.pLayerInfo = link->u.pLayerInfo->pNext;
    PFN_CreateDevice create = (PFN_CreateDevice)next_gipa(g_instance, "vkCreateDevice");
    if (!create) {
        return VK_ERROR_INITIALIZATION_FAILED;
    }
    VkResult result = create(gpu, pCreateInfo, pAllocator, pDevice);
    if (result == VK_SUCCESS) {
        g_next_gdpa = next_gdpa;
        g_next_create_image = (PFN_CreateImage)next_gdpa(*pDevice, "vkCreateImage");
        g_intel_device = 0;
        PFN_GetPhysicalDeviceProperties props_fn =
            (PFN_GetPhysicalDeviceProperties)next_gipa(g_instance,
                                                       "vkGetPhysicalDeviceProperties");
        if (props_fn) {
            unsigned char storage[1024];
            memset(storage, 0, sizeof(storage));
            props_fn(gpu, storage);
            const VkPhysicalDevicePropertiesPrefix *props =
                (const VkPhysicalDevicePropertiesPrefix *)storage;
            g_intel_device = props->vendorID == VK_VENDOR_ID_INTEL;
        }
    }
    return result;
}

static VkResult create_image(VkDevice device, const VkImageCreateInfo *pCreateInfo,
                             const void *pAllocator, VkImage *pImage) {
    if (!g_next_create_image) {
        return VK_ERROR_INITIALIZATION_FAILED;
    }
    if (!g_intel_device || pCreateInfo->tiling != VK_IMAGE_TILING_OPTIMAL) {
        return g_next_create_image(device, pCreateInfo, pAllocator, pImage);
    }
    // skwd-wall-vk chains the external-memory struct as the first pNext entry of
    // its stream export images; leave any other shape untouched.
    const VkBaseInStructure *head = (const VkBaseInStructure *)pCreateInfo->pNext;
    if (!head || head->sType != VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_IMAGE_CREATE_INFO) {
        return g_next_create_image(device, pCreateInfo, pAllocator, pImage);
    }
    const VkExternalMemoryImageCreateInfo *external =
        (const VkExternalMemoryImageCreateInfo *)head;
    if (!(external->handleTypes & VK_EXTERNAL_MEMORY_HANDLE_TYPE_OPAQUE_FD_BIT)) {
        return g_next_create_image(device, pCreateInfo, pAllocator, pImage);
    }
    VkImageCreateInfo copy = *pCreateInfo;
    copy.pNext = external->pNext;
    return g_next_create_image(device, &copy, pAllocator, pImage);
}

static VkResult enumerate_instance_extensions(
        const VkEnumerateInstanceExtensionPropertiesChain *chain, const char *layer_name,
        uint32_t *count, void *properties) {
    if (layer_name && !strcmp(layer_name, "VK_LAYER_SKWD_gpu_stream")) {
        if (count) {
            *count = 0;
        }
        return VK_SUCCESS;
    }
    return chain->pfnNextLayer(chain->pNextLink, layer_name, count, properties);
}

static VkResult enumerate_instance_layers(
        const VkEnumerateInstanceLayerPropertiesChain *chain, uint32_t *count, void *properties) {
    return chain->pfnNextLayer(chain->pNextLink, count, properties);
}

static VkResult enumerate_instance_version(const VkEnumerateInstanceVersionChain *chain,
                                           uint32_t *version) {
    return chain->pfnNextLayer(chain->pNextLink, version);
}

EXPORT VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL layer_GetDeviceProcAddr(VkDevice device,
        const char *name) {
    if (!strcmp(name, "vkGetDeviceProcAddr")) {
        return (PFN_vkVoidFunction)layer_GetDeviceProcAddr;
    }
    if (!strcmp(name, "vkCreateImage")) {
        return (PFN_vkVoidFunction)create_image;
    }
    return g_next_gdpa ? g_next_gdpa(device, name) : NULL;
}

EXPORT VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL layer_GetInstanceProcAddr(VkInstance instance,
        const char *name) {
    if (!strcmp(name, "vkGetInstanceProcAddr")) {
        return (PFN_vkVoidFunction)layer_GetInstanceProcAddr;
    }
    if (!strcmp(name, "vkCreateInstance")) {
        return (PFN_vkVoidFunction)create_instance;
    }
    if (!strcmp(name, "vkCreateDevice")) {
        return (PFN_vkVoidFunction)create_device;
    }
    if (!strcmp(name, "vkEnumerateInstanceExtensionProperties")) {
        return (PFN_vkVoidFunction)enumerate_instance_extensions;
    }
    if (!strcmp(name, "vkEnumerateInstanceLayerProperties")) {
        return (PFN_vkVoidFunction)enumerate_instance_layers;
    }
    if (!strcmp(name, "vkEnumerateInstanceVersion")) {
        return (PFN_vkVoidFunction)enumerate_instance_version;
    }
    return g_next_gipa ? g_next_gipa(instance, name) : NULL;
}

EXPORT VKAPI_ATTR VkResult VKAPI_CALL vkNegotiateLoaderLayerInterfaceVersion(
        VkNegotiateLayerInterface *version) {
    if (version->loaderLayerInterfaceVersion > 2) {
        version->loaderLayerInterfaceVersion = 2;
    }
    version->pfnGetInstanceProcAddr = layer_GetInstanceProcAddr;
    version->pfnGetDeviceProcAddr = layer_GetDeviceProcAddr;
    version->pfnGetPhysicalDeviceProcAddr = NULL;
    return VK_SUCCESS;
}
