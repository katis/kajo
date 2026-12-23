#!/bin/zsh
# Trial T4, beyond the rule: a Mac program that finds the table and its
# names in its own image (getsectiondata, as an app finds its native
# module) and calls crc32 through it.   t4-read.sh <links dir>
cd $1 || exit 1
cat > reader.c <<'C'
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <stdio.h>
#include <string.h>
int main(void) {
    const struct mach_header_64 *h = (const void *)_dyld_get_image_header(0);
    unsigned long n = 0, m = 0;
    void *const *t = (void *const *)getsectiondata(h, "__DATA_CONST", "__kajo_ffi", &n);
    const char *s = (const char *)getsectiondata(h, "__TEXT", "__kajo_ffi_names", &m);
    if (!t || !s) { puts("no table"); return 1; }
    for (unsigned long i = 0; i < n / 8; i++, s += strlen(s) + 1) {
        printf("entry %lu %s %s", i, s, t[i] ? "bound" : "nil");
        if (!strcmp(s, "crc32")) printf(" crc32('abc')=%lu", ((unsigned long (*)(unsigned long, const char *, unsigned))t[i])(0, "abc", 3));
        puts("");
    }
    return 0;
}
C
xcrun --sdk macosx clang -target arm64-apple-macos15.0 -O2 -dead_strip reader.c libtable-mac.a -Wl,-force_load,libtable-mac.a -o reader && ./reader; print rc=$?
