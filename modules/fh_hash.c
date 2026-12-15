/*
 * th, tth and dc modules: drop-in replacements for the closed i386 binaries
 * shipped with FlexHub 0.2. Output formats were verified against the
 * originals (see tests/vectors*.txt and tests/test_modules.lua).
 *
 *   th.hash(s)                    -> "%08X%08X %08X%08X %08X%08X" (Tiger words)
 *   tth.buffer(s)                 -> base32 TTH root (39 chars)
 *   tth.file(path)                -> base32 TTH root, error if unreadable
 *   dc.hashpid(pid)               -> base32(tiger(base32decode(pid, 24)))
 *   dc.hashpas(pass, salt)        -> base32(tiger(pass .. base32decode(salt)))
 *   dc.hashpasos(pass, salt, cid) -> base32(tiger(cid .. pass .. salt))
 *   dc.computeAccessKey(lock)     -> NMDC $Key for lock
 *   dc.EncodetoBase32(s), dc.EncodefromBase32(s)
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lua.h"
#include "lauxlib.h"

#include "tiger.h"

static void push_base32(lua_State *L, const unsigned char *data, size_t len)
{
	char small[64];
	size_t outlen = dc_base32_encoded_len(len) + 1;
	char *out = outlen <= sizeof(small) ? small : (char *)malloc(outlen);
	if (!out) { luaL_error(L, "out of memory"); return; }
	dc_base32_encode(data, len, out);
	lua_pushstring(L, out);
	if (out != small) free(out);
}

/* ---------------------------------------------------------------- th */

static int th_hash(lua_State *L)
{
	size_t len;
	const char *s = luaL_checklstring(L, 1, &len);
	unsigned char d[TIGER_DIGEST_SIZE];
	char out[3 * 17 + 1];
	unsigned long w[6];
	int i;

	tiger_hash(s, len, d);
	for (i = 0; i < 3; i++) {
		uint64_t v = 0;
		int b;
		for (b = 7; b >= 0; b--) v = (v << 8) | d[i * 8 + b];
		w[i * 2] = (unsigned long)(uint32_t)(v >> 32);
		w[i * 2 + 1] = (unsigned long)(uint32_t)v;
	}
	snprintf(out, sizeof(out), "%08lX%08lX %08lX%08lX %08lX%08lX",
		w[0], w[1], w[2], w[3], w[4], w[5]);
	lua_pushstring(L, out);
	return 1;
}

static const luaL_Reg th_funcs[] = {
	{"hash", th_hash},
	{NULL, NULL}
};

int luaopen_th(lua_State *L)
{
	luaL_register(L, "th", th_funcs);
	return 1;
}

/* --------------------------------------------------------------- tth */

static int tth_buffer(lua_State *L)
{
	size_t len;
	const char *s = luaL_checklstring(L, 1, &len);
	unsigned char d[TIGER_DIGEST_SIZE];
	tth_ctx *ctx = tth_new();
	if (!ctx) return luaL_error(L, "out of memory");
	tth_update(ctx, s, len);
	tth_final(ctx, d);
	push_base32(L, d, sizeof(d));
	return 1;
}

static int tth_file(lua_State *L)
{
	const char *path = luaL_checkstring(L, 1);
	unsigned char d[TIGER_DIGEST_SIZE];
	unsigned char buf[64 * 1024];
	size_t n;
	tth_ctx *ctx;
	FILE *f = fopen(path, "rb");

	if (!f) return luaL_error(L, "file not found : %s", path);
	ctx = tth_new();
	if (!ctx) { fclose(f); return luaL_error(L, "out of memory"); }
	while ((n = fread(buf, 1, sizeof(buf), f)) > 0) tth_update(ctx, buf, n);
	if (ferror(f)) {
		fclose(f);
		tth_final(ctx, d);
		return luaL_error(L, "read error : %s", path);
	}
	fclose(f);
	tth_final(ctx, d);
	push_base32(L, d, sizeof(d));
	return 1;
}

static const luaL_Reg tth_funcs[] = {
	{"buffer", tth_buffer},
	{"file", tth_file},
	{NULL, NULL}
};

int luaopen_tth(lua_State *L)
{
	luaL_register(L, "tth", tth_funcs);
	return 1;
}

/* ---------------------------------------------------------------- dc */

static int dc_hashpid(lua_State *L)
{
	size_t len;
	const char *pid = luaL_checklstring(L, 1, &len);
	unsigned char raw[TIGER_DIGEST_SIZE], d[TIGER_DIGEST_SIZE];
	dc_base32_decode(pid, len, raw, sizeof(raw));
	tiger_hash(raw, sizeof(raw), d);
	push_base32(L, d, sizeof(d));
	return 1;
}

/* tiger(prefix .. pass .. base32decode(salt)) */
static int dc_hash_salted(lua_State *L, const char *pass, size_t passlen,
	const char *salt, size_t saltlen, const unsigned char *prefix, size_t prefixlen)
{
	size_t saltbytes = saltlen * 5 / 8;
	unsigned char *chunk = (unsigned char *)malloc(saltbytes ? saltbytes : 1);
	unsigned char d[TIGER_DIGEST_SIZE];
	tiger_ctx ctx;

	if (!chunk) return luaL_error(L, "out of memory");
	dc_base32_decode(salt, saltlen, chunk, saltbytes);
	tiger_init(&ctx);
	if (prefixlen) tiger_update(&ctx, prefix, prefixlen);
	tiger_update(&ctx, pass, passlen);
	tiger_update(&ctx, chunk, saltbytes);
	tiger_final(&ctx, d);
	free(chunk);
	push_base32(L, d, sizeof(d));
	return 1;
}

static int dc_hashpas(lua_State *L)
{
	size_t plen, slen;
	const char *pass = luaL_checklstring(L, 1, &plen);
	const char *salt = luaL_checklstring(L, 2, &slen);
	return dc_hash_salted(L, pass, plen, salt, slen, NULL, 0);
}

static int dc_hashpasos(lua_State *L)
{
	size_t plen, slen, clen;
	const char *pass = luaL_checklstring(L, 1, &plen);
	const char *salt = luaL_checklstring(L, 2, &slen);
	const char *cid = luaL_checklstring(L, 3, &clen);
	unsigned char raw[TIGER_DIGEST_SIZE];
	dc_base32_decode(cid, clen, raw, sizeof(raw));
	return dc_hash_salted(L, pass, plen, salt, slen, raw, sizeof(raw));
}

/* NMDC Lock -> Key */
static int dc_computeAccessKey(lua_State *L)
{
	size_t len, i;
	const unsigned char *lock = (const unsigned char *)luaL_checklstring(L, 1, &len);
	unsigned char *key;
	luaL_Buffer b;

	if (len == 0) { lua_pushnil(L); return 1; }
	key = (unsigned char *)malloc(len);
	if (!key) return luaL_error(L, "out of memory");
	key[0] = lock[0] ^ lock[len - 1] ^ (len >= 2 ? lock[len - 2] : 0) ^ 5;
	for (i = 1; i < len; i++) key[i] = lock[i] ^ lock[i - 1];

	luaL_buffinit(L, &b);
	for (i = 0; i < len; i++) {
		unsigned char c = (unsigned char)(((key[i] << 4) & 0xF0) | ((key[i] >> 4) & 0x0F));
		switch (c) {
		case 0: case 5: case 36: case 96: case 124: case 126: {
			char esc[16];
			snprintf(esc, sizeof(esc), "/%%DCN%03d%%/", c);
			luaL_addstring(&b, esc);
			break;
		}
		default:
			luaL_addchar(&b, (char)c);
		}
	}
	free(key);
	luaL_pushresult(&b);
	return 1;
}

static int dc_EncodetoBase32(lua_State *L)
{
	size_t len;
	const char *s = luaL_checklstring(L, 1, &len);
	push_base32(L, (const unsigned char *)s, len);
	return 1;
}

static int dc_EncodefromBase32(lua_State *L)
{
	size_t len;
	const char *s = luaL_checklstring(L, 1, &len);
	size_t outlen = (len * 5 + 7) / 8;
	unsigned char *out = (unsigned char *)malloc(outlen + 1);
	if (!out) return luaL_error(L, "out of memory");
	dc_base32_decode(s, len, out, outlen);
	out[outlen] = 0;
	/* the original returned a C string, i.e. stopped at the first NUL */
	lua_pushstring(L, (const char *)out);
	free(out);
	return 1;
}

static const luaL_Reg dc_funcs[] = {
	{"hashpid", dc_hashpid},
	{"hashpas", dc_hashpas},
	{"hashpasos", dc_hashpasos},
	{"computeAccessKey", dc_computeAccessKey},
	{"EncodetoBase32", dc_EncodetoBase32},
	{"EncodefromBase32", dc_EncodefromBase32},
	{NULL, NULL}
};

int luaopen_dc(lua_State *L)
{
	luaL_register(L, "dc", dc_funcs);
	return 1;
}
