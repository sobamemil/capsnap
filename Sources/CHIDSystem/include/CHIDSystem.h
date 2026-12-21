#ifndef CHIDSYSTEM_H
#define CHIDSYSTEM_H

#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach.h>
#include <stdbool.h>
#include <stdint.h>

CF_ASSUME_NONNULL_BEGIN

// Opaque references mirroring the types declared in
// <IOKit/hidsystem/IOHIDEventSystemClient.h> and
// <IOKit/hidsystem/IOHIDServiceClient.h>.
typedef struct CF_BRIDGED_TYPE(id) __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef struct CF_BRIDGED_TYPE(id) __IOHIDServiceClient *IOHIDServiceClientRef;

// MARK: - IOHIDEventSystemClient
//
// `IOHIDEventSystemClientCreate` ships in IOKit.framework and is present in
// IOKit.tbd, but the Xcode 27.3 SDK exposes no header declaration for it
// (only `IOHIDEventSystemClientCreateSimpleClient` is declared). Declaring it
// here keeps the bridge compiling across SDK versions.

IOHIDEventSystemClientRef _Nullable IOHIDEventSystemClientCreate(CFAllocatorRef _Nullable allocator);

CFArrayRef _Nullable IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);

// MARK: - IOHIDServiceClient

CFTypeRef _Nullable IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef key);

Boolean IOHIDServiceClientSetProperty(IOHIDServiceClientRef service, CFStringRef key, CFTypeRef property);

CFTypeRef _Nullable IOHIDServiceClientGetRegistryID(IOHIDServiceClientRef service);

// MARK: - IOHIDSetModifierLockState

// `io_connect_t` is an alias of `mach_port_t` on macOS. Using `mach_port_t`
// keeps this header free of the broader IOKit umbrella headers.
kern_return_t IOHIDSetModifierLockState(mach_port_t handle, int selector, bool state);

// MARK: - Bridge introspection (no system state is read or modified)

/// Number of IOKit HID symbols resolved by this bridge.
int CHIDSystemBridgedSymbolCount(void);

/// Static identifier of the bridge; never NULL.
const char *CHIDSystemBridgeIdentifier(void);

CF_ASSUME_NONNULL_END

#endif /* CHIDSYSTEM_H */
