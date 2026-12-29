--!strict
-- Helpers for specs whose tasks yield or check garbage collection.

local process = require("@lune/process")
local task = require("@lune/task")

local Gate = {}

function Gate.watchdog(): () -> ()
	local cancelled = false
	local timer = task.spawn(function()
		local deadline = os.clock() + 15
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
		task.cancel(timer)
	end
end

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
