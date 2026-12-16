// Calling C, part 1: chooses libffi's made `ffi.h` for the system being
// built (made by libffi's own configure, unchanged; see README.md).
#if defined(__APPLE__)
#include "apple/ffi.h"
#elif defined(__linux__)
#include "linux/ffi.h"
#else
#error "CFFI: no made headers for this system"
#endif
