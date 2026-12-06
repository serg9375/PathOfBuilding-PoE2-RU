"""Общий читатель таблиц .datc64 (по схеме dat-schema) и разбор файлов описаний статов (.csd)
для аудита перевода. Читает всё то же, что export_data.py, но возвращает любые столбцы
(числа, ссылки на строки, массивы), а не только строки."""

import json
import re
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "ru" / "cache"
DATA = CACHE / "data"
BAL = DATA / "balance"
STATDIR = DATA / "statdescriptions"

SIZE = {"bool": 1, "u8": 1, "i8": 1, "u16": 2, "i16": 2, "i32": 4, "u32": 4, "f32": 4, "enumrow": 4,
	"i64": 8, "u64": 8, "f64": 8, "string": 8, "row": 8, "foreignrow": 16}
FMT = {"bool": "<?", "u8": "<B", "i8": "<b", "u16": "<H", "i16": "<h", "i32": "<i", "u32": "<I", "f32": "<f",
	"enumrow": "<I", "i64": "<q", "u64": "<Q", "f64": "<d"}
NULL_ROW = 0xFEFEFEFEFEFEFEFE

_schema = None


def schema():
	global _schema
	if _schema is None:
		data = json.loads((CACHE / "schema.json").read_text(encoding="utf-8"))
		_schema = {}
		for t in data["tables"]:
			if t["validFor"] & 2:
				_schema[t["name"].lower()] = t["columns"]
	return _schema


def colsize(c):
	return 16 if c["array"] else SIZE[c["type"]] * (2 if c.get("interval") else 1)


class Table:
	def __init__(self, name, lang=None):
		path = (BAL / "russian" if lang == "ru" else BAL) / f"{name}.datc64"
		self.name = name
		self.raw = path.read_bytes()
		self.rows = struct.unpack_from("<I", self.raw)[0]
		self.dataOff = self.raw.find(b"\xBB" * 8, 4)
		self.rowSize = (self.dataOff - 4) // self.rows if self.rows else 0
		self.cols = schema()[name]
		if sum(colsize(c) for c in self.cols) != self.rowSize:
			raise ValueError(f"{name}: размер строки {self.rowSize} не совпал со схемой")
		self.offsets = {}
		off = 0
		for i, c in enumerate(self.cols):
			self.offsets[c["name"] or f"#{i + 1}"] = (off, c)
			off += colsize(c)

	def _string(self, off):
		start = end = self.dataOff + off
		raw = self.raw
		while end < len(raw) and raw[end:end + 4] != b"\x00\x00\x00\x00":
			end += 2
		return raw[start:end].decode("utf-16-le", errors="replace")

	def _scalar(self, t, pos):
		if t == "string":
			return self._string(struct.unpack_from("<Q", self.raw, pos)[0])
		if t == "row":
			v = struct.unpack_from("<Q", self.raw, pos)[0]
			return None if v == NULL_ROW else v
		if t == "foreignrow":
			v = struct.unpack_from("<Q", self.raw, pos)[0]
			return None if v == NULL_ROW else v
		return struct.unpack_from(FMT[t], self.raw, pos)[0]

	def get(self, row, col):
		off, c = self.offsets[col]
		pos = 4 + row * self.rowSize + off
		t = c["type"]
		if c["array"]:
			count, ptr = struct.unpack_from("<QQ", self.raw, pos)
			base = self.dataOff + ptr
			step = SIZE[t]
			return [self._scalar(t, base + i * step) for i in range(count)] if count < 100000 else []
		return self._scalar(t, pos)

	def column(self, col):
		return [self.get(r, col) for r in range(self.rows)]


# ------------------------------------------------------------------ описания статов

LINE_RE = re.compile(r'^\s*([\d\-#| !]+?)\s*([A-Za-z_]\w*)?\s*"(.*)"\s*(.*)$')


def parse_limit(tok):
	if tok == "#":
		return None, None
	if re.fullmatch(r"-?\d+", tok):
		return int(tok), int(tok)
	if m := re.fullmatch(r"!(-?\d+)", tok):
		return "!", int(m.group(1))
	a, b = tok.split("|")
	return (int(a) if a != "#" else None), (int(b) if b != "#" else None)


def _link(m):
	"""[Ключ|Текст], [Ключ|Вариант|Текст], [Ключ||Текст]: показывается последний непустой текст; у [Ключ|] без
	текста русской формы нет, ссылка снимается вместе с ключом."""
	parts = m.group(1).split("|")
	if len(parts) == 1:
		return parts[0]
	shown = [p for p in parts[1:] if p]
	return shown[-1] if shown else ""


def escape_ggg(text):
	text = re.sub(r"<[^>]+>\{([^}]+)\}", r"\1", text)
	text = re.sub(r"\[([^\[\]]*)\]", _link, text)
	text = re.sub(r"\[\w+\|", "", text)
	text = re.sub(r"\b[A-Za-z]\w*\|([^\s\]|]+)\]", r"\1", text)
	text = re.sub(r"  +", " ", text)
	# Метки направления текста U+200E/U+200F: в растровых шрифтах PoB таких глифов нет
	return text.replace(chr(0x200E), "").replace(chr(0x200F), "")


def parse_csd(root_name, lang_names=("English", "Russian")):
	"""Файл описаний -> список описаний {stats: [id], file, lines: {lang: [(limits, text, handlers)]}}.
	Включаемые файлы разбираются раньше, затем сам файл; английский текст идёт без метки lang."""
	descs = []
	seen = set()

	def parse(name):
		if name in seen:
			return
		seen.add(name)
		text = (STATDIR / name).read_bytes().decode("utf-16-le").lstrip("﻿")
		cur, lang = None, None
		for line in text.splitlines():
			if m := re.match(r'^include "(?:Metadata|Data)/StatDescriptions/(.+)"', line, re.I):
				parse(m.group(1).lower())
				continue
			s = line.strip()
			if s.startswith("no_description") or not s:
				continue
			if s == "description" or s.startswith("description ") or s == "handed_description":
				cur = {"stats": None, "file": name, "lines": {"English": [], "Russian": []}}
				lang = "English"
				descs.append(cur)
				continue
			if cur is None:
				continue
			if cur["stats"] is None:
				if m := re.match(r"^\d+\s+(.+)$", s):
					cur["stats"] = m.group(1).split()
				continue
			if m := re.match(r'^lang "(.+)"', s):
				lang = m.group(1) if m.group(1) in lang_names else None
				continue
			if lang is None or "table_only" in s:
				continue
			if m := LINE_RE.match(s):
				limits = [parse_limit(t) for t in m.group(1).split()]
				cur["lines"][lang].append((limits, escape_ggg(m.group(3)).replace("\\n", "\n"), m.group(4).strip()))
	parse(root_name)
	return [d for d in descs if d["stats"]]


def limits_ok(limits, values):
	for i, (lo, hi) in enumerate(limits):
		v = values[i] if i < len(values) else 0
		if lo == "!":
			if v == hi:
				return False
		else:
			if lo is not None and v < lo:
				return False
			if hi is not None and v > hi:
				return False
	return True


def fmt_num(x, dp=None):
	if dp is not None:
		s = f"{x:.{dp}f}"
		return s
	if isinstance(x, float):
		if abs(x - round(x)) < 1e-9:
			return str(int(round(x)))
		s = f"{x:.10f}".rstrip("0").rstrip(".")
		return s
	return str(x)


def apply_handlers(handlers, values):
	"""Строка-хвост ("negate 1 divide_by_one_hundred 2") -> значения; ValueError для неизвестных."""
	vals = [float(v) if not isinstance(v, float) else v for v in values]
	dps = {}
	toks = handlers.split()
	i = 0
	while i < len(toks):
		if toks[i] in ("reminderstring", "canonical_stat", "canonical_line"):
			i += 2 if toks[i] == "reminderstring" else 1
			continue
		h, idx = toks[i], int(toks[i + 1])
		i += 2
		j = idx - 1
		while j >= len(vals):
			vals.append(0.0)
		v = vals[j]
		if h == "negate":
			v = -v
		elif h == "divide_by_one_hundred":
			v = v / 100
		elif h == "divide_by_one_hundred_2dp":
			v = v / 100; dps[j] = 2
		elif h == "divide_by_one_hundred_2dp_if_required":
			v = v / 100
		elif h == "divide_by_ten_0dp":
			v = round(v / 10)
		elif h == "divide_by_ten_1dp":
			v = v / 10; dps[j] = 1
		elif h == "divide_by_ten_1dp_if_required":
			v = v / 10
		elif h == "divide_by_two_0dp":
			v = round(v / 2)
		elif h == "divide_by_three":
			v = v / 3
		elif h == "divide_by_four":
			v = v / 4
		elif h == "divide_by_five":
			v = v / 5
		elif h == "divide_by_six":
			v = v / 6
		elif h == "divide_by_ten":
			v = v / 10
		elif h == "divide_by_twelve":
			v = v / 12
		elif h == "divide_by_fifteen_0dp":
			v = round(v / 15)
		elif h == "divide_by_twenty_then_double_0dp":
			v = round(v / 20) * 2
		elif h == "divide_by_one_thousand":
			v = v / 1000
		elif h == "per_minute_to_per_second":
			v = v / 60
		elif h == "per_minute_to_per_second_0dp":
			v = round(v / 60)
		elif h == "per_minute_to_per_second_1dp":
			v = v / 60; dps[j] = 1
		elif h == "per_minute_to_per_second_2dp":
			v = v / 60; dps[j] = 2
		elif h == "per_minute_to_per_second_2dp_if_required":
			v = v / 60
		elif h == "milliseconds_to_seconds":
			v = v / 1000
		elif h == "milliseconds_to_seconds_0dp":
			v = round(v / 1000)
		elif h == "milliseconds_to_seconds_1dp":
			v = v / 1000; dps[j] = 1
		elif h == "milliseconds_to_seconds_2dp":
			v = v / 1000; dps[j] = 2
		elif h == "milliseconds_to_seconds_2dp_if_required":
			v = v / 1000
		elif h == "deciseconds_to_seconds":
			v = v / 10
		elif h == "double":
			v = v * 2
		elif h == "times_twenty":
			v = v * 20
		elif h == "times_one_point_five":
			v = v * 1.5
		elif h == "plus_two_hundred":
			v = v + 200
		elif h == "multiply_by_four":
			v = v * 4
		elif h == "multiplicative_damage_modifier":
			v = v + 100
		elif h == "30%_of_value":
			v = v * 0.3
		elif h == "60%_of_value":
			v = v * 0.6
		elif h == "multiplicative_permyriad_damage_modifier":
			v = v / 100 + 100
		elif h == "old_leech_percent" or h == "old_leech_permyriad":
			v = v / (1 if h.endswith("percent") else 100)
		elif h == "permyriad_to_percent":
			v = v / 100
		else:
			raise ValueError(h)
		vals[j] = v
	return vals, dps


def render(desc, lang, values):
	"""Описание + значения статов (по порядку desc.stats) -> текст на языке lang или None."""
	lines = desc["lines"][lang]
	for limits, text, handlers in lines:
		if limits_ok(limits, values):
			vals, dps = apply_handlers(handlers, values)

			def sub(m):
				idx = int(m.group(1)) if m.group(1) else 0
				v = vals[idx] if idx < len(vals) else 0
				s = fmt_num(v, dps.get(idx))
				if m.group(2) == "+d" and not s.startswith("-"):
					s = "+" + s
				return s
			return re.sub(r"\{(\d*)(?::([^}]*))?\}", sub, text)
	return None
