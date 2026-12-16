// Calling C, part 1: chooses libffi's made `fficonfig.h` for the system
// being built (made by libffi's own configure, unchanged; see README.md).
#if defined(__APPLE__)
#include "apple/fficonfig.h"
#elif defined(__linux__)
#include "linux/fficonfig.h"
#else
#error "CFFI: no made headers for this system"
#endif
