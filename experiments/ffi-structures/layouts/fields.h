// Each structure's fields as a binding's author would copy them from the
// header, in order. T(name, C type, fields); a field is V(name, kind),
// A(name, count, kind) or N(name, kinds of the structure inside).
#define _GNU_SOURCE 1
#include <dirent.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <pwd.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/time.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <sys/utsname.h>
#include <termios.h>
#include <time.h>
#include <zlib.h>
#ifdef __APPLE__
#include <CoreGraphics/CoreGraphics.h>
#endif

#define I8 1
#define U8 2
#define I16 3
#define U16 4
#define I32 5
#define U32 6
#define I64 7
#define U64 8
#define F32 9
#define F64 10
#define PTR 11
#define TWO(a, b) 12, a, b, 13
#define TS TWO(I64, I64)

#ifdef __APPLE__
#define TV TWO(I64, I32)
#define DIFFERING(T) \
  T(timeval, struct timeval, V(tv_sec, I64) V(tv_usec, I32)) \
  T(stat, struct stat, V(st_dev, I32) V(st_mode, U16) V(st_nlink, U16) V(st_ino, U64) V(st_uid, U32) V(st_gid, U32) V(st_rdev, I32) \
    N(st_atimespec, TS) N(st_mtimespec, TS) N(st_ctimespec, TS) N(st_birthtimespec, TS) V(st_size, I64) V(st_blocks, I64) \
    V(st_blksize, I32) V(st_flags, U32) V(st_gen, U32) V(st_lspare, I32) A(st_qspare, 2, I64)) \
  T(sockaddr_in, struct sockaddr_in, V(sin_len, U8) V(sin_family, U8) V(sin_port, U16) N(sin_addr, 12, U32, 13) A(sin_zero, 8, I8)) \
  T(sockaddr_in6, struct sockaddr_in6, V(sin6_len, U8) V(sin6_family, U8) V(sin6_port, U16) V(sin6_flowinfo, U32) \
    N(sin6_addr, 12, 14, 4, 0, U32, 13) V(sin6_scope_id, U32)) \
  T(sockaddr_un, struct sockaddr_un, V(sun_len, U8) V(sun_family, U8) A(sun_path, 104, I8)) \
  T(addrinfo, struct addrinfo, V(ai_flags, I32) V(ai_family, I32) V(ai_socktype, I32) V(ai_protocol, I32) V(ai_addrlen, U32) \
    V(ai_canonname, PTR) V(ai_addr, PTR) V(ai_next, PTR)) \
  T(passwd, struct passwd, V(pw_name, PTR) V(pw_passwd, PTR) V(pw_uid, U32) V(pw_gid, U32) V(pw_change, I64) V(pw_class, PTR) \
    V(pw_gecos, PTR) V(pw_dir, PTR) V(pw_shell, PTR) V(pw_expire, I64)) \
  T(utsname, struct utsname, A(sysname, 256, I8) A(nodename, 256, I8) A(release, 256, I8) A(version, 256, I8) A(machine, 256, I8)) \
  T(dirent, struct dirent, V(d_ino, U64) V(d_seekoff, U64) V(d_reclen, U16) V(d_namlen, U16) V(d_type, U8) A(d_name, 1024, I8)) \
  T(termios, struct termios, V(c_iflag, U64) V(c_oflag, U64) V(c_cflag, U64) V(c_lflag, U64) A(c_cc, 20, U8) V(c_ispeed, U64) V(c_ospeed, U64)) \
  T(statvfs, struct statvfs, V(f_bsize, U64) V(f_frsize, U64) V(f_blocks, U32) V(f_bfree, U32) V(f_bavail, U32) V(f_files, U32) \
    V(f_ffree, U32) V(f_favail, U32) V(f_fsid, U64) V(f_flag, U64) V(f_namemax, U64)) \
  T(CGPoint, CGPoint, V(x, F64) V(y, F64)) \
  T(CGSize, CGSize, V(width, F64) V(height, F64)) \
  T(CGRect, CGRect, N(origin, TWO(F64, F64)) N(size, TWO(F64, F64))) \
  T(CGAffineTransform, CGAffineTransform, V(a, F64) V(b, F64) V(c, F64) V(d, F64) V(tx, F64) V(ty, F64))
#else
#define TV TWO(I64, I64)
#define DIFFERING(T) \
  T(timeval, struct timeval, V(tv_sec, I64) V(tv_usec, I64)) \
  T(stat, struct stat, V(st_dev, U64) V(st_ino, U64) V(st_mode, U32) V(st_nlink, U32) V(st_uid, U32) V(st_gid, U32) V(st_rdev, U64) \
    V(__pad1, U64) V(st_size, I64) V(st_blksize, I32) V(__pad2, I32) V(st_blocks, I64) N(st_atim, TS) N(st_mtim, TS) N(st_ctim, TS) \
    A(__glibc_reserved, 2, I32)) \
  T(sockaddr_in, struct sockaddr_in, V(sin_family, U16) V(sin_port, U16) N(sin_addr, 12, U32, 13) A(sin_zero, 8, U8)) \
  T(sockaddr_in6, struct sockaddr_in6, V(sin6_family, U16) V(sin6_port, U16) V(sin6_flowinfo, U32) \
    N(sin6_addr, 12, 14, 4, 0, U32, 13) V(sin6_scope_id, U32)) \
  T(sockaddr_un, struct sockaddr_un, V(sun_family, U16) A(sun_path, 108, U8)) \
  T(addrinfo, struct addrinfo, V(ai_flags, I32) V(ai_family, I32) V(ai_socktype, I32) V(ai_protocol, I32) V(ai_addrlen, U32) \
    V(ai_addr, PTR) V(ai_canonname, PTR) V(ai_next, PTR)) \
  T(passwd, struct passwd, V(pw_name, PTR) V(pw_passwd, PTR) V(pw_uid, U32) V(pw_gid, U32) V(pw_gecos, PTR) V(pw_dir, PTR) V(pw_shell, PTR)) \
  T(utsname, struct utsname, A(sysname, 65, U8) A(nodename, 65, U8) A(release, 65, U8) A(version, 65, U8) A(machine, 65, U8) A(domainname, 65, U8)) \
  T(dirent, struct dirent, V(d_ino, U64) V(d_off, I64) V(d_reclen, U16) V(d_type, U8) A(d_name, 256, U8)) \
  T(termios, struct termios, V(c_iflag, U32) V(c_oflag, U32) V(c_cflag, U32) V(c_lflag, U32) V(c_line, U8) A(c_cc, 32, U8) V(c_ispeed, U32) V(c_ospeed, U32)) \
  T(statvfs, struct statvfs, V(f_bsize, U64) V(f_frsize, U64) V(f_blocks, U64) V(f_bfree, U64) V(f_bavail, U64) V(f_files, U64) \
    V(f_ffree, U64) V(f_favail, U64) V(f_fsid, U64) V(f_flag, U64) V(f_namemax, U64) V(f_type, U32) A(__f_spare, 5, I32))
#endif

#define ALIKE(T) \
  T(timespec, struct timespec, V(tv_sec, I64) V(tv_nsec, I64)) \
  T(tm, struct tm, V(tm_sec, I32) V(tm_min, I32) V(tm_hour, I32) V(tm_mday, I32) V(tm_mon, I32) V(tm_year, I32) V(tm_wday, I32) \
    V(tm_yday, I32) V(tm_isdst, I32) V(tm_gmtoff, I64) V(tm_zone, PTR)) \
  T(z_stream, z_stream, V(next_in, PTR) V(avail_in, U32) V(total_in, U64) V(next_out, PTR) V(avail_out, U32) V(total_out, U64) V(msg, PTR) \
    V(state, PTR) V(zalloc, PTR) V(zfree, PTR) V(opaque, PTR) V(data_type, I32) V(adler, U64) V(reserved, U64)) \
  T(div_t, div_t, V(quot, I32) V(rem, I32)) \
  T(ldiv_t, ldiv_t, V(quot, I64) V(rem, I64)) \
  T(rlimit, struct rlimit, V(rlim_cur, U64) V(rlim_max, U64)) \
  T(rusage, struct rusage, N(ru_utime, TV) N(ru_stime, TV) V(ru_maxrss, I64) V(ru_ixrss, I64) V(ru_idrss, I64) V(ru_isrss, I64) V(ru_minflt, I64) \
    V(ru_majflt, I64) V(ru_nswap, I64) V(ru_inblock, I64) V(ru_oublock, I64) V(ru_msgsnd, I64) V(ru_msgrcv, I64) V(ru_nsignals, I64) \
    V(ru_nvcsw, I64) V(ru_nivcsw, I64)) \
  T(pollfd, struct pollfd, V(fd, I32) V(events, I16) V(revents, I16)) \
  T(iovec, struct iovec, V(iov_base, PTR) V(iov_len, U64))

#define EVERY(T) ALIKE(T) DIFFERING(T)
