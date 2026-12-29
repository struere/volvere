--!strict
-- Loads the package's ModuleScripts under Lune. Each module gets a fake `script`
-- whose children are the files beside it, so `require(script.Parent.X)` and
-- `require(script.X)` work as in Roblox, plus any extra globals a spec passes.
-- Modules are cached per loader, like require(); make a new loader when module
-- state must not leak between cases.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

-- `lune run <spec> --native` loads every module as native code, as Roblox does.
local NATIVE = table.find(process.args, "--native") ~= nil

export type Loader = {
	native: boolean,
	globals: { [string]: any },
	cache: { [string]: any },
	nodes: { [string]: any },
	require: (self: Loader, path: string) -> any,
}

local Loader = {}
Loader.__index = Loader

-- Loads `source` with `env` as its globals. Lune leaves a chunk interpreted, without
-- a warning, when it has its own environment. Native code therefore takes the globals
-- it mentions as parameters. The wrapper shares a line with the source, so line
-- numbers do not move. Compiling is slow, so each wrapper is compiled once; calling it
-- again still gives a module with fresh state.
local compiled: { [string]: (...any) -> any } = {}

local function load(source: string, debugName: string, env: { [string]: any }, native: boolean): any
	if not native then
		return luau.load(source, { debugName = debugName, environment = env })()
	end
	local names, values = {}, {}
	for name in env do
		if string.find(source, `%f[%w_]{name}%f[^%w_]`) then
			table.insert(names, name)
		end
	end
	table.sort(names)
	for index, name in names do
		values[index] = env[name]
	end
	local start = 1
	while string.sub(source, start, start + 2) == "--!" do
		start = (string.find(source, "\n", start, true) or #source) + 1
	end
	local wrapped = string.sub(source, 1, start - 1)
		.. `return function({table.concat(names, ", ")}) `
		.. string.sub(source, start)
		.. "\nend"
	local key = `{debugName}\0{wrapped}`
	local factory = compiled[key]
	if factory == nil then
		factory = luau.load(wrapped, { debugName = debugName, codegenEnabled = true })()
		compiled[key] = factory
	end
	return factory(table.unpack(values, 1, #names))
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
	local nodes = (loader :: any).nodes
	if nodes[path] then
		return nodes[path]
	end
	local node = (loader :: any).hosts[path]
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
