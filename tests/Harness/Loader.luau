--!strict
-- Loads a library's ModuleScripts under Lune. Each module gets a fake `script`
-- whose children are the files beside it, so `require(script.Parent.X)` and
-- `require(script.X)` work as in Roblox, plus any extra globals a spec passes
-- (a fake `game`, `task`, `warn`...). Modules are cached per loader, like
-- require(); make a new loader when module state must not leak between cases.
--
-- Example:
--	local Loader = require("../Harness/Loader")
--	local loader = Loader.new({ game = fakeGame })
--	local Library = loader:require("src/init.luau")

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

-- `lune run <spec> --native` loads every module as native code, as Roblox does. Before
-- timing with it, check that `_VERSION` names a recent Luau: Lune 0.10.4 embeds 0.694.
local NATIVE = table.find(process.args, "--native") ~= nil

export type Loader = {
	native: boolean,
	globals: { [string]: any },
	hosts: { [string]: any },
	cache: { [string]: any },
	nodes: { [string]: any },
	require: (self: Loader, path: string) -> any,
}

local Loader = {}
Loader.__index = Loader

-- Specs build many isolated runtimes from identical source. Share the compiled
-- factory, whose parameters and module state are fresh on every invocation.
local nativeFactories: { [string]: { source: string, create: (...any) -> any } } = {}

-- The words of each source, found once: searching a module for every global name
-- costs more than loading it.
local sourceWords: { [string]: { [string]: true } } = {}

local function wordsOf(source: string): { [string]: true }
	local words = sourceWords[source]
	if words == nil then
		local found: { [string]: true } = {}
		for word in string.gmatch(source, "[%w_]+") do
			found[word] = true
		end
		sourceWords[source] = found
		return found
	end
	return words
end

-- Loads `source` with `env` as its globals. Lune leaves a chunk interpreted, without
-- a warning, when it has its own environment. Native code therefore takes the globals
-- it mentions as parameters. The wrapper shares a line with the source, so line
-- numbers do not move.
local function load(source: string, debugName: string, env: { [string]: any }, native: boolean): any
	if not native then
		return luau.load(source, { debugName = debugName, environment = env })()
	end
	local names, values = {}, {}
	local words = wordsOf(source)
	for name in env do
		if words[name] then
			table.insert(names, name)
		end
	end
	table.sort(names)
	for index, name in names do
		values[index] = env[name]
	end
	local parameters = table.concat(names, ", ")
	local key = debugName .. "\0" .. parameters
	local compiled = nativeFactories[key]
	if compiled == nil or compiled.source ~= source then
		local start = 1
		while string.sub(source, start, start + 2) == "--!" do
			start = (string.find(source, "\n", start, true) or #source) + 1
		end
		local wrapped = string.sub(source, 1, start - 1)
			.. `return function({parameters}) `
			.. string.sub(source, start)
			.. "\nend"
		compiled = { source = source, create = luau.load(wrapped, { debugName = debugName, codegenEnabled = true })() }
		nativeFactories[key] = compiled
	end
	return compiled.create(table.unpack(values, 1, #names))
end

-- The file a module node stands for: `dir/Name.luau` or `dir/Name/init.luau`.
local function moduleFile(path: string): string?
	if fs.isFile(path .. ".luau") then
		return path .. ".luau"
	elseif fs.isFile(path .. "/init.luau") then
		return path .. "/init.luau"
	end
	return nil
end

-- A stand-in for the ModuleScript or Folder at `dir/name`, with its children
-- built eagerly: Lune's fs calls yield, which a metamethod cannot.
local function nodeFor(loader: Loader, dir: string, name: string, parent: any): any
	local path = if dir == "" then name else `{dir}/{name}`
	local nodes = loader.nodes
	if nodes[path] then
		return nodes[path]
	end
	-- A spec may supply the node for a path: an instance-like table that stands
	-- for that module on both sides, with attributes and room for children.
	local node = loader.hosts[path]
	if node == nil then
		node = setmetatable({ Name = name, Parent = parent, __path = path }, {
			__tostring = function()
				return name
			end,
		})
	else
		rawset(node, "__path", path)
	end
	nodes[path] = node
	if fs.isDir(path) then
		for _, entry in fs.readDir(path) do
			local childName = string.gsub(entry, "%.luau$", "")
			if childName ~= "init" and (entry ~= childName or fs.isDir(`{path}/{entry}`)) then
				node[childName] = nodeFor(loader, path, childName, node)
			end
		end
	end
	return node
end

function Loader.new(globals: { [string]: any }?, hosts: { [string]: any }?): Loader
	local self = setmetatable({}, Loader) :: any
	self.globals = globals or {}
	self.hosts = hosts or {}
	self.cache = {}
	self.nodes = {}
	self.native = NATIVE
	return self
end

-- Loads `path` (a file under the repository root, e.g. "src/init.luau").
function Loader.require(self: Loader, path: string): any
	local cached = self.cache[path]
	if cached ~= nil then
		return cached
	end
	local source = fs.readFile(path)
	local dir, file = string.match(path, "^(.*)/([^/]+)$")
	dir = dir or ""
	file = file or path
	local moduleName = string.gsub(file :: string, "%.luau$", "")
	-- init.luau stands for its folder; its parent is the folder's parent.
	local scriptNode
	local function folderNode(folder: string): any
		local parentDir, folderName = string.match(folder, "^(.*)/([^/]+)$")
		local parent = if parentDir then folderNode(parentDir) else nil
		return nodeFor(self, parentDir or "", folderName or folder, parent)
	end
	if moduleName == "init" then
		scriptNode = folderNode(dir :: string)
	else
		scriptNode = folderNode(dir :: string)[moduleName]
	end

	-- Lune injects its standard globals into this table; Roblox datatypes
	-- (Vector3, Enum...) and the spec's globals are set on it directly.
	local env: { [string]: any } = {}
	for key, value in roblox :: any do
		env[key] = value
	end
	for key, value in self.globals do
		env[key] = value
	end
	env.script = scriptNode
	env.require = function(target: any): any
		if type(target) == "table" and target.__path then
			local resolved = moduleFile(target.__path)
			assert(resolved, `Loader: no module at {target.__path}`)
			return self:require(resolved :: string)
		elseif type(target) == "string" then
			local base = if string.sub(target, 1, 2) == "./" then dir else ""
			local resolved = moduleFile(`{base}/{string.gsub(target, "^%./", "")}`)
			assert(resolved, `Loader: no module {target} from {path}`)
			return self:require(resolved :: string)
		end
		error(`Loader: cannot require {tostring(target)}`)
	end

	local result = load(source, path, env, self.native)
	self.cache[path] = result
	return result
end

return Loader
