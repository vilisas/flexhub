-- Protocol smoke test against a running hub.
--   flexhub -C tests smoke_client.lua --host=127.0.0.1 --port=411 --nick=Owner --pass=secret
-- Logs in over NMDC (as the given registered user and as a guest) and over ADC,
-- and checks that main chat messages are delivered.
require "socket"
require "dc"
require "zlib"
package.path = "../hub/lib/?.lua;" .. package.path

local opt = {host = "127.0.0.1", port = "411", nick = "Owner", pass = ""}
for _, a in ipairs(arg) do
	local k, v = a:match("^%-%-(%w+)=(.*)$")
	if k then opt[k] = v end
end
local verbose = (os.getenv("SMOKE_VERBOSE") or "") ~= ""
math.randomseed(os.time())

local failures, passes = 0, 0
local function check(name, cond, detail)
	if cond then passes = passes + 1 print("ok   " .. name)
	else failures = failures + 1 print("FAIL " .. name .. (detail and (": " .. tostring(detail)) or "")) end
end

local function connect()
	local c = assert(socket.tcp())
	c:settimeout(5)
	local ok, err = c:connect(opt.host, tonumber(opt.port))
	if not ok then return nil, err end
	if opt.tls then	-- --tls=1: secure port (adcs:// / nmdcs://)
		local ssl = require "ssl"
		local s, werr = ssl.wrap(c, {mode = "client", protocol = "any", verify = {"none"}})
		if not s then return nil, werr end
		s:settimeout(5)
		local hs, herr = s:dohandshake()
		if not hs then return nil, "TLS handshake: " .. tostring(herr) end
		c = s
	end
	c:settimeout(0.2)
	return c
end

-- read until pattern appears in accumulated data or timeout
local function read_until(c, buf, pattern, timeout)
	local deadline = socket.gettime() + (timeout or 5)
	while socket.gettime() < deadline do
		if buf.data:find(pattern) then return true end
		local d, err, partial = c:receive(4096)
		d = d or partial
		if d and #d > 0 then
			if verbose then io.write("<< ", (d:gsub("[\r\n]", "\\n"):gsub("[%z\1-\8\14-\31\128-\255]", "?")), "\n") end
			buf.data = buf.data .. d
			-- NMDC ZPipe: "$ZOn|" followed by a zlib stream
			local pre, z = buf.data:match("^(.-)%$ZOn|(.*)$")
			if z then
				local plain = zlib.decompress(z)
				if plain then
					buf.zlib_blocks = (buf.zlib_blocks or 0) + 1
					buf.data = pre .. plain
				end
			end
		elseif err == "closed" then
			return buf.data:find(pattern) ~= nil
		end
	end
	return buf.data:find(pattern) ~= nil
end

local function send(c, s)
	if verbose then io.write(">> ", (s:gsub("\n", "\\n")), "\n") end
	return c:send(s)
end

-- NMDC -----------------------------------------------------------------------
local function nmdc_login(nick, pass, zpipe)
	local c, err = connect()
	if not c then return nil, err end
	local buf = {data = ""}
	if not read_until(c, buf, "%$Lock ([^|]-) Pk=[^|]*|", 8) then c:close() return nil, "no $Lock: " .. buf.data:sub(1, 200) end
	local lock = buf.data:match("%$Lock (%S+)")
	buf.data = ""
	send(c, "$Supports NoHello NoGetINFO UserCommand UserIP2 TTHSearch " .. (zpipe and "ZPipe0 " or "") .. "|$Key " .. dc.computeAccessKey(lock) .. "|$ValidateNick " .. nick .. "|")
	if not read_until(c, buf, "%$GetPass|", 3) then
		if not read_until(c, buf, "%$Hello " .. nick .. "|", 5) then c:close() return nil, "no $Hello/$GetPass: " .. buf.data:sub(1, 300) end
	else
		send(c, "$MyPass " .. pass .. "|")
		if not read_until(c, buf, "%$Hello " .. nick .. "|", 5) then c:close() return nil, "password rejected: " .. buf.data:sub(1, 300) end
	end
	send(c, "$Version 1,0091|$GetNickList|$MyINFO $ALL " .. nick .. " smoke test<++ V:0.868,M:A,H:1/0/0,S:5>$ $100\1$smoke@example.invalid$1073741824$|")
	if not read_until(c, buf, "%$MyINFO %$ALL " .. nick .. " ", 5) then c:close() return nil, "own $MyINFO not echoed: " .. buf.data:sub(1, 300) end
	return c, buf
end

if opt.restart then
	-- only ask the hub to restart itself (used by run_smoke.sh)
	local c, b = nmdc_login(opt.nick, opt.pass, false)
	check("NMDC login for restart", c ~= nil, b)
	if c then
		b.data = ""
		send(c, "<" .. opt.nick .. "> +restart " .. opt.restart .. "|")
		-- the hub answers "<FlexBot> Restarting..." (or "Wrong or missing confirmation code")
		local ok = read_until(c, b, "<[^>]+> Restarting%.%.%.|", 10)
		check("restart accepted", ok, (b.data:match("<[^>]+> [^|]*onfirm[^|]*") or b.data:sub(-200)))
		-- stay connected until the hub goes down, so the command is surely processed
		if ok then read_until(c, b, "\0never\0", 10) end
		c:close()
	end
	os.exit(failures > 0 and 1 or 0)
end

local owner, obuf = nmdc_login(opt.nick, opt.pass, true)
check("NMDC login as registered " .. opt.nick .. " (ZPipe)", owner ~= nil, obuf)
check("NMDC ZPipe block decoded", owner and (obuf.zlib_blocks or 0) > 0)

if opt.tls then check("connected over TLS", owner ~= nil) end

local guestnick = "smoke" .. math.random(1000, 9999)
local guest, gbuf = nmdc_login(guestnick, "")
check("NMDC login as guest " .. guestnick, guest ~= nil, gbuf)

if owner and guest then
	local msg = "hello from the portable flexhub " .. os.time()
	send(guest, "<" .. guestnick .. "> " .. msg .. "|")
	check("NMDC main chat delivered", read_until(owner, obuf, msg, 5))
	obuf.data = ""
	send(owner, "<" .. opt.nick .. "> +help|")
	check("NMDC hub command +help answered", read_until(owner, obuf, "help", 5), obuf.data:sub(1, 200))
end

-- ADC ------------------------------------------------------------------------
local function adc_login(nick)
	local c, err = connect()
	if not c then return nil, err end
	local buf = {data = ""}
	send(c, "HSUP ADBASE ADTIGR\n")
	if not read_until(c, buf, "ISID ([A-Z2-7][A-Z2-7][A-Z2-7][A-Z2-7])\n", 5) then c:close() return nil, "no ISID: " .. buf.data:sub(1, 200) end
	local sid = buf.data:match("ISID (%w+)")
	local pid = dc.EncodetoBase32(string.rep("\7", 24))     -- any 24 byte PID
	local cid = dc.hashpid(pid)
	send(c, "BINF " .. sid .. " ID" .. cid .. " PD" .. pid .. " NI" .. nick .. " SS0 SF0 VEsmoke HN1 HR0 HO0 SL1 I4127.0.0.1 SUTCP4\n")
	if not read_until(c, buf, "BINF " .. sid .. " ", 5) then c:close() return nil, "own BINF not echoed: " .. buf.data:sub(1, 300) end
	return c, buf, sid
end

local adcnick = "adcsmoke" .. math.random(1000, 9999)
local adc, abuf, asid = adc_login(adcnick)
check("ADC login " .. adcnick, adc ~= nil, abuf)
if adc and owner then
	local msg = "adc to nmdc " .. os.time()
	send(adc, "BMSG " .. asid .. " " .. msg:gsub(" ", "\\s") .. "\n")
	check("ADC chat reaches NMDC user", read_until(owner, obuf, msg, 5))
end

for _, c in ipairs{owner, guest, adc} do if c then c:close() end end
print(("%d passed, %d failed"):format(passes, failures))
if failures > 0 then os.exit(1) end
