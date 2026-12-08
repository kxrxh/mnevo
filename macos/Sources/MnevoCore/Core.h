#ifndef MNEVO_CORE_H
#define MNEVO_CORE_H

#include <stdint.h>
#include <stddef.h>
void *ck_open(const char *path);
void ck_close(void *store);
const char *ck_error(void);
int32_t ck_begin(void *store, const char *title, const char *kind);
int32_t ck_add(void *store, uint32_t item, const char *kind, const uint8_t *data, size_t size);
int64_t ck_commit(void *store);
int32_t ck_abort(void *store);
char *ck_json(void *store, const char *operation, int64_t id, const char *query);
void ck_string_free(char *value);
uint8_t *ck_read(void *store, int64_t id, uint32_t item, const char *kind, size_t *size);
void ck_bytes_free(uint8_t *value, size_t size);

int32_t ck_set_thumbnail(void *store, const uint8_t *data, size_t size);

int32_t ck_set_preview(void *store, const char *kind, const char *detail, const uint8_t *data, size_t size);
char *ck_plain_html(const uint8_t *data, size_t size);

#endif
