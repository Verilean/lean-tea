/* The Postgres placeholder rewrite, run under AddressSanitizer in CI:
     cc -fsanitize=address -g c/tests/pg_rewrite_test.c -o pg_rewrite_test && ./pg_rewrite_test
   The buffer used to be sized at five bytes per input byte, which the
   10000th `?` and later outgrow; the large case overflowed the heap. */
#include "../leantea_pg_rewrite.h"

static int failures = 0;

static void expect(const char *name, const char *in, const char *want, size_t want_count) {
  size_t count = 0;
  char *out = rewrite_placeholders(in, &count);
  int ok = out && strcmp(out, want) == 0 && count == want_count;
  printf("%s %s\n", ok ? "ok  " : "FAIL", name);
  if (!ok) failures++;
  free(out);
}

int main(void) {
  expect("plain", "SELECT ?, ?", "SELECT $1, $2", 2);
  expect("quoted ? stays", "SELECT '?', \"?\", ?", "SELECT '?', \"?\", $1", 1);
  expect("doubled quote", "SELECT 'it''s ?', ?", "SELECT 'it''s ?', $1", 1);

  /* 15200 `?` then 1000 characters: past the old fixed-factor buffer. */
  size_t qs = 15200, tail = 1000;
  char *in = malloc(qs + tail + 1);
  memset(in, '?', qs);
  memset(in + qs, 'x', tail);
  in[qs + tail] = 0;
  size_t count = 0;
  char *out = rewrite_placeholders(in, &count);
  size_t want_len = 0;
  for (size_t i = 1; i <= qs; i++) want_len += 1 + (size_t)snprintf(NULL, 0, "%zu", i);
  want_len += tail;
  int ok = out && count == qs && strlen(out) == want_len &&
           strncmp(out, "$1$2$3", 6) == 0 && out[want_len - 1] == 'x';
  printf("%s many placeholders (%zu)\n", ok ? "ok  " : "FAIL", count);
  if (!ok) failures++;
  free(out);
  free(in);

  printf("%d failed\n", failures);
  return failures ? 1 : 0;
}
