-- Run from the repository root: lune run tools/tests/diagnostics.spec.luau
local Diagnostics = require("../lib/diagnostics")

local FIXTURE = "tests/Types/invalid.luau"
local LOG = "[INFO] Loading definitions file: @roblox - x\r\n[WARN] client does not allow registration\r\n"

local function at(line: number, path: string?): string
	return `{path or FIXTURE}({line},3): TypeError: Expected this to be 'a', but got 'b'\n`
end

local function failures(expected: { number }, code: number, output: string): string
	return table.concat(Diagnostics.evaluate(FIXTURE, expected, code, LOG .. output), "\n")
end

local function passes(expected: { number }, code: number, output: string)
	local found = failures(expected, code, output)
	assert(found == "", `expected a pass:\n{found}`)
end

local function fails(text: string, expected: { number }, code: number, output: string)
	local found = failures(expected, code, output)
	assert(string.find(found, text, 1, true), `expected "{text}" in:\n{found}`)
end

local lines = Diagnostics.annotatedLines("a\r\nb() -- error: one\r\n-- an error here is prose\r\nc() --error: two\r\n")
assert(#lines == 2 and lines[1] == 2 and lines[2] == 4, "annotated lines")

passes({}, 0, "")
passes({ 4, 9 }, 1, at(4) .. "caused by:\n  Argument #1 type is not compatible.\n" .. at(4) .. at(9))
passes({ 4 }, 1, at(4, "C:\\repo\\tests\\Types\\invalid.luau"))
-- Lint warnings are not type errors.
passes({ 4 }, 1, at(4) .. `{FIXTURE}(2,7): LocalUnused: Variable 'x' is never used\n`)

fails("got none", { 4, 9 }, 1, at(4))
fails("got none", { 4 }, 0, "")
fails("unexpected TypeError", { 4 }, 1, at(4) .. at(5))
fails("unexpected TypeError", {}, 1, at(5))
fails("unexpected SyntaxError", {}, 1, `{FIXTURE}(1,1): SyntaxError: Expected identifier\n`)
-- An error elsewhere does not stand in for one in the fixture.
fails("src/init.luau:4", { 4 }, 1, at(4) .. at(4, "c:\\repo\\src\\init.luau [game/ReplicatedStorage/Volvere]"))
fails("got none", { 4 }, 1, at(4, "other/invalid.luau"))
-- Tool and setup failures.
fails("Failed to read definitions", { 4 }, 1, "[ERROR] Failed to read definitions file x\n" .. at(4))
fails("path does not exist", {}, 1, "Cannot get x.luau: path does not exist\n")
fails("path does not exist", { 4 }, 1, at(4) .. "Cannot get x.luau: path does not exist\n")
fails("segmentation fault", {}, 139, "segmentation fault\n")
fails("exited 1", {}, 1, "")
fails("exited 0", { 4 }, 0, at(4))

print("diagnostics spec passed")
