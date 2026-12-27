--!strict
-- Type-checks the public API fixtures: tests/Types/valid.luau must be clean and
-- invalid.luau must report errors on exactly its `-- error:` lines.
-- Usage (from the repository root): lune run tools/typecheck.luau
-- Needs luau-lsp and Argon as pinned in rokit.toml; set LUAU_LSP to use another
-- luau-lsp path. The Roblox definitions are downloaded once and checked by hash.

local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")

local Diagnostics = require("./lib/diagnostics")
local Toolchain = require("./lib/toolchain")

-- scripts/globalTypes.d.luau at the luau-lsp release tag. Update the hash with
-- the luau-lsp pin in rokit.toml and .github/workflows/ci.yml.
local DEFINITIONS_SHA256 = {
	["1.70.1"] = "2857efa8245485f8c25c19c018ee1ef9b46afab4efd2ea70fc3257cd3faf7080",
}

local OUT = "build/typecheck"
local PROJECT = "tests/Types/typecheck.project.json"
local VALID = "tests/Types/valid.luau"
local INVALID = "tests/Types/invalid.luau"

local function definitions(version: string, scratch: string): string
	local wanted = DEFINITIONS_SHA256[version]
	assert(wanted, `no definitions hash for luau-lsp {version} in tools/typecheck.luau`)
	local path = `{OUT}/globalTypes-{version}.d.luau`
	if fs.isFile(path) and serde.hash("sha256", fs.readFile(path)) == wanted then
		return path
	end
	local url = `https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/{version}/scripts/globalTypes.d.luau`
	print(`downloading {url}`)
	-- GitHub answers with the occasional 503, which should not fail a release check.
	local response: any
	local problem = ""
	for attempt = 1, 5 do
		local sent, result = pcall(net.request, { url = url, method = "GET" })
		if sent and result.ok then
			response = result
			break
		end
		problem = if sent then `HTTP {result.statusCode}` else tostring(result)
		if attempt < 5 then
			task.wait(2 ^ attempt)
		end
	end
	assert(response, `download failed: {problem} from {url}`)
	local got = serde.hash("sha256", response.body)
	assert(got == wanted, `definitions hash mismatch: expected {wanted}, got {got}`)
	local incoming = `{scratch}/definitions.tmp`
	fs.writeFile(incoming, response.body)
	fs.move(incoming, path, true)
	return path
end

local function main(): boolean
	assert(#process.args == 0, "usage: lune run tools/typecheck.luau")
	local luauLsp = process.env.LUAU_LSP or "luau-lsp"
	local version = Toolchain.requireVersion("luau-lsp", luauLsp)
	Toolchain.requireVersion("argon")

	local scratch = Toolchain.scratch(OUT)
	local defs = definitions(version, scratch)
	local sourcemap = `{scratch}/sourcemap.json`
	Toolchain.check("argon", { "sourcemap", PROJECT, "-o", sourcemap })
	assert(fs.isFile(sourcemap), "argon wrote no sourcemap")

	local expected = Diagnostics.annotatedLines(fs.readFile(INVALID))
	assert(#expected > 0, `{INVALID} has no "-- error:" lines`)

	local passed = true
	-- An error in src/ shows up under both fixtures; print it once.
	local printed: { [string]: boolean } = {}
	for _, case in { { VALID, {} :: { number } }, { INVALID, expected } } do
		local fixture, lines = case[1] :: string, case[2] :: { number }
		local result = Toolchain.run(
			luauLsp,
			{ "analyze", `--sourcemap={sourcemap}`, `--definitions={defs}`, fixture }
		)
		local failures = Diagnostics.evaluate(fixture, lines, result.code, result.stdout .. "\n" .. result.stderr)
		if #failures == 0 then
			print(`{fixture}: ok ({#lines} expected error line(s))`)
		else
			passed = false
			print(`{fixture}: FAILED`)
			local repeated = 0
			for _, failure in failures do
				if printed[failure] then
					repeated += 1
				else
					printed[failure] = true
					print(`  {failure}`)
				end
			end
			if repeated > 0 then
				print(`  and {repeated} failure(s) already listed above`)
			end
		end
	end
	fs.removeDir(scratch)
	return passed
end

local ran, passed = pcall(main)
if not ran then
	print(`type check could not run: {passed}`)
	process.exit(2)
end
process.exit(if passed then 0 else 1)
