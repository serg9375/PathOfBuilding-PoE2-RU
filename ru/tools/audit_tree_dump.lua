-- Аудит перевода пассивного дерева, шаг 1: выгружает через настоящий код подсказок PoB
-- (PassiveTreeView:AddNodeTooltip) строки подсказки каждого узла каждой версии дерева.
-- Запуск (из каталога src): luajit ..\ru\tools\audit_tree_dump.lua <выходной.tsv> [ru]
-- Без "ru" - английский оригинал (русский слой не подключается); с "ru" - русский слой включён.
-- Результат: node<TAB>версия<TAB>id<TAB>stringId<TAB>тип<TAB>kind<TAB>индекс<TAB>текст
--   kind: name (dn), sd (сырые строки статов из данных дерева), tip (строки подсказки), err.
local outPath, mode = arg[1], arg[2]
if mode == "ru" then RU_COVERAGE = true end
package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
dofile("HeadlessWrapper.lua")
if mode == "ru" then assert(_G.russian and russian.Translate, "Русский слой не загружен") end

newBuild()
local main = __mainObject__.main
local build = main.modes["BUILD"]
local viewer = build.treeTab.viewer
build.treeTab.viewer.showStatDifferences = os.getenv("AUDIT_DIFFS") == "1"
local versions = { }
for v in (os.getenv("AUDIT_VERSIONS") or table.concat(treeVersionList, ",")):gmatch("[^,]+") do versions[#versions + 1] = v end

local out = assert(io.open(outPath, "wb"))
local function put(head, ...)
	local t = { unpack(head) }
	for _, v in ipairs({ ... }) do t[#t + 1] = v end
	for i = 1, #t do t[i] = tostring(t[i]):gsub("[\t\r\n]", " ") end
	out:write(table.concat(t, "\t"), "\n")
end

local origSpec = build.spec
for _, ver in ipairs(versions) do
	io.stderr:write("tree ", ver, "\n")
	local spec = new("PassiveSpec"):PassiveSpec(build, ver)
	build.spec = spec
	local ids = { }
	for id, node in pairs(spec.nodes) do
		if type(id) == "number" then
			ids[#ids + 1] = id
			-- finalModList в игре строит расчёт; для проверки подсказок достаточно списка модов узла
			node.finalModList = node.finalModList or node.modList
		end
	end
	table.sort(ids)
	for _, id in ipairs(ids) do
		local node = spec.nodes[id]
		local kind = node.type .. ((node.isAttribute and "+attr") or "") .. (node.ascendancyName and ("@" .. node.ascendancyName) or "")
		local head = { "node", ver, id, node.iname or "", node.type, kind }
		put(head, "name", 0, node.dn or "")
		for i, l in ipairs(node.sd or { }) do put(head, "sd", i, l) end
		local tt = new("Tooltip")
		tt:Tooltip()
		local ok, err = pcall(viewer.AddNodeTooltip, viewer, tt, node, build, 0)
		if not ok then
			put(head, "err", 0, tostring(err))
		else
			for i, l in ipairs(tt.lines or { }) do put(head, "tip", i, l.text) end
			tt.lines = nil
		end
	end
end
build.spec = origSpec
out:close()
