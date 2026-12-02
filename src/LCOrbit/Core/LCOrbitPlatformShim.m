// Runtime shim for compiler-rt availability builtins.
//
// Clang lowers `@available` / `__builtin_available` down to a call to
// `__isPlatformVersionAtLeast`, which normally comes from the platform's
// compiler-rt builtins library. A cross toolchain built for Windows/Linux only
// ships host builtins, so that symbol is missing at load time and dyld refuses
// the dylib with "symbol not found in flat namespace".
//
// The contract is simple: report whether the running OS is at least the given
// version. Platform ids are ignored because this dylib only ever loads on iOS.
//
// The C name differs from the emitted symbol on purpose: clang treats
// `__isPlatformVersionAtLeast` itself as a builtin and would fold the
// definition away instead of exporting it.
#import <Foundation/Foundation.h>
#include <stdint.h>

int fmPlatformVersionAtLeast(uint32_t platform, uint32_t major, uint32_t minor, uint32_t subminor)
    __asm__("___isPlatformVersionAtLeast");

int fmPlatformVersionAtLeast(uint32_t platform, uint32_t major, uint32_t minor, uint32_t subminor) {
    (void)platform;
    NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
    if((uint32_t)version.majorVersion != major) return (uint32_t)version.majorVersion > major;
    if((uint32_t)version.minorVersion != minor) return (uint32_t)version.minorVersion > minor;
    return (uint32_t)version.patchVersion >= subminor;
}
