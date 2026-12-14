/* leantea_pg_rewrite.h — the `?` → `$N` placeholder rewrite of
   leantea_postgres.c, on its own (no Lean, no libpq) so that
   c/tests/pg_rewrite_test.c can run it under AddressSanitizer. */
#ifndef LEANTEA_PG_REWRITE_H
#define LEANTEA_PG_REWRITE_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---------- ? → $N translator ----------

   Rewrites the SQL so each `?` becomes `$1`, `$2`, … in order.
   Counts the placeholders along the way for sanity-checking against
   the params array. Returns a malloc'd null-terminated string the
   caller must free; sets `*out_count` to the number of placeholders
   seen. Returns NULL on OOM. */
static char *rewrite_placeholders(const char *sql, size_t *out_count) {
  size_t sql_len = strlen(sql);
  /* Room for every `?` growing into `$N`: at most 21 bytes ("$" and 20
     digits) in place of 1. Counting first makes the bound exact, so the
     single-byte writes below cannot run past it (a fixed factor did, from
     the 10000th `?` on). */
  size_t qs = 0;
  for (size_t i = 0; i < sql_len; i++) if (sql[i] == '?') qs++;
  size_t cap = sql_len + qs * 20 + 1;
  char *out = (char *)malloc(cap);
  if (!out) return NULL;
  size_t oi = 0;
  size_t count = 0;
  int in_squote = 0;          /* inside '...' literal */
  int in_dquote = 0;          /* inside "..." identifier */
  for (size_t i = 0; i < sql_len; i++) {
    char c = sql[i];
    /* Toggle string-literal state — Postgres allows `''` to escape
       a single quote inside a literal. Same for double-quoted
       identifiers. */
    if (!in_dquote && c == '\'') {
      if (in_squote && i + 1 < sql_len && sql[i + 1] == '\'') {
        out[oi++] = c;
        out[oi++] = sql[++i];
        continue;
      }
      in_squote = !in_squote;
      out[oi++] = c;
      continue;
    }
    if (!in_squote && c == '"') {
      in_dquote = !in_dquote;
      out[oi++] = c;
      continue;
    }
    if (c == '?' && !in_squote && !in_dquote) {
      count++;
      int n = snprintf(out + oi, cap - oi, "$%zu", count);
      if (n < 0 || (size_t)n >= cap - oi) {
        free(out);
        return NULL;
      }
      oi += (size_t)n;
      continue;
    }
    out[oi++] = c;
  }
  out[oi] = '\0';
  *out_count = count;
  return out;
}

#endif /* LEANTEA_PG_REWRITE_H */
