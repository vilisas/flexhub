#!/bin/sh
# End-to-end test: stage a throw-away hub, start it, log in over NMDC and ADC,
# then stop it with SIGTERM and check it shut down cleanly.
#
#   tests/run_smoke.sh [path/to/flexhub-binary]
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
bin=${1:-$root/build/$(${CC:-cc} -dumpmachine)/flexhub}
bin=$(cd "$(dirname "$bin")" && pwd)/$(basename "$bin")
port=${SMOKE_PORT:-14111}
sport=$((port + 1))
work=$(mktemp -d "${TMPDIR:-/tmp}/flexhub-smoke.XXXXXX")
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$work"' EXIT INT TERM

cp -a "$root/hub/." "$work/"
cp "$bin" "$work/flexhub"

# TLS port: only when the runtime has TLS built in and the openssl tool is there for a test certificate
tls=no
if "$bin" -v | grep -q "^TLS: luasec" && command -v openssl >/dev/null 2>&1; then
	mkdir -p "$work/certificates"
	if openssl req -x509 -nodes -sha256 -days 1 -subj /CN=smoke.invalid -newkey rsa:2048 \
		-keyout "$work/certificates/key.pem" -out "$work/certificates/cert.pem" >/dev/null 2>&1; then
		tls=yes
	fi
fi
sportarg=
[ $tls = yes ] && sportarg="--sport=$sport"

FLEXHUB_PASS=smoke-pass-123 "$work/flexhub" -C "$work" --nick=Owner --port="$port" $sportarg >"$work/hub.out" 2>&1 &
pid=$!

i=0
until "$bin" -C "$here" smoke_probe.lua "$port" >/dev/null 2>&1; do
	i=$((i + 1))
	if [ $i -gt 60 ] || ! kill -0 "$pid" 2>/dev/null; then
		echo "hub did not start listening on port $port"; cat "$work/hub.out"; exit 1
	fi
	sleep 0.5
done

status=0
"$bin" -C "$here" smoke_client.lua --port="$port" --nick=Owner --pass=smoke-pass-123 || status=1

if [ $tls = yes ]; then
	echo "---- TLS port $sport"
	"$bin" -C "$here" smoke_client.lua --port="$sport" --tls=1 --nick=Owner --pass=smoke-pass-123 || status=1
	if grep -q "keyprint: SHA256/[A-Z2-7]\{52\}" "$work/hub.out" "$work/logs/Feed.log" 2>/dev/null; then echo "ok   TLS keyprint logged"; else echo "FAIL TLS keyprint logged"; status=1; fi
else
	echo "skip TLS port (runtime built with TLS=0 or no openssl tool)"
fi

# in-hub restart: the runtime re-execs itself (same pid) and must bind the port again
code=$(sed -n 's/.*"bConfirmCode"\] = "\([A-Z2-7]*\)".*/\1/p' "$work/settings/HubSettings.ini" | head -n 1)
if [ -n "$code" ] && "$bin" -C "$here" smoke_client.lua --port="$port" --nick=Owner --pass=smoke-pass-123 --restart="$code"; then
	i=0
	restarted=no
	while [ $i -le 60 ] && kill -0 "$pid" 2>/dev/null; do
		if grep -q "flexhub: restarting" "$work/hub.out" \
			&& [ "$(grep -c "starting FlexHub.lua (pid $pid," "$work/hub.out")" -ge 2 ] \
			&& "$bin" -C "$here" smoke_probe.lua "$port" >/dev/null 2>&1; then
			restarted=yes; break
		fi
		i=$((i + 1))
		sleep 0.5
	done
	if [ "$restarted" = yes ]; then
		echo "ok   hub restarted in place (pid $pid, $((i / 2))s)"
		"$bin" -C "$here" smoke_client.lua --port="$port" --nick=Owner --pass=smoke-pass-123 || status=1
	else
		echo "FAIL hub restart"; status=1
	fi
else
	echo "FAIL could not request a restart (confirm code: '$code')"; status=1
fi

kill -TERM "$pid"
i=0
while kill -0 "$pid" 2>/dev/null; do
	i=$((i + 1))
	if [ $i -gt 40 ]; then echo "FAIL hub did not stop within 20s after SIGTERM"; status=1; break; fi
	sleep 0.5
done
if grep -q "stop signal received" "$work/hub.out" && grep -q "FlexHub.lua finished" "$work/hub.out"; then
	echo "ok   clean shutdown on SIGTERM"
else
	echo "FAIL clean shutdown on SIGTERM"; status=1
fi
if [ -s "$work/settings/HubSettings.ini" ] && [ -s "$work/settings/HubAccounts.ini" ]; then
	echo "ok   settings saved"
else
	echo "FAIL settings saved"; status=1
fi
if [ -s "$work/logs/Error.log" ]; then
	echo "---- logs/Error.log"; cat "$work/logs/Error.log"
fi
[ $status -eq 0 ] || { echo "---- hub output"; cat "$work/hub.out"; }
exit $status
