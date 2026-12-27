--!strict
-- Reads `luau-lsp analyze` output and judges it against a fixture's expectations.
-- Anything it does not recognise counts as a failure, so a broken tool or setup
-- cannot pass for an expected type error.

export type Diagnostic = { path: string, line: number, category: string, message: string }

local Diagnostics = {}

local ERROR_CATEGORIES = { TypeError = true, SyntaxError = true }

local function normalize(path: string): string
	local slashed = string.gsub(path, "\\", "/")
	return slashed
end

local function samePath(reported: string, fixture: string): boolean
	local path = normalize(reported)
	return path == fixture or string.sub(path, -(#fixture + 1)) == "/" .. fixture
end

function Diagnostics.parse(output: string): ({ Diagnostic }, { string })
	local diagnostics: { Diagnostic } = {}
	local problems: { string } = {}
	-- Messages span lines, so an unmatched line after a diagnostic belongs to it.
	local inMessage = false
	for _, raw in string.split(output, "\n") do
		local line = string.gsub(raw, "\r$", "")
		if string.match(line, "^%s*$") then
			continue
		end
		local level = string.match(line, "^%[(%u+)%]")
		if level then
			inMessage = false
			if level == "ERROR" then
				table.insert(problems, line)
			end
			continue
		end
		local path, row, _, category, message = string.match(line, "^(.-)%((%d+),(%d+)%): (%u%a+): (.*)$")
		if path then
			inMessage = true
			table.insert(diagnostics, {
				-- Modules reached through the sourcemap read `file [game/Path]`.
				path = normalize((string.gsub(path, " %[.-%]$", ""))),
				line = tonumber(row) :: number,
				category = category :: string,
				message = message :: string,
			})
		elseif not inMessage or string.match(line, "^Cannot ") or string.match(line, "^Failed ") then
			table.insert(problems, line)
		end
	end
	return diagnostics, problems
end

-- The lines of a fixture marked `-- error: reason`.
function Diagnostics.annotatedLines(source: string): { number }
	local lines = {}
	for number, line in string.split(source, "\n") do
		if string.find(line, "%-%-%s*error:") then
			table.insert(lines, number)
		end
	end
	return lines
end

-- Returns why the run does not match: nothing when `fixture` reported errors on
-- exactly the `expected` lines (none for a clean fixture) and nothing else did.
function Diagnostics.evaluate(fixture: string, expected: { number }, code: number, output: string): { string }
	local diagnostics, problems = Diagnostics.parse(output)
	local failures: { string } = {}
	for _, problem in problems do
		table.insert(failures, `tool or setup failure: {problem}`)
	end

	local wanted: { [number]: boolean } = {}
	for _, line in expected do
		wanted[line] = true
	end

	local seen: { [number]: boolean } = {}
	local errorCount = 0
	for _, diagnostic in diagnostics do
		if not ERROR_CATEGORIES[diagnostic.category] then
			continue
		end
		errorCount += 1
		if samePath(diagnostic.path, fixture) and wanted[diagnostic.line] then
			seen[diagnostic.line] = true
		else
			table.insert(
				failures,
				`unexpected {diagnostic.category} at {diagnostic.path}:{diagnostic.line}: {diagnostic.message}`
			)
		end
	end
	for _, line in expected do
		if not seen[line] then
			table.insert(failures, `expected an error at {fixture}:{line}, got none`)
		end
	end

	-- 0 is a clean run and 1 reports errors; anything else is the tool failing.
	local wantedCode = if errorCount > 0 then 1 else 0
	if code ~= wantedCode then
		table.insert(failures, `luau-lsp exited {code} after reporting {errorCount} error(s)`)
	end
	return failures
end

return Diagnostics
