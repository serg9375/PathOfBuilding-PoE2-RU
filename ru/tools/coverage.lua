-- Headless-проверка полноты перевода: прогоняет через переводчик реальные строки PoB
-- (гемы, пассивки, уники, моды, база предметов, настройки, вкладки) и печатает, что осталось
-- на английском. Запуск из корня репозитория:
--   powershell -File ru\tools\coverage.ps1 [путь к билду .xml]
-- Результат: ru/tools/coverage_out.tsv (категория, исходная строка, результат).
RU_COVERAGE = true
package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path

local buildPath = arg and arg[1]
local outPath = (arg and arg[2]) or "../ru/tools/coverage_out.tsv"

dofile("HeadlessWrapper.lua")
local russian = _G.russian
assert(russian and russian.Translate, "Русский слой не загружен")
local translate = russian.Translate

-- Слова, которые допустимо оставлять латиницей
local allowed = {
	DPS = true, PoB = true, Path = true, Building = true, Exile = true, URL = true, ID = true, FPS = true,
	XML = true, JSON = true, OK = true, PoE = true, GGG = true, ESC = true, Esc = true, Ctrl = true, Shift = true,
	Alt = true, Enter = true, Tab = true, Backspace = true, Delete = true, Home = true, End = true, CPU = true,
	UI = true, API = true, HTML = true, pobb = true, Pastebin = true, Github = true, GitHub = true, Discord = true,
	RU = true, FullDPS = true, ASCII = true, II = true, III = true, IV = true, coverage = true, PvP = true, PvE = true, EHP = true, DoT = true, Tvalue = true, T = true, Mac = true, Windows = true, Linux = true, LeechCalc = true, TOTAL = true, Dev = true, CWDT = true, Tvalue = true, CX = true, LUT = true, CTRL = true, JIT = true, SSL = true, POE = true, F4 = true, F5 = true, DPI = true, Hex = true, hex = true, zip = true, bin = true, csv = true, BuildPlanner = true, PoE2 = true, SSF = true, HC = true, EE = true, AoE = true, HP = true, ES = true,
}

-- Названия продуктов и сервисов, которые не переводятся
local keepPhrases = { "Path of Exile", "Path of Building Community", "Path of Building", "Community Fork", "PoE Trade",
	"Chaos Orb Equivalent", "Hex", "OneDrive", "PoEURL", "PoEDB", "Maxroll", "Unicode", "json", "Sony", "Xbox",
	"Steam", "Standalone", "Lua", "Pob", "Pastebin", "poe.ninja", "pobarchives", "PC" }

local function leftover(text)
	local t = text:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", "")
	for _, phrase in ipairs(keepPhrases) do
		t = t:gsub(phrase, "")
	end
	for word in t:gmatch("%a[%a']*") do
		if #word >= 2 and word:match("^[%a']+$") and not word:find("[\128-\255]") and not allowed[word] then
			return true
		end
	end
	return false
end

local seen = { }
local rows = { }
local counts = { }
local totals = { }
local function check(cat, text)
	if type(text) ~= "string" then return end
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		line = line:gsub("^{[^}]*}", "") -- теги {variant:N}, {unscalable}: PoB убирает их при показе
		if line:match("%a") then
			totals[cat] = (totals[cat] or 0) + 1
			local key = cat .. "\t" .. line
			if not seen[key] then
				seen[key] = true
				local tr = translate(line)
				if leftover(tr) then
					counts[cat] = (counts[cat] or 0) + 1
					table.insert(rows, cat .. "\t" .. line:gsub("\t", " ") .. "\t" .. tr:gsub("\t", " "))
				end
			end
		end
	end
end

local function newTooltip()
	local tt = new("Tooltip")
	tt:Tooltip()
	return tt
end

local clock = os.clock
local function safe(cat, fn, ...)
	io.stderr:write(string.format("[%.0fs] %s\n", clock(), cat))
	local ok, err = pcall(fn, ...)
	if not ok then
		print("ОШИБКА в " .. cat .. ": " .. tostring(err))
	end
end

local function checkTooltip(cat, tt)
	for _, l in ipairs(tt.lines or { }) do
		check(cat, l.text)
	end
	if tt.childTooltips then
		for _, c in ipairs(tt.childTooltips) do
			checkTooltip(cat, c)
		end
	end
end

-- Загрузка билда: из файла или пустой
if buildPath and buildPath ~= "-" then
	local f = assert(io.open(buildPath, "rb"))
	local xml = f:read("*a")
	f:close()
	loadBuildFromXML(xml, "coverage")
else
	newBuild()
end
local main = __mainObject__.main
local build = main.modes["BUILD"]

-- ===== Гемы
safe("gems", function()
	for _, gem in pairs(data.gems) do
		check("gem.name", gem.name)
		check("gem.tags", gem.tagString)
		local inst = { gemData = gem, level = gem.naturalMaxLevel or 20, quality = 0, enabled = true, count = 1 }
		local tt = newTooltip()
		safe("gem tooltip " .. tostring(gem.name), function()
			LoadModule("Classes/GemTooltip").AddGemTooltip(tt, build, inst)
		end)
		checkTooltip("gem.tooltip", tt)
	end
end)

-- ===== Пассивное дерево
safe("tree", function()
	local viewer = build.treeTab.viewer
	for _, node in pairs(build.spec.tree.nodes) do
		check("passive.name", node.dn)
		local tt = newTooltip()
		safe("node " .. tostring(node.dn), function()
			node.finalModList = node.finalModList or node.modList
			viewer:AddNodeTooltip(tt, node, build, 0)
		end)
		checkTooltip("passive.tooltip", tt)
	end
end)

-- ===== Уники, базы, моды
safe("uniques", function()
	local itemsTab = build.itemsTab
	for _, list in pairs(data.uniques) do
		for _, raw in ipairs(list) do
			local ok, item = pcall(function() return new("Item"):Item(raw) end)
			if ok and item and item.base then
				check("unique.name", item.name)
				for _, group in ipairs({ item.implicitModLines or { }, item.explicitModLines or { }, item.enchantModLines or { } }) do
					for _, ml in ipairs(group) do
						check("unique.mod", ml.line)
					end
				end
				for _, l in ipairs(item.explicitModLines or { }) do end
			end
		end
	end
end)

safe("bases", function()
	for _, base in pairs(data.itemBases) do
		check("base.name", base.name)
		check("base.type", base.type)
		check("base.subType", base.subType)
		check("base.implicit", base.implicit)
		if base.tags then
			for tag in pairs(base.tags) do
				-- теги внутренние, не показываются
			end
		end
	end
	-- подписи выпадающего списка баз: "База (Level 23)", "База (#2)", "База (неявное свойство)"
	for _, list in pairs(data.itemBaseLists or { }) do
		for _, entry in ipairs(list) do
			if entry.label ~= entry.name then
				check("base.label", entry.label)
			end
		end
	end
end)

safe("mods", function()
	for set, mods in pairs(data.itemMods) do
		for _, mod in pairs(mods) do
			check("mod.affix", mod.affix)
			for i = 1, #mod do
				check("mod.line", mod[i])
			end
		end
	end
	for _, ench in pairs(data.enchantments or { }) do
		for _, list in pairs(ench) do
			if type(list) == "table" then
				for _, line in ipairs(list) do
					if type(line) == "string" then check("mod.enchant", line) end
				end
			end
		end
	end
end)

-- ===== Строковые литералы исходников (кнопки, подписи, подсказки): то, что PoB выводит как есть
local function looksLikeUi(s)
	if #s < 2 or not s:find("%a%a") then return false end
	if s:find("%%[a-z%[%(]") or s:find("%%[sdwa]") or s:find("\\%d") or s:find("^%^") or s:find("[{}<>]")
		or s:find("::", 1, true) or s:find("=>", 1, true) or s:find("%.lua$") or s:find("^[a-z_]+$")
		or s:find("^[A-Z_%d]+$") or s:find("^[%w%.%-]*/[%w%./%-]*$") or s:find("%.%.") then
		return false
	end
	if s:find("^%a+%u%l+%w*$") and not s:find(" ") then return false end
	if s:find("%w[%.:]%w") or s:find("^%s") or s:find("%w%(") or s:find("\t") then return false end
	return s:find("^%u") ~= nil or s:find(" ", 1, true) ~= nil
end

local function literalsOf(src)
	local out = { }
	local i, n = 1, #src
	while i <= n do
		local c = src:sub(i, i)
		if c == "-" and src:sub(i, i + 1) == "--" then
			local long = src:match("^%-%-%[(=*)%[", i)
			if long then
				local _, e = src:find("]" .. long .. "]", i, true)
				i = (e or n) + 1
			else
				i = (src:find("\n", i, true) or n) + 1
			end
		elseif c == '"' or c == "'" then
			local j = i + 1
			local buf = { }
			while j <= n do
				local d = src:sub(j, j)
				if d == "\\" then
					local nx = src:sub(j + 1, j + 1)
					buf[#buf + 1] = (nx == "n" and "\n") or (nx == "t" and "\t") or nx
					j = j + 2
				elseif d == c or d == "\n" then
					break
				else
					buf[#buf + 1] = d
					j = j + 1
				end
			end
			out[#out + 1] = table.concat(buf)
			i = j + 1
		elseif c == "[" and src:match("^%[=*%[", i) then
			local eq = src:match("^%[(=*)%[", i)
			local _, e = src:find("]" .. eq .. "]", i, true)
			out[#out + 1] = src:sub(i + #eq + 2, (e or n) - #eq - 2)
			i = (e or n) + 1
		else
			i = i + 1
		end
	end
	return out
end

safe("source literals", function()
	local skip = { ["ModParser.lua"] = true, ["Common.lua"] = true, ["Data.lua"] = true, ["ItemTools.lua"] = true,
		["CalcTools.lua"] = true, ["StatDescriber.lua"] = true }
	local files = { "Launch.lua", "UpdateCheck.lua" }
	for _, dir in ipairs({ "Classes", "Modules" }) do
		local p = io.popen('dir /b "' .. dir .. '\\*.lua"')
		for name in p:lines() do
			if not skip[name] then files[#files + 1] = dir .. "/" .. name end
		end
		p:close()
	end
	for _, file in ipairs(files) do
		local f = io.open(file, "rb")
		if f then
			local src = f:read("*a")
			f:close()
			for _, lit in ipairs(literalsOf(src)) do
				for part in (lit:gsub("%^x%x%x%x%x%x%x", "\0"):gsub("%^%d", "\0") .. "\0"):gmatch("(.-)%z") do
					for line in (part .. "\n"):gmatch("([^\n]*)\n") do
						local body = line:match("^%s*(.-)%s*$")
						local label, value = body:match("^(.-):%s*(.*)$")
						for _, seg in ipairs(label and label ~= "" and { label, value } or { body }) do
							-- обрывки склеиваемых строк (с маленькой буквы), шаблоны Lua, идентификаторы, служебные сообщения
							if seg ~= "" and looksLikeUi(seg) and seg:find("^[%u%d#]") and not seg:find("[%(%[]%.")
								and not seg:find("[=_/\\]") and not seg:find("^Path of")
								and not seg:find("element missing") and not seg:find("Unhandled") and not seg:find("LUT")
								and not seg:find("NodeIndexMapping") and not seg:find("^CX ") and not seg:find("OAuth") then
								check("ui.source", seg)
							end
						end
					end
				end
			end
		end
	end
end)

-- ===== Конфигурация
safe("config", function()
	local options = LoadModule("Modules/ConfigOptions")
	for _, opt in ipairs(options) do
		check("config.section", opt.section)
		check("config.label", opt.label)
		check("config.tooltip", opt.tooltip)
		for _, v in ipairs(opt.list or { }) do
			check("config.list", v.label)
		end
		if opt.tooltipFunc and opt.list then
			for i, v in ipairs(opt.list) do
				local tt = newTooltip()
				pcall(opt.tooltipFunc, tt, "HOVER", i, v)
				checkTooltip("config.tooltipFunc", tt)
			end
		end
	end
end)

-- ===== Вкладки: реальный вывод через DrawString
local drawn = { }
do
	local inner = DrawString
	function DrawString(left, top, align, height, font, text)
		if type(text) == "string" then
			drawn[#drawn + 1] = text
		end
		return inner(left, top, align, height, font, text)
	end
end
local function frames(cat)
	drawn = { }
	for _ = 1, 2 do
		safe(cat, runCallback, "OnFrame")
	end
	for _, text in ipairs(drawn) do
		check(cat, text)
	end
end
for _, tab in ipairs({ "TREE", "SKILLS", "ITEMS", "CALCS", "CONFIG", "NOTES", "PARTY", "IMPORT" }) do
	safe("tab " .. tab, function()
		build.viewMode = tab
		frames("tab." .. tab)
	end)
end

-- Результат
table.sort(rows)
local out = assert(io.open(outPath, "wb"))
out:write(table.concat(rows, "\n"), "\n")
out:close()
local cats = { }
for cat in pairs(totals) do cats[#cats + 1] = cat end
table.sort(cats)
print("=== Покрытие (осталось английским / проверено уникальных+всего строк) ===")
for _, cat in ipairs(cats) do
	print(string.format("%-22s %6d / %d", cat, counts[cat] or 0, totals[cat]))
end
print("Всего строк с английским: " .. #rows)
