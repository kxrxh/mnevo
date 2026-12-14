#ifndef MNEVO_CORE_H
#define MNEVO_CORE_H

#include <stddef.h>
#include <stdint.h>

/* Keep each store on one serial storage queue. */
void *ck_open(const char *path);
void ck_close(void *store);

/* Borrowed error text: copy it on the calling thread before the next failure. */
const char *ck_error(void);
int32_t ck_error_retryable(void);

/* Save one clipboard change atomically. Abort a failed capture before retrying. */
int32_t ck_begin(void *store, const char *title, const char *kind);
int32_t ck_add(void *store, uint32_t item, const char *kind,
               const uint8_t *data, size_t size);
int32_t ck_set_thumbnail(void *store, const uint8_t *data, size_t size);
int32_t ck_set_preview(void *store, const char *kind, const char *detail,
                       const uint8_t *data, size_t size);
int64_t ck_commit(void *store);
/* A zero limit keeps all unpinned history; failed cleanup leaves capture abortable. */
int64_t ck_commit_with_limit(void *store, int64_t max_items);
int64_t ck_commit_with_limits(void *store, int64_t items, int64_t bytes, int64_t days);
int32_t ck_abort(void *store);

/* Metadata stays separate from full payload reads. */
char *ck_json(void *store, const char *operation, int64_t id, const char *query);
uint8_t *ck_read(void *store, int64_t id, uint32_t item, const char *kind, size_t *size);
char *ck_plain_html(const uint8_t *data, size_t size);

/* Returned strings/bytes belong to Rust. Free bytes with the exact returned size. */
void ck_string_free(char *value);
void ck_bytes_free(uint8_t *value, size_t size);

#endif
