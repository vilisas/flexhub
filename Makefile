# FlexHub - headless, portable build
#
#   make                 build build/<arch>/flexhub for this machine
#   make test            run module + runtime self tests
#   make dist            stage a ready to run hub in build/<arch>/dist/flexhub
#   make install         copy the staged hub to $(DESTDIR)$(PREFIX) (default /opt/flexhub)
#
# Cross compiling (needs a cross zlib for the final link), e.g.:
#   make CC=aarch64-linux-gnu-gcc
#
# Requirements: a C99 compiler, make, zlib headers + library (zlib1g-dev / zlib-dev),
# and for TLS ports (--sport) OpenSSL 1.1.1 or 3.x headers + library (libssl-dev / openssl-dev).
# Without OpenSSL build with TLS=0 (the hub then runs without secure ports).

CC      ?= cc
CFLAGS  ?= -O2 -g
ARCH    ?= $(shell $(CC) -dumpmachine 2>/dev/null || uname -m)
BUILD   := build/$(ARCH)
PREFIX  ?= /opt/flexhub
TLS     ?= 1

WARN    := -Wall -Wextra -Wno-unused-parameter -Wno-sign-compare -Wno-implicit-fallthrough
DEFS    := -DLUA_USE_LINUX -DLUA_USER_H='"luauser.h"' -D_FILE_OFFSET_BITS=64 -D_TIME_BITS=64 -D_GNU_SOURCE
ifeq ($(TLS),1)
DEFS    += -DFLEXHUB_TLS
endif
INCS    := -Iruntime -Iruntime/lua -Imodules
ALL_CFLAGS := -std=gnu99 -pthread $(DEFS) $(INCS) $(CFLAGS)
LDLIBS  := -lz -lm -ldl -pthread
# -E exports the Lua API so extra C modules can still be loaded with require()
ALL_LDFLAGS := -Wl,-E $(LDFLAGS)

LUA_SRC := $(filter-out runtime/lua/lua.c runtime/lua/luac.c runtime/lua/print.c,$(wildcard runtime/lua/*.c))

MOD_SRC := modules/tiger.c modules/fh_hash.c modules/fh_bit.c modules/fh_zlib.c \
           modules/iconv/luaiconv.c modules/lfs/lfs.c \
           $(addprefix modules/profiler/,clocks.c core_profiler.c function_meter.c stack.c lua50_profiler.c) \
           $(addprefix modules/luasocket/,auxiliar.c buffer.c except.c inet.c io.c luasocket.c mime.c \
                                          options.c select.c tcp.c timeout.c udp.c usocket.c)

# luasec 1.3.2 (TLS): built with its own include path, and its private copy of the
# LuaSocket internals is renamed (lsec_rename.h) so it can't clash with LuaSocket 2.0.2
LSEC_SRC := $(addprefix modules/luasec/,ssl.c context.c x509.c config.c ec.c options.c) \
            $(addprefix modules/luasec/luasocket/,buffer.c io.c timeout.c usocket.c)
ifeq ($(TLS),1)
MOD_SRC += $(LSEC_SRC)
LDLIBS  := -lssl -lcrypto $(LDLIBS)
endif

RT_SRC  := runtime/flexhub.c

OBJS    := $(patsubst %.c,$(BUILD)/obj/%.o,$(LUA_SRC) $(MOD_SRC) $(RT_SRC))
BIN     := $(BUILD)/flexhub
DIST    := $(BUILD)/dist/flexhub

.PHONY: all test dist install clean

all: $(BIN)

$(BIN): $(OBJS)
	$(CC) $(ALL_CFLAGS) $(ALL_LDFLAGS) -o $@ $(OBJS) $(LDLIBS)
	@echo "built $@"

# third party code is kept as released; only our own code gets the full warning set
$(BUILD)/obj/runtime/lua/%.o: runtime/lua/%.c runtime/luauser.h
	@mkdir -p $(dir $@)
	$(CC) $(ALL_CFLAGS) -Wall -c -o $@ $<

$(BUILD)/obj/modules/luasocket/%.o: modules/luasocket/%.c
	@mkdir -p $(dir $@)
	$(CC) $(ALL_CFLAGS) -w -c -o $@ $<

$(BUILD)/obj/modules/luasec/%.o: modules/luasec/%.c modules/luasec/lsec_rename.h
	@mkdir -p $(dir $@)
	$(CC) -std=gnu99 -pthread $(DEFS) -Iruntime -Iruntime/lua -Imodules/luasec \
	      -include modules/luasec/lsec_rename.h $(CFLAGS) -w -c -o $@ $<

$(BUILD)/obj/modules/profiler/%.o: modules/profiler/%.c
	@mkdir -p $(dir $@)
	$(CC) $(ALL_CFLAGS) -w -c -o $@ $<

$(BUILD)/obj/%.o: %.c runtime/luauser.h modules/tiger.h
	@mkdir -p $(dir $@)
	$(CC) $(ALL_CFLAGS) $(WARN) -c -o $@ $<

test: $(BIN)
	$(BIN) -C tests test_modules.lua
	$(BIN) -C tests test_threads.lua
	$(BIN) -C tests test_tls.lua

dist: $(BIN)
	rm -rf $(DIST)
	mkdir -p $(DIST)
	cp -a hub/. $(DIST)/
	cp $(BIN) $(DIST)/flexhub
	cp packaging/flexhub.service $(DIST)/
	cp README.md $(DIST)/README-portable.md
	@echo "staged hub in $(DIST)"

install: dist
	mkdir -p $(DESTDIR)$(PREFIX)
	cp -a $(DIST)/. $(DESTDIR)$(PREFIX)/
	@echo "installed to $(DESTDIR)$(PREFIX)"

clean:
	rm -rf build
