--!strict
-- Shared by the tooling scripts: run a program, and hold it to its rokit.toml pin.
-- Paths are relative to the repository root, where every script is run from.

local fs = require("@lune/fs")
local process = require("@lune/process")
local datetime = require("@lune/datetime")

export type Result = { ok: boolean, code: number, stdout: string, stderr: string }

local Toolchain = {}

-- Simultaneous local and CI checks must have independent staging files.
function Toolchain.scratch(parent: string): string
	local path = string.format(
		"%s/%d-%08x-%08x",
		parent,
		datetime.now().unixTimestampMillis,
		math.random(0, 0x7fffffff),
		math.random(0, 0x7fffffff)
	)
	fs.writeDir(path)
	return path
end

-- Runs `program`; a program that cannot be started is an error, not a result.
function Toolchain.run(program: string, args: { string }, cwd: string?): Result
	local started, result = pcall(process.exec, program, args, if cwd then { cwd = cwd } else nil)
	if not started then
		error(`could not run {program}: {result}`, 0)
	end
	return result :: any
end

-- Like `run`, but a non-zero exit is an error carrying the program's output.
function Toolchain.check(program: string, args: { string }, cwd: string?): Result
	local result = Toolchain.run(program, args, cwd)
	if not result.ok then
		error(`{program} {table.concat(args, " ")} exited {result.code}\n{result.stdout}{result.stderr}`, 0)
	end
	return result
end

function Toolchain.pinned(tool: string): string
	local manifest = fs.readFile("rokit.toml")
	local version = string.match("\n" .. manifest, `\n{string.gsub(tool, "%-", "%%-")}%s*=%s*"[^"@]+@([^"]+)"`)
	if version == nil then
		error(`rokit.toml does not pin {tool}`, 0)
	end
	return version
end

-- Errors unless `program --version` reports the version rokit.toml pins.
function Toolchain.requireVersion(tool: string, program: string?): string
	local wanted = Toolchain.pinned(tool)
	local result = Toolchain.check(program or tool, { "--version" })
	local found = string.match(result.stdout .. result.stderr, "%d+%.%d+%.%d+")
	if found ~= wanted then
		error(`{tool} {wanted} is required (rokit.toml), found {found or "no version"}; run \`rokit install\``, 0)
	end
	return wanted
end

return Toolchain
