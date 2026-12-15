-- Runtime thread API test.   Run: flexhub -C tests test_threads.lua
require "socket"

local failures, passes = 0, 0
local function check(name, cond, detail)
	if cond then passes = passes + 1 else failures = failures + 1 print("FAIL " .. name .. (detail and (": " .. tostring(detail)) or "")) end
end

-- 1. several threads incrementing a shared counter under a mutex
local mx = ThreadNewMutex()
counter, done = 0, 0
local N, ITER = 8, 2000
local function worker(_, id)
	for i = 1, ITER do
		ThreadLockMutex(mx)
		counter = counter + 1
		ThreadUnlockMutex(mx)
		if i % 100 == 0 then ThreadWait(1) end
	end
	ThreadLockMutex(mx) done = done + 1 ThreadUnlockMutex(mx)
	ThreadDestroy()   -- FlexHub idiom: no-op at the end of a thread function
end
for i = 1, N do check("ThreadCreate " .. i, ThreadCreate(worker, {1, i}) ~= nil) end
local t0 = os.time()
while done < N and os.time() - t0 < 20 do ThreadWait(10) end
check("all workers finished", done == N, done)
check("counter", counter == N * ITER, counter)

-- 2. arguments are passed like Lua AIO: func(t[1], t[2], ...)
local got
ThreadCreate(function(a, b, c) got = {a, b, c} end, {1, "AAAA", "x"})
t0 = os.time()
while not got and os.time() - t0 < 5 do ThreadWait(10) end
check("thread args", got and got[1] == 1 and got[2] == "AAAA" and got[3] == "x")

-- 3. ThreadDestroy(handle) cancels a thread blocked in socket.select
local srv = assert(socket.tcp())
assert(srv:bind("127.0.0.1", 0))
assert(srv:listen(1))
local reached_after = false
local h = ThreadCreate(function()
	socket.select({srv}, nil, 30)     -- blocks without holding the interpreter lock
	reached_after = true
end, {})
ThreadWait(200)
check("handle tostring", tostring(h):find("running") ~= nil, tostring(h))
ThreadDestroy(h)
ThreadWait(300)
check("cancelled thread did not continue", not reached_after)
check("cancelled handle state", tostring(h):find("finished") ~= nil, tostring(h))
ThreadDestroy(h)    -- destroying a finished thread is harmless
ThreadDestroy(nil)  -- as is nil
srv:close()

-- 4. the interpreter keeps working after the cancel (no lock left behind)
local ok2 = false
ThreadCreate(function() ok2 = true end, {})
t0 = os.time()
while not ok2 and os.time() - t0 < 5 do ThreadWait(10) end
check("threads still run after cancel", ok2)

-- 5. errors inside a thread go to OnError and do not kill the process
local reported
function OnError(msg) reported = msg end
ThreadCreate(function() error("boom") end, {})
t0 = os.time()
while not reported and os.time() - t0 < 5 do ThreadWait(10) end
check("thread error reported to OnError", reported and reported:find("boom") ~= nil, reported)

-- 6. many short lived threads (handles must be collectable)
local finished = 0
for i = 1, 200 do
	ThreadCreate(function() ThreadLockMutex(mx) finished = finished + 1 ThreadUnlockMutex(mx) end, {})
end
t0 = os.time()
while finished < 200 and os.time() - t0 < 10 do ThreadWait(10) end
check("200 short threads", finished == 200, finished)
collectgarbage("collect")

ThreadDestroyMutex(mx)
check("runtime globals", type(_EXEPATH) == "string" and type(_RUNTIME) == "string" and type(RuntimeRestart) == "function")

print(("%d passed, %d failed"):format(passes, failures))
if failures > 0 then os.exit(1) end
