-- Run from the repository root: lune run tools/tests/discere.spec.luau
-- The shared test files are copies from https://github.com/struere/discere, unmodified. This
-- fails when one drifts from the hash in discere.json: change it there, then pin it again.
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local pin = serde.decode("json", fs.readFile("discere.json"))
assert(string.match(pin.commit, "^%x+$") and (#pin.commit == 40 or #pin.commit == 64), "the pin names a commit")

local count = 0
for file, expected in pin.files do
	assert(fs.isFile(file), `{file} is pinned but missing`)
	local source = string.gsub(fs.readFile(file), "\r\n", "\n")
	local actual = serde.hash("sha256", source)
	assert(actual == expected, `{file} differs from discere {pin.commit}`)
	count += 1
end
assert(count > 0, "nothing is pinned")
print(`discere.spec: {count} files match the pin`)
