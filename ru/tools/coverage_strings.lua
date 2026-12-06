-- Headless-проверка покрытия: прогоняет через переводчик (src/Russian/Init.lua) список строк интерфейса
-- (результат extract_ui_strings.py --all) и печатает, что осталось на английском.
-- Запуск из каталога src: luajit ../ru/tools/coverage_strings.lua <список строк> [выходной tsv] [--all]
-- С --all в выходной файл пишутся все пары (оригинал, перевод), а не только непереведённые.
RU_COVERAGE = true
package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path

local listPath = assert(arg and arg[1], "нужен файл со списком строк")
local outPath = (arg and arg[2]) or "../ru/tools/coverage_strings_out.tsv"

dofile("HeadlessWrapper.lua")
local russian = _G.russian
assert(russian and russian.Translate, "Русский слой не загружен")
local translate = russian.Translate

-- Слова, которые допустимо оставлять латиницей
local allowed = {
	DPS = true, PoB = true, Path = true, Building = true, Exile = true, URL = true, ID = true, FPS = true,
	XML = true, JSON = true, OK = true, PoE = true, PoE2 = true, GGG = true, ESC = true, Esc = true, Ctrl = true,
	Shift = true, Alt = true, Enter = true, Tab = true, Backspace = true, Delete = true, Home = true, End = true,
	CPU = true, UI = true, API = true, HTML = true, pobb = true, Pastebin = true, Github = true, GitHub = true,
	Discord = true, RU = true, FullDPS = true, ASCII = true, II = true, III = true, IV = true, PvP = true,
	PvE = true, EHP = true, DoT = true, Mac = true, Windows = true, Linux = true, AoE = true, HP = true, ES = true,
	SSF = true, HC = true, BuildPlanner = true, Lua = true, PoEAPI = true, OAuth = true, URI = true, XP = true,
	TOTAL = true, Dev = true, CWDT = true, Tvalue = true, CX = true, LUT = true, CTRL = true, GitHub = true, JIT = true, SSL = true, POE = true, F4 = true, F5 = true, DPI = true, Hex = true, hex = true, zip = true, bin = true, csv = true, T = true, I = true, S = true, D = true,
}
local keepPhrases = { "Path of Exile 2", "Path of Exile", "Path of Building Community", "Path of Building", "Community Fork",
	"PoE Trade", "OneDrive", "PoEURL", "PoEDB", "Maxroll", "Unicode", "json", "Steam", "Standalone", "Lua", "Pastebin",
	"poe.ninja", "pobarchives", "Xbox", "Sony", "PC" }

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

local dumpAll = arg and arg[3] == "--all"
local total, ok = 0, 0
local rows = { }
for line in io.lines(listPath) do
	local s = line:match("^([^\t]*)")
	if s and s:match("%a") then
		total = total + 1
		local tr = translate(s)
		if dumpAll then
			rows[#rows + 1] = s:gsub("	", " ") .. "	" .. tr:gsub("	", " ")
			if not leftover(tr) then ok = ok + 1 end
		elseif leftover(tr) then
			rows[#rows + 1] = s:gsub("\t", " ") .. "\t" .. tr:gsub("\t", " ")
		else
			ok = ok + 1
		end
	end
end
local out = assert(io.open(outPath, "w"))
out:write(table.concat(rows, "\n"), "\n")
out:close()
print(string.format("COVERAGE total=%d translated=%d (%.1f%%) untranslated=%d -> %s", total, ok, total > 0 and ok * 100 / total or 0, total - ok, outPath))
