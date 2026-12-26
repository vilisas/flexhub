# FlexHub-Sutemos 0.4.0 – headless, portable FlexHub fork

FlexHub-Sutemos is a fork of FlexHub — a Direct Connect hub for NMDC and ADC,
written in Lua — rebuilt so it no longer depends on the 2008 i386 binaries it shipped with.
It runs headless on Linux amd64, arm64, armhf (and anything else with a C compiler).

## Version and credits

| | |
|---|---|
| This version | **FlexHub-Sutemos 0.4.0** (fork of FlexHub, portable headless build), runtime 1.0 |
| Based on | **FlexHub Beta 0.2, svn rev 1469** (2013, last revisions by Ruud), from the FlexHub project on SourceForge: [sourceforge.net/projects/flexhubdc/files](https://sourceforge.net/projects/flexhubdc/files/) |
| Original release | FlexHub Beta 0.2 svn 1236 for Linux, from SourceForge: [FlexHub_0.2_1236_linux.tgz](https://sourceforge.net/projects/flexhubdc/files/FlexHub%20Beta/FlexHub_0.2_1236_linux.tgz) (project page: https://sourceforge.net/projects/flexhubdc/) |
| Fork by | **Vlz**, using **Claude** (Anthropic) |
| Tested on | Linux amd64; arm64 on a Raspberry Pi 5 |
| Original authors | Daywalker, FlipFlop and en_dator, and the FlexHub team (see `!about`) |

The hub reports itself as `FlexHub-Sutemos 0.4.0` (e.g. in the ADC `IINF VE`, NMDC
`$HubINFO` and `!about`, which also names the FlexHub code it is based on).
Versions are `x.y.z`: `z` for fixes, `y` for new features. `hub/Changelog.txt` lists the
changes per version on top of svn 1469 (0.3 was the first portable build, still named FlexHub Beta 0.3).
FlexHub is licensed under the GNU AGPL v3 (`hub/License.txt`); so are the changes in this fork.

```
make            # build/<arch>/flexhub  (needs gcc/cc, make, zlib and OpenSSL headers)
make TLS=0      # same, without TLS ports (no OpenSSL needed)
make test       # module, thread and TLS tests
make dist       # ready-to-run hub in build/<arch>/dist/flexhub
tests/run_smoke.sh   # end-to-end: start hub, NMDC+ADC logins (plain and TLS), chat, !restart, SIGTERM
```

## What changed

The original hub was Lua code plus closed i386 binaries: `lua` / `lua.so`
(the "Lua AIO 2.0" interpreter with pthreads) and `lib/*.so`.
These have been replaced by **one executable**, `flexhub`:

| original                  | replacement                                                     |
|---------------------------|-----------------------------------------------------------------|
| `lua`, `lua.so` (Lua AIO) | `runtime/flexhub.c` + Lua 5.1.5 with a global interpreter lock |
| `th.so`, `tth.so`, `dc.so`| `modules/fh_hash.c` + portable `modules/tiger.c` (new code)    |
| `bit.so`                  | `modules/fh_bit.c` (bitlib-compatible, 32-bit signed results)   |
| `zlib.so` (lzlib API)     | `modules/fh_zlib.c` (`compress`/`decompress`/`crc32`/`adler32`) |
| `socket.so`               | LuaSocket 2.0.2 (socket.core + mime.core)                       |
| `iconv.so`, `lfs.so`, `profiler.so` | lua-iconv 7, LuaFileSystem, LuaProfiler                |
| `ssl.so` (luasec 0.4.1)   | luasec 1.3.2 (`modules/luasec`, `hub/lib/ssl.lua`), OpenSSL 1.1.1 / 3.x |
| `wx.so`, `xml.so`, `geoip.so`, `uname.so` | not needed / not built (see limitations)  |

All C modules are compiled in and registered in `package.preload`, so nothing
architecture specific lives in `hub/lib`. `require` still loads extra `.so`
modules from `./lib` if you add some (the Lua API is exported).

**Compatibility was verified against the original binaries:** the old i386
`lua` and modules were run on this machine, and their outputs were captured in
`tests/vectors*.txt`. `tests/test_modules.lua` checks the new modules against them.
It covers Tiger hashes, TTH, CID/PID and password hashes, NMDC lock→key,
base32, bit operations, and zlib streams; all 123 checks match exactly.
Existing `settings/` from an old hub therefore keep working: stored password
hashes and hub IDs come out the same.

The hub's Lua code is FlexHub svn 1469, with these small edits:

* `core/Hub-Start.lua` — `DoRequire` no longer crashes when a module is missing
  (e.g. `wx`); the OS detection no longer shadows the `os` library; `RestartScript.sh`
  points at the real executable.
* `core/Hub-Start.lua` — name and version (`_APPNAME`, `_APPVER`, `_BASE`); `core/Hub-Cmds.lua` — fork credit in `!about`.
* `core/Hub-Funcs.lua` — `!restart` asks the runtime to re-exec itself (same PID,
  listening sockets released) instead of spawning `RestartScript.sh` via `io.popen`.

## Runtime

```
flexhub [runtime options] [script.lua] [--hub-option[=value] ...]

  -C DIR   hub directory (default: $FLEXHUB_HOME, else cwd if it has FlexHub.lua,
           else the directory of the executable)
  -d       daemonize (default: foreground — best for systemd/docker)
  -l FILE  with -d: log output to FILE
  -p FILE  write pid file
  -v / -h  version / help
```

Hub options are as before (see `hub/FlexHub.lua`): `--port=`, `--nick=`, `--pass=`,
`--passfile=`, `--resetpass`,
`--bind=`, `--userlimit=`, `--storagedir=`, `--noupdate`, ... First start:

```
cd build/x86_64-linux-gnu/dist/flexhub
read -rs FLEXHUB_PASS && export FLEXHUB_PASS    # owner password, kept out of `ps`
./flexhub --nick=Owner --port=411
```

The owner password can come from `FLEXHUB_PASS`, from the first line of a file
(`--passfile=FILE`) or from `--pass=` (visible to all local users in `ps`, so the hub warns).
It is used only to create the account; afterwards the password set in the hub
(`!setmypass`) stays, even if the hub is started with a password again.
Add `--resetpass` to replace it from the command line. A `--nickip` given at start replaces
the account's BindIP; without it, a BindIP set in the hub is kept.

* **SIGTERM / SIGINT** → the hub saves settings and stops (via its own `_SHUTDOWN`
  path); a second signal, or 30 s without finishing, forces exit.
* **!restart** inside the hub → clean stop, then the process re-executes itself.
* SIGPIPE/SIGHUP are ignored; output is line buffered (good for journald).

Thread API kept from Lua AIO: `ThreadCreate`, `ThreadDestroy`, `ThreadWait`,
`ThreadNewMutex`, `ThreadLockMutex`, `ThreadUnlockMutex`, `ThreadDestroyMutex`.
Improvements over the original: thread handles are garbage-collected objects, so a
stale handle can never cancel an unrelated thread. A thread can only be cancelled
while it does not hold the interpreter lock, so `ThreadDestroy` cannot freeze the hub.
Errors inside a thread are reported through `OnError` on that thread, not on the main state.

## TLS ports (adcs:// and nmdcs://)

Secure ports are opened with `--sport=` (comma separated, like `--port=`) or the
`FLEXHUB_SPORT` environment variable (same format; `--sport` wins if both are given),
and are saved in the hub settings like the regular ports. With Docker Compose put
`FLEXHUB_SPORT=1411` in `.env`. They need a certificate in the `certificates`
folder of the storage directory (`./certificates/`, in Docker `/data/certificates/`):

* `cert.pem` and `key.pem` of your own (e.g. from Let's Encrypt; `cert.pem` may contain the chain), or
* a self-signed one: set the real address with `!set hub_address host:port`, then `!createcert`
  (`-force` replaces an existing one). This needs the `openssl` command line tool; secure
  ports that could not open without a certificate are opened right away.

Only TLS 1.2 and 1.3 are accepted. When the certificate is loaded the hub logs its keyprint;
ADC clients can pin it with `adcs://host:sport/?kp=SHA256/<keyprint>` (`!createcert` prints
the full address). Handshakes are non-blocking and run in their own thread: a client that
stalls during the handshake is dropped after `!set ssl_handshaketimeout` (default 10 s),
and a client that doesn't speak TLS is dropped right away.

## ARM / other architectures

On the device itself (Raspberry Pi OS, Debian, Ubuntu, Alpine, ...):

```
sudo apt install gcc make zlib1g-dev libssl-dev openssl   # alpine: apk add build-base zlib-dev openssl-dev openssl
make && make test && make dist
```

Cross compiling (zlib and OpenSSL for the target are needed at link time; add `TLS=0` to
build without OpenSSL):

```
make CC=aarch64-linux-gnu-gcc   CFLAGS="-O2 -I/path/to/zlib -I/path/to/openssl/include" LDFLAGS="-L/path/to/zlib -L/path/to/openssl/lib"
make CC=arm-linux-gnueabihf-gcc CFLAGS="-O2 -I/path/to/zlib" LDFLAGS="-L/path/to/zlib" TLS=0
```

Docker (multi-arch via buildx): see `Dockerfile`; data lives in the `/data` volume.

Docker Compose:

```
cp .env.example .env && chmod 600 .env    # then edit: owner nick/password, ports, TLS port, TZ
                                           # FLEXHUB_PASS is only needed on first start
docker compose up -d --build
docker compose logs -f
docker compose down                        # hub saves its settings and stops cleanly
```

## systemd

`make install` (PREFIX=/opt/flexhub), then follow the comments in
`packaging/flexhub.service`.

## Limitations

* The wxWidgets console GUI is gone (headless only); `--nogui` is implied.
* `!update` and hublist/webstats registration talk to flexhub.org, which no longer exists.
* Country lookup uses `scripts/IpToCountry.csv` (webnet77), whose data is from 2020.

## Layout

```
runtime/     flexhub.c (launcher, threads, signals), luauser.h, lua/ (Lua 5.1.5, +2 lines in luaconf.h)
modules/     tiger/TTH/base32, th/tth/dc, bit, zlib + vendored luasocket, luasec, lfs, iconv, profiler
hub/         FlexHub Lua code and data (rev 1469)
tests/       test_modules.lua, test_threads.lua, test_tls.lua, run_smoke.sh, smoke_client.lua, vectors*.txt
packaging/   flexhub.service
```
