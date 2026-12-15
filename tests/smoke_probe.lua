-- exits 0 when something accepts TCP connections on 127.0.0.1:<arg[1]>
require "socket"
local c = socket.tcp()
c:settimeout(1)
local ok = c:connect("127.0.0.1", tonumber(arg[1]))
c:close()
os.exit(ok and 0 or 1)
