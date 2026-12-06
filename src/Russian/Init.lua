-- Path of Building 2: русская локализация
--
-- Module: Russian Init
-- Переводит текст на этапе вывода: перехватывает DrawString/DrawStringWidth и перенос
-- строк, а расчётный код PoB продолжает работать с английскими строками.
--
-- Источники перевода, по порядку:
--   Data/UI.lua               - строки интерфейса PoB2 (ru/ui_tr/*.tsv, ru/ui_overrides*.tsv; термины - по русскому клиенту PoE2);
--   Data/Names.lua            - официальные названия из клиента Path of Exile 2;
--   Data/StatDescriptions.lua - официальные описания статов (тексты модов) из клиента.
-- Подключается из Launch.lua сразу после загрузки Modules/Main (см. ru/patches/Launch.lua.patch).
-- Не найденные строки копятся в Missing.txt, чтобы их можно было допереводить.
--
local main = ...

-- Тесты (HeadlessWrapper.lua) сравнивают английские тексты подсказок, а перевод подставляется
-- уже при переносе строк, поэтому в headless-режиме слой перевода не подключаем.
if _G.__callbackTable__ and not _G.RU_COVERAGE then
	return { }
end

local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local t_insert = table.insert
local t_concat = table.concat
local s_find = string.find
local s_sub = string.sub
local s_gsub = string.gsub

local russian = { }
_G.russian = russian

local function loadData(name)
	local ok, data = pcall(LoadModule, "Russian/Data/" .. name)
	if ok and type(data) == "table" then
		return data
	end
	ConPrintf("Russian: не удалось загрузить %s: %s", name, tostring(data))
	local log = io.open("Russian/Errors.log", "a")
	if log then
		log:write(os.date("%Y-%m-%d %H:%M:%S "), name, ": ", tostring(data), "\n")
		log:close()
	end
	return { }
end

local uiStrings = loadData("UI")
local names = loadData("Names")
local statDescriptions = loadData("StatDescriptions")
local passiveNames = loadData("Passives")

-- Служебный ключ словаря статов: номер файла описаний -> имя файла (см. export_data.py)
local statFileIndex = { }
for index, name in ipairs(statDescriptions["\1files"] or { }) do
	statFileIndex[name] = index
end
statDescriptions["\1files"] = nil

-- Контекст выбора варианта текста мода. Один и тот же английский текст в клиенте описан в нескольких
-- файлах по-разному (общий stat_descriptions.csd - для предметов, passive_skill_* - для древа, skill_* - для
-- умений); пока открыт контекст, варианты из его файлов предпочитаются.
local statContexts = {
	passive = function(name) return name:find("^passive_skill") ~= nil end,
	gem = function(name)
		return name:find("^specific_skill") or name:find("^skill_stat") or name:find("^gem_")
			or name:find("^active_skill_gem") or name:find("^meta_gem")
	end,
}
local statPrefer

-- ============================================================ описания статов

-- Заменяет числа и диапазоны вида "(10-20)" на "#" и возвращает ключ шаблона и список чисел
local function normalizeNumbers(text)
	local tokens = { }
	local out = { }
	local pos = 1
	local len = #text
	while pos <= len do
		local s, e = s_find(text, "[%+%-]?%(%-?%d+%.?%d*%-%-?%d+%.?%d*%)", pos)
		local sTo, eTo = s_find(text, "[%+%-]?%(%-?%d+%.?%d*%s+to%s+%-?%d+%.?%d*%)", pos)
		if sTo and (not s or sTo < s) then
			s, e = sTo, eTo
		end
		local s2, e2 = s_find(text, "[%+%-]?%d+", pos)
		if s2 and (not s or s2 < s) then
			s, e = s2, e2
			-- Дробная часть, но не точка в конце предложения
			local frac = text:match("^%.%d+", e + 1)
			if frac then
				e = e + #frac
			end
		end
		if not s then
			break
		end
		t_insert(out, s_sub(text, pos, s - 1))
		t_insert(out, "#")
		t_insert(tokens, (s_gsub(s_sub(text, s, e), "%s+to%s+", "-")))
		pos = e + 1
	end
	t_insert(out, s_sub(text, pos))
	return t_concat(out), tokens
end

local function tokenValue(token)
	local num = token:match("^[%+%-]?%(?(%-?%d+%.?%d*)")
	num = tonumber(num) or 0
	if token:match("^%-") then
		num = -num
	end
	return num
end

local function limitsMatch(limits, values)
	for index, limit in ipairs(limits) do
		local value = values[index - 1]
		if value then
			if limit[1] == "!" then
				if value == limit[2] then
					return false
				end
			else
				if limit[1] ~= "#" and value < limit[1] then
					return false
				end
				if limit[2] ~= "#" and value > limit[2] then
					return false
				end
			end
		end
	end
	return true
end

local function negateValues(values)
	local out = { }
	for k, v in pairs(values) do
		out[k] = -v
	end
	return out
end

local function formatTemplate(template, shown)
	local auto = 0
	return (s_gsub(template, "(){(%d*):?([^}]*)}", function(pos, index, fmt)
		local statIndex = tonumber(index)
		if not statIndex then
			statIndex = auto
			auto = auto + 1
		end
		local token = shown[statIndex]
		if not token then
			return "{" .. index .. "}"
		end
		token = token:gsub("^%+", "")
		-- Знак уже стоит в шаблоне ("-{0} секунда"): показанное число берётся без своего минуса
		local prev = s_sub(template, math.max(1, pos - 3), pos - 1)
		if token:match("^%-") and (prev:match("[%-%+]$") or prev:match("\226\136\146$")) then
			token = token:sub(2)
		end
		if fmt == "+d" and not token:match("^%-") then
			token = "+" .. token
		end
		return token
	end))
end

-- Названия без учёта регистра и диакритики ("Bound by Destiny"/"Bound By Destiny", "Mjolner"/"Mjölner")
local foldMap = {
	["\195\182"] = "o", ["\195\188"] = "u", ["\195\169"] = "e", ["\195\161"] = "a", ["\195\173"] = "i",
	["\195\179"] = "o", ["\195\186"] = "u", ["\195\162"] = "a", ["\195\180"] = "o", ["\195\164"] = "a",
}
local function foldKey(text)
	return (s_gsub(text:lower(), "\195[\128-\191]", foldMap))
end
local namesFold = { }
for key, value in pairs(names) do
	local folded = foldKey(key)
	if namesFold[folded] == nil or key == folded then
		namesFold[folded] = value
	end
end

-- Регистр в строках PoB местами отличается от клиентского ("radius"/"Radius")
local statKeysLower = { }
for key in pairs(statDescriptions) do
	statKeysLower[key:lower()] = key
end

local function translateStat(text)
	local key, tokens = normalizeNumbers(text)
	key = s_gsub(key, "[%+%-]#", "#")
	local variants = statDescriptions[key] or statDescriptions[statKeysLower[key:lower()] or ""]
	if not variants then
		return nil
	end
	-- Подходящих вариантов (по числу чисел и литералам вроде "per 25 Dexterity") может быть несколько:
	-- берём тот, что описан в файлах текущего контекста, иначе первый
	local chosen
	for _, variant in ipairs(variants) do
		if #variant.s == #tokens then
			local fits = true
			if variant.v then
				for slot, literal in pairs(variant.v) do
					if tokenValue(tokens[slot]) ~= tonumber(literal) then
						fits = false
						break
					end
				end
			end
			if fits then
				chosen = chosen or variant
				if not statPrefer then
					break
				end
				local preferred = false
				for _, file in ipairs(variant.f) do
					if statPrefer[file] then
						preferred = true
						break
					end
				end
				if preferred then
					chosen = variant
					break
				end
			end
		end
	end
	for _, variant in ipairs({ chosen }) do
		do
			-- Значения статов в том виде, как они показаны в английской строке, и "сырые" значения
			-- (до обработчиков вида milliseconds_to_seconds/negate): лимиты строк заданы для них
			local shown, values = { }, { }
			for slot, statIndex in ipairs(variant.s) do
				if statIndex then
					shown[statIndex] = tokens[slot]
					local raw = tokenValue(tokens[slot])
					local factor = variant.h and variant.h[statIndex]
					if factor then
						raw = raw * (factor < 0 and -1 or 1) * math.abs(factor)
						-- обработчик negate: показывается модуль, а в строках "reduced" знак уже отброшен
					end
					values[statIndex] = raw
				end
			end
			-- Строки "reduced"/"less" показывают модуль отрицательного значения
			if not limitsMatch(variant.l, values) and limitsMatch(variant.l, negateValues(values)) then
				values = negateValues(values)
			end
			-- Русская строка с тем же номером, что у английской, если её лимиты подходят; иначе первая
			-- подходящая по лимитам (в русском описании строк может быть больше или меньше)
			-- Клиент берёт первую подходящую строку. Если её лимиты целиком опираются на известные
			-- значения, это и есть показанная строка; если лимит стоит на значении, которого в строке
			-- нет (скрытый стат), выбираем строку с тем же номером, что у английской
			local line
			local function decisive(limits)
				for k, limit in ipairs(limits) do
					if values[k - 1] == nil and not (limit[1] == "#" and limit[2] == "#") then
						return false
					end
				end
				return true
			end
			-- Литералы, вшитые в английскую строку ("up to a maximum of 32,000", "spends 100% of"), есть только в
			-- одной из русских строк с теми же лимитами: берём её, а не обрывок соседней строки описания
			if variant.v then
				local slots = { }
				for slot in pairs(variant.v) do slots[#slots + 1] = slot end
				table.sort(slots)
				local literal = ""
				for _, slot in ipairs(slots) do literal = literal .. variant.v[slot] end
				if #literal >= 2 then
					for _, ruLine in ipairs(variant.r) do
						if limitsMatch(ruLine.l, values) and s_find(ruLine.t, "%f[%d]" .. literal .. "%f[%D]") then
							line = ruLine
							break
						end
					end
				end
			end
			for _, ruLine in ipairs(variant.r) do
				if not line and limitsMatch(ruLine.l, values) then
					if decisive(ruLine.l) then
						line = ruLine
					end
					break
				end
			end
			if not line then
				line = #variant.r == variant.n and variant.r[variant.i] or nil
				if not (line and limitsMatch(line.l, values)) then
					for _, ruLine in ipairs(variant.r) do
						if limitsMatch(ruLine.l, values) then
							line = ruLine
							break
						end
					end
				end
			end
			line = line or variant.r[1]
			-- Знак показанного числа: английская строка могла показывать отрицательное значение, а
			-- русская - его модуль (negate), и наоборот
			for index, token in pairs(shown) do
				local englishNegates = variant.h and variant.h[index] and variant.h[index] < 0
				local russianNegates = false
				for _, negated in ipairs(line.n or { }) do
					if negated == index then
						russianNegates = true
					end
				end
				if (englishNegates or false) ~= russianNegates then
					shown[index] = token:match("^%-") and token:sub(2) or ("-" .. token:gsub("^%+", ""))
				end
			end
			return formatTemplate(line.t, shown)
		end
	end
end

-- ============================================================ общий перевод строк

local missing = { }
local missingDirty = false

local function noteMissing(text)
	if not missing[text] and #text > 1 and text:match("%a%a") then
		missing[text] = true
		missingDirty = true
	end
end

local lookup

-- Строки интерфейса с числами: в словаре записаны с "#" или "{0}" на месте чисел ("Downloading #/#")
local function templateLookup(body)
	local key, tokens = normalizeNumbers(body)
	if #tokens == 0 then
		return nil
	end
	local template = uiStrings[key] or names[key]
	if template then
		local index = 0
		return (s_gsub(template, "#", function()
			index = index + 1
			return tokens[index] or "#"
		end))
	end
	local index = -1
	local braced = s_gsub(key, "#", function()
		index = index + 1
		return "{" .. index .. "}"
	end)
	template = uiStrings[braced] or names[braced]
	if template then
		return (s_gsub(template, "{(%d+)}", function(i)
			return tokens[tonumber(i) + 1] or "{" .. i .. "}"
		end))
	end
end


-- Многие моды в клиенте содержат название умения/пассивки/предмета параметром ("Allocates {0} if..."),
-- в словаре статов такая строка записана с "#" на месте названия. Подменяем известное название
-- (подпоследовательность слов, которая есть в Names) числовой меткой и переводим как обычный стат.
local NAME_MARK = "987654321"
local function translateStatNamed(body)
	local words = { }
	for word in body:gmatch("%S+") do
		t_insert(words, word)
	end
	for len = math.min(7, #words), 1, -1 do
		for first = 1, #words - len + 1 do
			if words[first]:match("^[%u]") then
				local span = t_concat(words, " ", first, first + len - 1)
				local trimmed = span:gsub("[,%.]$", "")
				local ru = names[trimmed]
				if ru and #trimmed >= 4 then
					local rest = { }
					for i = 1, first - 1 do t_insert(rest, words[i]) end
					t_insert(rest, NAME_MARK .. (span:match("[,%.]$") or ""))
					for i = first + len, #words do t_insert(rest, words[i]) end
					local joined = t_concat(rest, " ")
					local result = translateStat(joined) or templateLookup(joined)
					if result then
						return (s_gsub(result, NAME_MARK, function() return ru end))
					end
				end
			end
		end
	end
end

-- Первая буква русской строки в нижний регистр (для вставки после "Пока ..., ")
local function lowerFirst(s)
	local b1, b2 = s:byte(1, 2)
	if b1 == 0xD0 and b2 and b2 >= 0x90 and b2 <= 0x9F then
		return "\208" .. string.char(b2 + 32) .. s_sub(s, 3)
	elseif b1 == 0xD0 and b2 and b2 >= 0xA0 and b2 <= 0xAF then
		return "\209" .. string.char(b2 - 32) .. s_sub(s, 3)
	end
	return s
end

-- Верхний регистр кириллицы (UTF-8): а-п = D0 B0-BF, р-я = D1 80-8F, ё = D1 91
local function upperCyr(s)
	return (s_gsub(s, "([\208\209])([\128-\191])", function(a, b)
		local c1, c2 = a:byte(), b:byte()
		if c1 == 0xD0 and c2 >= 0xB0 then
			return "\208" .. string.char(c2 - 32)
		elseif c1 == 0xD1 and c2 <= 0x8F then
			return "\208" .. string.char(c2 + 32)
		elseif c1 == 0xD1 and c2 == 0x91 then
			return "\208\129"
		end
	end))
end

-- Название умения/камня; у камней поддержки в строках модов нет слова "Support" в клиентском тексте
local function skillName(name)
	local base = name:match("^(.-) Support$")
	local ru = (base and names[base]) or names[name]
	if not ru then
		-- В клиенте у поддержек название вида "Поддержка: Усилитель": слово "Поддержка" не нужно
		local support = names[name .. " Support"]
		ru = support and support:gsub("^[^:]+:%s*", "")
	end
	return ru
end

-- Строки модов, собираемые из шаблона и названия умения (в клиенте название подставляется
-- отдельным параметром, поэтому в словаре статов такие строки не находятся по тексту)
local compositeRules = {
	{ "^Tip: Press Ctrl%+D in the Items tab to disable the display of stat differences%.$", function()
		return "Подсказка: Нажмите Ctrl+D на вкладке предметов, чтобы отключить отображение разницы характеристик."
	end },
	{ "^Tip: Hold Shift to display a tooltip for the granted skills?%.$", function()
		return "Подсказка: Удерживайте Shift, чтобы показать описание дарованного умения."
	end },
	-- Тексты предметов, которых нет в клиенте как шаблонов
	{ "^Grants Skill: Level (%S+) (.+)$", function(lvl, gem)
		local ru = skillName(gem)
		return ru and ("Дарует умение: " .. ru .. " " .. lvl .. " уровня")
	end },
	{ "^([%d%.]+) metres$", function(num)
		return num .. " м"
	end },
	{ "^([%+%-][%d%.]+)m (.+)$", function(num, rest)
		local ru = lookup(rest)
		return ru and (num .. "м " .. ru)
	end },
	{ "^Flask uptime: (.-) average, (.-) minimum$", function(avg, min)
		return "Время работы флакона: " .. avg .. " в среднем, " .. min .. " минимум"
	end },
	{ "^Source: Drops from (.+) in (.+)$", function(boss, area)
		boss = boss:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", "")
		return "Источник: выпадает с «" .. (lookup(boss) or lookup("The " .. boss) or boss) .. "» в области «" .. (lookup(area) or area) .. "»"
	end },
	{ "^Source: Drops from (.+)$", function(boss)
		local plain = boss:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", "")
		local ru = lookup(plain) or lookup("The " .. plain)
		return ru and ("Источник: выпадает с «" .. ru .. "»")
	end },
	{ "^Source: (.+)$", function(rest)
		local ru = lookup(rest)
		return ru and ("Источник: " .. lowerFirst(ru))
	end },
	{ "^Variant: (.+) %((%d+) variants%)$", function(label, n)
		local ru = label == "Current" and "текущий" or (lookup(label) or label)
		return "Вариант: " .. ru .. " (вариантов: " .. n .. ")"
	end },
	{ "^Variant: (.+)$", function(label)
		return "Вариант: " .. (lookup(label) or label)
	end },
	{ "^Passives in radius of (.+) can be Allocated without being connected to your tree$", function(name)
		local ru = passiveNames[name] or names[name]
		return ru and ("Пассивные умения в радиусе «" .. ru .. "» могут быть выбраны без связи с остальным деревом")
	end },
	{ "^Socketed Gems are Supported by [Ll]evel (%S+) (.+)$", function(lvl, gem)
		local ru = skillName(gem)
		return ru and ("Размещённые камни усилены камнем " .. ru .. " " .. lvl .. " уровня")
	end },
	{ "^Skills Socketed in your (.-) are Supported by [Ll]evel (%S+) (.+)$", function(slot, lvl, gem)
		local ru, ruSlot = skillName(gem), names[slot]
		return ru and ruSlot and ("Умения в слоте «" .. ruSlot .. "» усилены камнем " .. ru .. " " .. lvl .. " уровня")
	end },
	{ "^Skills granted by your Passive Tree are Supported by [Ll]evel (%S+) (.+)$", function(lvl, gem)
		local ru = skillName(gem)
		return ru and ("Умения от древа пассивных умений усилены камнем " .. ru .. " " .. lvl .. " уровня")
	end },
	{ "^([%+%-]?%S+) to Level of all (.+) Gems$", function(num, gem)
		local ru = names[gem]
		return ru and (num .. " к уровню всех камней умения " .. ru)
	end },
	{ "^Grants Level (%S+) (.+)$", function(lvl, gem)
		local ru = names[gem]
		return ru and ("Дарует умение " .. ru .. " " .. lvl .. " уровня")
	end },
	-- Подсказки сравнения предметов: слот подставляется в шаблон
	{ "^Equipping this item in (.+) will give you:$", function(slot)
		return "Если надеть этот предмет в слот «" .. (lookup(slot) or slot) .. "», вы получите:"
	end },
	{ "^Removing this item from (.+) will give you:$", function(slot)
		return "Если снять этот предмет из слота «" .. (lookup(slot) or slot) .. "», вы получите:"
	end },
	-- "[+7 (+0.0%) per point]" в подсказках узлов древа
	{ "^%[(.-) per point%]$", function(inner)
		return "[" .. inner .. " за единицу]"
	end },
	{ "^%(replacing (.+)%)$", function(name)
		return "(заменяет " .. (lookup(name) or name) .. ")"
	end },
	{ "^Grants Summon (.+)$", function(gem)
		local ru = names["Summon " .. gem] or names[gem]
		return ru and ("Дарует умение " .. ru)
	end },
}

-- ==== BEGIN content-handoff rules (ветка ru-audit-content): названия редких предметов, очищенные эмоции и т.п. ====
local rareName -- название редкого предмета из слов Words.dat ("Grim Crest" -> "Зловещий герб")
do
	local words = (function()
		local ok, data = pcall(LoadModule, "Russian/Data/Words")
		return ok and type(data) == "table" and data or { adj = { }, noun = { } }
	end)()
	-- Род русского названия эмоции (английское "Distilled <Emotion>" -> "Очищенный гнев")
	local emotionForm = {
		Contempt = "Очищенное", Despair = "Очищенное", Disgust = "Очищенное", Isolation = "Очищенное", Suffering = "Очищенное",
		Envy = "Очищенная", Ferocity = "Очищенная", Greed = "Очищенная", Guilt = "Очищенная", Melancholy = "Очищенная",
		Paranoia = "Очищенная", Fear = "Очищенный", Ire = "Очищенный",
	}
	rareName = function(body)
		local from = 1
		while true do
			local space = body:find(" ", from, true)
			if not space then
				return nil
			end
			local adj, noun = words.adj[body:sub(1, space - 1)], words.noun[body:sub(space + 1)]
			if adj and noun and adj[noun[2]] then
				return adj[noun[2]] .. " " .. noun[1]
			end
			from = space + 1
		end
	end
	local contentRules = {
		-- Название редкого предмета: прилагательное (Words, списки 1 и 3) согласуется с родом существительного (список 2)
		{ "^([%a'%-]+[%a'%- ]*)$", function(body)
			return rareName(body)
		end },
		{ "^Distilled (%a+)$", function(emotion)
			local form, ru = emotionForm[emotion], names[emotion]
			return form and ru and (form .. " " .. lowerFirst(ru))
		end },
		{ "^(%u%a*) Passive Skills in Radius also grant (.+)$", function(kind, stat)
			local template = names[kind .. " Passive Skills in Radius also grant {0}"]
			local ru = template and lookup(stat)
			return ru and (template:gsub("{0}", (ru:gsub("%%", "%%%%"))))
		end },
		{ "^([%d%.,%-]+) %(([%d%.,]+) DPS%)$", function(range, dps)
			return range .. " (" .. dps .. " УВС)"
		end },
		{ "^(%d+)%% as (%a+)$", function(percent, kind)
			local ru = names[kind]
			return ru and (percent .. "% как " .. lowerFirst(ru))
		end },
	}
	for _, rule in ipairs(contentRules) do
		compositeRules[#compositeRules + 1] = rule
	end
end
-- ==== END content-handoff rules ====

-- Условия-приставки вида "While a Unique Enemy is in your Presence, {0}": ключи словаря с "{0}" в конце
local prefixRules = { }
for _, dict in ipairs({ uiStrings, names }) do
	for key, value in pairs(dict) do
		local prefix = key:match("^([^{}]+, )%{0%}$")
		local ruPrefix = prefix and value:match("^(.-)%{0%}$")
		if ruPrefix then
			t_insert(prefixRules, { prefix, ruPrefix })
		end
	end
end

-- Составные строки; возвращает перевод или nil
local function translateComposite(body)
	for _, rule in ipairs(compositeRules) do
		local r = { body:match(rule[1]) }
		if r[1] then
			local res = rule[2](unpack(r))
			if res then
				return res
			end
		end
	end
	for _, rule in ipairs(prefixRules) do
		if s_sub(body, 1, #rule[1]) == rule[1] then
			local rest = lookup(s_sub(body, #rule[1] + 1))
			if rest then
				return rule[2] .. lowerFirst(rest)
			end
		end
	end
	-- "Подпись (+1.2%)": изменение характеристик в подсказках дерева и предметов
	local withoutParen, paren = body:match("^(.-) (%([%+%-]?[%w%.,]+%%%))$")
	if withoutParen then
		local ru = lookup(withoutParen)
		if ru then
			return ru .. " " .. paren
		end
	end
	-- "+1,234.5 Подпись", "+inf Подпись"
	local num, label = body:match("^([%+%-]?[%d,]*%.?%d+%%?) (%a.-)$")
	if not num then
		num, label = body:match("^([%+%-]?inf) (%a.-)$")
		num = num and num:gsub("inf", "\226\136\158")
	end
	if num then
		local ru = lookup(label)
		if ru then
			return num .. " " .. ru
		end
	end
	-- "Maxarius (Transcendence)": части в скобках переводятся отдельно
	local outer, inner = body:match("^([^%(]-)%s+%(([^%)]+)%)$")
	if outer and not s_find(inner, "%d") then
		local ruOuter, ruInner = lookup(outer), lookup(inner)
		if ruOuter and ruInner then
			return ruOuter .. " (" .. ruInner .. ")"
		end
	end
	-- Названия свойств-зачарований: "Enchantment A and B"
	local enchantBody = body:match("^Enchantment (.+)$")
	if enchantBody then
		local out = { }
		for part in (enchantBody .. " and "):gmatch("(.-) and ") do
			local ru = lookup(part)
			if not ru then
				out = nil
				break
			end
			t_insert(out, ru)
		end
		if out then
			return "Зачарование: " .. t_concat(out, " и ")
		end
	end
	-- "Строка 1/Строка 2": строки мода-зачарования, склеенные PoB в одну
	if s_find(body, "/", 1, true) and not s_find(body, "%s/%s") then
		local out = { }
		for part in (body .. "/"):gmatch("(.-)/") do
			local ru = lookup(part)
			if not ru then
				out = nil
				break
			end
			t_insert(out, ru)
		end
		if out then
			return t_concat(out, "/")
		end
	end
	-- "Summon Chaos Golem of the Maelstrom": база и суффикс "of ..." переводятся отдельно
	local prefixPart, suffixPart = body:match("^(.-) (of .+)$")
	if prefixPart and names[prefixPart] and names[suffixPart] then
		return names[prefixPart] .. " " .. names[suffixPart]
	end
	-- Название камня без слова "Support"/вариант "Vaal X of Y"
	local supportName = names[body .. " Support"]
	if supportName then
		return supportName
	end
	local vaalBase, vaalAlt = body:match("^Vaal (.-) of (.+)$")
	if vaalBase and names[vaalBase .. " of " .. vaalAlt] then
		return names[vaalBase .. " of " .. vaalAlt] .. " ваал"
	end
	-- Подписи из Data/ModMap.lua: "Короткая подпись<много пробелов>описание обрезки<Название>"
	local first, rest = body:match("^(.-)%s%s%s%s%s%s%s%s+(.*)$")
	if first then
		local ruFirst = lookup(first)
		if ruFirst then
			for i = 1, #rest do
				local prev, cur = rest:sub(i - 1, i - 1), rest:sub(i, i)
				if i == 1 or (prev:match("%l") and (cur:match("%u") or rest:sub(i, i + 2) == "of ")) then
					local ruName = lookup(rest:sub(i))
					if ruName then
						return ruFirst .. " (" .. ruName .. ")"
					end
				end
			end
			return ruFirst
		end
	end
	-- ВЕРХНИЙ РЕГИСТР ("RARE", "COLD"): переводим как обычное слово и поднимаем регистр
	if #body >= 3 and body == body:upper() and body:match("^%u[%u%s]+$") then
		local ru = uiStrings[body:sub(1, 1) .. body:sub(2):lower()] or names[body:sub(1, 1) .. body:sub(2):lower()]
		if ru then
			return upperCyr(ru)
		end
	end
	-- Название предмета: "Имя, База" (имя редкого предмета - текст игры, переводим базу)
	-- и магический "Приставка База суффикс"
	local itemName, itemBase = body:match("^(.-), ([^,]+)$")
	if itemBase and data and data.itemBases and data.itemBases[itemBase] and names[itemBase] then
		return (uiStrings[itemName] or names[itemName] or namesFold[foldKey(itemName)] or itemName) .. ", " .. names[itemBase]
	end
	if data and data.itemBases and not s_find(body, "[%d%(%)%%:]") then
		local words = { }
		for word in body:gmatch("%S+") do
			t_insert(words, word)
		end
		for len = math.min(5, #words), 2, -1 do
			for first = 1, #words - len + 1 do
				local base = t_concat(words, " ", first, first + len - 1)
				if data.itemBases[base] and names[base] then
					local before = t_concat(words, " ", 1, first - 1)
					local after = t_concat(words, " ", first + len)
					local ruBefore = before == "" and "" or (names[before] and (names[before] .. " "))
					local ruAfter = after == "" and "" or (names[after] and (" " .. names[after]))
					if ruBefore and ruAfter then
						return ruBefore .. names[base] .. ruAfter
					end
				end
			end
		end
	end
	-- "Огонь, Холод": перечисления названий и тегов
	if s_find(body, ", ", 1, true) then
		local out = { }
		for part in (body .. ", "):gmatch("(.-), ") do
			local ru = lookup(part)
			if not ru then
				return nil
			end
			t_insert(out, ru)
		end
		return t_concat(out, ", ")
	end
end

-- Старый английский текст -> текущий текст клиента (для версий дерева 0_3/0_4, где текст ещё не был переименован)
local legacy = (function()
	local ok, data = pcall(LoadModule, "Russian/Legacy")
	return ok and type(data) == "table" and data or { }
end)()
-- Тексты Legacy.lua, которые применяются только если клиентского перевода нет (в клиенте 0.5 есть вариант с другим числом)
local legacyLate = { ["Gain # Life Flask Charge per #% Life spent"] = true }
local legacyRewrites = {
	{ "Global Defences", "Armour, Evasion and Energy Shield" },
	{ "Defences", "Armour, Evasion and Energy Shield" },
}

-- Перевод фрагмента без пробелов по краям и без цветовых кодов; nil, если не нашли
lookup = function(body)
	if body == "" or not body:match("%a") then
		return nil
	end
	local result
	-- Очки пассивных умений: клиентский шаблон не склоняет слово и ставит число в конец
	do
		local points = body:match("^Grants (%d+) Passive Skill Points?$")
		if points then
			local k = tonumber(points)
			local word = (k % 10 == 1 and k % 100 ~= 11) and "очко" or ((k % 10 >= 2 and k % 10 <= 4 and (k % 100 < 12 or k % 100 > 14)) and "очка" or "очков")
			return "Дарует " .. points .. " " .. word .. " пассивных умений"
		end
		local weapon = body:match("^(%d+) Passive Skill Points become Weapon Set Skill Points$")
		if weapon then
			return weapon .. " очков пассивных умений становятся очками умений для набора оружия"
		end
	end
	-- ==== content-handoff: "Название редкого, База" (подпись предмета в списках) ====
	do
		local name, base = body:match("^([%a'%-]+[%a'%- ]*), (.+)$")
		local ruName = name and rareName(name)
		local ruBase = ruName and lookup(base)
		if ruBase then
			return ruName .. ", " .. ruBase
		end
	end
	-- ==== end content-handoff ====
	-- Вручную переведённые тексты (Legacy.lua): строки, которых нет в клиенте
	do
		local key, tokens = normalizeNumbers((s_gsub(body, "  +", " ")))
		key = s_gsub(key, "[%+%-]#", "#")
		local template = not legacyLate[key] and legacy[key]
		if template then
			local index = 0
			return (s_gsub(template, "#", function()
				index = index + 1
				return tokens[index] or "#"
			end))
		end
	end
	-- "+298 Armour" (подпись изменения характеристики PoB): знак сохраняется, подпись - слово словаря
	do
		local signed, label = body:match("^([%+%-]%d[%d,%.]*%%?) (%a[%a ]*)$")
		local ruLabel = label and not statPrefer and (uiStrings[label] or names[label])
		if ruLabel then
			return signed .. " " .. ruLabel
		end
	end
	if statPrefer then
		-- Внутри подсказки узла/умения строка мода - это описание стата клиента, а не общий перевод слова
		result = translateStat(body)
		if result and not s_find(result, "[\208\209]") then
			result = nil
		end
	end
	result = result or uiStrings[body] or names[body] or namesFold[foldKey(body)]
	if not result then
		result = translateStat(body)
		if result and not s_find(result, "[\208\209]") then
			result = nil
		end
		result = result or translateStatNamed(body)
	end
	result = result or templateLookup(body)
	if not result then
		-- Вручную переведённые тексты старых версий дерева (Legacy.lua)
		local key, tokens = normalizeNumbers(body)
		key = s_gsub(key, "[%+%-]#", "#")
		local template = legacy[key]
		if template then
			local index = 0
			result = s_gsub(template, "#", function()
				index = index + 1
				return tokens[index] or "#"
			end)
		end
	end
	if not result then
		-- Тексты старых версий дерева, переименованные в клиенте 0.5 ("Defences" -> "Armour, Evasion and Energy Shield")
		for _, rewrite in ipairs(legacyRewrites) do
			if s_find(body, rewrite[1], 1, true) then
				local text = s_gsub(body, rewrite[1]:gsub("%p", "%%%0"), (rewrite[2]:gsub("%%", "%%%%")))
				local ru = text ~= body and lookup(text)
				if ru then
					result = ru
					break
				end
			end
		end
	end
	if not result then
		-- "Подпись: значение"
		local label, sep, value = body:match("^(.-)(:%s*)(.*)$")
		if label and label ~= "" and not s_find(value, "%s%s%s%s%s%s%s%s") then
			local trLabel = lookup(label)
			if trLabel then
				local trValue = value
				if value ~= "" then
					trValue = lookup(value)
					if not trValue and s_find(value, "\n", 1, true) then
						-- Список строк после подписи ("Usage Tips:\n- ...\n- ...")
						local out = { }
						for line in (value .. "\n"):gmatch("([^\n]*)\n") do
							local lead, rest = line:match("^(%s*)(.-)%s*$")
							out[#out + 1] = lead .. (lookup(rest) or rest)
						end
						trValue = t_concat(out, "\n")
					end
				end
				-- Значение с английскими словами, которое не нашлось, не склеиваем с переведённой подписью:
				-- иначе строка считается переведённой, и её английский хвост не получает шанса
				-- быть переведённым по частям (цветовые коды) или попасть в Missing.txt
				if trValue or not s_find(value, "%a%a") then
					result = trLabel .. sep .. (trValue or value)
				end
			end
		end
	end
	return result or translateComposite(body)
end

-- Перевод фрагмента без цветовых кодов; quiet - не записывать промахи в Missing.txt
local translateSegment
translateSegment = function(text, quiet)
	local lead, body, trail = text:match("^(%s*)(.-)(%s*)$")
	if body == "" or not body:match("%a") then
		return text, true
	end
	local result = lookup(body)
	if not result and s_find(body, "\n", 1, true) then
		-- Многострочный текст (подсказки, сообщения): каждая строка отдельно
		local lines, allOk = { }, true
		for line in (body .. "\n"):gmatch("([^\n]*)\n") do
			local ru, ok = translateSegment(line, quiet)
			t_insert(lines, ru)
			allOk = allOk and ok
		end
		return lead .. t_concat(lines, "\n") .. trail, allOk
	end
	if not result then
		if not quiet then
			noteMissing(body)
		end
		return text, false
	end
	return lead .. result .. trail, true
end

local cache = { }
local cacheSize = 0

-- Переводит строку целиком, сохраняя цветовые коды ^7 и ^xRRGGBB
local translate
local passThrough = os.getenv("POB_RU_EN") ~= nil -- Dev-only: английский оригинал для сравнения скриншотов
function russian.Translate(text)
	if passThrough or type(text) ~= "string" or text == "" then
		return text
	end
	local cached = cache[text]
	if cached then
		return cached
	end
	local original = text
	-- Метки направления текста (U+200E/U+200F) из клиентских строк: в шрифтах PoB таких глифов нет
	text = s_gsub(text, "\226\128[\142\143]", "")
	local result
	local head, tail = text:match("^(.-)(%s*%([^()]*[\208\209][^()]*%))$")
	if head and head ~= "" and not s_find(head, "[\208\209]") then
		-- Английская фраза с русской припиской в скобках
		result = translate(head) .. s_gsub(tail, "%(replacing ", "(заменяет ")
	elseif s_find(text, "[\208\209]") and s_find(text, "(replacing ", 1, true) then
		result = (s_gsub(text, "%(replacing ", "(заменяет "))
	elseif s_find(text, "[\208\209]") or not s_find(text, "%a") then
		-- Уже по-русски или без слов
		result = text
	else
		local parts = { }
		local segments = { }
		local allOk = true
		local pos = 1
		while true do
			local s, e = s_find(text, "%^x%x%x%x%x%x%x", pos)
			local s2, e2 = s_find(text, "%^%d", pos)
			if s2 and (not s or s2 < s) then
				s, e = s2, e2
			end
			if not s then
				break
			end
			local seg, ok = translateSegment(s_sub(text, pos, s - 1), true)
			t_insert(segments, s_sub(text, pos, s - 1))
			t_insert(parts, seg)
			allOk = allOk and ok
			t_insert(parts, s_sub(text, s, e))
			pos = e + 1
		end
		local seg, ok = translateSegment(s_sub(text, pos), true)
		t_insert(segments, s_sub(text, pos))
		t_insert(parts, seg)
		allOk = allOk and ok
		result = t_concat(parts)
		local lettered = 0
		for _, segment in ipairs(segments) do
			if s_find(segment, "%a%a%a") then
				lettered = lettered + 1
			end
		end
		if lettered >= 2 then
			-- "Herald of Ash's base ^xB97123Burning ^7damage": по сегментам получится мешанина
			local plain = s_gsub(s_gsub(text, "%^x%x%x%x%x%x%x", ""), "%^%d", "")
			local wholeResult, wholeOk = translateSegment(plain, true)
			if wholeOk then
				result = (text:match("^(%^x%x%x%x%x%x%x)") or text:match("^(%^%d)") or "") .. wholeResult
				allOk = true
			end
		end
		if not allOk then
			-- Цветовой код может разрезать фразу ("^x7070FFМана ^7spent Recently"): переводим
			-- строку без кодов и оставляем только код в начале
			local plain = s_gsub(s_gsub(text, "%^x%x%x%x%x%x%x", ""), "%^%d", "")
			local wholeResult, wholeOk = translateSegment(plain, true)
			if wholeOk and wholeResult ~= plain then
				result = (text:match("^(%^x%x%x%x%x%x%x)") or text:match("^(%^%d)") or "") .. wholeResult
			else
				for _, segment in ipairs(segments) do
					translateSegment(segment, false)
				end
			end
		end
	end
	if cacheSize > 50000 then
		cache = { }
		cacheSize = 0
	end
	cache[original] = result
	cacheSize = cacheSize + 1
	return result
end

translate = russian.Translate
russian.NormalizeNumbers = normalizeNumbers
russian.TranslateStat = translateStat
russian.Lookup = lookup
russian.FormatTemplate = formatTemplate

-- Включает контекст выбора вариантов мода ("passive", "gem" или nil - общий); кэш переводов у каждого
-- контекста свой. Возвращает прежний контекст.
local caches = { }
function russian.SetStatContext(kind)
	local previous = russian.statKind
	caches[previous or false] = cache
	russian.statKind = kind
	statPrefer = nil
	if kind then
		statPrefer = { }
		for name, index in pairs(statFileIndex) do
			if statContexts[kind](name) then
				statPrefer[index] = true
			end
		end
	end
	cache = caches[kind or false] or { }
	return previous
end

-- Вызывает fn(...) в контексте kind и возвращает прежний контекст на место даже при ошибке
function russian.WithStatContext(kind, fn, ...)
	local previous = russian.SetStatContext(kind)
	local results = { pcall(fn, ...) }
	russian.SetStatContext(previous)
	if not results[1] then
		error(results[2], 0)
	end
	return unpack(results, 2)
end

-- Название и цитата узла дерева по его id: переводятся по узлу, а не по английскому тексту
function russian.PassiveName(node)
	return node and node.iname and passiveNames[node.iname]
end

-- ============================================================ перехват вывода

-- Пока > 0, текст выводится как есть (например, содержимое полей ввода)
russian.suspend = 0

local drawString = DrawString
local drawStringWidth = DrawStringWidth
local drawStringCursorIndex = DrawStringCursorIndex

-- Если задано, текст шире этой ширины выводится меньшим шрифтом (подписи кнопок)
russian.fitWidth = nil
-- Dev-only: отчёт о кнопках с ужатым текстом (заполняется при POB_RU_SHOTS)
russian.fitReport = os.getenv("POB_RU_SHOTS") and { } or nil

-- Размеры, для которых в SimpleGraphic/Fonts есть атласы: любой другой размер движок масштабирует
-- (мыло и рваные интервалы между буквами), поэтому уменьшаем только до этих значений
local atlasHeights = { 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 32, 36, 40, 48, 56, 64 }

-- Самый крупный размер атласа не больше height, при котором текст влезает в maxWidth (минимум 10)
local function fitHeight(height, font, text, maxWidth)
	local fit = math.min(atlasHeights[1], height)
	for i = #atlasHeights, 1, -1 do
		local h = atlasHeights[i]
		if h <= height then
			fit = h
			if drawStringWidth(h, font, text) <= maxWidth then
				break
			end
		end
	end
	return fit
end

function DrawString(left, top, align, height, font, text)
	if russian.suspend == 0 then
		text = translate(text)
	end
	local fitWidth = russian.fitWidth
	if fitWidth and type(text) == "string" and drawStringWidth(height, font, text) > fitWidth then
		local fit = fitHeight(height, font, text, fitWidth)
		if russian.fitReport then
			russian.fitReport[text] = { height, fit, fitWidth, drawStringWidth(height, font, text) }
		end
		top = top + math.floor((height - fit) / 2)
		height = fit
	elseif align == "RIGHT_X" and type(text) == "string" then
		-- Подпись, выровненная по правому краю, не должна уходить за левый край экрана
		local width = drawStringWidth(height, font, text)
		if left - width < 0 then
			local fit = fitHeight(height, font, text, left)
			top = top + math.floor((height - fit) / 2)
			height = fit
		end
	end
	return drawString(left, top, align, height, font, text)
end

function DrawStringWidth(height, font, text)
	if russian.suspend == 0 then
		text = translate(text)
	end
	return drawStringWidth(height, font, text)
end

function DrawStringCursorIndex(height, font, text, cursorX, cursorY)
	if russian.suspend == 0 then
		text = translate(text)
	end
	return drawStringCursorIndex(height, font, text, cursorX, cursorY)
end

-- Переносим строки уже переведёнными, иначе разбиение по английскому тексту рвёт фразы
local wrapString = main.WrapString
function main:WrapString(str, height, width)
	return wrapString(self, translate(str), height, width)
end

-- Нижний регистр кириллицы (UTF-8)
local function lowerCyr(s)
	return (s_gsub(s_gsub(s, "\208([\144-\175])", function(b)
		local c = b:byte()
		if c <= 0x9F then
			return "\208" .. string.char(c + 32)
		end
		return "\209" .. string.char(c - 32)
	end), "\208\129", "\209\145"))
end

-- Поля ввода: подпись переводим, содержимое - нет. Исключение: названия камней и метка группы
-- показываются по-русски, пока поле не редактируется (внутри PoB значение остаётся английским)
LoadModule("Classes/EditControl")
local editClass = common.classes.EditControl
local editDraw = editClass.Draw
function editClass:Draw(...)
	local prompt, placeholder, buf = self.prompt, self.placeholder, self.buf
	self.prompt = prompt and translate(prompt)
	self.placeholder = placeholder and translate(placeholder)
	if buf and buf ~= "" and not self.hasFocus and (self.gems or prompt == "Label") then
		self.buf = translate(buf)
	end
	russian.suspend = russian.suspend + 1
	local ok, err = pcall(editDraw, self, ...)
	russian.suspend = russian.suspend - 1
	self.prompt, self.placeholder, self.buf = prompt, placeholder, buf
	if not ok then
		error(err, 0)
	end
end

-- Поиск камня по русскому названию: на время построения списка подставляем русские названия
-- Класс GemSelectControl тянет данные игры, поэтому подключаем его к первому кадру
function russian.PatchGemSelect()
	LoadModule("Classes/GemSelectControl")
	local gemSelectClass = common.classes.GemSelectControl
	local gemCtor = gemSelectClass.GemSelectControl
	rawset(gemSelectClass, "GemSelectControl", function(self, ...)
		local ret = gemCtor(self, ...)
		-- В поиске разрешаем кириллицу
		self.filter = "^ %a':\128-\255-"
		self.filterPattern = "[" .. self.filter .. "]"
		return ret
	end)
	local gemBuildList = gemSelectClass.BuildList
	function gemSelectClass:BuildList(buf)
		if not buf or not s_find(buf, "[\208\209]") then
			return gemBuildList(self, buf)
		end
		local saved = { }
		for _, gemData in pairs(self.gems) do
			if saved[gemData] == nil then
				saved[gemData] = gemData.name
				gemData.name = lowerCyr(translate(gemData.name))
			end
		end
		local ok, err = pcall(gemBuildList, self, lowerCyr(buf))
		for gemData, name in pairs(saved) do
			gemData.name = name
		end
		if not ok then
			error(err, 0)
		end
	end
end

-- Кнопки имеют фиксированную ширину: длинную русскую подпись ужимаем по ширине
LoadModule("Classes/ButtonControl")
local buttonClass = common.classes.ButtonControl
local buttonDraw = buttonClass.Draw
function buttonClass:Draw(...)
	local width = self:GetSize()
	local prevFit = russian.fitWidth
	russian.fitWidth = width - 4
	local ok, err = pcall(buttonDraw, self, ...)
	russian.fitWidth = prevFit
	if not ok then
		error(err, 0)
	end
end

-- ============================================================ пассивное дерево

-- Название и цитата узла берутся по id узла (одинаковые английские названия у разных узлов и у строк
-- интерфейса переводятся по-разному), моды переводятся в контексте описаний пассивных умений
LoadModule("Classes/PassiveTreeView")
local treeViewClass = common.classes.PassiveTreeView

local treeAddNodeName = treeViewClass.AddNodeName
function treeViewClass:AddNodeName(tooltip, node, build)
	local ru = russian.PassiveName(node)
	if not ru then
		return treeAddNodeName(self, tooltip, node, build)
	end
	local saved = node.dn
	node.dn = ru
	local ok, err = pcall(treeAddNodeName, self, tooltip, node, build)
	node.dn = saved
	if not ok then
		error(err, 0)
	end
end

local treeAddNodeTooltip = treeViewClass.AddNodeTooltip
function treeViewClass:AddNodeTooltip(tooltip, node, ...)
	local flavour = node.iname and passiveNames["flavour:" .. node.iname]
	local saved = node.flavourText
	if flavour and saved then
		node.flavourText = flavour
	end
	local previous = russian.SetStatContext("passive")
	local ok, err = pcall(treeAddNodeTooltip, self, tooltip, node, ...)
	russian.SetStatContext(previous)
	node.flavourText = saved
	if not ok then
		error(err, 0)
	end
end

-- Поиск по дереву на русском: поисковые слова в нижнем регистре, а название и строки узла на время
-- проверки подменяются русскими (внутри PoB они остаются английскими)
local treeMatchSearch = treeViewClass.DoesNodeMatchSearchParams
function treeViewClass:DoesNodeMatchSearchParams(build, node)
	local params = self.searchParams
	local cyrillic = false
	for _, word in ipairs(params or { }) do
		if s_find(word, "[\208\209]") then
			cyrillic = true
			break
		end
	end
	if not cyrillic then
		return treeMatchSearch(self, build, node)
	end
	local savedParams, savedName, savedStats = params, node.dn, node.sd
	local lowered = { }
	for index, word in ipairs(params) do
		lowered[index] = lowerCyr(word)
	end
	self.searchParams = lowered
	node.dn = lowerCyr(russian.PassiveName(node) or translate(savedName or ""))
	local stats = { }
	russian.WithStatContext("passive", function()
		for index, line in ipairs(savedStats or { }) do
			stats[index] = lowerCyr(translate(line))
		end
	end)
	node.sd = stats
	local ok, result = pcall(treeMatchSearch, self, build, node)
	self.searchParams, node.dn, node.sd = savedParams, savedName, savedStats
	if not ok then
		error(result, 0)
	end
	return result
end

-- ============================================================ непереведённые строки

function russian.SaveMissing()
	if not missingDirty then
		return
	end
	local list = { }
	for text in pairs(missing) do
		t_insert(list, text)
	end
	table.sort(list)
	local out = io.open("Russian/Missing.txt", "w")
	if out then
		out:write(t_concat(list, "\n"), "\n")
		out:close()
		missingDirty = false
	end
end

local launchExit = launch.OnExit
function launch:OnExit(...)
	russian.SaveMissing()
	return launchExit(self, ...)
end

local launchFrame = launch.OnFrame
local nextSave = 0
local firstFrame = true
function launch:OnFrame(...)
	if firstFrame then
		-- К первому кадру main:Init уже загрузил данные игры
		firstFrame = false
		local ok, err = pcall(russian.PatchGemSelect)
		if not ok then
			ConPrintf("Russian: поиск камней: %s", tostring(err))
		end
		if russian.SelfTestItems then
			local ok, err = pcall(russian.SelfTestItems)
			if not ok then
				ConPrintf("Russian: самопроверка предметов: %s", tostring(err))
			end
		end
	end
	if GetTime() >= nextSave then
		nextSave = GetTime() + 5000
		russian.SaveMissing()
	end
	return launchFrame(self, ...)
end

-- Самопроверка: если есть SelfTest/input.txt, переводим каждую строку и пишем пары в output.tsv
local selfTestInput = io.open("Russian/SelfTest/input.txt", "r")
if selfTestInput then
	local out = io.open("Russian/SelfTest/output.tsv", "w")
	for line in selfTestInput:lines() do
		out:write(line, "\t", translate(line), "\n")
	end
	out:close()
	selfTestInput:close()
end

-- Импорт предметов, скопированных в русском клиенте (модуль необязателен: в PoE2-форке может отсутствовать)
do
	local f = io.open("Russian/ItemImport.lua", "r") or io.open("../src/Russian/ItemImport.lua", "r")
	if f then
		f:close()
		local ok, err = pcall(LoadModule, "Russian/ItemImport", russian)
		if not ok then
			ConPrintf("Russian: импорт предметов: %s", tostring(err))
		end
	end
end

local function count(t)
	local n = 0
	for _ in pairs(t) do
		n = n + 1
	end
	return n
end
ConPrintf("Russian: интерфейс %d, названий %d, шаблонов статов %d", count(uiStrings), count(names), count(statDescriptions))

-- Dev-only: скриптовые скриншоты (POB_RU_SHOTS=<каталог>), см. Russian/Shots.lua
if os.getenv("POB_RU_SHOTS") then
	local ok, err = pcall(LoadModule, "Russian/Shots", russian, main)
	if not ok then
		ConPrintf("Russian: Shots: %s", tostring(err))
	end
end

return russian
