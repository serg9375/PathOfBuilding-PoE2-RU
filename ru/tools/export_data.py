"""Выгружает официальные русские тексты из клиента Path of Exile 2 в Lua-данные перевода.

Результат:
  src/Russian/Data/StatDescriptions.lua - английские шаблоны описаний статов и их
      русские варианты (с условиями выбора формы по значению);
  src/Russian/Data/Names.lua            - словарь "английская строка -> русская"
      из локализованных игровых таблиц (скиллы, предметы, пассивки, строки клиента).

Файлы достаёт ru/tools/extract_poe2.mjs (npm pathofexile-dat); путь к клиенту - ru/local.json.
Запуск: python ru/tools/export_ggpk.py [путь к клиенту PoE]
"""

import json
import re
import struct
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "ru" / "cache"
DATA = CACHE / "data"
BAL = DATA / "balance"
STATDIR = DATA / "statdescriptions"
OUT_DIR = ROOT / "src" / "Russian" / "Data"
DEFAULT_CLIENT = r"C:\SteamLibrary\steamapps\common\Path of Exile 2"
REPORT = CACHE / "report.txt"


def client_path():
	"""Путь к клиенту: аргумент командной строки > ru/local.json > значение по умолчанию."""
	if len(sys.argv) > 1:
		return sys.argv[1]
	local = ROOT / "ru" / "local.json"
	if local.exists():
		return json.loads(local.read_text(encoding="utf-8-sig")).get("client", DEFAULT_CLIENT)
	return DEFAULT_CLIENT

# ---------------------------------------------------------------- извлечение файлов


def extract(client):
	"""Файлы достаёт ru/tools/extract_poe2.mjs (npm pathofexile-dat, MIT): таблицы
	data/balance[/russian]/*.datc64, описания статов data/statdescriptions/**/*.csd и схема таблиц."""
	tools = Path(__file__).parent
	if not (tools / "node_modules").exists():
		subprocess.run(["npm", "install"], cwd=tools, check=True, shell=True)
	subprocess.run(["node", "extract_poe2.mjs", client, str(CACHE)], cwd=tools, check=True)

# ---------------------------------------------------------------- dat64

# Размеры типов схемы dat-schema (poe-tool-dev/dat-schema), столбцы идут подряд без выравнивания
TYPE_SIZE = {"bool": 1, "u8": 1, "i8": 1, "u16": 2, "i16": 2, "i32": 4, "u32": 4, "f32": 4, "enumrow": 4,
	"i64": 8, "u64": 8, "f64": 8, "string": 8, "row": 8, "foreignrow": 16}


def load_schema():
	"""schema.json -> {таблица в нижнем регистре: [(имя, тип, список, интервал)]} для PoE2."""
	data = json.loads((CACHE / "schema.json").read_text(encoding="utf-8"))
	schema = {}
	for t in data["tables"]:
		if t["validFor"] & 2:
			schema[t["name"].lower()] = [(c["name"] or "", c["type"], bool(c["array"]), bool(c["interval"])) for c in t["columns"]]
	return schema


def col_size(t, lst, interval):
	return 16 if lst else TYPE_SIZE[t] * (2 if interval else 1)


def dat_info(path):
	raw = path.read_bytes()
	rows = struct.unpack_from("<I", raw)[0]
	dataOff = raw.find(b"\xBB" * 8, 4)
	rowSize = (dataOff - 4) // rows if rows else 0
	return raw, rows, dataOff, rowSize


def read_dat(path, cols):
	"""Возвращает {имя столбца: [значения]} для строковых столбцов (в т.ч. списков строк).
	None, если размер строки не совпал со схемой (такую таблицу нельзя читать молча)."""
	raw, rows, dataOff, rowSize = dat_info(path)
	if rows == 0 or dataOff < 0:
		return None
	if sum(col_size(t, lst, iv) for _, t, lst, iv in cols) != rowSize:
		return None

	def string_at(off):
		# UTF-16LE с терминатором из четырёх нулевых байт
		start = end = dataOff + off
		while end < len(raw) and raw[end:end + 4] != b"\x00\x00\x00\x00":
			end += 2
		return raw[start:end].decode("utf-16-le", errors="replace")

	out = {}
	offset = 0
	for idx, (name, t, lst, iv) in enumerate(cols):
		size = col_size(t, lst, iv)
		if t == "string" and not iv:
			key = name or f"#{idx + 1}"
			vals = []
			for r in range(rows):
				base = 4 + r * rowSize + offset
				if lst:
					count, off = struct.unpack_from("<QQ", raw, base)
					vals.append(tuple(string_at(struct.unpack_from("<Q", raw, dataOff + off + i * 8)[0]) for i in range(count)) if count < 1000 else ())
				else:
					vals.append(string_at(struct.unpack_from("<Q", raw, base)[0]))
			out[key] = vals
		offset += size
	return out


# При расхождении перевода одной английской строки побеждает таблица с меньшим номером.
# Слова-аффиксы (words) согласуются по роду и для общих терминов не годятся.
TABLE_PRIORITY = {"clientstrings": 0, "activeskills": 1, "baseitemtypes": 1, "passiveskills": 2,
	"stats": 3, "mods": 8, "words": 9}


def split_paragraph(en, ru):
	"""Многострочный английский текст -> пары (строка, русская строка). Если строк по-русски
	столько же, берутся как есть, иначе русский текст режется по словам пропорционально длине
	английских строк."""
	enLines = en.split("\n")
	if len(enLines) < 2 or "{" in ru:
		return []
	ruLines = ru.split("\n")
	if len(ruLines) != len(enLines):
		words = " ".join(ruLines).split()
		total = sum(len(l) for l in enLines)
		ruLines, pos = [], 0
		for k, line in enumerate(enLines):
			if k == len(enLines) - 1:
				ruLines.append(" ".join(words[pos:]))
				break
			target = round(len(" ".join(words)) * len(line) / total)
			end = pos
			while end < len(words) - (len(enLines) - k - 1) and len(" ".join(words[pos:end + 1])) < target:
				end += 1
			end = max(end, pos + 1)
			ruLines.append(" ".join(words[pos:end]))
			pos = end
	return [(e.strip(), r.strip()) for e, r in zip(enLines, ruLines)
		if len(e.strip()) >= 12 and " " in e.strip() and r.strip()]


# Реплики и озвучка NPC/персонажей и магазинные косметические названия PoB не показывает
# (десятки тысяч строк, раздувают словарь).
EXCLUDE_TABLES = {"npctextaudio", "charactertextaudio", "npctalkdialoguetextaudio", "npctalk", "mtxtypes"}
CYR = re.compile("[А-Яа-яЁё]")
# Статистика по таблицам для отчёта: {таблица: {...}}
TABLE_STATS = {}


def stat_like(text, statKeys):
	"""Строка похожа на мод: с числами и её шаблон есть среди описаний статов. Такие строки в словарь
	названий не берём: их переводит шаблон описания (по стату и контексту), а пара "английская мод-строка
	-> русская" из случайной таблицы (абзац с подписью, цитата) даёт чужую формулировку."""
	return bool(statKeys) and re.search(r"\d", text) is not None and normalize_template(text)[0].lower() in statKeys


def build_names(ruTables, schema, statKeys=()):
	"""Возвращает (английский -> русский, русский -> английский)."""
	pairs = defaultdict(lambda: defaultdict(Counter))
	reverse = defaultdict(lambda: defaultdict(Counter))
	for table in ruTables:
		cols = schema.get(table)
		if table in EXCLUDE_TABLES:
			continue
		st = TABLE_STATS[table] = {"rows": 0, "strings": 0, "cyr": 0, "pairs": 0, "status": "ok", "samples": []}
		if not cols:
			st["status"] = "NO SCHEMA"
			continue
		enPath, ruPath = BAL / f"{table}.datc64", BAL / "russian" / f"{table}.datc64"
		rawEn, rowsEn, _, _ = dat_info(enPath)
		_, rowsRu, _, _ = dat_info(ruPath)
		st["rows"] = rowsRu
		if rowsRu == 0:
			st["status"] = "empty"
			continue
		if rowsEn != rowsRu:
			st["status"] = f"ROW COUNT MISMATCH en={rowsEn} ru={rowsRu}"
			continue
		en = read_dat(enPath, cols)
		ru = read_dat(ruPath, cols)
		if en is None or ru is None:
			st["status"] = "ROW SIZE MISMATCH (schema)"
			continue
		for col, enVals in en.items():
			if col.lower() in ("id", "hash") or col.endswith("Id"):
				continue
			for e, r in zip(enVals, ru[col]):
				for ev, rv in (zip(e, r) if isinstance(e, tuple) else [(e, r)]):
					if not rv:
						continue
					st["strings"] += 1
					if CYR.search(rv):
						st["cyr"] += 1
					if "<if:" in rv and table != "mods":
						# Прилагательные для имён редких предметов, согласуемые по роду
						continue
					ev, rv = clean_markup(ev).strip(), clean_markup(rv).strip()
					if ev and rv and ev != rv and CYR.search(rv) and "Metadata/" not in ev:
						if "\n" not in ev and stat_like(ev, statKeys):
							continue
						pairs[ev][TABLE_PRIORITY.get(table, 5)][rv] += 1
						reverse[rv][TABLE_PRIORITY.get(table, 5)][ev] += 1
						st["pairs"] += 1
						if len(st["samples"]) < 5:
							st["samples"].append((ev, rv))
						# PoB выводит многострочные тексты (цитаты, описания) построчно
						for enLine, ruLine in split_paragraph(ev, rv):
							if not stat_like(enLine, statKeys):
								pairs[enLine][7][ruLine] += 1
	pick = lambda byPrio: byPrio[min(byPrio)].most_common(1)[0][0]
	return {e: pick(p) for e, p in pairs.items()}, {r: pick(p) for r, p in reverse.items()}

# ---------------------------------------------------------------- описания статов


def _link(m):
	"""[Ключ|Текст], [Ключ|Вариант|Текст], [Ключ||Текст]: показывается последний непустой текст; у [Ключ|] без
	текста русской формы нет, ссылка снимается вместе с ключом."""
	parts = m.group(1).split("|")
	if len(parts) == 1:
		return parts[0]
	shown = [p for p in parts[1:] if p]
	return shown[-1] if shown else ""


def escape_ggg(text):
	"""Как escapeGGGString в Modules/Common.lua: снимает разметку ссылок GGG."""
	text = re.sub(r"<[^>]+>\{([^}]+)\}", r"\1", text)
	text = re.sub(r"\[([^\[\]]*)\]", _link, text)
	# опечатки в разметке клиента: "[Melee|ближнем бою" без закрывающей скобки и "Stun|оглушаете]" без открывающей
	text = re.sub(r"\[\w+\|", "", text)
	text = re.sub(r"\b[A-Za-z]\w*\|([^\s\]|]+)\]", r"\1", text)
	# опечатка клиента (glacial_bolt.csd): "Длительность стены {0} - 1 секунд(-ы)" вместо "стены - {0} секунд(-ы)"
	text = re.sub(r"(Длительность стены) (\{0\}) - 1 ", r"\1 - \2 ", text)
	text = text.replace("пунического барьера", "рунического барьера")  # опечатка клиента (Runic Ward)
	# в шаблонах клиента иногда нет пробела между русским словом и подстановкой: "в размере{0}%", "до{1}"
	text = re.sub(r"([а-яёА-ЯЁ])(\{\d*(?::[^}]*)?\})", r"\1 \2", text)
	return re.sub(r"  +", " ", text)


def clean_markup(text):
	"""Снимает разметку GGG и оставляет первый вариант из согласования по роду/числу
	("<if:MS>{Отравляющий}<elif:FS>{Отравляющая}..." -> "Отравляющий")."""
	text = re.sub(r"<if:\w+>\{([^{}]*)\}(?:<elif:\w+>\{[^{}]*\})*(?:<else>\{[^{}]*\})?", r"\1", text)
	# Метки направления текста U+200E/U+200F: в растровых шрифтах PoB таких глифов нет
	text = text.replace(chr(0x200E), "").replace(chr(0x200F), "")
	return escape_ggg(text)


LINE_RE = re.compile(r'^\s*([\d\-#| !]+?)\s*([A-Za-z_]\w*)?\s*"(.*)"\s*(.*)$')


def parse_limit(tok):
	if tok == "1|99#":  # Опечатка в описаниях свойств PoE 3.30
		tok = "1|99"
	if tok == "#":
		return ["#", "#"]
	if re.fullmatch(r"-?\d+", tok):
		return [int(tok), int(tok)]
	if m := re.fullmatch(r"!(-?\d+)", tok):
		return ["!", int(m.group(1))]
	a, b = tok.split("|")
	return [int(a) if a != "#" else "#", int(b) if b != "#" else "#"]


def parse_stat_files(statFiles):
	"""Список описаний: {stats, en: [строки], ru: [строки]}; строка = (лимиты, текст)."""
	descs = []
	seen = set()

	def parse(name):
		if name in seen:
			return
		seen.add(name)
		text = (STATDIR / name).read_bytes().decode("utf-16-le").lstrip("\ufeff")
		cur, lang = None, None
		for line in text.splitlines():
			if m := re.match(r'^include "(?:Metadata|Data)/StatDescriptions/(.+)"', line, re.I):
				parse(m.group(1).lower())
				continue
			s = line.strip()
			if s.startswith("no_description") or not s:
				continue
			if s == "description" or s.startswith("description ") or s == "handed_description":
				cur, lang = {"stats": None, "en": [], "ru": [], "file": name}, "en"
				descs.append(cur)
				continue
			if cur is None:
				continue
			if cur["stats"] is None:
				if m := re.match(r"^\d+\s+(.+)$", s):
					cur["stats"] = m.group(1).split()
				continue
			if m := re.match(r'^lang "(.+)"', s):
				lang = "ru" if m.group(1) == "Russian" else None
				continue
			if lang is None or "table_only" in s:
				continue
			if m := LINE_RE.match(s):
				limits = [parse_limit(t) for t in m.group(1).split()]
				# Перенос строки в файлах клиента записан как два символа "\" и "n"
				cur[lang].append((limits, escape_ggg(m.group(3)).replace("\\n", "\n"), m.group(4)))

	for name in sorted(statFiles):
		parse(name)
	return [d for d in descs if d["stats"] and d["en"] and d["ru"]]


PLACEHOLDER_RE = re.compile(r"\{(\d*)(?::([^}]*))?\}")
NUMBER_RE = re.compile(r"[+\-]?\d+(?:\.\d+)?")


def normalize_template(text):
	"""Шаблон -> (ключ, слоты): слот = индекс стата или None для литерального числа."""
	key, slots, _ = normalize_template_lits(text)
	return key, slots


def normalize_template_lits(text):
	"""Как normalize_template, но третьим значением отдаёт литералы: {номер слота: число из текста}.
	Литерал входит в ключ как "#", поэтому строки "per 10 Dexterity" и "per 25 Dexterity" в словаре
	лежат под одним ключом и различаются только литералом."""
	slots, out, pos, auto, lits = [], [], 0, 0, {}
	for m in re.finditer(r"\{(\d*)(?::([^}]*))?\}|[+\-]?\d+(?:\.\d+)?", text):
		out.append(text[pos:m.start()])
		if m.group(0).startswith("{"):
			if m.group(1):
				slots.append(int(m.group(1)))
			else:
				slots.append(auto)
				auto += 1
		else:
			slots.append(None)
			lits[len(slots)] = m.group(0).lstrip("+")
		out.append("#")
		pos = m.end()
	out.append(text[pos:])
	key = re.sub(r"[+\-]#", "#", "".join(out))
	return key, slots, lits


def lua_str(s):
	return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'


def lua_limits(limits):
	return "{" + ",".join("{" + ",".join(lua_str(v) if isinstance(v, str) else str(v) for v in l) + "}" for l in limits) + "}"


def split_lines(ruText, enParts, partSets):
	"""Делит русский вариант на столько же строк, сколько в английском: PoB выводит строки
	многострочного мода отдельно. Если число строк разное, а в английском их две, русская
	строка режется по пробелу так, чтобы {n} каждой половины были в её английской строке.
	Если резать нельзя, вся фраза идёт в первую строку, остальные не переводятся (None)."""
	n = len(enParts)
	if ruText.count("\n") == n - 1:
		return ruText.split("\n")
	whole = [ruText] + [None] * (n - 1)
	if "\n" in ruText or n != 2 or len(enParts[1].split()) < 3:
		return whole
	if re.search(r"\{(?::[^}]*)?\}", ruText):  # безымянные {} - нумерацию не знаем
		return whole
	phs = lambda t: {int(m) for m in re.findall(r"\{(\d+)(?::[^}]*)?\}", t)}
	target = len(enParts[0]) / (len(enParts[0]) + len(enParts[1]))
	best = None
	for m in re.finditer(" ", ruText):
		a, b = ruText[:m.start()], ruText[m.end():]
		if phs(a) <= partSets[0] and phs(b) <= partSets[1]:
			score = abs(len(a) / len(ruText) - target)
			if best is None or score < best[0]:
				best = (score, [a, b])
	return best[1] if best else whole


# Во сколько раз "сырое" значение стата больше показанного после обработчика строки описания
# ("milliseconds_to_seconds 1": 1000 мс показываются как 1). Отрицательный множитель - negate.
HANDLER_FACTORS = {
	"negate": -1, "divide_by_one_hundred": 100, "divide_by_one_hundred_2dp": 100,
	"divide_by_one_hundred_2dp_if_required": 100, "divide_by_ten_0dp": 10, "divide_by_ten_1dp": 10,
	"divide_by_ten_1dp_if_required": 10, "divide_by_ten": 10, "divide_by_two_0dp": 2, "divide_by_three": 3,
	"divide_by_four": 4, "divide_by_five": 5, "divide_by_six": 6, "divide_by_twelve": 12,
	"divide_by_fifteen_0dp": 15, "divide_by_one_thousand": 1000, "per_minute_to_per_second": 60,
	"per_minute_to_per_second_0dp": 60, "per_minute_to_per_second_1dp": 60, "per_minute_to_per_second_2dp": 60,
	"per_minute_to_per_second_2dp_if_required": 60, "milliseconds_to_seconds": 1000,
	"milliseconds_to_seconds_0dp": 1000, "milliseconds_to_seconds_1dp": 1000, "milliseconds_to_seconds_2dp": 1000,
	"milliseconds_to_seconds_2dp_if_required": 1000, "deciseconds_to_seconds": 10, "double": 0.5,
	"times_twenty": 0.05, "permyriad_to_percent": 100,
}


def handler_factors(tail):
	"""Хвост строки описания ("negate 1 milliseconds_to_seconds 2") -> {индекс стата с 0: множитель}."""
	toks, out, i = tail.split(), {}, 0
	while i + 1 < len(toks):
		h, arg = toks[i], toks[i + 1]
		i += 2
		if not re.fullmatch(r"\d+", arg):
			continue
		f = HANDLER_FACTORS.get(h)
		if f is not None:
			out[int(arg) - 1] = out.get(int(arg) - 1, 1) * f
	return out


def negated(tail):
	"""Индексы статов, к которым русская строка применяет negate (показывает модуль отрицательного значения)."""
	return tuple(sorted(i for i, f in handler_factors(tail).items() if f < 0))


BULLET = re.compile(r"^\s*[•·]\s*")


def split_for_pob(ruText, en):
	"""Русский вариант -> список строк по числу строк английского (None - строки нет). PoB рисует
	строки многострочного мода отдельно и без маркеров списка "•", поэтому маркеры здесь снимаются.
	Если число строк разное, а маркерных строк поровну, "шапка" (строки до первого маркера)
	режется по словам так же, как в split_lines."""
	enRaw, ruRaw = en.split("\n"), ruText.split("\n")
	enParts = [BULLET.sub("", p).strip() for p in enRaw]
	partSets = [set(x for x in normalize_template(part)[1] if x is not None) for part in enParts]
	if len(ruRaw) == len(enRaw):
		return [BULLET.sub("", p).strip() for p in ruRaw]
	bulEn = [i for i, p in enumerate(enRaw) if BULLET.match(p)]
	bulRu = [i for i, p in enumerate(ruRaw) if BULLET.match(p)]
	if bulEn and len(bulEn) == len(bulRu) and bulEn[0] == len(enRaw) - len(bulEn) and bulRu[0] == len(ruRaw) - len(bulRu):
		headEn, headRu = enParts[:bulEn[0]], ruRaw[:bulRu[0]]
		bullets = [BULLET.sub("", p).strip() for p in ruRaw[bulRu[0]:]]
		if len(headRu) == 1 and len(headEn) == 2:
			head = split_lines(headRu[0].strip(), headEn, partSets[:2])
		elif len(headRu) == len(headEn):
			head = [p.strip() for p in headRu]
		else:
			head = [" ".join(p.strip() for p in headRu)] + [None] * (len(headEn) - 1)
		return head + bullets
	return split_lines(ruText, enParts, partSets)


def write_stat_descriptions(descs):
	"""Пишет StatDescriptions.lua: ключ - английский шаблон с "#" вместо чисел; значение - варианты
	{i, n, l, s, v, h, f, r}: i/n - номер/число английских строк описания, l - лимиты, s - слоты
	(индекс стата или false для литерала), v - {слот: литерал}, h - {индекс стата: множитель "сырого"
	значения к показанному}, f - номера файлов описаний, где
	вариант встречается (файл passive_skill_* важнее общего stat_descriptions для узлов дерева),
	r - русские строки с лимитами. Один и тот же английский текст в разных файлах (и для разных
	статов) имеет разные русские варианты, выбор между ними делает Russian/Init.lua."""
	entries = {}
	files = {}

	def add(key, ident, slots, lits, fileName, factors):
		slot = entries.setdefault(key, {}).setdefault(ident, [slots, lits, set(), factors])
		slot[2].add(files.setdefault(fileName, len(files) + 1))

	for d in descs:
		for i, (limits, en, tail) in enumerate(d["en"]):
			key, slots, lits = normalize_template_lits(en)
			factors = handler_factors(tail)
			if "#" not in key and not key.strip():
				continue
			ru = tuple((tuple(map(tuple, l)), t, negated(tail)) for l, t, tail in d["ru"])
			lim = tuple(map(tuple, limits))
			add(key, (i, len(d["en"]), lim, ru), slots, lits, d["file"], factors)
			# PoB выводит многострочный мод построчно (и без маркеров "•")
			enParts = en.split("\n")
			if len(enParts) > 1:
				pieces = [split_for_pob(t, en) for _, t, _ in ru]
				for j, part in enumerate(enParts):
					partKey, partSlots, partLits = normalize_template_lits(BULLET.sub("", part).strip())
					# Часть, в русском тексте которой есть {n} чужих строк (фразу не удалось разрезать), не пишем:
					# иначе в подсказке остался бы сырой "{0}"
					own = {s for s in partSlots if s is not None}
					ph = lambda t: {int(m) for m in re.findall(r"\{(\d+)(?::[^}]*)?\}", t)} <= own
					# строки, не подходящие части, отбрасываем; если не подходит первая, часть не пишем
					okPieces = [(l, p[j], ng) for (l, _, ng), p in zip(ru, pieces) if p[j] is not None and ph(p[j])]
					if partKey.strip() and okPieces and (okPieces[0][0], okPieces[0][1]) == (ru[0][0], pieces[0][j]):
						add(partKey, (i, len(d["en"]), lim, tuple(okPieces)), partSlots, partLits, d["file"], factors)
	items = []
	for key in sorted(entries):
		variants = []
		for (i, nEn, limits, ru), (slots, lits, fset, factors) in entries[key].items():
			ruLines = ",".join("{l=" + lua_limits(l) + ",t=" + lua_str(t) + (",n={" + ",".join(map(str, ng)) + "}" if ng else "") + "}" for l, t, ng in ru)
			slotStr = ",".join("false" if s is None else str(s) for s in slots)
			litStr = ("v={" + ",".join(f"[{k}]={lua_str(v)}" for k, v in sorted(lits.items())) + "},") if lits else ""
			fileStr = ",".join(str(x) for x in sorted(fset))
			facStr = ("h={" + ",".join(f"[{k}]={v}" for k, v in sorted(factors.items())) + "},") if factors else ""
			variants.append(f"{{i={i + 1},n={nEn},l={lua_limits(limits)},s={{{slotStr}}},{litStr}{facStr}f={{{fileStr}}},r={{{ruLines}}}}}")
		items.append((key, "{" + ",".join(variants) + "}"))
	# служебный ключ: номер файла -> имя (метки в начале не встречаются в английских строках)
	items.append(("\x01files", "{" + ",".join(f"{lua_str(n)}" for n, _ in sorted(files.items(), key=lambda kv: kv[1])) + "}"))
	write_lua_map(OUT_DIR / "StatDescriptions.lua", items)
	return {key.lower() for key in entries}


def limit_range(limit):
	"""Лимит -> (мин, макс) с бесконечностями; "!" трактуется как весь диапазон."""
	if limit[0] == "!":
		return float("-inf"), float("inf")
	lo = float("-inf") if limit[0] == "#" else limit[0]
	hi = float("inf") if limit[1] == "#" else limit[1]
	return lo, hi


def covers(outer, inner):
	"""Каждый диапазон outer содержит соответствующий диапазон inner."""
	if len(outer) != len(inner):
		return False
	for o, i in zip(outer, inner):
		(olo, ohi), (ilo, ihi) = limit_range(o), limit_range(i)
		if not (olo <= ilo and ihi <= ohi):
			return False
	return True


def write_stat_reverse(descs):
	"""Русский шаблон мода -> английский: для импорта предметов из русского клиента."""
	entries = {}

	def add(ruText, enText):
		key, slots = normalize_template(ruText)
		if key.strip():
			entries.setdefault(re.sub(r"[+\-]#", "#", key), {})[enText] = slots

	for d in descs:
		en, ru = d["en"], d["ru"]
		for k, (rl, rt, _) in enumerate(ru):
			match = next((e for e in en if e[0] == rl), None)
			if match is None and len(en) == len(ru):
				match = en[k]
			if match is None:
				match = next((e for e in en if covers(e[0], rl)), None)
			if match is None:
				continue
			et = match[1]
			add(rt, et)
			# Многострочные моды предмет в буфере обмена тоже несёт построчно
			enParts, ruParts = et.split("\n"), rt.split("\n")
			if len(enParts) > 1 and len(enParts) == len(ruParts):
				for ep, rp in zip(enParts, ruParts):
					add(rp, ep)
	items = []
	for key in sorted(entries):
		variants = ",".join("{e=" + lua_str(e) + ",s={" + ",".join("false" if s is None else str(s) for s in slots) + "}}"
			for e, slots in entries[key].items())
		items.append((key, "{" + variants + "}"))
	write_lua_map(OUT_DIR / "StatReverse.lua", items)
	return len(entries)


def write_passives(schema):
	"""Passives.lua: названия и цитаты пассивных узлов по строковому id узла (stringId дерева).
	Название узла зависит от узла: "Attack Damage" - это и строка интерфейса ("Урон от атаки"), и
	несколько десятков узлов ("Урон от атак"), поэтому перевод по английскому тексту не годится."""
	cols = schema["passiveskills"]
	en = read_dat(BAL / "passiveskills.datc64", cols)
	ru = read_dat(BAL / "russian" / "passiveskills.datc64", cols)
	if en is None or ru is None:
		raise ValueError("passiveskills: не удалось прочитать таблицу")
	items = []
	for row, sid in enumerate(en["Id"]):
		if not sid:
			continue
		name = clean_markup(ru["Name"][row]).strip()
		if CYR.search(name):
			items.append((sid, lua_str(name)))
		flavour = clean_markup(ru["FlavourText"][row]).strip()
		if CYR.search(flavour):
			items.append(("flavour:" + sid, lua_str(flavour)))
	write_lua_map(OUT_DIR / "Passives.lua", items)
	return len(items)


def write_names(names, reverse):
	write_lua_map(OUT_DIR / "Names.lua", [(e, lua_str(names[e])) for e in sorted(names)])
	write_lua_map(OUT_DIR / "NamesReverse.lua", [(r, lua_str(reverse[r])) for r in sorted(reverse)])


def write_words():
	"""Слова для названий редких предметов (Words.dat): "Grim Crest" = прилагательное из списка 1/3 + существительное
	из списка 2 (с пробелом в начале). По-русски прилагательное согласуется с родом существительного
	("Зловещий герб"), поэтому пишется таблица форм и таблица существительных с родом."""
	sys.path.insert(0, str(Path(__file__).parent))
	import datlib
	en, ru = datlib.Table("words"), datlib.Table("words", "ru")
	adj, noun = {}, {}
	for i in range(en.rows):
		key, wordlist = en.get(i, "Text"), en.get(i, "Wordlist")
		text = ru.get(i, "Text2")
		if wordlist in (1, 3) and "<if:" in text:
			forms = dict(re.findall(r"<(?:el)?if:(\w+)>\{([^}]*)\}", text))
			if forms and key.strip() and key.strip() not in adj:
				adj[key.strip()] = forms
		elif wordlist == 2 and key.startswith(" ") and text and "<" not in text:
			noun.setdefault(key.strip(), (text, ru.get(i, "Inflection") or "MS"))
	out = ["-- Сгенерировано ru/tools/export_data.py из words.datc64, не редактировать вручную",
		"return {", "\tadj = {"]
	for key in sorted(adj):
		out.append(f"\t\t[{lua_str(key)}] = {{ " + ", ".join(f"{g} = {lua_str(v)}" for g, v in sorted(adj[key].items())) + " },")
	out += ["\t}, noun = {"]
	for key in sorted(noun):
		out.append(f"\t\t[{lua_str(key)}] = {{ {lua_str(noun[key][0])}, {lua_str(noun[key][1])} }},")
	out += ["\t},", "}"]
	(OUT_DIR / "Words.lua").write_text("\n".join(out) + "\n", encoding="utf-8")
	return len(adj), len(noun)


def write_lua_map(path, items):
	"""Пишет пары (ключ, Lua-значение) как PoB пишет Data/ModCache.lua: присваивания
	пачками по 1000 в отдельных функциях, иначе LuaJIT упирается в лимит констант."""
	out = ["-- Сгенерировано ru/tools/export_ggpk.py из файлов клиента, не редактировать вручную",
		"local t = {}", "(function()"]
	for n, (key, value) in enumerate(items, 1):
		out.append(f"t[{lua_str(key)}]={value}")
		if n % 1000 == 0:
			out.append("end)();(function()")
	out += ["end)()", "return t"]
	path.write_text("\n".join(out) + "\n", encoding="utf-8")


def write_report():
	lines = ["table\trows\tstrings\tcyrillic\tpairs\tstatus"]
	for t in sorted(TABLE_STATS):
		s = TABLE_STATS[t]
		pct = f"{100 * s['cyr'] / s['strings']:.0f}%" if s["strings"] else "-"
		lines.append(f"{t}\t{s['rows']}\t{s['strings']}\t{pct}\t{s['pairs']}\t{s['status']}")
		for e, r in s["samples"]:
			lines.append(f"\t\t{e[:60]!r} -> {r[:60]!r}")
	REPORT.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main():
	if "--no-extract" not in sys.argv:
		extract(client_path())
	OUT_DIR.mkdir(parents=True, exist_ok=True)
	ruTables = sorted(p.stem for p in (BAL / "russian").glob("*.datc64"))
	statFiles = sorted(p.relative_to(STATDIR).as_posix() for p in STATDIR.rglob("*.csd")
		if p.stem != "skillpopup_stat_filters")
	descs = parse_stat_files(statFiles)
	if not descs:
		raise ValueError("Нет русских описаний свойств")
	statKeys = write_stat_descriptions(descs)
	print(f"Файлов описаний: {len(statFiles)}, описаний статов с русским текстом: {len(descs)}, шаблонов: {len(statKeys)}")
	print(f"Обратных шаблонов статов: {write_stat_reverse(descs)}")
	names, reverse = build_names(ruTables, load_schema(), statKeys)
	write_names(names, reverse)
	print(f"Пассивных узлов (названия и цитаты): {write_passives(load_schema())}")
	print("Слова для названий редких предметов (прилагательных, существительных): %d, %d" % write_words())
	write_report()
	bad = [t for t, s in TABLE_STATS.items() if s["status"] not in ("ok", "empty")]
	print(f"Названий: {len(names)}, обратных: {len(reverse)}; таблиц: {len(ruTables)}, проблемных: {bad}")


if __name__ == "__main__":
	main()
