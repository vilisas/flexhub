/*
 * FlexHub runtime - headless, portable replacement for the "Lua AIO 2.0"
 * interpreter (./lua) that FlexHub 0.2 shipped as an i386 binary.
 *
 * - Lua 5.1.5 with a global interpreter lock (see luauser.h)
 * - the Lua AIO thread API used by FlexHub:
 *     ThreadCreate(func, {args...}) -> handle
 *     ThreadDestroy([handle]), ThreadWait(ms)
 *     ThreadNewMutex(), ThreadLockMutex(m), ThreadUnlockMutex(m), ThreadDestroyMutex(m)
 * - all C modules FlexHub needs are compiled in and registered in
 *   package.preload, so no architecture specific .so files are needed
 * - runs in the foreground by default (systemd / docker friendly),
 *   SIGTERM / SIGINT request a clean hub shutdown
 *
 * Copyright (C) 2026 - this file is released under the same licence as
 * FlexHub (GNU AGPL v3 or later).
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

#include "lua.h"
#include "lualib.h"
#include "lauxlib.h"

#define FLEXHUB_RUNTIME_VERSION "1.0"
#define DEFAULT_SCRIPT "FlexHub.lua"
#define THREAD_HANDLE_MT "FlexHub.Thread"
#define SHUTDOWN_GRACE_SECONDS 30

/* ------------------------------------------------------------------ */
/* Global interpreter lock                                             */
/* ------------------------------------------------------------------ */

static pthread_mutex_t gil = PTHREAD_MUTEX_INITIALIZER;

/*
 * Worker threads may be killed with ThreadDestroy (pthread_cancel).
 * Cancellation is only allowed while the thread does NOT hold the GIL,
 * otherwise a thread cancelled inside e.g. dofile() would keep the lock
 * forever and freeze the whole hub.
 */
static __thread int tl_cancellable = 0;

void flexhub_lua_lock(struct lua_State *L)
{
	(void)L;
	if (tl_cancellable) {
		int old;
		pthread_setcancelstate(PTHREAD_CANCEL_DISABLE, &old);
	}
	pthread_mutex_lock(&gil);
}

void flexhub_lua_unlock(struct lua_State *L)
{
	(void)L;
	pthread_mutex_unlock(&gil);
	if (tl_cancellable) {
		int old;
		pthread_setcancelstate(PTHREAD_CANCEL_ENABLE, &old);
	}
}

/* ------------------------------------------------------------------ */
/* Runtime state                                                       */
/* ------------------------------------------------------------------ */

static pthread_t main_thread;
static volatile sig_atomic_t stop_signals = 0;
static int shutdown_forwarded = 0;
static int restart_requested = 0;
static char exe_path[PATH_MAX];
static char **saved_argv;

static void log_msg(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void log_msg(const char *fmt, ...)
{
	va_list ap;
	time_t now = time(NULL);
	struct tm tmv;
	char ts[32];
	localtime_r(&now, &tmv);
	strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S", &tmv);
	fprintf(stderr, "[%s] flexhub: ", ts);
	va_start(ap, fmt);
	vfprintf(stderr, fmt, ap);
	va_end(ap);
	fputc('\n', stderr);
	fflush(stderr);
}

/* Report an uncaught error through the script's OnError(), like Lua AIO did. */
static void report_error(lua_State *L, const char *msg)
{
	const char *m = msg ? msg : "(error object is not a string)";
	lua_getglobal(L, "OnError");
	if (lua_isfunction(L, -1)) {
		lua_pushfstring(L, "ERROR: %s", m);
		if (lua_pcall(L, 1, 0, 0) == 0) return;
		log_msg("ERROR: OnError() failed: %s", lua_tostring(L, -1));
	}
	lua_pop(L, 1);
	log_msg("ERROR: %s", m);
}

/* ------------------------------------------------------------------ */
/* Threads                                                             */
/* ------------------------------------------------------------------ */

enum { TH_STARTING, TH_RUNNING, TH_CANCELLING, TH_FINISHED };

typedef struct {
	pthread_t tid;
	int state;
	lua_State *co;
} thread_rec;

static pthread_mutex_t threads_mx = PTHREAD_MUTEX_INITIALIZER;

/* registry[lightuserdata(rec)] = handle userdata, registry[lightuserdata(co)] = co */
static void thread_unanchor(thread_rec *rec)
{
	lua_State *co = rec->co;
	lua_pushlightuserdata(co, co);
	lua_pushnil(co);
	lua_settable(co, LUA_REGISTRYINDEX);
	lua_pushlightuserdata(co, rec);
	lua_pushnil(co);
	lua_settable(co, LUA_REGISTRYINDEX);
}

static void thread_mark_finished(thread_rec *rec)
{
	pthread_mutex_lock(&threads_mx);
	rec->state = TH_FINISHED;
	pthread_mutex_unlock(&threads_mx);
}

/* runs in the worker when it is cancelled (never with the GIL held) */
static void thread_cancelled(void *arg)
{
	thread_rec *rec = (thread_rec *)arg;
	tl_cancellable = 0;
	thread_mark_finished(rec);
	thread_unanchor(rec);  /* last use of rec: it may be collected afterwards */
}

static void *thread_entry(void *arg)
{
	thread_rec *rec = (thread_rec *)arg;
	lua_State *co = rec->co;
	int n = 1, err;

	{
		/* stop signals are for the main loop, not for worker selects */
		sigset_t set;
		sigemptyset(&set);
		sigaddset(&set, SIGTERM);
		sigaddset(&set, SIGINT);
		pthread_sigmask(SIG_BLOCK, &set, NULL);
	}
	tl_cancellable = 1;
	pthread_cleanup_push(thread_cancelled, rec);

	/* stack: func, argtable -> func, args... (same convention as Lua AIO) */
	for (;;) {
		lua_rawgeti(co, 2, n++);
		if (lua_isnil(co, -1)) break;
	}
	lua_remove(co, 2);
	err = lua_pcall(co, n - 1, 0, 0);

	/* from here on: no cancellation */
	tl_cancellable = 0;
	{
		int old;
		pthread_setcancelstate(PTHREAD_CANCEL_DISABLE, &old);
	}
	pthread_cleanup_pop(0);

	if (err) report_error(co, lua_tostring(co, -1));
	lua_settop(co, 0);
	thread_mark_finished(rec);
	thread_unanchor(rec);
	return NULL;
}

static thread_rec *opt_thread(lua_State *L, int idx)
{
	void *p = lua_touserdata(L, idx);
	if (p && lua_getmetatable(L, idx)) {
		lua_getfield(L, LUA_REGISTRYINDEX, THREAD_HANDLE_MT);
		if (lua_rawequal(L, -1, -2)) {
			lua_pop(L, 2);
			return (thread_rec *)p;
		}
		lua_pop(L, 2);
	}
	return NULL;
}

static int l_ThreadCreate(lua_State *L)
{
	thread_rec *rec;
	lua_State *co;
	pthread_attr_t attr;
	int rc;

	luaL_checktype(L, 1, LUA_TFUNCTION);
	luaL_checktype(L, 2, LUA_TTABLE);
	lua_settop(L, 2);

	rec = (thread_rec *)lua_newuserdata(L, sizeof(thread_rec));      /* 3 */
	memset(rec, 0, sizeof(*rec));
	luaL_getmetatable(L, THREAD_HANDLE_MT);
	lua_setmetatable(L, 3);

	co = lua_newthread(L);                                             /* 4 */
	rec->co = co;
	rec->state = TH_STARTING;

	/* anchor the coroutine and the handle while the thread runs */
	lua_pushlightuserdata(L, co);
	lua_pushvalue(L, 4);
	lua_settable(L, LUA_REGISTRYINDEX);
	lua_pushlightuserdata(L, rec);
	lua_pushvalue(L, 3);
	lua_settable(L, LUA_REGISTRYINDEX);

	lua_pushvalue(L, 1);
	lua_pushvalue(L, 2);
	lua_xmove(L, co, 2);
	lua_pop(L, 1);                                                     /* handle on top */

	pthread_attr_init(&attr);
	pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
	pthread_mutex_lock(&threads_mx);
	rc = pthread_create(&rec->tid, &attr, thread_entry, rec);
	if (rc == 0 && rec->state == TH_STARTING) rec->state = TH_RUNNING;
	pthread_mutex_unlock(&threads_mx);
	pthread_attr_destroy(&attr);

	if (rc != 0) {
		lua_pushlightuserdata(L, co);
		lua_pushnil(L);
		lua_settable(L, LUA_REGISTRYINDEX);
		lua_pushlightuserdata(L, rec);
		lua_pushnil(L);
		lua_settable(L, LUA_REGISTRYINDEX);
		return luaL_error(L, "cannot create new thread: %s", strerror(rc));
	}
	return 1;
}

/* ThreadDestroy()        - no-op (FlexHub calls it at the end of thread functions)
 * ThreadDestroy(handle)  - cancel that thread */
static int l_ThreadDestroy(lua_State *L)
{
	thread_rec *rec;
	if (lua_gettop(L) < 1 || lua_isnil(L, 1)) return 0;
	rec = opt_thread(L, 1);
	if (!rec) return luaL_error(L, "ThreadDestroy: invalid thread handle (%s)", luaL_typename(L, 1));
	pthread_mutex_lock(&threads_mx);
	if (rec->state == TH_RUNNING) {
		rec->state = TH_CANCELLING;
		pthread_cancel(rec->tid);
	}
	pthread_mutex_unlock(&threads_mx);
	return 0;
}

static int l_thread_tostring(lua_State *L)
{
	thread_rec *rec = (thread_rec *)lua_touserdata(L, 1);
	static const char *names[] = {"starting", "running", "cancelling", "finished"};
	lua_pushfstring(L, "thread: %p (%s)", (void *)rec, names[rec->state & 3]);
	return 1;
}

static void *shutdown_watchdog(void *arg)
{
	(void)arg;
	sleep(SHUTDOWN_GRACE_SECONDS);
	log_msg("hub did not stop within %d seconds, exiting", SHUTDOWN_GRACE_SECONDS);
	fflush(NULL);
	_exit(1);
	return NULL;
}

static void forward_stop_signal(lua_State *L)
{
	if (stop_signals > 0 && !shutdown_forwarded) {
		shutdown_forwarded = 1;
		lua_getglobal(L, "_SHUTDOWN");
		if (lua_isnil(L, -1)) {
			lua_pushstring(L, "s");
			lua_setglobal(L, "_SHUTDOWN");
		}
		lua_pop(L, 1);
		log_msg("stop signal received, shutting down the hub");
		{
			pthread_t wd;
			if (pthread_create(&wd, NULL, shutdown_watchdog, NULL) == 0) pthread_detach(wd);
		}
	}
}

static int l_ThreadWait(lua_State *L)
{
	lua_Number ms = luaL_optnumber(L, 1, 0);
	struct timespec ts;
	if (ms < 0) return luaL_error(L, "unexpected arguments for ThreadWait(%d)", (int)ms);
	ts.tv_sec = (time_t)(ms / 1000);
	ts.tv_nsec = (long)((ms - (lua_Number)ts.tv_sec * 1000) * 1000000);
	while (nanosleep(&ts, &ts) == -1 && errno == EINTR) {
		if (stop_signals && pthread_equal(pthread_self(), main_thread)) break;
	}
	/* the headless main loop is ThreadWait(1000) + DoMainTimer + CheckShutdown */
	if (pthread_equal(pthread_self(), main_thread)) forward_stop_signal(L);
	return 0;
}

static pthread_mutex_t *check_mutex(lua_State *L, const char *fn)
{
	pthread_mutex_t *m = (pthread_mutex_t *)lua_touserdata(L, 1);
	if (!m || lua_type(L, 1) != LUA_TLIGHTUSERDATA)
		luaL_error(L, "unexpected arguments for %s(%s)", fn, luaL_typename(L, 1));
	return m;
}

static int l_ThreadNewMutex(lua_State *L)
{
	pthread_mutex_t *m = (pthread_mutex_t *)malloc(sizeof(pthread_mutex_t));
	if (!m) return luaL_error(L, "out of memory");
	pthread_mutex_init(m, NULL);
	lua_pushlightuserdata(L, m);
	return 1;
}

static int l_ThreadLockMutex(lua_State *L)
{
	pthread_mutex_lock(check_mutex(L, "ThreadLockMutex"));
	return 0;
}

static int l_ThreadUnlockMutex(lua_State *L)
{
	pthread_mutex_unlock(check_mutex(L, "ThreadUnlockMutex"));
	return 0;
}

static int l_ThreadDestroyMutex(lua_State *L)
{
	pthread_mutex_t *m = check_mutex(L, "ThreadDestroyMutex");
	pthread_mutex_destroy(m);
	free(m);
	return 0;
}

/* RuntimeRestart(): restart the process (re-exec) after the script returns */
static int l_RuntimeRestart(lua_State *L)
{
	(void)L;
	restart_requested = 1;
	return 0;
}

/* ------------------------------------------------------------------ */
/* Compiled-in modules                                                 */
/* ------------------------------------------------------------------ */

int luaopen_socket_core(lua_State *L);
int luaopen_mime_core(lua_State *L);
int luaopen_th(lua_State *L);
int luaopen_tth(lua_State *L);
int luaopen_dc(lua_State *L);
int luaopen_bit(lua_State *L);
int luaopen_zlib(lua_State *L);
int luaopen_iconv(lua_State *L);
int luaopen_lfs(lua_State *L);
int luaopen_profiler(lua_State *L);
#ifdef FLEXHUB_TLS
#include <openssl/crypto.h>
/* luasec 1.3.2 (modules/luasec); its Lua part is hub/lib/ssl.lua */
int luaopen_ssl_core(lua_State *L);
int luaopen_ssl_context(lua_State *L);
int luaopen_ssl_x509(lua_State *L);
int luaopen_ssl_config(lua_State *L);
#endif

/* The old FlexHub socket.so also opened mime.core and was required as "socket". */
static int open_socket_all(lua_State *L)
{
	lua_pushcfunction(L, luaopen_mime_core);
	lua_call(L, 0, 0);
	return luaopen_socket_core(L);
}

static const struct {
	const char *name;      /* name for require() */
	lua_CFunction open;
	const char *global;    /* global the original module set (FlexHub relies on it) */
} builtin_modules[] = {
	{"socket",      open_socket_all,     "socket"},
	{"socket.core", open_socket_all,     "socket"},
	{"mime.core",   luaopen_mime_core,   NULL},
	{"th",          luaopen_th,          "th"},
	{"tth",         luaopen_tth,         "tth"},
	{"dc",          luaopen_dc,          "dc"},
	{"bit",         luaopen_bit,         "bit"},
	{"zlib",        luaopen_zlib,        "zlib"},
	{"iconv",       luaopen_iconv,       "iconv"},
	{"lfs",         luaopen_lfs,         "lfs"},
	{"profiler",    luaopen_profiler,    "profiler"},
#ifdef FLEXHUB_TLS
	{"ssl.core",    luaopen_ssl_core,    NULL},
	{"ssl.context", luaopen_ssl_context, NULL},
	{"ssl.x509",    luaopen_ssl_x509,    NULL},
	{"ssl.config",  luaopen_ssl_config,  NULL},
#endif
};

/* package.preload loader: open the module, make sure the global exists */
static int builtin_loader(lua_State *L)
{
	int i = (int)lua_tointeger(L, lua_upvalueindex(1));
	int top = lua_gettop(L);
	lua_pushcfunction(L, builtin_modules[i].open);
	lua_pushstring(L, builtin_modules[i].name);
	lua_call(L, 1, 1);
	if (lua_isnil(L, -1) && builtin_modules[i].global) {
		lua_pop(L, 1);
		lua_getglobal(L, builtin_modules[i].global);
	}
	if (builtin_modules[i].global) {
		lua_getglobal(L, builtin_modules[i].global);
		if (lua_isnil(L, -1)) {
			lua_pushvalue(L, -2);
			lua_setglobal(L, builtin_modules[i].global);
		}
		lua_pop(L, 1);
	}
	return lua_gettop(L) - top;
}

static void register_builtins(lua_State *L)
{
	size_t i;
	lua_getglobal(L, "package");
	lua_getfield(L, -1, "preload");
	for (i = 0; i < sizeof(builtin_modules) / sizeof(builtin_modules[0]); i++) {
		lua_pushinteger(L, (lua_Integer)i);
		lua_pushcclosure(L, builtin_loader, 1);
		lua_setfield(L, -2, builtin_modules[i].name);
	}
	lua_pop(L, 2);
}

static const luaL_Reg runtime_funcs[] = {
	{"ThreadCreate", l_ThreadCreate},
	{"ThreadDestroy", l_ThreadDestroy},
	{"ThreadWait", l_ThreadWait},
	{"ThreadNewMutex", l_ThreadNewMutex},
	{"ThreadLockMutex", l_ThreadLockMutex},
	{"ThreadUnlockMutex", l_ThreadUnlockMutex},
	{"ThreadDestroyMutex", l_ThreadDestroyMutex},
	{"RuntimeRestart", l_RuntimeRestart},
	{NULL, NULL}
};

/* ------------------------------------------------------------------ */
/* Process handling                                                    */
/* ------------------------------------------------------------------ */

static void on_stop_signal(int sig)
{
	(void)sig;
	stop_signals++;
	if (stop_signals >= 2) {
		static const char msg[] = "flexhub: second stop signal, exiting immediately\n";
		ssize_t r = write(STDERR_FILENO, msg, sizeof(msg) - 1);
		(void)r;
		_exit(1);
	}
}

static void setup_signals(void)
{
	struct sigaction sa;
	memset(&sa, 0, sizeof(sa));
	sigemptyset(&sa.sa_mask);
	sa.sa_handler = SIG_IGN;
	sigaction(SIGPIPE, &sa, NULL);   /* writes to dead sockets must not kill the hub */
	sigaction(SIGHUP, &sa, NULL);
	sa.sa_handler = on_stop_signal;  /* no SA_RESTART: interrupt the main ThreadWait */
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGINT, &sa, NULL);
}

static void close_inherited_fds(void)
{
	DIR *d = opendir("/proc/self/fd");
	if (d) {
		struct dirent *e;
		int dfd = dirfd(d);
		while ((e = readdir(d)) != NULL) {
			int fd = atoi(e->d_name);
			if (fd > 2 && fd != dfd) fcntl(fd, F_SETFD, FD_CLOEXEC);
		}
		closedir(d);
	} else {
		long fd, max = sysconf(_SC_OPEN_MAX);
		if (max < 0 || max > 65536) max = 65536;
		for (fd = 3; fd < max; fd++) fcntl((int)fd, F_SETFD, FD_CLOEXEC);
	}
}

static void restart_process(void)
{
	log_msg("restarting");
	fflush(NULL);
	close_inherited_fds();   /* listening sockets must not leak into the new image */
	execv(exe_path, saved_argv);
	log_msg("restart failed: execv(%s): %s", exe_path, strerror(errno));
}

static int daemonize(const char *logfile)
{
	pid_t pid = fork();
	int fd;
	if (pid < 0) { log_msg("fork failed: %s", strerror(errno)); return -1; }
	if (pid > 0) _exit(0);
	setsid();
	pid = fork();             /* never reacquire a controlling terminal */
	if (pid < 0) { log_msg("fork failed: %s", strerror(errno)); return -1; }
	if (pid > 0) _exit(0);
	fd = open("/dev/null", O_RDWR);
	if (fd >= 0) { dup2(fd, STDIN_FILENO); if (fd > 2) close(fd); }
	fd = logfile ? open(logfile, O_WRONLY | O_CREAT | O_APPEND, 0640) : open("/dev/null", O_WRONLY);
	if (fd < 0) { log_msg("cannot open %s: %s", logfile, strerror(errno)); return -1; }
	dup2(fd, STDOUT_FILENO);
	dup2(fd, STDERR_FILENO);
	if (fd > 2) close(fd);
	return 0;
}

static int write_pidfile(const char *path)
{
	FILE *f = fopen(path, "w");
	if (!f) { log_msg("cannot write pidfile %s: %s", path, strerror(errno)); return -1; }
	fprintf(f, "%ld\n", (long)getpid());
	fclose(f);
	return 0;
}

static int file_exists(const char *path)
{
	struct stat st;
	return stat(path, &st) == 0 && S_ISREG(st.st_mode);
}

static void usage(FILE *out)
{
	fprintf(out,
		"FlexHub runtime %s (%s, global-lock threads)\n"
		"\n"
		"usage: flexhub [runtime options] [script.lua] [--hub-option[=value] ...]\n"
		"\n"
		"runtime options (must come first):\n"
		"  -C DIR      hub directory (default: $FLEXHUB_HOME, the current directory if\n"
		"              it contains %s, else the directory of this executable)\n"
		"  -d          run as a daemon (default: stay in the foreground)\n"
		"  -l FILE     with -d: append output to FILE instead of discarding it\n"
		"  -p FILE     write the process id to FILE\n"
		"  -v          print version and exit\n"
		"  -h          this help\n"
		"\n"
		"Everything after the runtime options is passed to the hub, e.g.\n"
		"  flexhub -C /srv/flexhub --nick=Owner --pass=secret --port=411\n"
		"See FlexHub.lua for the hub options.\n",
		FLEXHUB_RUNTIME_VERSION, LUA_RELEASE, DEFAULT_SCRIPT);
}

static int ends_with(const char *s, const char *suffix)
{
	size_t ls = strlen(s), lx = strlen(suffix);
	return ls >= lx && strcmp(s + ls - lx, suffix) == 0;
}

int main(int argc, char *argv[])
{
	const char *dir = NULL, *pidfile = NULL, *logfile = NULL;
	const char *script = DEFAULT_SCRIPT;
	char scriptbuf[PATH_MAX];
	int daemon_mode = 0, i, first_arg, status = 0;
	lua_State *L;
	ssize_t n;

	saved_argv = argv;
	n = readlink("/proc/self/exe", exe_path, sizeof(exe_path) - 1);
	if (n > 0) exe_path[n] = '\0';
	else if (!realpath(argv[0], exe_path)) snprintf(exe_path, sizeof(exe_path), "%s", argv[0]);

	/* runtime options: single dash, before anything else */
	for (i = 1; i < argc; i++) {
		const char *a = argv[i];
		if (strcmp(a, "--") == 0) { i++; break; }
		if (a[0] != '-' || a[1] == '-' || a[1] == '\0') break;
		switch (a[1]) {
		case 'C': case 'l': case 'p':
			if (a[2] == '\0' && i + 1 >= argc) { usage(stderr); return 2; }
			{
				const char *v = a[2] ? a + 2 : argv[++i];
				if (a[1] == 'C') dir = v; else if (a[1] == 'l') logfile = v; else pidfile = v;
			}
			break;
		case 'd': daemon_mode = 1; break;
		case 'v':
			printf("FlexHub runtime %s, %s\n", FLEXHUB_RUNTIME_VERSION, LUA_RELEASE);
#ifdef FLEXHUB_TLS
			printf("TLS: luasec 1.3.2, %s\n", OpenSSL_version(OPENSSL_VERSION));
#else
			printf("TLS: not built in (TLS=0)\n");
#endif
			return 0;
		case 'h': usage(stdout); return 0;
		default:
			fprintf(stderr, "flexhub: unknown runtime option %s\n\n", a);
			usage(stderr);
			return 2;
		}
	}
	if (i < argc && ends_with(argv[i], ".lua")) script = argv[i++];
	first_arg = i;

	/* pick the hub directory: FlexHub uses paths relative to it */
	if (strchr(script, '/')) {
		char *slash;
		size_t len = strlen(script);
		if (len >= sizeof(scriptbuf)) { log_msg("script path too long"); return 2; }
		memcpy(scriptbuf, script, len + 1);
		slash = strrchr(scriptbuf, '/');
		*slash = '\0';
		if (!dir) dir = scriptbuf[0] ? scriptbuf : "/";
		script = slash + 1;
	}
	if (!dir) dir = getenv("FLEXHUB_HOME");
	if (!dir && !file_exists(script)) {
		static char exedir[PATH_MAX];
		char *slash;
		snprintf(exedir, sizeof(exedir), "%s", exe_path);
		slash = strrchr(exedir, '/');
		if (slash) { *slash = '\0'; dir = exedir; }
	}
	if (dir && chdir(dir) != 0) {
		log_msg("cannot change to hub directory %s: %s", dir, strerror(errno));
		return 1;
	}
	if (!file_exists(script)) {
		char cwd[PATH_MAX];
		log_msg("%s not found in %s (use -C DIR)", script, getcwd(cwd, sizeof(cwd)) ? cwd : "?");
		return 1;
	}

	if (daemon_mode && daemonize(logfile) != 0) return 1;
	if (pidfile && write_pidfile(pidfile) != 0) return 1;

	setvbuf(stdout, NULL, _IOLBF, 0);
	main_thread = pthread_self();
	setup_signals();

	L = luaL_newstate();
	if (!L) { log_msg("cannot create Lua state: out of memory"); return 1; }
	luaL_openlibs(L);
	register_builtins(L);

	luaL_newmetatable(L, THREAD_HANDLE_MT);
	lua_pushcfunction(L, l_thread_tostring);
	lua_setfield(L, -2, "__tostring");
	lua_pop(L, 1);
	for (i = 0; runtime_funcs[i].name; i++) lua_register(L, runtime_funcs[i].name, runtime_funcs[i].func);

	lua_pushstring(L, exe_path);
	lua_setglobal(L, "_EXEPATH");
	lua_pushstring(L, "FlexHub runtime " FLEXHUB_RUNTIME_VERSION);
	lua_setglobal(L, "_RUNTIME");

	/* arg[1..n]: hub arguments (Lua AIO convention), arg[0]: script */
	lua_createtable(L, argc - first_arg, 1);
	lua_pushstring(L, script);
	lua_rawseti(L, -2, 0);
	for (i = first_arg; i < argc; i++) {
		lua_pushstring(L, argv[i]);
		lua_rawseti(L, -2, i - first_arg + 1);
	}
	lua_setglobal(L, "arg");

	log_msg("starting %s (pid %ld, %s)", script, (long)getpid(), LUA_RELEASE);
	if (luaL_loadfile(L, script) != 0 || lua_pcall(L, 0, 0, 0) != 0) {
		report_error(L, lua_tostring(L, -1));
		lua_pop(L, 1);
		status = 1;
	}

	if (restart_requested) {
		restart_process();
		status = 1;
	} else {
		log_msg("%s finished", script);
	}

	/* Worker threads may still be inside the Lua state, so it is not closed:
	 * exit() flushes all files and the OS reclaims the rest. */
	fflush(NULL);
	exit(status);
}
