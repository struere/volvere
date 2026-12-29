--!strict
-- File discovery and model inspection for tools/verify.luau.

local fs = require("@lune/fs")
local roblox = require("@lune/roblox")

export type Module = { class: string, source: string? }
export type Tree = { [string]: Module }

local Release = {}

-- Every file under `dir`, as sorted paths relative to it.
function Release.files(dir: string): { string }
	local found = {}
	local function walk(relative: string)
		local path = if relative == "" then dir else `{dir}/{relative}`
		for _, entry in fs.readDir(path) do
			local child = if relative == "" then entry else `{relative}/{entry}`
			if fs.isDir(`{dir}/{child}`) then
				walk(child)
			else
				table.insert(found, child)
			end
		end
	end
	walk("")
	table.sort(found)
	return found
end

function Release.specs(dir: string): { string }
	local specs = {}
	for _, file in Release.files(dir) do
		if string.match(file, "%.spec%.luau$") then
			table.insert(specs, `{dir}/{file}`)
		end
	end
	return specs
end

-- Checkout line endings are not part of a module.
function Release.normalize(source: string): string
	local normalized = string.gsub(source, "\r\n", "\n")
	return normalized
end
local normalize = Release.normalize

-- The instances a model built from `dir` must hold, keyed by slash path.
function Release.expectedTree(dir: string, name: string): Tree
	local tree: Tree = {}
	local function walk(path: string, at: string)
		local init = `{path}/init.luau`
		tree[at] = if fs.isFile(init)
			then { class = "ModuleScript", source = normalize(fs.readFile(init)) }
			else { class = "Folder" }
		for _, entry in fs.readDir(path) do
			local child = `{path}/{entry}`
			if fs.isDir(child) then
				walk(child, `{at}/{entry}`)
			elseif entry ~= "init.luau" then
				local module = string.match(entry, "^([^%.]+)%.luau$")
				assert(module, `{child}: only plain .luau modules are expected in the model`)
				tree[`{at}/{module}`] = { class = "ModuleScript", source = normalize(fs.readFile(child)) }
			end
		end
	end
	walk(dir, name)
	return tree
end

-- Why the model at `path` does not hold exactly `expected`; empty when it does.
function Release.compareModel(path: string, expected: Tree): { string }
	local failures: { string } = {}
	local seen: { [string]: boolean } = {}
	local function walk(instance: any, at: string)
		if seen[at] then
			table.insert(failures, `{at}: appears twice`)
			return
		end
		seen[at] = true
		local wanted = expected[at]
		if wanted == nil then
			table.insert(failures, `{at}: not in the source tree`)
		elseif instance.ClassName ~= wanted.class then
			table.insert(failures, `{at}: is a {instance.ClassName}, expected a {wanted.class}`)
		elseif wanted.source ~= nil and normalize(instance.Source) ~= wanted.source then
			table.insert(failures, `{at}: source differs from the file it was built from`)
		end
		for _, child in instance:GetChildren() do
			walk(child, `{at}/{child.Name}`)
		end
	end
	for _, instance in roblox.deserializeModel(fs.readFile(path)) do
		walk(instance, (instance :: any).Name)
	end
	for at in expected do
		if not seen[at] then
			table.insert(failures, `{at}: missing from the model`)
		end
	end
	table.sort(failures)
	return failures
end

return Release
