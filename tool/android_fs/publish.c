// Android app data disallows hard links. Publish the already synced temporary
// file atomically, retaining the kernel's no-overwrite contract under races.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/fs.h>
#include <node_api.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

static bool read_path(napi_env env, napi_value value, char *path) {
  size_t size;
  return napi_get_value_string_utf8(env, value, NULL, 0, &size) == napi_ok &&
         size > 0 && size < PATH_MAX &&
         napi_get_value_string_utf8(env, value, path, PATH_MAX, NULL) == napi_ok &&
         strlen(path) == size;
}

static napi_value publish(napi_env env, napi_callback_info info) {
  size_t count = 2;
  napi_value args[2], result;
  char from[PATH_MAX], to[PATH_MAX];
  if (napi_get_cb_info(env, info, &count, args, NULL, NULL) != napi_ok ||
      count != 2 || !read_path(env, args[0], from) || !read_path(env, args[1], to)) {
    napi_throw_type_error(env, "EINVAL", "Expected two valid file paths");
    return NULL;
  }
  // bionic exposes the libc wrapper only on newer Android APIs.
  int error = syscall(SYS_renameat2, AT_FDCWD, from, AT_FDCWD, to,
                      RENAME_NOREPLACE) == 0 ? 0 : errno;
  if (napi_create_int32(env, error, &result) != napi_ok) return NULL;
  return result;
}

NAPI_MODULE_INIT() {
  (void)exports;
  napi_value fn;
  if (napi_create_function(env, "publish", NAPI_AUTO_LENGTH, publish, NULL, &fn) != napi_ok)
    return NULL;
  return fn;
}
