#include "CHIDSystem.h"

// Taking the address of each bridged function forces the linker to resolve
// every symbol against IOKit.framework. `CHIDSystemBridgedSymbolCount` walks
// the table at runtime so the references survive dead-code stripping, while
// never calling into the HID system. Linking and inspecting the table
// therefore cannot mutate system state.

static const void *const kCHIDSystemSymbols[] = {
    (const void *)IOHIDEventSystemClientCreate,
    (const void *)IOHIDEventSystemClientCopyServices,
    (const void *)IOHIDServiceClientCopyProperty,
    (const void *)IOHIDServiceClientSetProperty,
    (const void *)IOHIDServiceClientGetRegistryID,
    (const void *)IOHIDSetModifierLockState,
};

int CHIDSystemBridgedSymbolCount(void) {
    const int symbolCount = (int)(sizeof(kCHIDSystemSymbols) / sizeof(kCHIDSystemSymbols[0]));
    int resolved = 0;

    for (int index = 0; index < symbolCount; index += 1) {
        if (kCHIDSystemSymbols[index] != NULL) {
            resolved += 1;
        }
    }

    return resolved;
}

const char *CHIDSystemBridgeIdentifier(void) {
    return "CHIDSystem 0.1.0 (IOKit HID bridge)";
}
