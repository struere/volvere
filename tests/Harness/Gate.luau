--!strict
-- Helpers for specs whose tasks yield or check garbage collection.

local process = require("@lune/process")
local task = require("@lune/task")

local Gate = {}

-- Lune exits successfully when a spec's main chunk yields and nothing will
-- resume it, so a call that blocks when it must not would pass unnoticed. Call
-- this at the top of a spec and the returned function at its end: the waiting
-- thread keeps the process alive and fails it after `seconds`, 15 by default.
-- It polls because a cancelled timer still holds Lune open to its deadline.
function Gate.watchdog(seconds: number?): () -> ()
	local cancelled = false
	task.spawn(function()
		local deadline = os.clock() + (seconds or 15)
		while not cancelled do
			if os.clock() >= deadline then
				print("FAILED: the spec never finished; a call that must not yield did")
				process.exit(1)
			end
			task.wait(0.05)
		end
	end)
	return function()
		cancelled = true
	end
end

-- Waits for deferred work: one resumption point, then up to a second more. Under load
-- Lune can resume a `task.wait()` before a thread deferred earlier.
function Gate.waitUntil(condition: () -> boolean)
	local deadline = os.clock() + 1
	repeat
		task.wait()
	until condition() or os.clock() >= deadline
end

-- A place for listeners to suspend. `hold` records the running thread and
-- yields; `release` resumes the i-th held thread and fails the spec if the
-- thread cannot be resumed or the listener raises out of it.
function Gate.new()
	local held: { thread } = {}
	local gate = { held = held }

	function gate.hold()
		table.insert(held, coroutine.running())
		coroutine.yield()
	end

	function gate.release(index: number)
		local thread = held[index]
		assert(thread ~= nil, `no held thread {index}`)
		assert(coroutine.status(thread) == "suspended", `held thread {index} is {coroutine.status(thread)}`)
		local ok, err = coroutine.resume(thread)
		assert(ok, `releasing thread {index}: {err}`)
	end

	function gate.releaseAll()
		for i = 1, #held do
			gate.release(i)
		end
		table.clear(held)
	end

	return gate
end

-- Luau has no collectgarbage("collect"): allocate until the collector has
-- emptied `weak`, a table with weak values.
function Gate.collected(weak: { any }): boolean
	for _ = 1, 3000 do
		if next(weak) == nil then
			return true
		end
		local garbage = table.create(100)
		for i = 1, 100 do
			garbage[i] = { string.rep("x", 100), table.create(32, i) }
		end
	end
	return next(weak) == nil
end

-- Compares a log with a space-separated expectation, then empties it.
function Gate.expectLog(log: { any }, expected: string, label: string)
	local parts = {}
	for i = 1, #log do
		parts[i] = tostring(log[i])
	end
	local got = table.concat(parts, " ")
	assert(got == expected, `{label}: expected [{expected}], got [{got}]`)
	table.clear(log)
end

return Gate
