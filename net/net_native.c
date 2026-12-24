#include <dlfcn.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

#include "moonbit.h"

#define YTCTX_MAX_HTTP_BYTES (16L * 1024L * 1024L)
#define YTCTX_MAX_FILE_BYTES (16L * 1024L * 1024L)
#define YTCTX_MAX_TOKEN_BYTES 8192

/* Stable libcurl ABI constants (identical across libcurl 7.x / 8.x on macOS & Linux) */
#define YT_CURLOPT_WRITEDATA          10001
#define YT_CURLOPT_URL                10002
#define YT_CURLOPT_TIMEOUT            13
#define YT_CURLOPT_USERAGENT          10018
#define YT_CURLOPT_HTTPHEADER         10023
#define YT_CURLOPT_FOLLOWLOCATION     52
#define YT_CURLOPT_MAXREDIRS          68
#define YT_CURLOPT_CONNECTTIMEOUT     78
#define YT_CURLOPT_ACCEPT_ENCODING    10102
#define YT_CURLOPT_WRITEFUNCTION      20011
#define YT_CURLOPT_PROTOCOLS          181
#define YT_CURLOPT_REDIR_PROTOCOLS    182
#define YT_CURLOPT_PROTOCOLS_STR      10318
#define YT_CURLOPT_REDIR_PROTOCOLS_STR 10319
#define YT_CURLPROTO_HTTPS            2L
#define YT_CURLE_UNKNOWN_OPTION       48
#define YT_CURLINFO_RESPONSE_CODE     0x200002

typedef void *(*fn_curl_easy_init)(void);
typedef int (*fn_curl_easy_setopt)(void *, int, ...);
typedef int (*fn_curl_easy_perform)(void *);
typedef int (*fn_curl_easy_getinfo)(void *, int, ...);
typedef void (*fn_curl_easy_cleanup)(void *);
typedef void *(*fn_curl_slist_append)(void *, const char *);
typedef void (*fn_curl_slist_free_all)(void *);

typedef struct {
  int loaded;
  fn_curl_easy_init easy_init;
  fn_curl_easy_setopt easy_setopt;
  fn_curl_easy_perform easy_perform;
  fn_curl_easy_getinfo easy_getinfo;
  fn_curl_easy_cleanup easy_cleanup;
  fn_curl_slist_append slist_append;
  fn_curl_slist_free_all slist_free_all;
} ytctx_curl_api_t;

static ytctx_curl_api_t g_curl = {0};

static int ytctx_load_curl(void) {
  if (g_curl.loaded) return 1;
  static const char *candidates[] = {
#ifdef __APPLE__
    "/usr/lib/libcurl.4.dylib",
    "libcurl.4.dylib",
    "libcurl.dylib",
#else
    "libcurl.so.4",
    "libcurl.so",
    "libcurl-gnutls.so.4",
#endif
    NULL
  };
  void *h = NULL;
  for (int i = 0; candidates[i] != NULL; i++) {
    h = dlopen(candidates[i], RTLD_LAZY | RTLD_LOCAL);
    if (h) break;
  }
  if (!h) return 0;

  g_curl.easy_init = (fn_curl_easy_init)dlsym(h, "curl_easy_init");
  g_curl.easy_setopt = (fn_curl_easy_setopt)dlsym(h, "curl_easy_setopt");
  g_curl.easy_perform = (fn_curl_easy_perform)dlsym(h, "curl_easy_perform");
  g_curl.easy_getinfo = (fn_curl_easy_getinfo)dlsym(h, "curl_easy_getinfo");
  g_curl.easy_cleanup = (fn_curl_easy_cleanup)dlsym(h, "curl_easy_cleanup");
  g_curl.slist_append = (fn_curl_slist_append)dlsym(h, "curl_slist_append");
  g_curl.slist_free_all = (fn_curl_slist_free_all)dlsym(h, "curl_slist_free_all");

  if (!g_curl.easy_init || !g_curl.easy_setopt || !g_curl.easy_perform ||
      !g_curl.easy_getinfo || !g_curl.easy_cleanup ||
      !g_curl.slist_append || !g_curl.slist_free_all) {
    dlclose(h);
    return 0;
  }
  g_curl.loaded = 1;
  return 1;
}

typedef struct {
  char *data;
  size_t len;
  size_t cap;
  int overflow;
} ytctx_buf_t;

static size_t ytctx_write_cb(char *ptr, size_t size, size_t nmemb, void *userdata) {
  ytctx_buf_t *b = (ytctx_buf_t *)userdata;
  if (size == 0 || nmemb == 0) return 0;
  if (size > (size_t)YTCTX_MAX_HTTP_BYTES / nmemb) {
    b->overflow = 1;
    return 0;
  }
  size_t chunk = size * nmemb;
  if (b->len + chunk > (size_t)YTCTX_MAX_HTTP_BYTES) {
    b->overflow = 1;
    return 0;
  }
  if (b->len + chunk + 1 > b->cap) {
    size_t new_cap = b->cap ? b->cap * 2 : 8192;
    while (new_cap < b->len + chunk + 1) new_cap *= 2;
    if (new_cap > (size_t)YTCTX_MAX_HTTP_BYTES + 1) {
      new_cap = (size_t)YTCTX_MAX_HTTP_BYTES + 1;
    }
    char *next = (char *)realloc(b->data, new_cap);
    if (!next) {
      b->overflow = 1;
      return 0;
    }
    b->data = next;
    b->cap = new_cap;
  }
  memcpy(b->data + b->len, ptr, chunk);
  b->len += chunk;
  b->data[b->len] = '\0';
  return chunk;
}

/*
 * Perform an HTTPS-only GET via dynamically loaded libcurl.
 * `headers_lf`: optional '\n'-separated HTTP header lines (CR/LF-validated by caller).
 * Writes HTTP status code into `out_status[0]` (or negative error code on failure).
 */
MOONBIT_FFI_EXPORT moonbit_bytes_t ytctx_http_get(
    moonbit_bytes_t url,
    moonbit_bytes_t headers_lf,
    int timeout_sec,
    int follow_redirects,
    int *out_status) {
  if (!ytctx_load_curl()) {
    *out_status = -100;
    return moonbit_make_bytes(0, 0);
  }
  void *curl = g_curl.easy_init();
  if (!curl) {
    *out_status = -1;
    return moonbit_make_bytes(0, 0);
  }

  ytctx_buf_t buf = {NULL, 0, 0, 0};
  void *hdrs = NULL;
  int opt_err = 0;

  const char *hstr = (const char *)headers_lf;
  if (hstr && hstr[0] != '\0') {
    const char *p = hstr;
    while (*p != '\0') {
      const char *nl = strchr(p, '\n');
      size_t hlen = nl ? (size_t)(nl - p) : strlen(p);
      if (hlen > 0) {
        char *line = (char *)malloc(hlen + 1);
        if (!line) {
          opt_err = -101;
          goto fail;
        }
        memcpy(line, p, hlen);
        line[hlen] = '\0';
        void *next_hdrs = g_curl.slist_append(hdrs, line);
        free(line);
        if (!next_hdrs) {
          opt_err = -101;
          goto fail;
        }
        hdrs = next_hdrs;
      }
      if (!nl) break;
      p = nl + 1;
    }
  }

  /* Enforce HTTPS-only protocols & redirects (fallback to legacy bitmask on older libcurl) */
  int pr = g_curl.easy_setopt(curl, YT_CURLOPT_PROTOCOLS_STR, "https");
  if (pr == YT_CURLE_UNKNOWN_OPTION) {
    pr = g_curl.easy_setopt(curl, YT_CURLOPT_PROTOCOLS, YT_CURLPROTO_HTTPS);
  }
  int rpr = g_curl.easy_setopt(curl, YT_CURLOPT_REDIR_PROTOCOLS_STR, "https");
  if (rpr == YT_CURLE_UNKNOWN_OPTION) {
    rpr = g_curl.easy_setopt(curl, YT_CURLOPT_REDIR_PROTOCOLS, YT_CURLPROTO_HTTPS);
  }
  if (pr != 0 || rpr != 0) {
    opt_err = -102;
    goto fail;
  }

  if (g_curl.easy_setopt(curl, YT_CURLOPT_URL, (const char *)url) != 0 ||
      g_curl.easy_setopt(curl, YT_CURLOPT_FOLLOWLOCATION, follow_redirects ? 1L : 0L) != 0 ||
      g_curl.easy_setopt(curl, YT_CURLOPT_MAXREDIRS, follow_redirects ? 5L : 0L) != 0 ||
      g_curl.easy_setopt(curl, YT_CURLOPT_ACCEPT_ENCODING, "") != 0 ||
      g_curl.easy_setopt(curl, YT_CURLOPT_USERAGENT, "ytctx/0.1.2 (https://github.com/hiroyannnn/ytctx)") != 0 ||
      g_curl.easy_setopt(curl, YT_CURLOPT_TIMEOUT, (long)(timeout_sec > 0 ? timeout_sec : 20)) != 0 ||
      g_curl.easy_setopt(curl, YT_CURLOPT_CONNECTTIMEOUT, 10L) != 0 ||
      g_curl.easy_setopt(curl, YT_CURLOPT_WRITEFUNCTION, ytctx_write_cb) != 0 ||
      g_curl.easy_setopt(curl, YT_CURLOPT_WRITEDATA, &buf) != 0) {
    opt_err = -103;
    goto fail;
  }
  if (hdrs && g_curl.easy_setopt(curl, YT_CURLOPT_HTTPHEADER, hdrs) != 0) {
    opt_err = -103;
    goto fail;
  }

  int res = g_curl.easy_perform(curl);
  if (res != 0 || buf.overflow) {
    opt_err = buf.overflow ? -2 : -res;
    goto fail;
  }

  long http_code = 0;
  if (g_curl.easy_getinfo(curl, YT_CURLINFO_RESPONSE_CODE, &http_code) != 0) {
    opt_err = -104;
    goto fail;
  }
  *out_status = (int)http_code;

  if (hdrs) g_curl.slist_free_all(hdrs);
  g_curl.easy_cleanup(curl);

  if (buf.len > (size_t)INT32_MAX) {
    free(buf.data);
    *out_status = -2;
    return moonbit_make_bytes(0, 0);
  }
  int32_t out_len = (int32_t)buf.len;
  moonbit_bytes_t out = moonbit_make_bytes(out_len, 0);
  if (out_len > 0 && buf.data) {
    memcpy(out, buf.data, (size_t)out_len);
  }
  free(buf.data);
  return out;

fail:
  *out_status = opt_err;
  if (hdrs) g_curl.slist_free_all(hdrs);
  g_curl.easy_cleanup(curl);
  free(buf.data);
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT moonbit_bytes_t ytctx_read_file(moonbit_bytes_t path, int *out_ok) {
  FILE *f = fopen((const char *)path, "rb");
  if (!f) {
    *out_ok = 0;
    return moonbit_make_bytes(0, 0);
  }
  if (fseek(f, 0, SEEK_END) != 0) {
    fclose(f);
    *out_ok = 0;
    return moonbit_make_bytes(0, 0);
  }
  long sz = ftell(f);
  if (sz < 0 || sz > YTCTX_MAX_FILE_BYTES || sz > (long)INT32_MAX) {
    fclose(f);
    *out_ok = 0;
    return moonbit_make_bytes(0, 0);
  }
  if (fseek(f, 0, SEEK_SET) != 0) {
    fclose(f);
    *out_ok = 0;
    return moonbit_make_bytes(0, 0);
  }
  int32_t alloc_len = (int32_t)sz;
  moonbit_bytes_t buf = moonbit_make_bytes(alloc_len, 0);
  if (alloc_len > 0) {
    size_t nread = fread(buf, 1, (size_t)alloc_len, f);
    if (nread != (size_t)alloc_len) {
      fclose(f);
      moonbit_decref(buf);
      *out_ok = 0;
      return moonbit_make_bytes(0, 0);
    }
  }
  fclose(f);
  *out_ok = 1;
  return buf;
}

MOONBIT_FFI_EXPORT moonbit_bytes_t ytctx_read_stdin_secret(int *out_ok) {
  unsigned char tmp[YTCTX_MAX_TOKEN_BYTES + 1];
  size_t total = 0;
  while (total <= (size_t)YTCTX_MAX_TOKEN_BYTES) {
    size_t want = (size_t)YTCTX_MAX_TOKEN_BYTES + 1 - total;
    size_t n = fread(tmp + total, 1, want, stdin);
    total += n;
    if (n == 0) break;
  }
  if (ferror(stdin) || total == 0 || total > (size_t)YTCTX_MAX_TOKEN_BYTES) {
    volatile unsigned char *vp = tmp;
    for (size_t i = 0; i < sizeof(tmp); i++) vp[i] = 0;
    *out_ok = 0;
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t res = moonbit_make_bytes((int32_t)total, 0);
  memcpy(res, tmp, total);
  volatile unsigned char *vp = tmp;
  for (size_t i = 0; i < sizeof(tmp); i++) vp[i] = 0;
  *out_ok = 1;
  return res;
}

MOONBIT_FFI_EXPORT void ytctx_write_stderr(moonbit_bytes_t data, int len) {
  if (len > 0) {
    size_t _ignored = fwrite(data, 1, (size_t)len, stderr);
    (void)_ignored;
    fflush(stderr);
  }
}

MOONBIT_FFI_EXPORT moonbit_bytes_t ytctx_utc_date_offset(int days_ago) {
  time_t now = time(NULL);
  time_t target = now - (time_t)days_ago * 86400;
  struct tm tm_buf;
#ifdef _WIN32
  gmtime_s(&tm_buf, &target);
#else
  gmtime_r(&target, &tm_buf);
#endif
  char out_s[16];
  int n = snprintf(out_s, sizeof(out_s), "%04d-%02d-%02d",
                   tm_buf.tm_year + 1900, tm_buf.tm_mon + 1, tm_buf.tm_mday);
  if (n < 0) n = 0;
  if (n > 15) n = 15;
  moonbit_bytes_t res = moonbit_make_bytes((int32_t)n, 0);
  if (n > 0) memcpy(res, out_s, (size_t)n);
  return res;
}

MOONBIT_FFI_EXPORT void ytctx_exit(int code) {
  exit(code);
}
