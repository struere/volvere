--!strict
-- Checks that native code generation really compiles Volvere's Fenwick kernels.
-- A function that outgrows the compiler's limits silently falls back to the
-- interpreter while returning correct results, so only timing catches it.

local fs = require("@lune/fs")

local Toolchain = require("./toolchain")

-- Measured ratios are 3.6x (IndexAtOffset) to 11x; interpreted code would give about 1x.
local MINIMUM_SPEEDUP = 1.5

local Native = {}

-- `luau.load(..., { codegenEnabled = true })` compiles every function, but Roblox
-- only compiles modules marked `--!native`.
function Native.unmarked(dir: string): { string }
	local names: { string } = {}
	for _, file in fs.readDir(dir) do
		local name = string.gsub(file, "%.luau$", "")
		local source = string.gsub(fs.readFile(`{dir}/{file}`), "\r\n", "\n")
		local hasNative = string.find(source, "^%-%-!native\n%-%-!optimize 2\n") ~= nil
			or string.find(source, "^%-%-!strict\n%-%-!native\n%-%-!optimize 2\n") ~= nil
		if not hasNative then
			table.insert(names, name)
		end
	end
	table.sort(names)
	return names
end

function Native.parse(output: string): { [string]: number }
	local times: { [string]: number } = {}
	for name, seconds in string.gmatch(output, "([%w_]+)=([%d%.e%-]+)") do
		times[name :: string] = tonumber(seconds) :: number
	end
	return times
end

function Native.compare(interpreted: { [string]: number }, native: { [string]: number }): { string }
	local lines: { string } = {}
	for name, before in interpreted do
		local after = native[name]
		assert(after, `no native time for {name}`)
		local speedup = before / after
		assert(
			speedup >= MINIMUM_SPEEDUP,
			string.format("%s is only %.1fx faster as native code; is a function too large to compile?", name, speedup)
		)
		table.insert(lines, string.format("%s is %.1fx faster as native code", name, speedup))
	end
	assert(#lines > 0, "no operations were timed")
	table.sort(lines)
	return lines
end

function Native.check(): { string }
	local unmarked = Native.unmarked("src")
	assert(#unmarked == 0, `not marked --!native, --!optimize 2: {table.concat(unmarked, ", ")}`)
	local script = "tools/lib/native_times.luau"
	return Native.compare(
		Native.parse(Toolchain.check("lune", { "run", script }).stdout),
		Native.parse(Toolchain.check("lune", { "run", script, "--native" }).stdout)
	)
end

return Native
