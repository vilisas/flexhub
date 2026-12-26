-- TLS (luasec) test.   Run: flexhub -C tests test_tls.lua
-- Uses the same server context settings as hub/protocols/Hub-SECURE.lua and the same
-- non-blocking pattern as the hub (settimeout(0), dohandshake until done, select + dirty).
-- Needs the openssl command line tool to create a throw-away certificate.
package.path = "../hub/lib/?.lua;" .. package.path
require "socket"
require "dc"

local failures, passes = 0, 0
local function check(name, cond, detail)
	if cond then passes = passes + 1 print("ok   " .. name)
	else failures = failures + 1 print("FAIL " .. name .. (detail and (": " .. tostring(detail)) or "")) end
end

local okreq, ssl = pcall(require, "ssl")
if not okreq or type(ssl) ~= "table" then
	print("skip: TLS not built in (" .. tostring(ssl):match("^[^\n]*") .. ")")
	os.exit(0)
end

-- throw-away certificate
local dir = os.tmpname()
os.remove(dir)
assert(os.execute("mkdir -m 700 '" .. dir .. "'") == 0)
local cert, key = dir .. "/cert.pem", dir .. "/key.pem"
local rc = os.execute("openssl req -x509 -nodes -sha256 -days 1 -subj /CN=test.invalid -newkey rsa:2048" ..
	" -keyout '" .. key .. "' -out '" .. cert .. "' >/dev/null 2>&1")
if rc ~= 0 then
	print("skip: could not create a certificate with the openssl tool")
	os.execute("rm -rf '" .. dir .. "'")
	os.exit(0)
end

local srvctx, err = ssl.newcontext({
	mode = "server", protocol = "any", key = key, certificate = cert, verify = {"none"},
	options = {"all", "no_sslv2", "no_sslv3", "no_tlsv1", "no_tlsv1_1", "no_compression", "no_renegotiation", "cipher_server_preference"},
})
check("server context", srvctx ~= nil, err)

local listener = assert(socket.tcp())
assert(listener:setoption("reuseaddr", true))
assert(listener:bind("127.0.0.1", 0))
assert(listener:listen(4))
local _, port = listener:getsockname()
listener:settimeout(2)

-- connect a client with the given protocol, run both handshakes non-blocking side by side
local function pair(protocol)
	local c = assert(socket.tcp())
	c:settimeout(2)
	assert(c:connect("127.0.0.1", port))
	local s = assert(listener:accept())
	local cli = assert(ssl.wrap(c, {mode = "client", protocol = protocol, verify = {"none"}}))
	local srv = assert(ssl.wrap(s, srvctx))
	cli:settimeout(0)
	srv:settimeout(0)
	local cdone, sdone, cerr, serr = false, false, nil, nil
	local deadline = socket.gettime() + 5
	while socket.gettime() < deadline and not ((cdone or cerr) and (sdone or serr)) do
		if not cdone and not cerr then
			local r, e = cli:dohandshake()
			if r then cdone = true elseif e ~= "wantread" and e ~= "wantwrite" then cerr = e end
		end
		if not sdone and not serr then
			local r, e = srv:dohandshake()
			if r then sdone = true elseif e ~= "wantread" and e ~= "wantwrite" then serr = e end
		end
		socket.select({cli, srv}, nil, 0.01)
	end
	return cli, srv, cdone and sdone, cerr or serr
end

-- 1. modern client: handshake, keyprint, data both ways, select sees buffered data
local cli, srv, ok, herr = pair("any")
check("handshake TLS 1.2+", ok, herr)
if ok then
	local info = srv:info()
	check("negotiated version is TLS 1.2 or 1.3", info and (info.protocol == "TLSv1.2" or info.protocol == "TLSv1.3"), info and info.protocol)

	-- the hub reads with receive(n) and keeps the partial data; 3 lines arrive in one TLS record
	assert(cli:send("HSUP ADBASE ADTIGR\nBINF AAAA NItest\nHMSG hello\n"))
	local got, deadline = "", socket.gettime() + 3
	while socket.gettime() < deadline and #got < 49 do
		local rect = socket.select({srv}, nil, 0.05)
		if #rect > 0 then
			local d, e, partial = srv:receive(8)        -- smaller than the record: rest stays buffered in OpenSSL
			got = got .. (d or partial or "")
			if e and e ~= "timeout" and e ~= "wantread" then break end
		end
	end
	check("server receives all data (select + dirty)", got == "HSUP ADBASE ADTIGR\nBINF AAAA NItest\nHMSG hello\n", got)

	-- large send in non-blocking mode: partial writes must be resumable with the rest of the data
	local big = string.rep("0123456789abcdef", 64 * 1024)   -- 1 MiB
	local sent, recv, rbuf = 0, 0, {}
	deadline = socket.gettime() + 10
	while socket.gettime() < deadline and recv < #big do
		if sent < #big then
			local r, e, last = srv:send(big, sent + 1)
			local n = r or last or sent
			if n > sent then sent = n end
		end
		local d, e, partial = cli:receive(65536)
		d = d or partial
		if d and #d > 0 then recv = recv + #d rbuf[#rbuf + 1] = d end
	end
	check("1 MiB non-blocking transfer", recv == #big and table.concat(rbuf) == big, recv .. "/" .. #big)

	cli:close()
	srv:close()
end

-- 2. TLS 1.0 and 1.1 clients are refused
for _, proto in ipairs({"tlsv1", "tlsv1_1"}) do
	local c2, s2, ok2, e2 = pair(proto)
	check(proto .. " refused", not ok2, "handshake succeeded")
	c2:close()
	s2:close()
end

-- 3. keyprint as the hub computes it (SHA256, base32 without padding, 52 chars)
local f = assert(io.open(cert))
local pem = f:read("*a")
f:close()
local x = ssl.loadcertificate(pem)
local hex = x:digest("sha256")
local raw = hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end)
local kp = dc.EncodetoBase32(raw):gsub("=", "")
check("keyprint format", #kp == 52 and kp:find("^[A-Z2-7]+$") ~= nil, kp)

listener:close()
os.execute("rm -rf '" .. dir .. "'")
print(("%d passed, %d failed"):format(passes, failures))
if failures > 0 then os.exit(1) end
