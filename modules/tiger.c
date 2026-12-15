/*
 * Portable Tiger hash, Tiger Tree Hash and DC base32.
 * Tiger algorithm by Ross Anderson and Eli Biham (public domain reference).
 */
#include <stdlib.h>
#include <string.h>

#include "tiger.h"
#include "tiger_sboxes.h"

#define t1 (tiger_sbox)
#define t2 (tiger_sbox + 256)
#define t3 (tiger_sbox + 256 * 2)
#define t4 (tiger_sbox + 256 * 3)

#define ROUND(a, b, c, x, mul) do {                                        \
	c ^= x;                                                            \
	a -= t1[(uint8_t)(c)] ^ t2[(uint8_t)((c) >> 16)] ^                 \
	     t3[(uint8_t)((c) >> 32)] ^ t4[(uint8_t)((c) >> 48)];          \
	b += t4[(uint8_t)((c) >> 8)] ^ t3[(uint8_t)((c) >> 24)] ^          \
	     t2[(uint8_t)((c) >> 40)] ^ t1[(uint8_t)((c) >> 56)];          \
	b *= mul;                                                          \
} while (0)

#define PASS(a, b, c, mul) do {        \
	ROUND(a, b, c, x0, mul);       \
	ROUND(b, c, a, x1, mul);       \
	ROUND(c, a, b, x2, mul);       \
	ROUND(a, b, c, x3, mul);       \
	ROUND(b, c, a, x4, mul);       \
	ROUND(c, a, b, x5, mul);       \
	ROUND(a, b, c, x6, mul);       \
	ROUND(b, c, a, x7, mul);       \
} while (0)

#define KEY_SCHEDULE do {                                   \
	x0 -= x7 ^ 0xA5A5A5A5A5A5A5A5ULL;                   \
	x1 ^= x0;                                           \
	x2 += x1;                                           \
	x3 -= x2 ^ ((~x1) << 19);                           \
	x4 ^= x3;                                           \
	x5 += x4;                                           \
	x6 -= x5 ^ ((~x4) >> 23);                           \
	x7 ^= x6;                                           \
	x0 += x7;                                           \
	x1 -= x0 ^ ((~x7) << 19);                           \
	x2 ^= x1;                                           \
	x3 += x2;                                           \
	x4 -= x3 ^ ((~x2) >> 23);                           \
	x5 ^= x4;                                           \
	x6 += x5;                                           \
	x7 -= x6 ^ 0x0123456789ABCDEFULL;                   \
} while (0)

static uint64_t load_le64(const unsigned char *p)
{
	return  (uint64_t)p[0]        | ((uint64_t)p[1] << 8)  |
	       ((uint64_t)p[2] << 16) | ((uint64_t)p[3] << 24) |
	       ((uint64_t)p[4] << 32) | ((uint64_t)p[5] << 40) |
	       ((uint64_t)p[6] << 48) | ((uint64_t)p[7] << 56);
}

static void store_le64(unsigned char *p, uint64_t v)
{
	int i;
	for (i = 0; i < 8; i++) p[i] = (unsigned char)(v >> (8 * i));
}

static void tiger_compress(const unsigned char block[TIGER_BLOCK_SIZE], uint64_t state[3])
{
	uint64_t a = state[0], b = state[1], c = state[2], tmpa;
	uint64_t aa, bb, cc;
	uint64_t x0 = load_le64(block),      x1 = load_le64(block + 8);
	uint64_t x2 = load_le64(block + 16), x3 = load_le64(block + 24);
	uint64_t x4 = load_le64(block + 32), x5 = load_le64(block + 40);
	uint64_t x6 = load_le64(block + 48), x7 = load_le64(block + 56);

	aa = a; bb = b; cc = c;
	PASS(a, b, c, 5);
	KEY_SCHEDULE;
	PASS(c, a, b, 7);
	KEY_SCHEDULE;
	PASS(b, c, a, 9);
	a ^= aa; b -= bb; c += cc;
	(void)tmpa;

	state[0] = a; state[1] = b; state[2] = c;
}

void tiger_init(tiger_ctx *ctx)
{
	ctx->state[0] = 0x0123456789ABCDEFULL;
	ctx->state[1] = 0xFEDCBA9876543210ULL;
	ctx->state[2] = 0xF096A5B4C3B2E187ULL;
	ctx->length = 0;
	ctx->buflen = 0;
}

void tiger_update(tiger_ctx *ctx, const void *data, size_t len)
{
	const unsigned char *p = (const unsigned char *)data;
	ctx->length += len;
	if (ctx->buflen) {
		size_t n = TIGER_BLOCK_SIZE - ctx->buflen;
		if (n > len) n = len;
		memcpy(ctx->buf + ctx->buflen, p, n);
		ctx->buflen += n; p += n; len -= n;
		if (ctx->buflen < TIGER_BLOCK_SIZE) return;
		tiger_compress(ctx->buf, ctx->state);
		ctx->buflen = 0;
	}
	while (len >= TIGER_BLOCK_SIZE) {
		tiger_compress(p, ctx->state);
		p += TIGER_BLOCK_SIZE; len -= TIGER_BLOCK_SIZE;
	}
	if (len) {
		memcpy(ctx->buf, p, len);
		ctx->buflen = len;
	}
}

void tiger_final(tiger_ctx *ctx, unsigned char digest[TIGER_DIGEST_SIZE])
{
	/* original Tiger padding: 0x01, zeros, 64-bit little-endian bit length */
	ctx->buf[ctx->buflen++] = 0x01;
	if (ctx->buflen > TIGER_BLOCK_SIZE - 8) {
		memset(ctx->buf + ctx->buflen, 0, TIGER_BLOCK_SIZE - ctx->buflen);
		tiger_compress(ctx->buf, ctx->state);
		ctx->buflen = 0;
	}
	memset(ctx->buf + ctx->buflen, 0, TIGER_BLOCK_SIZE - 8 - ctx->buflen);
	store_le64(ctx->buf + TIGER_BLOCK_SIZE - 8, ctx->length << 3);
	tiger_compress(ctx->buf, ctx->state);
	store_le64(digest,      ctx->state[0]);
	store_le64(digest + 8,  ctx->state[1]);
	store_le64(digest + 16, ctx->state[2]);
}

void tiger_hash(const void *data, size_t len, unsigned char digest[TIGER_DIGEST_SIZE])
{
	tiger_ctx ctx;
	tiger_init(&ctx);
	tiger_update(&ctx, data, len);
	tiger_final(&ctx, digest);
}

/* ------------------------------------------------------------------ */
/* Tiger Tree Hash                                                     */
/* ------------------------------------------------------------------ */

#define TTH_LEAF_SIZE 1024
#define TTH_MAX_LEVELS 64

struct tth_ctx {
	unsigned char leaf[TTH_LEAF_SIZE];
	size_t leaflen;
	uint64_t leaves;
	/* stack of pending nodes: level i holds a hash covering 2^i leaves */
	unsigned char node[TTH_MAX_LEVELS][TIGER_DIGEST_SIZE];
	int used[TTH_MAX_LEVELS];
};

static void tth_internal(const unsigned char *l, const unsigned char *r, unsigned char *out)
{
	tiger_ctx c;
	unsigned char prefix = 0x01;
	tiger_init(&c);
	tiger_update(&c, &prefix, 1);
	tiger_update(&c, l, TIGER_DIGEST_SIZE);
	tiger_update(&c, r, TIGER_DIGEST_SIZE);
	tiger_final(&c, out);
}

static void tth_push_leaf(tth_ctx *ctx)
{
	unsigned char h[TIGER_DIGEST_SIZE];
	tiger_ctx c;
	unsigned char prefix = 0x00;
	int lvl = 0;

	tiger_init(&c);
	tiger_update(&c, &prefix, 1);
	tiger_update(&c, ctx->leaf, ctx->leaflen);
	tiger_final(&c, h);
	ctx->leaves++;
	ctx->leaflen = 0;

	while (lvl < TTH_MAX_LEVELS && ctx->used[lvl]) {
		tth_internal(ctx->node[lvl], h, h);
		ctx->used[lvl] = 0;
		lvl++;
	}
	memcpy(ctx->node[lvl], h, TIGER_DIGEST_SIZE);
	ctx->used[lvl] = 1;
}

tth_ctx *tth_new(void)
{
	return (tth_ctx *)calloc(1, sizeof(tth_ctx));
}

void tth_update(tth_ctx *ctx, const void *data, size_t len)
{
	const unsigned char *p = (const unsigned char *)data;
	while (len) {
		size_t n = TTH_LEAF_SIZE - ctx->leaflen;
		if (n > len) n = len;
		memcpy(ctx->leaf + ctx->leaflen, p, n);
		ctx->leaflen += n; p += n; len -= n;
		if (ctx->leaflen == TTH_LEAF_SIZE) tth_push_leaf(ctx);
	}
}

void tth_final(tth_ctx *ctx, unsigned char digest[TIGER_DIGEST_SIZE])
{
	unsigned char acc[TIGER_DIGEST_SIZE];
	int have = 0, lvl;

	/* a trailing partial leaf, or the single empty leaf of empty input */
	if (ctx->leaflen > 0 || ctx->leaves == 0) tth_push_leaf(ctx);

	/* fold the stack from the lowest level up: unpaired right nodes are promoted */
	for (lvl = 0; lvl < TTH_MAX_LEVELS; lvl++) {
		if (!ctx->used[lvl]) continue;
		if (!have) {
			memcpy(acc, ctx->node[lvl], TIGER_DIGEST_SIZE);
			have = 1;
		} else {
			tth_internal(ctx->node[lvl], acc, acc);
		}
	}
	memcpy(digest, acc, TIGER_DIGEST_SIZE);
	free(ctx);
}

/* ------------------------------------------------------------------ */
/* Base32                                                              */
/* ------------------------------------------------------------------ */

static const char b32_alpha[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

size_t dc_base32_encoded_len(size_t len)
{
	return (len * 8 + 4) / 5;
}

void dc_base32_encode(const unsigned char *src, size_t len, char *dst)
{
	size_t i = 0, o = 0;
	unsigned int index = 0;
	unsigned char word;

	while (i < len) {
		/* same bit walk as DC++ Encoder::toBase32 */
		if (index > 3) {
			word = (unsigned char)(src[i] & (0xFF >> index));
			index = (index + 5) % 8;
			word <<= index;
			if (i + 1 < len) word |= src[i + 1] >> (8 - index);
			i++;
		} else {
			word = (unsigned char)(src[i] >> (8 - (index + 5))) & 0x1F;
			index = (index + 5) % 8;
			if (index == 0) i++;
		}
		dst[o++] = b32_alpha[word];
	}
	dst[o] = '\0';
}

static int b32_value(unsigned char ch)
{
	if (ch >= 'A' && ch <= 'Z') return ch - 'A';
	if (ch >= 'a' && ch <= 'z') return ch - 'a';
	if (ch >= '2' && ch <= '7') return ch - '2' + 26;
	return -1;
}

void dc_base32_decode(const char *src, size_t srclen, unsigned char *dst, size_t dstlen)
{
	size_t i, offset = 0;
	unsigned int index = 0;

	memset(dst, 0, dstlen);
	if (dstlen == 0) return;
	for (i = 0; i < srclen; i++) {
		int v = b32_value((unsigned char)src[i]);
		if (v < 0) continue;
		if (index <= 3) {
			index = (index + 5) % 8;
			if (index == 0) {
				dst[offset] |= (unsigned char)v;
				if (++offset == dstlen) break;
			} else {
				dst[offset] |= (unsigned char)(v << (8 - index));
			}
		} else {
			index = (index + 5) % 8;
			dst[offset] |= (unsigned char)(v >> index);
			if (++offset == dstlen) break;
			dst[offset] |= (unsigned char)(v << (8 - index));
		}
	}
}
