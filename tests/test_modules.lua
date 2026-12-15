-- Compares the compiled-in modules with output captured from the original
-- i386 FlexHub 0.2 binaries (lib/th.so, tth.so, dc.so, bit.so, zlib.so).
-- Raw captures: vectors.txt, vectors2.txt.   Run: flexhub -C tests test_modules.lua

local failures, passes = 0, 0
local function hex(s) return (tostring(s):gsub(".", function(c) return string.format("%02x", c:byte()) end)) end
local function unhex(h) return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end
local function check(name, got, want)
	if got == want then
		passes = passes + 1
	else
		failures = failures + 1
		print(("FAIL %s\n  got:  %s\n  want: %s"):format(name, tostring(got), tostring(want)))
	end
end

for _, m in ipairs{"socket", "th", "tth", "dc", "bit", "zlib", "iconv", "lfs", "profiler"} do
	local ok, err = pcall(require, m)
	check("require " .. m, ok and true or err, true)
	check("global " .. m, type(_G[m]), "table")
end
check("global mime (opened by socket)", type(mime), "table")
check("socket.gettime", type(socket.gettime()), "number")

-- th.hash ------------------------------------------------------------------
local inputs = {
	[""] = {"24F0130C63AC9332 16166E76B1BB925F F373DE2D49584E7A", "LWPNACQDBZRYXW3VHJVCJ64QBZNGHOHHHZWCLNQ"},
	["abc"] = {"F258C1E88414AB2A 527AB541FFC5B8BF 935F7B951C132951", "ASD4UJSEH5M47PDYB46KBTSQTSGDKLBHYXOMUIA"},
	["Tiger"] = {"9F00F599072300DD 276ABB38C8EB6DEC 37790C116F9D2BDF", "VD5PXIETOFDRL47QTK2K3XPX2A6LG5XTQFAC5OA"},
	["1234567890"] = {"F83765A3B2AA5A87 CD5467424B94A595 9FA2C4EA7742421C", "DV7XK7TJHR3JSVAVC5T5RSZSISWI3E25L2NIWUY"},
	[string.rep("A", 63)] = {"B172000ACFDAC18A 540CD692350C7D0D 703F667E290D6018", "6KURI7W7Z7LLYIWSHANLUEHLNN2NWZK4UXYUMNY"},
	[string.rep("B", 64)] = {"0F58E8E95D3D6E3B 489BB699AC6DC627 C8D109996F925C0A", "YN4DL464Y2YXX4WQ4TECIBAB7EK7VBJ5VDYVEUA"},
	[string.rep("x", 1025)] = {"AA48674F65EDEE23 84A18A706D63FEBD AF848638C80EE93E", "KIGHSCQH5NDKM5WYEJ26PW7JYVKUNAMPWSJAVSI"},
	[string.rep("q", 5000)] = {"806A9E21FB543150 4D27804C3E688E66 673ABC9016C2DA5C", "5CBHGUHVMANJIKVEI4GQUZ6SJHD77N43FPZVSFQ"},
	["1300000000"] = {"2916F44DBAD8B241 B17BCDBB230319B7 BE31DADD288A751F", "TVSTCABOBBCVPFDYYUTPUBUUEIXEY73VKVFQX3Y"},
}
for s, want in pairs(inputs) do
	check("th.hash #" .. #s, th.hash(s), want[1])
	check("tth.buffer #" .. #s, tth.buffer(s), want[2])
end
check("th.hash(number)", th.hash(1300000000), "2916F44DBAD8B241 B17BCDBB230319B7 BE31DADD288A751F")

-- tth.file -----------------------------------------------------------------
local tmp = os.tmpname()
local f = assert(io.open(tmp, "wb")) f:write(string.rep("z", 3000)) f:close()
check("tth.file", tth.file(tmp), "3PBK73S5TXKQF3W323I6WO4ZVECWMLIQ7RGLMUI")
-- larger file: several tree levels and a partial last leaf
f = assert(io.open(tmp, "wb")) for i = 1, 300 do f:write(string.rep(string.char(i % 256), 1000)) end f:close()
local fh = assert(io.open(tmp, "rb")) local content = fh:read("*a") fh:close()
check("tth.file == tth.buffer (300000 bytes)", tth.file(tmp), tth.buffer(content))
os.remove(tmp)
check("tth.file missing", select(2, pcall(tth.file, "/nonexistent/x")):match("file not found") ~= nil, true)

-- dc -----------------------------------------------------------------------
local pid = th.hash("hubidnickip")
check("hub pid", pid, "926B6703B6602BF1 62C9B5F522820E34 F18C5F17DA3A20D9")
check("dc.hashpid(th pid)", dc.hashpid(pid), "OU3RWDPYWH2PRMAT32HA7DHWUQJ6XGJGF5TKKAQ")
check("dc.hashpid AAAB", dc.hashpid("AAAB"), "UFTJKWKZMK2ET5VP5PGSBGA5XWUHRRJBTJKFOBY")
check("dc.hashpid ABCD", dc.hashpid("ABCD"), "JG43DKVQJN5R2NA55QZ7TEX7O3FWRNORJG7Y5ZY")
check("dc.hashpid empty", dc.hashpid(""), "ZXO4VT7KPNYLJBLFLOR5YP3A33SPNOHYMEDJ4MY")
check("dc.hashpid cid", dc.hashpid("OU3RWDPYWH2PRMAT32HA7DHWUQJ6XGJGF5TKKAQ"), "3NZPQKSCRMRTTPMMVDWSJWN6HGKLILUTLPQPW3A")
check("dc.hashpid lower", dc.hashpid("zzzz"), "LILCH7U2SVLJVZVUZQTK3LV6N3AYOXQVPISBHPI")
check("dc.hashpid A*60", dc.hashpid(string.rep("A", 60)), "ZXO4VT7KPNYLJBLFLOR5YP3A33SPNOHYMEDJ4MY")

local cid = "OU3RWDPYWH2PRMAT32HA7DHWUQJ6XGJGF5TKKAQ"
local pas = {
	{"secret", "SALTSALTSALT", "RMXLR7QZDMEOS2362XKW7OMTSOPGN6V6UBJXOVI", "J4Q6UU5PPCPB5U7IJ2LTSTPPGECWCP24XLY6CMI"},
	{"", "", "GKJ2YYYMCPYCIX4SXOYXM3QWCZ5E4WCJFXPHH4Y", "3NZPQKSCRMRTTPMMVDWSJWN6HGKLILUTLPQPW3A"},
	{"x", "A", "XPAWE6QFJ4HTJVW6MMPRBFYJI43KJ257BMSN2MI", "2H74IRT5I5L5E64G263ZGLSEVXM6GEN3KZUNCXI"},
	{"pw", "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567", "G6CLDBYGWWUAFFXA5OQ5GFIX4EOIEB2IRGRWS7A", "HPVG4QM7EP2MP5F3VHHWLS66ELCARZBGLWHRHSA"},
	{"pw", "ABCDEFGHIJKLMNOPQRSTUVWXYZ2345678", "G6CLDBYGWWUAFFXA5OQ5GFIX4EOIEB2IRGRWS7A", "HPVG4QM7EP2MP5F3VHHWLS66ELCARZBGLWHRHSA"},
	{"pw", "MZXW6YTBOI", "5BCLDAOK545KST65NYBCNEXCQM57RDOYT2F355A", "3JWLRWXV2IIQXYILPWA7WZNGQSALSDKZX6FAK7Y"},
}
for i, t in ipairs(pas) do
	check("dc.hashpas " .. i, dc.hashpas(t[1], t[2]), t[3])
	check("dc.hashpasos " .. i, dc.hashpasos(t[1], t[2], cid), t[4])
end

local keys = {
	{"EXTENDEDPROTOCOL_FLEXHUB_MULTIPROTOCOL_AAAB", "34d1c011b0a010104120d1b1b1c0c0303191a090d101d171d121819181d19120d1b1b1c0c03031e12f2544434e303030252f2f2544434e303030252f30"},
	{"EXTENDEDPROTOCOL_ABCABCABCABCABCABC Pk=version", "14d1c011b0a010104120d1b1b1c0c03031e130102030102030102030102030102030103607b365b4317110a12f2544434e303936252f10"},
	{"abc", "563010"},
	{"a", "50"},
	{"\5\36\96\124\126$|`~\1\255", "ef1244c120a585c1e1f7ef"},
	{"ZZZZ", "f52f2544434e303030252f2f2544434e303030252f2f2544434e303030252f"},
}
for i, t in ipairs(keys) do check("dc.computeAccessKey " .. i, hex(dc.computeAccessKey(t[1])), t[2]) end
check("dc.computeAccessKey empty", dc.computeAccessKey(""), nil)

local to32 = {{"", ""}, {"f", "MY"}, {"fo", "MZXQ"}, {"foo", "MZXW6"}, {"foob", "MZXW6YQ"}, {"fooba", "MZXW6YTB"}, {"foobar", "MZXW6YTBOI"},
	{string.rep("x", 24), "PB4HQ6DYPB4HQ6DYPB4HQ6DYPB4HQ6DYPB4HQ6A"}}
for _, t in ipairs(to32) do check("dc.EncodetoBase32 " .. t[1], dc.EncodetoBase32(t[1]), t[2]) end
local from32 = {{"", ""}, {"MY", "66"}, {"MZXQ", "666f"}, {"MZXW6", "666f6f"}, {"MZXW6YQ", "666f6f62"}, {"MZXW6YTB", "666f6f6261"},
	{"MZXW6YTBOI", "666f6f626172"}, {"mzxw6ytboi", "666f6f626172"}, {"MZ XW 6Y 01 89 TB", "666f6f6261"}, {"AAAB", ""}, {"7777777", "ffffffffe0"}}
for _, t in ipairs(from32) do check("dc.EncodefromBase32 " .. t[1], hex(dc.EncodefromBase32(t[1])), t[2]) end

-- bit ----------------------------------------------------------------------
check("bit.bits", bit.bits, 32)
check("bxor", bit.bxor(5, 3), 6)
check("band", bit.band(0xff00, 0x0ff0), 3840)
check("bor", bit.bor(1, 2), 3)
check("bnot 0", bit.bnot(0), -1)
check("lshift 1,31", bit.lshift(1, 31), -2147483648)
check("bxor -1,1", bit.bxor(-1, 1), -2)
check("bnot 5", bit.bnot(5), -6)
check("band -1", bit.band(-1, 0xffffffff), -1)
check("bor 2^31", bit.bor(2^31, 1), -2147483647)
check("bxor 2^32+5", bit.bxor(2^32 + 5, 1), 4)
check("lshift 0xff,28", bit.lshift(0xff, 28), -268435456)
check("rshift -1,1", bit.rshift(-1, 1), 2147483647)
check("arshift -16,2", bit.arshift(-16, 2), -4)
check("cast 2^32+7", bit.cast(2^32 + 7), 7)
check("cast 3e9", bit.cast(3000000000), -1294967296)
check("band 4.7", bit.band(4.7, 7), 4)
check("bxor variadic", bit.bxor(1, 2, 4, 8), 15)

-- NMDC key computed in Lua by Hub-Funcs (uses bit) must equal dc.computeAccessKey
local function lua_lock2key(lock)
	local aKey = {}
	table.insert(aKey, bit.bxor(bit.bxor(bit.bxor(lock:byte(1), lock:byte(-1), lock:byte(-2), 5))))
	for i = 2, #lock do table.insert(aKey, bit.bxor(lock:byte(i), lock:byte(i - 1))) end
	local out = {}
	for i = 1, #aKey do
		local b = bit.bor(bit.band(aKey[i] * (2 ^ 4), 240), bit.band(math.floor(aKey[i] / (2 ^ 4)), 15))
		if b == 0 or b == 5 or b == 36 or b == 96 or b == 124 or b == 126 then
			out[#out + 1] = string.format("/%%DCN%03d%%/", b)
		else
			out[#out + 1] = string.char(b)
		end
	end
	return table.concat(out)
end
local lock = "EXTENDEDPROTOCOL_FLEXHUB_MULTIPROTOCOL_AAAB"
check("lua lock2key == dc.computeAccessKey", lua_lock2key(lock), dc.computeAccessKey(lock))

-- zlib ---------------------------------------------------------------------
check("zlib level 1", hex(zlib.compress("hello hello hello hello", 1)), "7801cb48cdc9c957c8402701680308b1")
check("zlib header default", hex(zlib.compress("abc")):sub(1, 4), "789c")
check("zlib header 9", hex(zlib.compress("x", 9)):sub(1, 4), "78da")
local big = string.rep("FlexHub zlib roundtrip ", 5000)
check("zlib roundtrip", zlib.decompress(zlib.compress(big, 1)), big)
check("zlib decompress garbage", zlib.decompress("not zlib"), nil)
check("crc32()", zlib.crc32(), 0)
check("crc32 abc", zlib.crc32(0, "abc"), 891568578)
check("adler32()", zlib.adler32(), 1)
check("adler32 abc", zlib.adler32(1, "abc"), 38600999)

-- iconv --------------------------------------------------------------------
local cd = iconv.new("utf-8", "iso-8859-1")
check("iconv latin1->utf8", cd:iconv("\228bc"), "\195\164bc")
local cd2 = iconv.new("utf-8", "windows-1252")
check("iconv cp1252", cd2:iconv("\128"), "\226\130\172")
check("iconv constants", type(iconv.ERROR_INVALID), "number")

-- lfs ----------------------------------------------------------------------
check("lfs.currentdir", type(lfs.currentdir()), "string")
check("lfs.attributes", lfs.attributes(".", "mode"), "directory")

-- sockets: TCP loopback through select ------------------------------------
local srv = assert(socket.tcp())
assert(srv:setoption("reuseaddr", true))
assert(srv:bind("127.0.0.1", 0))
assert(srv:listen(5))
local _, port = srv:getsockname()
local cli = assert(socket.tcp())
cli:settimeout(2)
assert(cli:connect("127.0.0.1", port))
srv:settimeout(2)
local conn = assert(srv:accept())
cli:send("$Lock test|")
local r = socket.select({conn}, nil, 2)
check("socket.select readable", #r, 1)
conn:settimeout(2)
check("socket receive", conn:receive(11), "$Lock test|")
cli:close() conn:close() srv:close()

print(("%d passed, %d failed"):format(passes, failures))
if failures > 0 then os.exit(1) end
