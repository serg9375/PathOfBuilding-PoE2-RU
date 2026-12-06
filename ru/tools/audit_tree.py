"""Аудит перевода пассивного дерева, шаг 2: сравнивает выгрузки audit_tree_dump.lua (EN и RU) с
эталоном клиента (audit_oracle.py) и со шрифтами. Проверки на каждый узел:
  name     - название равно клиентскому русскому;
  english  - в русских строках не осталось английских слов;
  numbers  - числа и знаки русской строки равны английской, нет сырых {0}/%1%/_5;
  oracle   - строки статов равны тому, что рисует клиент по id статов и значениям;
  glyphs   - все символы есть в растровых шрифтах;
  lines    - число строк подсказки в EN и RU одинаково.
Запуск: python -I ru/tools/audit_tree.py <tree_en.tsv> <tree_ru.tsv> <каталог отчёта> [версия=0_5]
Результат: tree_nodes.tsv (по строке на узел) и tree_failures.tsv (по строке на нарушение)."""

import json
import re
import sys
from collections import Counter, defaultdict
from itertools import zip_longest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import datlib  # noqa: E402

COLOR = re.compile(r"\^x[0-9A-Fa-f]{6}|\^\d")
FONTS = datlib.ROOT / "runtime" / "SimpleGraphic" / "Fonts"

# Слова, допустимые латиницей (аббревиатуры PoB и клиента)
ALLOWED = set("""DPS PoB PoE PoE2 XML ID OK UI HP ES ESC Ctrl Shift Alt Enter Tab F1 F2 F3 F4 F5 Esc Q W E R T""".split())
RAW_PLACEHOLDER = re.compile(r"\{\d*\}|%\d+%|\{\d*:[^}]*\}|(?<![\w])_\d|\b\d_\d\b|%[sd]")
NUM = re.compile(r"(?<![\w.])([+\-−]?)(\d+(?:[.,]\d+)?)")


def strip(text):
	return COLOR.sub("", text)


UNSUPPORTED = re.compile(r"\s*\((?:Not supported in PoB yet|Пока не поддерживается в PoB)\)\s*$")


def normstat(text):
	"""Строка стата без приписки "(Not supported in PoB yet)"."""
	return UNSUPPORTED.sub("", norm(text))


def norm(text):
	return re.sub(r"\s+", " ", strip(text).replace(" ", " ")).strip()


def glyph_set():
	sets = []
	for f in FONTS.glob("*.tgf"):
		cps = set(range(32, 127))
		for line in f.read_bytes().decode("utf-8", "replace").splitlines():
			if m := re.match(r"char id=(\d+)", line):
				cps.add(int(m.group(1)))
		sets.append(cps)
	out = set.intersection(*sets)
	out |= {0x09, 0x0A, 0xA0}
	return out


def numbers(text):
	"""Числа строки как (знак, значение) с точкой вместо запятой; "(10-20)" даёт два числа."""
	res = []
	for m in NUM.finditer(strip(text)):
		sign = "-" if m.group(1) in ("-", "−") else m.group(1)
		val = m.group(2).replace(",", ".")
		# 3.0 и 3 - одно и то же число
		if "." in val:
			val = val.rstrip("0").rstrip(".")
		res.append((sign, val))
	return res


def english_words(text):
	words = re.findall(r"[A-Za-z][A-Za-z']+", strip(text).replace(".build", ""))
	return [w for w in words if w not in ALLOWED]


def load(path):
	nodes = defaultdict(lambda: {"name": "", "sd": [], "tip": [], "err": []})
	for line in Path(path).read_text(encoding="utf-8").split("\n"):
		if not line:
			continue
		p = line.split("\t")
		if len(p) < 9:
			p += [""] * (9 - len(p))
		_, ver, nid, sid, typ, kind, what, idx, text = p[:9]
		n = nodes[(ver, int(nid))]
		n.update(ver=ver, id=int(nid), sid=sid, type=typ, kind=kind)
		if what == "name":
			n["name"] = text
		else:
			n[what].append(text)
	return nodes


def main():
	enPath, ruPath, outDir = sys.argv[1], sys.argv[2], Path(sys.argv[3])
	only = set(sys.argv[4].split(",")) if len(sys.argv) > 4 else None
	outDir.mkdir(parents=True, exist_ok=True)
	en, ru = load(enPath), load(ruPath)
	oracle = json.loads((datlib.CACHE / "audit" / "tree_oracle.json").read_text(encoding="utf-8"))
	glyphs = glyph_set()
	clean = datlib.escape_ggg

	rows, fails = [], []
	stats = Counter()

	def fail(n, check, idx, e, r, o=""):
		fails.append((n["ver"], n["id"], n["sid"], n["kind"], check, idx, e, r, o))
		stats[(n["kind"].split("@")[0].split("+")[0], check)] += 1

	for key in sorted(en):
		if only and key[0] not in only:
			continue
		e, r = en[key], ru[key]
		o = oracle.get(e["sid"])
		start = len(fails)
		# цитата (цвет UNIQUE) в русском клиенте идёт одним абзацем, в данных дерева - по строкам: сравниваем отдельно
		flav_e = [t for t in e["tip"] if t.startswith("^xAF6025")]
		flav_r = [t for t in r["tip"] if t.startswith("^xAF6025")]
		tips_e = [t for t in e["tip"] if not t.startswith("^xAF6025")]
		tips_r = [t for t in r["tip"] if not t.startswith("^xAF6025")]
		if e["err"] or r["err"]:
			fail(e, "error", 0, "|".join(e["err"]), "|".join(r["err"]))
		if len(tips_e) != len(tips_r):
			fail(e, "lines", 0, str(len(tips_e)), str(len(tips_r)))
		# строки статов: те, чей текст совпадает с сырыми строками данных узла
		sdset = {norm(s) for s in e["sd"]}
		tips_stat = [normstat(t) for t in tips_e]
		name_ru = norm(tips_r[0]) if tips_r else ""
		oracle_ru_set = {norm(l) for l in o["ru"]} if o else set()
		stat_idx = [i for i, t in enumerate(tips_stat) if t in sdset]
		for i, (te, tr) in enumerate(zip(tips_e, tips_r)):
			if i == 0:
				continue
			if not norm(te):
				continue
			for w in english_words(tr):
				fail(e, "english" if i in stat_idx else "english_ui", i, norm(te), norm(tr), w)
				break
			if RAW_PLACEHOLDER.search(strip(tr)):
				fail(e, "numbers", i, norm(te), norm(tr), "raw placeholder")
			elif (i in stat_idx or re.search(r"\d", te)) and normstat(tr) not in oracle_ru_set:
				ne, nr = numbers(te), numbers(tr)
				if Counter(ne) != Counter(nr):
					# отличие только знаком "+" - отдельная причина
					if Counter(v for _, v in ne) == Counter(v for _, v in nr):
						fail(e, "sign", i, norm(te), norm(tr), f"{ne} vs {nr}")
					else:
						fail(e, "numbers", i, norm(te), norm(tr), f"{ne} vs {nr}")
			bad = sorted({c for c in tr if ord(c) not in glyphs and not COLOR.match(c)})
			if bad:
				fail(e, "glyphs", i, norm(te), norm(tr), "".join(bad))
		for t in flav_r:
			for w in english_words(t):
				fail(e, "english", 0, " ".join(norm(x) for x in flav_e), norm(t), w)
				break
		# название
		oracle_status = "none"
		if o:
			want_flavour = norm(clean(o["flavour_ru"]).replace("\n", " "))
			if flav_r and want_flavour and norm(" ".join(flav_r)) != want_flavour:
				fail(e, "flavour", 0, " ".join(norm(x) for x in flav_e), norm(" ".join(flav_r)), want_flavour)
			if flav_e and not flav_r:
				fail(e, "flavour", 0, " ".join(norm(x) for x in flav_e), "", want_flavour)
			want = norm(clean(o["name_ru"]))
			if not re.search("[А-Яа-яЁё]", want):
				pass  # в самом клиенте название не переведено
			elif name_ru != want:
				fail(e, "name", 0, e["name"], name_ru, want)
			# строки статов: эталон клиента по группам (одно описание статов = одна группа)
			sd_norm = [norm(x) for x in e["sd"]]
			tip_of = []  # индекс строки подсказки для каждой строки sd (по порядку)
			pos = 1
			for k, line in enumerate(sd_norm):
				while pos < len(tips_stat) and tips_stat[pos] != line:
					pos += 1
				tip_of.append(pos if pos < len(tips_stat) else None)
				pos += 1
			if o["problems"] or sorted(sd_norm) != sorted(norm(l) for l in o["en"]) or None in tip_of:
				oracle_status = "n/a"
			else:
				oracle_status = "ok"
				used = set()
				for g in o["groups"]:
					idxs = []
					for line in g["en"]:
						k = next((k for k, x in enumerate(sd_norm) if x == norm(line) and k not in used), None)
						if k is None:
							break
						used.add(k)
						idxs.append(k)
					if len(idxs) != len(g["en"]):
						continue
					mine = [normstat(tips_r[tip_of[k]]) for k in idxs if tip_of[k] < len(tips_r)]
					cl = [norm(x) for x in g["ru"]]
					same = mine == cl if len(mine) == len(cl) else " ".join(mine) == " ".join(cl)
					if not same:
						oracle_status = "diff"
						fail(e, "oracle", idxs[0], " / ".join(norm(x) for x in g["en"]), " / ".join(mine), " / ".join(cl))
		else:
			oracle_status = "no-dat-row"
		nf = len(fails) - start
		rows.append((e["ver"], e["id"], e["sid"], e["type"], e["kind"], e["name"], name_ru, len(e["sd"]), oracle_status,
			"OK" if nf == 0 else "FAIL", ",".join(sorted({f[4] for f in fails[start:]}))))

	hdr = "version\tid\tstringId\ttype\tkind\tname_en\tname_ru\tstat_lines\toracle\tstatus\tfailed_checks"
	(outDir / "tree_nodes.tsv").write_text(hdr + "\n" + "\n".join("\t".join(map(str, r)) for r in rows) + "\n", encoding="utf-8")
	fh = "version\tid\tstringId\tkind\tcheck\tline\ten\tru\tdetail"
	(outDir / "tree_failures.tsv").write_text(fh + "\n" + "\n".join("\t".join(str(x).replace("\t", " ").replace("\n", " ") for x in f) for f in fails) + "\n", encoding="utf-8")
	# сводка
	byType = Counter(r[4].split("@")[0].split("+")[0] for r in rows)
	bad = Counter(r[4].split("@")[0].split("+")[0] for r in rows if r[9] == "FAIL")
	print("узлов", len(rows), "с нарушениями", sum(bad.values()), "нарушений", len(fails))
	for t in sorted(byType):
		print(f"  {t:16} {byType[t]:5} узлов, с нарушениями {bad[t]}")
	byCheck = Counter(f[4] for f in fails)
	print("по проверкам:", dict(byCheck))
	print("oracle:", dict(Counter(r[8] for r in rows)))


if __name__ == "__main__":
	main()
