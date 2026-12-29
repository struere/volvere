-- Run from the repository root: lune run tools/tests/native_loader.spec.luau
-- `--native` specs must really run native code. Lune falls back to the interpreter
-- without a warning, and the results stay correct, so only time shows it.
local fs = require("@lune/fs")

local Loader = require("../../tests/Harness/Loader")
local Toolchain = require("../lib/toolchain")

-- The measured ratio is above 10, so this leaves room for a busy machine.
local MINIMUM_SPEEDUP = 4

local DIR = Toolchain.scratch("build/tool-tests/native")
fs.writeFile(
	`{DIR}/Hot.luau`,
	[[--!native
--!optimize 2
-- A comment on the wrapper's line.
local Hot = { injected = injected, absent = absent }
function Hot.run(count: number): number
	local state = 0
	for index = 1, count do
		state = bit32.bxor(state * 3, index)
	end
	return state
end
function Hot.fail()
	error("line 13")
end
local counter = injected
function Hot.bump()
	counter += 1
	return counter
end
return Hot
]]
)

local function loadHot(native: boolean, injected: number?): any
	local loader = Loader.new({ injected = injected or 7 })
	loader.native = native
	return loader:require(`{DIR}/Hot.luau`)
end

local function fastest(run: (number) -> number): (number, number)
	local best, result = math.huge, 0
	for _ = 1, 5 do
		local start = os.clock()
		result = run(1_000_000)
		best = math.min(best, os.clock() - start)
	end
	return best, result
end

local interpreted, native = loadHot(false), loadHot(true)
for _, hot in { interpreted, native } do
	assert(hot.injected == 7 and hot.absent == nil, "globals reach the module")
	local ok, message = pcall(hot.fail)
	assert(not ok and string.find(message, ":13: line 13", 1, true), `line numbers are kept: {message}`)
end

local other = loadHot(true, 50)
assert(other ~= native and other.injected == 50, "cached code used a different loader's globals")
assert(native.bump() == 8 and other.bump() == 51 and native.bump() == 9, "module state leaked between loaders")
local path = `{DIR}/Hot.luau`
fs.writeFile(path, (string.gsub(fs.readFile(path), "counter %+= 1", "counter += 2")))
assert(loadHot(true).bump() == 9 and native.bump() == 10, "cached code ignored a source change")

local slow, expected = fastest(interpreted.run)
local fast, got = fastest(native.run)
assert(got == expected, "both modes agree")
assert(slow / fast >= MINIMUM_SPEEDUP, string.format("native specs are only %.1fx faster; is code generation on?", slow / fast))
fs.removeDir(DIR)

print(string.format("native loader spec passed (%.0fx)", slow / fast))
