#include "CapHID.h"
#include <IOKit/IOKitLib.h>
#include <IOKit/hidsystem/IOHIDLib.h>
#include <IOKit/hidsystem/IOHIDParameter.h>
#include <IOKit/hidsystem/IOHIDShared.h>

uint32_t cap_open_keyboard(void) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass));
    if (!service) return 0;
    io_connect_t connection = IO_OBJECT_NULL;
    kern_return_t result = IOServiceOpen(service, mach_task_self(), kIOHIDParamConnectType, &connection);
    IOObjectRelease(service);
    return result == KERN_SUCCESS ? connection : 0;
}

bool cap_read_caps_lock(uint32_t connection, bool *enabled) {
    return connection && IOHIDGetModifierLockState(connection, kIOHIDCapsLockState, enabled) == KERN_SUCCESS;
}

bool cap_write_caps_lock(uint32_t connection, bool enabled) {
    return connection && IOHIDSetModifierLockState(connection, kIOHIDCapsLockState, enabled) == KERN_SUCCESS;
}

void cap_close_keyboard(uint32_t connection) {
    if (connection) IOServiceClose(connection);
}
