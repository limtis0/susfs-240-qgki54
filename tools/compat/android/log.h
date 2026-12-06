/*
 * Minimal glibc stand-in for Android's <android/log.h>.
 *
 * The SUSFS userspace CLI includes this header but never calls the NDK
 * logging functions: its own log() macro in includes/susfs_defs.h writes to
 * stdout with printf(). This stub only has to satisfy the #include so the
 * sources compile against glibc.
 */
#ifndef SUSFS_COMPAT_ANDROID_LOG_H
#define SUSFS_COMPAT_ANDROID_LOG_H

#include <stdio.h>
#include <stdarg.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum android_LogPriority {
	ANDROID_LOG_UNKNOWN = 0,
	ANDROID_LOG_DEFAULT,
	ANDROID_LOG_VERBOSE,
	ANDROID_LOG_DEBUG,
	ANDROID_LOG_INFO,
	ANDROID_LOG_WARN,
	ANDROID_LOG_ERROR,
	ANDROID_LOG_FATAL,
	ANDROID_LOG_SILENT
} android_LogPriority;

static inline int __android_log_print(int prio, const char *tag,
				      const char *fmt, ...)
{
	va_list ap;
	int n;

	(void)prio;
	va_start(ap, fmt);
	if (tag && *tag)
		fprintf(stderr, "%s: ", tag);
	n = vfprintf(stderr, fmt, ap);
	va_end(ap);
	return n;
}

static inline int __android_log_write(int prio, const char *tag,
				      const char *text)
{
	return __android_log_print(prio, tag, "%s", text);
}

#ifdef __cplusplus
}
#endif

#endif /* SUSFS_COMPAT_ANDROID_LOG_H */
