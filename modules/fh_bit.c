/*
 * bit: 32-bit bitwise operations compatible with bitlib 26 as shipped with
 * FlexHub (signed 32-bit results, variadic band/bor/bxor).
 * Works the same on 32 and 64-bit hosts.
 */
#include <math.h>
#include <stdint.h>

#include "lua.h"
#include "lauxlib.h"

static uint32_t tobit(lua_State *L, int idx)
{
	lua_Number n = luaL_checknumber(L, idx);
	n = fmod(n, 4294967296.0);          /* keeps the sign, drops high bits */
	return (uint32_t)(int64_t)n;        /* truncates the fraction */
}

static int pushbit(lua_State *L, uint32_t v)
{
	lua_pushnumber(L, (lua_Number)(int32_t)v);
	return 1;
}

static int bit_cast(lua_State *L)  { return pushbit(L, tobit(L, 1)); }
static int bit_bnot(lua_State *L)  { return pushbit(L, ~tobit(L, 1)); }

static int bit_band(lua_State *L)
{
	int i, n = lua_gettop(L);
	uint32_t r = tobit(L, 1);
	for (i = 2; i <= n; i++) r &= tobit(L, i);
	return pushbit(L, r);
}

static int bit_bor(lua_State *L)
{
	int i, n = lua_gettop(L);
	uint32_t r = tobit(L, 1);
	for (i = 2; i <= n; i++) r |= tobit(L, i);
	return pushbit(L, r);
}

static int bit_bxor(lua_State *L)
{
	int i, n = lua_gettop(L);
	uint32_t r = tobit(L, 1);
	for (i = 2; i <= n; i++) r ^= tobit(L, i);
	return pushbit(L, r);
}

static int bit_lshift(lua_State *L)
{
	uint32_t a = tobit(L, 1), s = tobit(L, 2) & 31;
	return pushbit(L, a << s);
}

static int bit_rshift(lua_State *L)
{
	uint32_t a = tobit(L, 1), s = tobit(L, 2) & 31;
	return pushbit(L, a >> s);
}

static int bit_arshift(lua_State *L)
{
	uint32_t a = tobit(L, 1), s = tobit(L, 2) & 31;
	uint32_t r = a >> s;
	if (s && (a & 0x80000000u)) r |= ~(0xFFFFFFFFu >> s);
	return pushbit(L, r);
}

static const luaL_Reg bit_funcs[] = {
	{"cast", bit_cast},
	{"bnot", bit_bnot},
	{"band", bit_band},
	{"bor", bit_bor},
	{"bxor", bit_bxor},
	{"lshift", bit_lshift},
	{"rshift", bit_rshift},
	{"arshift", bit_arshift},
	{NULL, NULL}
};

int luaopen_bit(lua_State *L)
{
	luaL_register(L, "bit", bit_funcs);
	lua_pushnumber(L, 32);
	lua_setfield(L, -2, "bits");
	return 1;
}
