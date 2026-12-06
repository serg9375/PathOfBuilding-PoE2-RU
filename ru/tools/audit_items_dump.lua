-- Аудит перевода умений/камней поддержки, уникальных предметов и баз предметов, шаг 1: выгружает строки
-- настоящих подсказок PoB (GemTooltip.AddGemTooltip, ItemsTab:AddItemTooltip) в EN или RU.
-- Запуск (из каталога src): luajit ..\ru\tools\audit_items_dump.lua <выходной.tsv> [ru]
-- Результат: вид<TAB>ключ<TAB>имя<TAB>индекс<TAB>текст;  вид: gem, unique, base; err - сбой построения подсказки.
local outPath, mode = arg[1], arg[2]
if mode == "ru" then RU_COVERAGE = true end
package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
dofile("HeadlessWrapper.lua")
if mode == "ru" then assert(_G.russian and russian.Translate, "Русский слой не загружен") end
newBuild()
local main = __mainObject__.main
local build = main.modes["BUILD"]
local itemsTab = build.itemsTab
local out = assert(io.open(outPath, "wb"))
local function put(kind, key, name, idx, text)
	out:write(table.concat({ kind, tostring(key), tostring(name), tostring(idx), (tostring(text):gsub("[\t\r\n]", " ")) }, "\t"), "\n")
end
local function dump(kind, key, name, tt)
	for i, l in ipairs(tt.lines or { }) do
		if l.text then put(kind, key, name, i, l.text) end
	end
end

-- умения и камни поддержки
local gems = { }
for id, gem in pairs(build.data.gems) do gems[#gems + 1] = id end
table.sort(gems)
local gemTooltip = LoadModule("Classes/GemTooltip")
for _, id in ipairs(gems) do
	local gemData = build.data.gems[id]
	local ok, err = pcall(function()
		local inst = {
			level = build.skillsTab:ProcessGemLevel(gemData), quality = 0, count = 1, enabled = true,
			enableGlobal1 = true, enableGlobal2 = true, gemId = gemData.id, nameSpec = gemData.name,
			skillId = gemData.grantedEffectId, gemData = gemData, corruptLevel = 0, corrupted = false,
		}
		local tt = new("Tooltip")
		tt:Tooltip()
		gemTooltip.AddGemTooltip(tt, build, inst, { })
		dump("gem", id, gemData.name, tt)
	end)
	if not ok then put("err", "gem:" .. id, gemData.name, 0, err) end
end

-- уникальные предметы
local uniques = { }
for key in pairs(main.uniqueDB.list) do uniques[#uniques + 1] = key end
table.sort(uniques)
for _, key in ipairs(uniques) do
	local item = main.uniqueDB.list[key]
	local ok, err = pcall(function()
		local tt = new("Tooltip")
		tt:Tooltip()
		itemsTab:AddItemTooltip(tt, item, nil, true)
		dump("unique", key, item.title or item.name, tt)
	end)
	if not ok then put("err", "unique:" .. key, key, 0, err) end
end

-- базы предметов
local bases = { }
for name in pairs(build.data.itemBases) do bases[#bases + 1] = name end
table.sort(bases)
for _, name in ipairs(bases) do
	local ok, err = pcall(function()
		local item = new("Item"):Item("Rarity: NORMAL\n" .. name)
		local tt = new("Tooltip")
		tt:Tooltip()
		itemsTab:AddItemTooltip(tt, item, nil, true)
		dump("base", name, name, tt)
	end)
	if not ok then put("err", "base:" .. name, name, 0, err) end
end
out:close()
