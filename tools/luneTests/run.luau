-- Run from the repository root: lune run tools/luneTests/run.luau
local fs = require("@lune/fs")

local specs = fs.readDir("tools/luneTests/specs")
table.sort(specs)

local files = 0
local checks = 0
for _, name in ipairs(specs) do
	if string.match(name, "%.spec%.luau$") then
		files += 1
		local moduleName = "./specs/" .. string.gsub(name, "%.luau$", "")
		local ok, result = pcall(require, moduleName)
		if not ok then
			error(`FAIL {name}: {result}`)
		end
		if type(result) == "table" and type(result.passed) == "number" then
			checks += result.passed
		end
	end
end

if files == 0 then
	print("SKIP: no project specs have been added under tools/luneTests/specs")
	return { skipped = true }
end

print(`PASS {files} Lune spec file(s), {checks} checks`)
