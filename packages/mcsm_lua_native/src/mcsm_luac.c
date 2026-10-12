/*
** mcsm_lua_native: compile Lua source with stock Lua 5.2.3 (configured like GameApp.exe)
** and hand back the dumped chunk or the error text. Everything happens in C, in a fresh
** state per call, so no Lua error or longjmp ever crosses into Dart.
*/
#include <stdlib.h>
#include <string.h>

#include "lua.h"
#include "lauxlib.h"

#if defined(_WIN32)
#define MCSM_EXPORT __declspec(dllexport)
#else
#define MCSM_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

typedef struct {
  char *buf;
  size_t len, cap;
  int failed;
} Buf;

static int add(Buf *b, const void *p, size_t n) {
  if (b->len + n > b->cap) {
    size_t cap = b->cap ? b->cap : 256;
    char *nb;
    while (cap < b->len + n) cap *= 2;
    nb = (char *)realloc(b->buf, cap);
    if (nb == NULL) { b->failed = 1; return 1; }
    b->buf = nb;
    b->cap = cap;
  }
  memcpy(b->buf + b->len, p, n);
  b->len += n;
  return 0;
}

static int writer(lua_State *L, const void *p, size_t sz, void *ud) {
  (void)L;
  return add((Buf *)ud, p, sz);
}

/* Compiles `len` bytes of Lua source as a text chunk named `name` in a fresh state.
   Returns 0 and the dumped chunk (host layout) in *out, 1 (syntax error) or 4 (memory)
   with the error message in *out. *out is malloc'd; release it with mcsm_luac_free. */
MCSM_EXPORT int mcsm_luac_compile(const char *src, size_t len, const char *name,
                                  char **out, size_t *outlen) {
  Buf b = {NULL, 0, 0, 0};
  int status;
  lua_State *L = luaL_newstate();
  if (L == NULL) {
    *out = NULL;
    *outlen = 0;
    return 4;
  }
  status = luaL_loadbufferx(L, src, len, name, "t");
  if (status == LUA_OK) {
    lua_dump(L, writer, &b);
    status = b.failed ? 4 : 0;
  } else {
    size_t n = 0;
    const char *m = lua_tolstring(L, -1, &n);
    if (m == NULL) { m = "(no message)"; n = strlen(m); }
    add(&b, m, n);
    status = (status == LUA_ERRMEM || b.failed) ? 4 : 1;
  }
  lua_close(L);
  *out = b.buf;
  *outlen = b.len;
  return status;
}

MCSM_EXPORT void mcsm_luac_free(void *p) { free(p); }
