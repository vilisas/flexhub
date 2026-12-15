/*
 * FlexHub runtime: Lua 5.1 user configuration.
 *
 * FlexHub runs several OS threads (listener, timers, http, ...) on a single
 * Lua state, like the original "Lua AIO" interpreter it shipped with.
 * Lua serialises access with lua_lock/lua_unlock; the lock is released
 * whenever the VM calls into C (socket.select, ThreadWait, file io, ...),
 * which is where threads get to run concurrently.
 */
#ifndef FLEXHUB_LUAUSER_H
#define FLEXHUB_LUAUSER_H

struct lua_State;

void flexhub_lua_lock(struct lua_State *L);
void flexhub_lua_unlock(struct lua_State *L);

#undef lua_lock
#undef lua_unlock
#define lua_lock(L)   flexhub_lua_lock(L)
#define lua_unlock(L) flexhub_lua_unlock(L)

#endif
