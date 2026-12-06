-- Аудит поиска по дереву на русском. Вход: TSV из audit_tree.py (stringId<TAB>запрос), выход: stringId<TAB>запрос<TAB>ok|FAIL
-- Запуск (из каталога src): luajit ..\ru\tools\audit_tree_search.lua <запросы.tsv> <результат.tsv> [версия дерева]
local inPath, outPath, ver = arg[1], arg[2], arg[3] or "0_5"
RU_COVERAGE = true
package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
dofile("HeadlessWrapper.lua")
newBuild()
local build = __mainObject__.main.modes["BUILD"]
local viewer = build.treeTab.viewer
local spec = new("PassiveSpec"):PassiveSpec(build, ver)
build.spec = spec
local byString = { }
for id, node in pairs(spec.nodes) do
	if type(id) == "number" then
		node.finalModList = node.finalModList or node.modList
		byString[node.iname or ""] = node
	end
end
local function prep(search)
	search = search:lower()
	local words = { }
	for m in search:gmatch('"([^"]*)"') do
		words[#words + 1] = m
		search = search:gsub('"' .. m:gsub("([%(%)])", "%%%1") .. '"', "")
	end
	for m in search:gmatch("(%S*)") do
		if m:match("%S") then words[#words + 1] = m end
	end
	return words
end
local out = assert(io.open(outPath, "wb"))
for line in io.lines(inPath) do
	local sid, query = line:match("^([^\t]*)\t(.*)$")
	local node = sid and byString[sid]
	local res = "nonode"
	if node then
		viewer.searchParams = prep(query)
		local ok, r = pcall(viewer.DoesNodeMatchSearchParams, viewer, build, node)
		res = ok and (r and "ok" or "FAIL") or ("err " .. tostring(r):sub(1, 80))
	end
	out:write(sid, "\t", query, "\t", res, "\n")
end
out:close()
