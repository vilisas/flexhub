/*
 * zlib: the subset of the lzlib API (Tiago Dionizio) that FlexHub and
 * PtokaX-style scripts use:
 *
 *   zlib.compress(s [, level [, method [, windowBits [, memLevel [, strategy]]]]])
 *   zlib.decompress(s [, windowBits])
 *   zlib.crc32([crc [, s]]), zlib.adler32([adler [, s]]), zlib.version()
 *
 * On error compress/decompress return nil, message.
 */
#include <string.h>
#include <zlib.h>

#include "lua.h"
#include "lauxlib.h"

#define CHUNK 16384

static int push_zerror(lua_State *L, z_stream *zs, int ret)
{
	lua_pushnil(L);
	lua_pushstring(L, zs->msg ? zs->msg : zError(ret));
	return 2;
}

static int lz_compress(lua_State *L)
{
	size_t len;
	const char *s = luaL_checklstring(L, 1, &len);
	int level = (int)luaL_optinteger(L, 2, Z_DEFAULT_COMPRESSION);
	int method = (int)luaL_optinteger(L, 3, Z_DEFLATED);
	int wbits = (int)luaL_optinteger(L, 4, MAX_WBITS);
	int memlevel = (int)luaL_optinteger(L, 5, 8);
	int strategy = (int)luaL_optinteger(L, 6, Z_DEFAULT_STRATEGY);
	z_stream zs;
	luaL_Buffer b;
	int ret;

	memset(&zs, 0, sizeof(zs));
	ret = deflateInit2(&zs, level, method, wbits, memlevel, strategy);
	if (ret != Z_OK) return push_zerror(L, &zs, ret);

	zs.next_in = (Bytef *)s;
	zs.avail_in = (uInt)len;
	luaL_buffinit(L, &b);
	do {
		char *out = luaL_prepbuffer(&b);
		zs.next_out = (Bytef *)out;
		zs.avail_out = LUAL_BUFFERSIZE;
		ret = deflate(&zs, Z_FINISH);
		if (ret == Z_STREAM_ERROR) {
			deflateEnd(&zs);
			luaL_pushresult(&b);
			lua_pop(L, 1);
			return push_zerror(L, &zs, ret);
		}
		luaL_addsize(&b, LUAL_BUFFERSIZE - zs.avail_out);
	} while (ret != Z_STREAM_END);
	deflateEnd(&zs);
	luaL_pushresult(&b);
	return 1;
}

static int lz_decompress(lua_State *L)
{
	size_t len;
	const char *s = luaL_checklstring(L, 1, &len);
	int wbits = (int)luaL_optinteger(L, 2, MAX_WBITS + 32); /* zlib or gzip */
	z_stream zs;
	luaL_Buffer b;
	int ret;

	memset(&zs, 0, sizeof(zs));
	ret = inflateInit2(&zs, wbits);
	if (ret != Z_OK) return push_zerror(L, &zs, ret);

	zs.next_in = (Bytef *)s;
	zs.avail_in = (uInt)len;
	luaL_buffinit(L, &b);
	for (;;) {
		char *out = luaL_prepbuffer(&b);
		zs.next_out = (Bytef *)out;
		zs.avail_out = LUAL_BUFFERSIZE;
		ret = inflate(&zs, Z_NO_FLUSH);
		luaL_addsize(&b, LUAL_BUFFERSIZE - zs.avail_out);
		if (ret == Z_STREAM_END) break;
		if (ret != Z_OK || (zs.avail_in == 0 && zs.avail_out != 0)) {
			if (ret == Z_OK || ret == Z_BUF_ERROR) ret = Z_DATA_ERROR; /* truncated */
			inflateEnd(&zs);
			luaL_pushresult(&b);
			lua_pop(L, 1);
			return push_zerror(L, &zs, ret);
		}
	}
	inflateEnd(&zs);
	luaL_pushresult(&b);
	return 1;
}

typedef uLong (*checksum_fn)(uLong, const Bytef *, uInt);

static int lz_checksum(lua_State *L, checksum_fn fn)
{
	uLong v;
	if (lua_gettop(L) == 0) {
		v = fn(0L, Z_NULL, 0);
	} else {
		size_t len;
		const char *s;
		v = (uLong)luaL_checknumber(L, 1);
		s = luaL_optlstring(L, 2, "", &len);
		/* feed in pieces that fit uInt on every platform */
		while (len > 0) {
			uInt n = len > 0x40000000u ? 0x40000000u : (uInt)len;
			v = fn(v, (const Bytef *)s, n);
			s += n; len -= n;
		}
	}
	lua_pushnumber(L, (lua_Number)v);
	return 1;
}

static int lz_crc32(lua_State *L)   { return lz_checksum(L, crc32); }
static int lz_adler32(lua_State *L) { return lz_checksum(L, adler32); }

static int lz_version(lua_State *L)
{
	lua_pushstring(L, zlibVersion());
	return 1;
}

static const luaL_Reg zlib_funcs[] = {
	{"compress", lz_compress},
	{"decompress", lz_decompress},
	{"crc32", lz_crc32},
	{"adler32", lz_adler32},
	{"version", lz_version},
	{NULL, NULL}
};

int luaopen_zlib(lua_State *L)
{
	luaL_register(L, "zlib", zlib_funcs);
	return 1;
}
