-- Path of Building: русская локализация
--
-- Module: Russian Audit
-- Dev-only: обход живого дерева контролов по всем экранам/окнам, сбор выведенного текста и проверки
-- (английские остатки, обрезка, наложение, плейсхолдеры). Включается POB_RU_AUDIT=<каталог отчёта>;
-- POB_RU_BUILD=<имя .xml из src/Builds>; POB_RU_NOSHOT=1 - без скриншотов; POB_RU_ONLY=<шаблоны (Lua) имён, через | сцен>;
-- POB_RU_TAG=<ru|en> (en: слой перевода выключен POB_RU_OFF=1, для сравнения чисел).
-- Запуск: ru\tools\audit_ui.ps1 <каталог> [имя сборки.xml]
local russian, main = ...
local outDir = os.getenv("POB_RU_AUDIT")
local noShot = os.getenv("POB_RU_NOSHOT") == "1"
local only = os.getenv("POB_RU_ONLY")
local tag = os.getenv("POB_RU_TAG") or "ru"

local fakeX, fakeY = -100, -100
function GetCursorPos() return fakeX, fakeY end
function IsKeyDown() return false end

local function esc(s)
	return (tostring(s):gsub("[\t\r]", " "):gsub("\n", "\\n"))
end

local files = { }
local function out(name, ...)
	local f = files[name]
	if not f then
		f = io.open(outDir .. "/" .. name, "w")
		files[name] = f
	end
	local parts = { }
	for i = 1, select("#", ...) do parts[i] = esc((select(i, ...))) end
	f:write(table.concat(parts, "\t"), "\n")
	f:flush()
end

local function log(...)
	local msg = string.format(...)
	ConPrintf("Audit: " .. msg)
	out("audit.log", msg)
end

-- ============================================================ перехват вывода

local cap = nil
local vp = nil
local layer, sub = 0, 0
local origSetViewport = SetViewport
function SetViewport(x, ...)
	if x then
		vp = { x, ... }
		return origSetViewport(x, ...)
	end
	vp = nil
	return origSetViewport()
end
local origSetDrawLayer = SetDrawLayer
function SetDrawLayer(l, ...)
	local s = ...
	if l ~= nil then layer = l end
	sub = s or 0
	return origSetDrawLayer(l, ...)
end

-- Каждый вывод строки приходит из слоя перевода уже переведённым и ужатым (russian.drawHook)
russian.drawHook = function(left, top, align, height, font, tr, orig)
	if cap and type(tr) == "string" and tr ~= "" then
		local w = DrawStringWidth(height, font, tr)
		local x0 = left
		if align == "CENTER" or align == "CENTER_X" then
			x0 = left - w / 2
		elseif align == "RIGHT" or align == "RIGHT_X" then
			x0 = left - w
		end
		local ox, oy = 0, 0
		local v
		if vp then
			ox, oy = vp[1], vp[2]
			v = { vp[1], vp[2], vp[3], vp[4] }
		end
		cap[#cap + 1] = {
			orig = orig, tr = tr, x0 = x0 + ox, x1 = x0 + ox + w, y0 = top + oy, y1 = top + oy + height,
			h = height, font = font, layer = layer, sub = sub, vp = v,
		}
	end
end

-- ============================================================ планировщик кадров

local function wait(frames)
	for _ = 1, frames do coroutine.yield() end
end

local function grab(frames)
	cap = { }
	wait(frames or 2)
	local r = cap
	cap = nil
	-- дедупликация
	local seen, list = { }, { }
	for _, rec in ipairs(r) do
		local key = rec.tr .. "|" .. math.floor(rec.x0) .. "|" .. math.floor(rec.y0) .. "|" .. rec.layer .. "|" .. rec.sub
		if not seen[key] then
			seen[key] = true
			list[#list + 1] = rec
		end
	end
	return list
end

local lastShot = 0
local shotCount = 0
local function shot(label, rect)
	if noShot then return end
	wait(6)
	while GetTime() - lastShot < 1100 do coroutine.yield() end
	local t = os.time()
	ConExecute("screenshot png")
	lastShot = GetTime()
	wait(4)
	for _, dt in ipairs({ 0, 1, -1, 2 }) do
		local name = os.date("%m%d%y_%H%M%S", t + dt)
		local src = GetRuntimePath() .. "/SimpleGraphic/Screenshots/" .. name .. ".png"
		local f = io.open(src, "rb")
		if f then
			local data = f:read("*a")
			f:close()
			shotCount = shotCount + 1
			local fname = string.format("%03d-%s.png", shotCount, label:gsub("[^%w%-_]", "_"))
			local o = io.open(outDir .. "/shots/" .. fname, "wb")
			if o then o:write(data) o:close() end
			os.remove(src)
			local r = rect or { 0, 0, main.screenW, main.screenH }
			out("shots.tsv", fname, label, main.screenW, main.screenH, r[1], r[2], r[3], r[4])
			return
		end
	end
	log("нет файла снимка для %s", label)
end

-- ============================================================ проверки

local function stripCodes(s)
	return (s:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", ""))
end

local allowWords = { }
for _, w in ipairs({ "PoB", "PoE", "POE2", "Ctrl", "Shift", "Alt", "Enter", "Esc", "Tab", "FPS", "URL", "ID", "GitHub",
	"Discord", "pobb", "poe", "ninja", "pastebin", "https", "http", "www", "com", "xml", "json", "Lua", "ms", "px", "DPI",
	"Unicode", "UTF", "RGB", "Steam", "Xbox", "PS", "PC", "x", "N", "nil", "NaN", "inf", "Del", "Home", "End",
	"Backspace", "Left", "Right", "Up", "Down", "Space", "wiki", "Wiki", "Mac", "Windows", "OAuth", "API", "SSL", "CDN",
	-- Общепринятые латинские обозначения, которые в русском клиенте и сообществе не переводятся
	"DoT", "DoTs", "EHP", "PvP", "HTTP", "HTTPS", "SOCKS", "SOCKS5H", "IPv", "Hex", "hex", "dev", "build", "PoEURL",
	"BuildPlanner", "RU", "PoE2", "Maxroll", "poe2db", "tw", "db", "VD", "Lua", "ctrl", "oil", "POSITIVE", "NEGATIVE",
	"BSP", "DEL", "PgUp", "PgDn", "MWheel", "Openarl", "net", "md", "RELEASE", "Leveling" }) do
	allowWords[w] = true
end

-- Допустимые целиком (тестовые данные: названия сборок, файлов, поля пользователя)
local allowTexts = { }
do
	local f = io.open("../ru/tools/audit_allow.tsv", "r")
	if f then
		for line in f:lines() do
			if line ~= "" and not line:match("^#") then
				allowTexts[line:gsub("\r", "")] = true
			end
		end
		f:close()
	end
end

-- Слова пользовательских данных (названия сборок, папок) - не считаются английскими остатками
local userWords = { }
local function allowUser(text)
	if type(text) ~= "string" then return end
	for word in text:gmatch("%a[%a']*") do userWords[word] = true end
end
local suppressEnglish = false
local recFilter = nil

local function englishLeft(tr)
	if suppressEnglish then return nil end
	local plain = stripCodes(tr)
	if allowTexts[plain] then return nil end
	-- Адреса, названия игры и шестнадцатеричные числа не считаются английским текстом
	plain = plain:gsub("https?://%S+", ""):gsub("Path of Building Community", ""):gsub("Path of Building", "")
	plain = plain:gsub("Path of Exile", ""):gsub("0x%x+", ""):gsub("[%w_]+%.[%w_%.|]+", ""):gsub("%a:[/\\][^%s']*", "")
	local found
	for word in plain:gmatch("%a[%a']*") do
		if #word >= 2 and word:match("^[A-Za-z']+$") and not allowWords[word] and not userWords[word]
			and not word:match("^[IVX]+$") then
			found = found or { }
			found[#found + 1] = word
		end
	end
	return found
end

-- Плейсхолдеры, которые не должны попадать на экран
local suppressPlaceholders = false
local function placeholders(tr)
	if suppressPlaceholders then return nil end
	local plain = stripCodes(tr)
	if plain:find("{%d+}") or plain:find("{%d*:[^}]+}") then return "{n}" end
	if plain:find("%%[ds]") or plain:find("%%%d") then return "%d" end
	if plain:find("<%d+:") then return "plural-tag" end
	if plain:find("\239\191\189") then return "U+FFFD" end
	return nil
end

local counts = { }
local function fail(scene, kind, path, en, ru, detail)
	counts[kind] = (counts[kind] or 0) + 1
	out("failures.tsv", scene, kind, path, en, ru, detail or "")
end

-- Русские числительные: слово после числа должно стоять в правильной форме
local plural = {
	["предупреждение"] = { "предупреждение", "предупреждения", "предупреждений" },
}
local function nounForms()
	return plural
end

local function checkPlural(scene, path, tr)
	local plain = stripCodes(tr)
	for num, word in plain:gmatch("(%d+)%s+([\208\209][\128-\191]+[%S]*)") do
		out("numnouns.tsv", num, word, plain)
	end
end

local function overlapArea(a, b)
	local dx = math.min(a.x1, b.x1) - math.max(a.x0, b.x0)
	local dy = math.min(a.y1, b.y1) - math.max(a.y0, b.y0)
	if dx > 0 and dy > 0 then return dx, dy end
	return 0, 0
end

local function analyzeRecs(scene, recs, ctls, kindPrefix, baselineKeys)
	-- Секции (рамки), которые не должны пересекать текст по вертикальным границам
	local containers, boxes = { }, { }
	for _, e in ipairs(ctls or { }) do
		if e.shown and e.w and e.w > 0 and e.h and e.h > 0 then
			if e.class == "SectionControl" or e.class == "CalcSectionControl" then
				containers[#containers + 1] = e
			elseif e.class == "ButtonControl" or e.class == "DropDownControl" or e.class == "EditControl" or e.class == "CheckBoxControl"
				or e.class == "SliderControl" or e.class == "ResizableEditControl" then
				boxes[#boxes + 1] = e
			end
		end
	end
	local sw, sh = main.screenW, main.screenH
	-- Всплывающее окно тоже контейнер: текст не должен пересекать его боковые границы
	if main.popups[1] and kindPrefix == "" then
		local p = main.popups[1]
		local okp, px, py = pcall(p.GetPos, p)
		local okq, pw, ph = pcall(p.GetSize, p)
		if okp and okq then
			containers[#containers + 1] = { x = px, y = py, w = pw, h = ph, path = "popup", class = "Popup" }
		end
	end
	local list = { }
	for _, r in ipairs(recs) do
		if recFilter and not recFilter(r) then
			-- пропущено фильтром сцены
		elseif not (baselineKeys and baselineKeys[r.tr .. "|" .. math.floor(r.x0) .. "|" .. math.floor(r.y0)]) then
			list[#list + 1] = r
		end
	end
	for _, r in ipairs(list) do
		local plain = stripCodes(r.tr)
		if #plain > 50 and not plain:find("%s") then goto continue end
		local eng = englishLeft(r.tr)
		if eng then
			fail(scene, kindPrefix .. "ENGLISH", "", r.orig, r.tr, table.concat(eng, ","))
		end
		local ph = placeholders(r.tr)
		if ph then
			fail(scene, kindPrefix .. "PLACEHOLDER", "", r.orig, r.tr, ph)
		end
		checkPlural(scene, "", r.tr)
		if r.x0 < -0.5 or r.x1 > sw + 0.5 then
			fail(scene, kindPrefix .. "OFFSCREEN", "", r.orig, r.tr, string.format("x=%d..%d screen=%d", r.x0, r.x1, sw))
		end
		if r.vp and plain:match("%S") then
			local v = r.vp
			if r.x0 < v[1] - 0.5 or r.x1 > v[1] + v[3] + 0.5 then
				-- допуск: текст, начинающийся внутри вьюпорта и выходящий вправо - обрезка
				fail(scene, kindPrefix .. "CLIPPED", "", r.orig, r.tr, string.format("text=%d..%d viewport=%d..%d", r.x0, r.x1, v[1], v[1] + v[3]))
			end
		end
		-- пересечение вертикальных границ секций (всплывающие списки и подсказки лежат поверх - пропускаем)
		if plain:match("%S") and kindPrefix == "" then
			local cy = (r.y0 + r.y1) / 2
			for _, c in ipairs(containers) do
				if cy > c.y + 6 and cy < c.y + c.h - 6 and r.y1 - r.y0 > 0 then
					for _, edge in ipairs({ c.x + 2, c.x + c.w - 2 }) do
						if r.x0 < edge - 1 and r.x1 > edge + 1 and not r.vp then
							local allowed = (edge < c.x + c.w / 2) and (r.x1 - (edge + 6)) or ((edge - 6) - r.x0)
							fail(scene, kindPrefix .. "BORDER", c.path, r.orig, r.tr, string.format("text=%d..%d border=%d (%s) allowed=%d", r.x0, r.x1, edge, c.class, allowed))
							break
						end
					end
				end
			end
		end
		-- пересечение с чужими рамками контролов
		-- Подсказки (подслой 100) и раскрытые списки/списки камней (подслой выше нуля, пока нет окна) рисуются поверх контролов
		-- на своём непрозрачном фоне: это не наложение
		local overlay = r.sub >= 100 or (r.sub > 0 and not main.popups[1])
		if plain:match("%S") and not r.vp and kindPrefix == "" and not overlay then
			local area = (r.x1 - r.x0) * (r.y1 - r.y0)
			for _, b in ipairs(boxes) do
				local dx, dy = overlapArea(r, { x0 = b.x, x1 = b.x + b.w, y0 = b.y, y1 = b.y + b.h })
				if dx > 3 and dy > 4 and dx * dy > 0.2 * area then
					local inside = r.x0 >= b.x - 2 and r.x1 <= b.x + b.w + 2 and r.y0 >= b.y - 2 and r.y1 <= b.y + b.h + 2
					if not inside then
						fail(scene, kindPrefix .. "OVERLAP_CONTROL", b.path, r.orig, r.tr, string.format("text=%d..%d box=%d..%d (%s)", r.x0, r.x1, b.x, b.x + b.w, b.class))
						break
					end
				end
			end
		end
		::continue::
	end
	-- наложение текста на текст в одном слое
	table.sort(list, function(a, b) return a.y0 < b.y0 end)
	for i = 1, #list do
		local a = list[i]
		for j = i + 1, #list do
			local b = list[j]
			if b.y0 >= a.y1 then break end
			if a.layer == b.layer and a.sub == b.sub and a.tr ~= b.tr then
				local dx, dy = overlapArea(a, b)
				local minH = math.min(a.y1 - a.y0, b.y1 - b.y0)
				if dx > 2 and dy > 0.5 * minH and stripCodes(a.tr):match("%S") and stripCodes(b.tr):match("%S") then
					fail(scene, kindPrefix .. "OVERLAP_TEXT", "", a.orig .. " || " .. b.orig, a.tr .. " || " .. b.tr,
						string.format("a=%d..%d b=%d..%d y=%d", a.x0, a.x1, b.x0, b.x1, a.y0))
				end
			end
		end
	end
	return list
end

-- ============================================================ обход контролов

local function prop(c, name)
	local v = c[name]
	if type(v) == "function" then
		local ok, r = pcall(v, c)
		if ok then v = r else v = nil end
	end
	return v
end

local function collect(host, path, outList, seen)
	local keys = { }
	for k in pairs(host.controls or { }) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for _, k in ipairs(keys) do
		local c = host.controls[k]
		if type(c) == "table" and not seen[c] and type(c.GetPos) == "function" then
			seen[c] = true
			local p = path .. "." .. tostring(k)
			local e = { c = c, path = p, class = c._className or "?" }
			local ok1, x, y = pcall(c.GetPos, c)
			local ok2, w, h = pcall(c.GetSize, c)
			if ok1 and ok2 then e.x, e.y, e.w, e.h = x, y, w, h end
			local okS, shown = pcall(c.IsShown, c)
			e.shown = okS and shown
			outList[#outList + 1] = e
			if type(c.controls) == "table" then
				collect(c, p, outList, seen)
			end
		end
	end
end

local function activeRoots()
	local roots = { }
	if main.popups[1] then
		roots[#roots + 1] = { "popup", main.popups[1] }
		return roots
	end
	roots[#roots + 1] = { "main", main }
	local mode = main.modes[main.mode]
	if mode then
		roots[#roots + 1] = { main.mode:lower(), mode }
		if main.mode == "BUILD" then
			local tabs = {
				TREE = mode.treeTab, SKILLS = mode.skillsTab, ITEMS = mode.itemsTab, CALCS = mode.calcsTab, CONFIG = mode.configTab,
				NOTES = mode.notesTab, PARTY = mode.partyTab, IMPORT = mode.importTab, COMPARE = mode.compareTab,
			}
			local tab = tabs[mode.viewMode]
			if tab then roots[#roots + 1] = { "tab", tab } end
		end
	end
	return roots
end

local function collectActive()
	local list, seen = { }, { }
	for _, r in ipairs(activeRoots()) do
		collect(r[2], r[1], list, seen)
	end
	return list
end

local atlasHeights = { 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 32, 36, 40, 48, 56, 64 }
local function fitHeightFor(height, text, maxWidth)
	local fit = math.min(atlasHeights[1], height)
	for i = #atlasHeights, 1, -1 do
		local h = atlasHeights[i]
		if h <= height then
			fit = h
			if DrawStringWidth(h, "VAR", text) <= maxWidth then break end
		end
	end
	return fit
end

local textKeys = { "label", "prompt", "placeholder", "title" }

local function elementRows(scene, ctls)
	for _, e in ipairs(ctls) do
		local c = e.c
		local base = { scene, e.path, e.class, e.shown and "shown" or "hidden" }
		local function row(kind, en, ctlw, txtw, extra)
			local ru = russian.Translate(en)
			out("elements.tsv", scene, e.path, e.class, kind, e.shown and 1 or 0, en, ru, ctlw or "", txtw or "", extra or "")
			if e.shown then
				local eng = englishLeft(ru)
				if eng then fail(scene, "ENGLISH", e.path, en, ru, kind .. ": " .. table.concat(eng, ",")) end
				local ph = placeholders(ru)
				if ph then fail(scene, "PLACEHOLDER", e.path, en, ru, kind .. ": " .. ph) end
			end
			return ru
		end
		local h = (e.h or 16)
		for _, key in ipairs(textKeys) do
			local v = prop(c, key)
			if type(v) == "string" and v ~= "" then
				local ru = russian.Translate(v)
				local width = DrawStringWidth(e.class == "SectionControl" and 14 or math.max(h - 4, 10), "VAR", ru)
				local extra
				if e.class == "ButtonControl" and key == "label" and e.w and e.w >= 10 and width > e.w - 4 then
					local fit = fitHeightFor(math.max(h - 4, 10), ru, e.w - 4)
					extra = "fit=" .. fit
					if fit <= 10 and e.shown then
						fail(scene, "BUTTON_SHRUNK", e.path, v, ru, string.format("fit=%d width=%d>%d", fit, width, e.w - 4))
					end
					if DrawStringWidth(fit, "VAR", ru) > e.w - 4 and e.shown then
						fail(scene, "BUTTON_OVERFLOW", e.path, v, ru, string.format("width=%d>%d", DrawStringWidth(fit, "VAR", ru), e.w - 4))
					end
				elseif e.class == "SectionControl" and key == "label" and e.w and width + 16 > e.w and e.shown then
					fail(scene, "SECTION_TITLE", e.path, v, ru, string.format("width=%d>%d", width, e.w - 16))
				end
				row(key, v, e.w, width, extra)
			end
		end
		local tt = prop(c, "tooltipText")
		if type(tt) == "string" and tt ~= "" then
			row("tooltipText", tt, e.w, nil)
		end
		-- списки выпадающих
		if e.class == "DropDownControl" and type(c.list) == "table" then
			local selected = c.list[c.selIndex]
			local sellabel = type(selected) == "table" and (selected.label or "") or selected
			local lineH = math.max((c.height or 20) - 4, 10)
			for i, item in ipairs(c.list) do
				local label = type(item) == "table" and (item.label or "") or item
				local detail = type(item) == "table" and item.detail
				if type(label) == "string" and label ~= "" then
					local ru = russian.Translate(label)
					local width = DrawStringWidth(lineH, "VAR", ru)
					local limit = (c.droppedWidth or c.width or 100) - 8
					local selW = (c.width or 100) - 20
					local flag = ""
					if i == c.selIndex and width > selW and e.shown then
						-- слой перевода ужимает подпись выбранного пункта до 10 px (russian.inDropDown); сбой - только если и так не влезает
						local w12 = DrawStringWidth(math.min(lineH, 10), "VAR", ru)
						if w12 > selW then
							flag = "SELECTED_TRUNCATED"
							fail(scene, "DROPDOWN_SELECTED", e.path, label, ru, string.format("width=%d>%d (10px: %d)", width, selW, w12))
						else
							flag = "SELECTED_SHRUNK"
						end
					end
					if width > limit and e.shown then
						flag = flag .. "ITEM_TRUNCATED"
						fail(scene, "DROPDOWN_ITEM", e.path, label, ru, string.format("width=%d>%d", width, limit))
					end
					row("item" .. i, label, limit, width, flag)
				end
				if type(detail) == "string" and detail ~= "" then
					row("detail" .. i, detail, nil, nil)
				end
			end
		end
	end
end

-- ============================================================ сцены

local scenes = 0
local currentScene = ""
local screenRect

local function cropOf(e, pad)
	pad = pad or 12
	return { e.x - pad, e.y - pad, e.w + pad * 2, e.h + pad * 2 }
end

local function closePopups()
	local n = 0
	while main.popups[1] and n < 10 do
		main:ClosePopup()
		n = n + 1
		wait(2)
	end
end

local function recKeys(recs)
	local keys = { }
	for _, r in ipairs(recs) do keys[r.tr .. "|" .. math.floor(r.x0) .. "|" .. math.floor(r.y0)] = true end
	return keys
end

local function numbersOf(recs)
	for _, r in ipairs(recs) do
		local plain = stripCodes(r.orig)
		for num in plain:gmatch("[%d][%d,%.]*") do
			out("numbers.tsv", currentScene, num:gsub("[,%.]+$", ""))
		end
	end
end

local function probeDropdowns(scene, ctls, baseKeys, opts)
	for _, e in ipairs(ctls) do
		if e.class == "DropDownControl" and e.shown and type(e.c.list) == "table" and #e.c.list > 0 and e.w > 0 then
			local c = e.c
			local ok = pcall(function()
				c.dropped = true
				wait(3)
			end)
			local recs = grab(2)
			local sceneName = scene .. "/dd:" .. e.path
			local newRecs = analyzeRecs(sceneName, recs, ctls, "DD_", baseKeys)
			for _, r in ipairs(newRecs) do
				out("rendered.tsv", sceneName, r.orig, r.tr)
			end
			if opts.shotDropdowns then
				local dh = (c.dropHeight or 200) + 6
				shot(sceneName, { e.x - 10, e.y - 6, (c.droppedWidth or e.w) + 20, e.h + dh + 12 })
			end
			c.dropped = false
			wait(2)
		end
	end
end

local function probeTooltips(scene, ctls, baseKeys, opts)
	local n = 0
	for _, e in ipairs(ctls) do
		local c = e.c
		if e.shown and e.w and e.w > 0 and e.h > 0 and (c.tooltipText or c.tooltipFunc) and not (c.IsEnabled and false) then
			local tt = prop(c, "tooltipText")
			if c.tooltipFunc or (type(tt) == "string" and tt ~= "") then
				fakeX, fakeY = e.x + math.min(e.w / 2, 40), e.y + e.h / 2
				wait(3)
				local recs = grab(2)
				local sceneName = scene .. "/tip:" .. e.path
				local newRecs = analyzeRecs(sceneName, recs, ctls, "TIP_", baseKeys)
				for _, r in ipairs(newRecs) do
					out("rendered.tsv", sceneName, r.orig, r.tr)
				end
				n = n + 1
				if opts.shotTips and n <= opts.shotTips then
					shot(sceneName)
				end
				fakeX, fakeY = -100, -100
				wait(2)
			end
		end
	end
end

-- opts: dropdowns=true, tooltips=true, shotDropdowns, shotTips, crop (rect), noShot, popupCrop
local function scene(name, setup, opts)
	opts = opts or { }
	if only then
		local hit
		for pat in only:gmatch("[^|]+") do if name:find(pat) then hit = true break end end
		if not hit then return end
	end
	currentScene = name
	scenes = scenes + 1
	recFilter = nil
	suppressEnglish = opts.noEnglish and true or false
	suppressPlaceholders = opts.noPlaceholder and true or false
	fakeX, fakeY = -100, -100
	local ok, err = pcall(setup)
	if not ok then
		log("ошибка сцены %s: %s", name, tostring(err))
		fail(name, "SCRIPT_ERROR", "", "", "", tostring(err))
		closePopups()
		return
	end
	if opts.noEnglish then
		recFilter = function(r) return not (r.orig:match("^%^7%* ") or r.orig:match("^%^7%-%-%-") or r.orig:match("^%^7Version %d")) end
	elseif main.popups[1] then
		recFilter = function(r) return r.layer >= 10 end
	end
	wait(opts.wait or 10)
	local ctls = collectActive()
	local recs = grab(2)
	local baseKeys = recKeys(recs)
	-- сначала сбор из отрисованного
	analyzeRecs(name, recs, ctls, "", nil)
	for _, r in ipairs(recs) do
		out("rendered.tsv", name, r.orig, r.tr)
	end
	numbersOf(recs)
	elementRows(name, ctls)
	local nShown = 0
	for _, e in ipairs(ctls) do if e.shown then nShown = nShown + 1 end end
	out("scenes.tsv", name, #ctls, nShown, #recs)
	local rect = opts.crop
	if not rect and main.popups[1] then
		local p = main.popups[1]
		local okp, px, py = pcall(p.GetPos, p)
		local okq, pw, ph = pcall(p.GetSize, p)
		if okp and okq then rect = { px - 6, py - 6, pw + 12, ph + 12 } end
	end
	if not opts.noShot then shot(name, rect) end
	if opts.dropdowns then probeDropdowns(name, ctls, baseKeys, opts) end
	if opts.tooltips then probeTooltips(name, ctls, baseKeys, opts) end
	if opts.after then
		local ok2, err2 = pcall(opts.after, ctls)
		if not ok2 then log("after %s: %s", name, tostring(err2)) end
	end
	if not opts.keepPopup then closePopups() end
end

-- ============================================================ сценарий

local scenarios = LoadModule("Russian/AuditScenes")

local function findBuild()
	local want = os.getenv("POB_RU_BUILD")
	local dir = os.getenv("POB_RU_BUILDS") or main.buildPath
	if not dir:match("[/\\]$") then dir = dir .. "/" end
	local handle = NewFileSearch(dir .. "*.xml")
	local first
	while handle do
		local name = handle:GetFileName()
		first = first or name
		if want and name == want then
			return dir .. name, (name:gsub("%.xml$", ""))
		end
		if not handle:NextFile() then break end
	end
	if first then return dir .. first, (first:gsub("%.xml$", "")) end
end

local co
local function script()
	local n = 0
	while not (main.mode and not main.newMode) do
		n = n + 1
		coroutine.yield()
	end
	wait(40)
	out("failures.tsv", "scene", "kind", "path", "en", "ru", "detail")
	out("elements.tsv", "scene", "path", "class", "kind", "shown", "en", "ru", "ctl_w", "text_w", "extra")
	out("scenes.tsv", "scene", "controls", "shown", "drawn")
	out("shots.tsv", "file", "scene", "screenW", "screenH", "x", "y", "w", "h")
	log("старт: тег=%s экран=%dx%d", tag, main.screenW, main.screenH)
	local path, name = findBuild()
	local ctx = {
		scene = scene, wait = wait, grab = grab, shot = shot, log = log, out = out, main = main, russian = russian,
		path = path, name = name, closePopups = closePopups, fail = fail, setCursor = function(x, y) fakeX, fakeY = x, y end,
		stripCodes = stripCodes, collectActive = collectActive, analyzeRecs = analyzeRecs, recKeys = recKeys,
		cropOf = cropOf, prop = prop, noShot = noShot, allowUser = allowUser,
	}
	local ok, err = pcall(scenarios.run, ctx)
	if not ok then log("сбой сценария: %s", tostring(err)) end
	local keys = { }
	for k in pairs(counts) do keys[#keys + 1] = k end
	table.sort(keys)
	for _, k in ipairs(keys) do log("итог %s: %d", k, counts[k]) end
	log("сцен: %d, снимков: %d", scenes, shotCount)
	for _, f in pairs(files) do f:close() end
	Exit()
end

local launchFrame = launch.OnFrame
function launch:OnFrame(...)
	if not co then co = coroutine.create(script) end
	if coroutine.status(co) ~= "dead" then
		local ok, err = coroutine.resume(co)
		if not ok then
			ConPrintf("Audit: сбой: %s", tostring(err))
			log("сбой: %s", tostring(err))
			Exit()
		end
	end
	-- движок сбрасывает слой/область вывода в начале кадра
	layer, sub, vp = 0, 0, nil
	return launchFrame(self, ...)
end
