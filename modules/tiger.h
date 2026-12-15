/*
 * Portable Tiger / Tiger Tree Hash / DC base32 helpers for the FlexHub runtime.
 *
 * Unlike the original 2008-era code these use fixed width integers and
 * explicit little-endian loads, so results are identical on i386, amd64,
 * arm, arm64 and big-endian machines.
 */
#ifndef FLEXHUB_TIGER_H
#define FLEXHUB_TIGER_H

#include <stddef.h>
#include <stdint.h>

#define TIGER_DIGEST_SIZE 24
#define TIGER_BLOCK_SIZE  64

typedef struct {
	uint64_t state[3];
	uint64_t length;                 /* total bytes hashed */
	unsigned char buf[TIGER_BLOCK_SIZE];
	size_t buflen;
} tiger_ctx;

void tiger_init(tiger_ctx *ctx);
void tiger_update(tiger_ctx *ctx, const void *data, size_t len);
/* digest is the 24 byte little-endian serialisation of the 3 state words */
void tiger_final(tiger_ctx *ctx, unsigned char digest[TIGER_DIGEST_SIZE]);
void tiger_hash(const void *data, size_t len, unsigned char digest[TIGER_DIGEST_SIZE]);

/* Tiger Tree Hash (THEX, 1024 byte leaves), as used by Direct Connect */
typedef struct tth_ctx tth_ctx;
tth_ctx *tth_new(void);
void tth_update(tth_ctx *ctx, const void *data, size_t len);
void tth_final(tth_ctx *ctx, unsigned char digest[TIGER_DIGEST_SIZE]); /* also frees ctx */

/* RFC 4648 base32 without padding (DC++ dialect) */
size_t dc_base32_encoded_len(size_t len);
void dc_base32_encode(const unsigned char *src, size_t len, char *dst); /* dst gets NUL */
/* DC++ decoder: skips characters outside the alphabet, accepts lower case */
void dc_base32_decode(const char *src, size_t srclen, unsigned char *dst, size_t dstlen);

#endif
