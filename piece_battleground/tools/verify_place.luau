-- Independent reading of the two places, called by verify_place.py:  lune run verify_place.luau old.rbxl new.rbxl out.json
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local old = roblox.deserializePlace(fs.readFile(process.args[1]))
local new = roblox.deserializePlace(fs.readFile(process.args[2]))
local database = roblox.getReflectionDatabase()

local differences, differenceCount, instances, values, added = {}, 0, 0, 0, {}
local function differ(text: string)
	differenceCount += 1
	if #differences < 50 then
		table.insert(differences, text)
	end
end

local cache: { [string]: { string } } = {}
local function properties(className: string): { string }
	local list = cache[className]
	if list then
		return list
	end
	list = {}
	local at: string? = className
	while at do
		local class = database:GetClass(at)
		if not class then
			break
		end
		for name in class.Properties do
			-- lune keeps one pool of UniqueIds for both places and renews those it meets twice; verify_place.py compares them itself
			if name ~= "UniqueId" then
				table.insert(list, name)
			end
		end
		at = class.Superclass
	end
	cache[className] = list
	return list
end

-- References point into two different places: compare the path of the target.
local function plain(value: any): any
	if typeof(value) == "Instance" then
		return "-> " .. value:GetFullName()
	end
	return value
end

local function addedTree(instance: any, path: string)
	local entry: any = { path = path, class = instance.ClassName }
	if string.find(instance.ClassName, "Script", 1, true) then
		entry.source = instance.Source
	end
	table.insert(added, entry)
	for _, child in instance:GetChildren() do
		addedTree(child, path .. "." .. child.Name)
	end
end

local function walk(a: any, b: any, path: string)
	instances += 1
	if a.ClassName ~= b.ClassName or a.Name ~= b.Name then
		differ(`{path}: {a.ClassName} {a.Name} became {b.ClassName} {b.Name}`)
		return
	end
	for _, name in properties(a.ClassName) do
		local okA, valueA = pcall(function()
			return a[name]
		end)
		local okB, valueB = pcall(function()
			return b[name]
		end)
		if okA ~= okB then
			differ(`{path}.{name}: readable on one side only`)
		elseif okA then
			values += 1
			local x, y = plain(valueA), plain(valueB)
			if x ~= y and tostring(x) ~= tostring(y) then
				differ(`{path}.{name}: {x} became {y}`)
			end
		end
	end
	local before, after = a:GetChildren(), b:GetChildren()
	for i, child in before do
		local twin = after[i]
		if twin then
			walk(child, twin, path .. "." .. child.Name)
		else
			differ(`{path}.{child.Name} is missing`)
		end
	end
	for i = #before + 1, #after do
		addedTree(after[i], (if path == "game" then "" else string.sub(path, 6) .. ".") .. after[i].Name)
	end
end

walk(old, new, "game")
instances -= 1 -- the DataModel itself
fs.writeFile(process.args[3], serde.encode("json", {
	differences = differences, differenceCount = differenceCount, instances = instances, values = values, added = added,
}))
