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


def build_names(ruTables, schema):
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
						pairs[ev][TABLE_PRIORITY.get(table, 5)][rv] += 1
						reverse[rv][TABLE_PRIORITY.get(table, 5)][ev] += 1
						st["pairs"] += 1
						if len(st["samples"]) < 5:
							st["samples"].append((ev, rv))
						# PoB выводит многострочные тексты (цитаты, описания) построчно
						for enLine, ruLine in split_paragraph(ev, rv):
							pairs[enLine][7][ruLine] += 1
	pick = lambda byPrio: byPrio[min(byPrio)].most_common(1)[0][0]
	return {e: pick(p) for e, p in pairs.items()}, {r: pick(p) for r, p in reverse.items()}

# ---------------------------------------------------------------- описания статов


def escape_ggg(text):
	"""Как escapeGGGString в Modules/Common.lua: снимает разметку ссылок GGG."""
	text = re.sub(r"<[^>]+>\{([^}]+)\}", r"\1", text)
	text = re.sub(r"\[([^|\]]+)\]", r"\1", text)
	return re.sub(r"\[[^|\]]+\|([^|\]]+)\]", r"\1", text)


def clean_markup(text):
	"""Снимает разметку GGG и оставляет первый вариант из согласования по роду/числу
	("<if:MS>{Отравляющий}<elif:FS>{Отравляющая}..." -> "Отравляющий")."""
	text = re.sub(r"<if:\w+>\{([^{}]*)\}(?:<elif:\w+>\{[^{}]*\})*(?:<else>\{[^{}]*\})?", r"\1", text)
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
				cur, lang = {"stats": None, "en": [], "ru": []}, "en"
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
	slots, out, pos, auto = [], [], 0, 0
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
		out.append("#")
		pos = m.end()
	out.append(text[pos:])
	key = re.sub(r"[+\-]#", "#", "".join(out))
	return key, slots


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


def write_stat_descriptions(descs):
	entries = {}
	for d in descs:
		for i, (limits, en, _) in enumerate(d["en"]):
			key, slots = normalize_template(en)
			if "#" not in key and not key.strip():
				continue
			ru = tuple((tuple(map(tuple, l)), t) for l, t, _ in d["ru"])
			entries.setdefault(key, {})[(i, len(d["en"]), tuple(map(tuple, limits)), ru)] = slots
			# PoB выводит многострочный мод построчно: если у русских вариантов столько же
			# строк, сколько у английского, сопоставляем строки по порядку
			enParts = en.split("\n")
			if len(enParts) > 1:
				partSets = [set(x for x in normalize_template(part)[1] if x is not None) for part in enParts]
				pieces = [split_lines(t, enParts, partSets) for _, t in ru]
				for j, part in enumerate(enParts):
					partKey, partSlots = normalize_template(part)
					if partKey.strip() and all(p[j] is not None for p in pieces):
						ruPart = tuple((l, p[j]) for (l, _), p in zip(ru, pieces))
						entries.setdefault(partKey, {})[(i, len(d["en"]), tuple(map(tuple, limits)), ruPart)] = partSlots
	items = []
	for key in sorted(entries):
		variants = []
		for (i, nEn, limits, ru), slots in entries[key].items():
			ruLines = ",".join("{l=" + lua_limits(l) + ",t=" + lua_str(t) + "}" for l, t in ru)
			slotStr = ",".join("false" if s is None else str(s) for s in slots)
			variants.append(f"{{i={i + 1},n={nEn},l={lua_limits(limits)},s={{{slotStr}}},r={{{ruLines}}}}}")
		items.append((key, "{" + ",".join(variants) + "}"))
	write_lua_map(OUT_DIR / "StatDescriptions.lua", items)
	return len(entries)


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


def write_names(names, reverse):
	write_lua_map(OUT_DIR / "Names.lua", [(e, lua_str(names[e])) for e in sorted(names)])
	write_lua_map(OUT_DIR / "NamesReverse.lua", [(r, lua_str(reverse[r])) for r in sorted(reverse)])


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
	print(f"Файлов описаний: {len(statFiles)}, описаний статов с русским текстом: {len(descs)}, шаблонов: {write_stat_descriptions(descs)}")
	print(f"Обратных шаблонов статов: {write_stat_reverse(descs)}")
	names, reverse = build_names(ruTables, load_schema())
	write_names(names, reverse)
	write_report()
	bad = [t for t, s in TABLE_STATS.items() if s["status"] not in ("ok", "empty")]
	print(f"Названий: {len(names)}, обратных: {len(reverse)}; таблиц: {len(ruTables)}, проблемных: {bad}")


if __name__ == "__main__":
	main()
