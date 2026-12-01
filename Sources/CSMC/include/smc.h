// AppleSMC user-client struct and command constants.
// Declared in C so the memory layout matches, byte for byte, what the kernel
// expects; Swift does not guarantee the layout of its own structs.

#ifndef TOPE_SMC_H
#define TOPE_SMC_H

#include <stddef.h>
#include <stdint.h>

/// Index of the AppleSMC user-client method that takes `SMCKeyData_t`.
#define KERNEL_INDEX_SMC 2

/// Command that reads the bytes of a key.
#define SMC_CMD_READ_BYTES 5
/// Command that writes the bytes of a key.
#define SMC_CMD_WRITE_BYTES 6
/// Command that returns the size and type of a key.
#define SMC_CMD_READ_KEYINFO 9

/// SMC firmware version (unused, but it takes its place in the struct).
typedef struct {
    uint8_t major;
    uint8_t minor;
    uint8_t build;
    uint8_t reserved;
    uint16_t release;
} SMCKeyData_vers_t;

/// Power limits (unused, but they take their place in the struct).
typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCKeyData_pLimitData_t;

/// Size, type and attributes of a key.
typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyData_keyInfo_t;

/// Input and output struct of every AppleSMC call.
///
/// This is the classic `smc.c` layout. One-byte fields are `uint8_t` so Swift
/// sees them as `UInt8`.
typedef struct {
    uint32_t key;
    SMCKeyData_vers_t vers;
    SMCKeyData_pLimitData_t pLimitData;
    SMCKeyData_keyInfo_t keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCKeyData_t;

// Size and offsets measured with a read-only probe.
// Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro). If they change, SMC calls
// would read or write garbage, so the build must fail.
_Static_assert(sizeof(SMCKeyData_t) == 80, "SMCKeyData_t must be 80 bytes");
_Static_assert(offsetof(SMCKeyData_t, keyInfo) == 28, "keyInfo must be at byte 28");
_Static_assert(offsetof(SMCKeyData_t, result) == 40, "result must be at byte 40");
_Static_assert(offsetof(SMCKeyData_t, data8) == 42, "data8 must be at byte 42");
_Static_assert(offsetof(SMCKeyData_t, data32) == 44, "data32 must be at byte 44");
_Static_assert(offsetof(SMCKeyData_t, bytes) == 48, "bytes must be at byte 48");

#endif
