"""Аудит перевода умений/камней поддержки, уникальных предметов и баз, шаг 2: сравнивает выгрузки
audit_items_dump.lua (EN и RU) между собой и с клиентом. Проверки на каждую подсказку:
  name     - название (первая строка) равно клиентскому русскому (базы: BaseItemTypes, умения: BaseItemTypes
             камня, уникальные: Words.Text2);
  english  - в русских строках не осталось английских слов;
  numbers  - числа и знаки равны английским, нет сырых {0}/%1%;
  glyphs   - все символы есть в растровых шрифтах;
  lines    - число строк подсказки в EN и RU одинаково.
Запуск: python -I ru/tools/audit_items.py <items_en.tsv> <items_ru.tsv> <каталог отчёта>
Результат: items_nodes.tsv (по строке на объект) и items_failures.tsv (по строке на нарушение)."""

import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import datlib  # noqa: E402
from audit_tree import (RAW_PLACEHOLDER, COLOR, english_words, glyph_set, norm, numbers, strip)  # noqa: E402


def load(path):
	items = defaultdict(lambda: {"name": "", "lines": []})
	for line in Path(path).read_text(encoding="utf-8").split("\n"):
		if not line:
			continue
		kind, key, name, idx, text = (line.split("\t") + [""] * 5)[:5]
		it = items[(kind, key)]
		it["name"] = name
		it["lines"].append(text)
	return items


ROMAN = re.compile(r"^(?:I{1,3}|IV|V|VI{0,3}|IX|X)$")


def untranslated_in_client():
	"""Регулярные выражения английских строк тех описаний статов, у которых в русском клиенте нет текста."""
	pats = []
	for f in ("skill_stat_descriptions.csd", "gem_stat_descriptions.csd", "stat_descriptions.csd",
		"active_skill_gem_stat_descriptions.csd", "passive_skill_stat_descriptions.csd"):
		try:
			descs = datlib.parse_csd(f)
		except Exception:
			continue
		for d in descs:
			if d["lines"].get("Russian"):
				continue
			for lim, text, _ in d["lines"].get("English", []):
				pat = re.sub(r"\\\{\d+\\\}", ".+?", re.escape(text.replace(chr(10), " ")))
				pats.append(re.compile("^" + pat + "$", re.I))
	return pats


def oracle_names():
	"""EN -> набор русских названий клиента по видам."""
	out = {"gem": defaultdict(set), "base": defaultdict(set), "unique": defaultdict(set)}
	be, br = datlib.Table("baseitemtypes"), datlib.Table("baseitemtypes", "ru")
	for i in range(be.rows):
		out["base"][be.get(i, "Name")].add(br.get(i, "Name"))
		out["gem"][be.get(i, "Id")].add(br.get(i, "Name"))
	we, wr = datlib.Table("words"), datlib.Table("words", "ru")
	for i in range(we.rows):
		if we.get(i, "Wordlist") == 6:
			out["unique"][we.get(i, "Text")].add(wr.get(i, "Text2"))
	return out


def main():
	enPath, ruPath, outDir = sys.argv[1], sys.argv[2], Path(sys.argv[3])
	outDir.mkdir(parents=True, exist_ok=True)
	en, ru = load(enPath), load(ruPath)
	glyphs = glyph_set()
	names = oracle_names()
	noRu = untranslated_in_client()
	clean = datlib.escape_ggg
	fails, rows = [], []
	for key in sorted(en):
		kind, ident = key
		if kind == "err":
			fails.append((kind, ident, "error", 0, en[key]["lines"][0], "", ""))
			continue
		e, r = en[key], ru.get(key)
		start = len(fails)

		def fail(check, idx, a, b, c=""):
			fails.append((kind, ident, check, idx, a, b, c))

		if r is None:
			fail("lines", 0, "", "no ru")
			continue
		if len(e["lines"]) != len(r["lines"]):
			fail("lines", 0, str(len(e["lines"])), str(len(r["lines"])))
		for i, (te, tr) in enumerate(zip(e["lines"], r["lines"])):
			ne, nr = norm(te), norm(tr)
			if i == 1 and kind == "gem":
				pass
			words = [w for w in english_words(tr) if not ROMAN.match(w) and w != "DoT"]
			if words:
				if any(p.match(re.sub(r" \(Not supported in PoB yet\)$", "", ne)) for p in noRu):
					fail("client_no_ru", i, ne, nr, words[0])
				else:
					fail("english", i, ne, nr, words[0])
			if RAW_PLACEHOLDER.search(strip(tr)):
				fail("numbers", i, ne, nr, "raw placeholder")
			else:
				a, b = numbers(te), numbers(tr)
				if Counter(a) != Counter(b):
					if Counter(v for _, v in a) == Counter(v for _, v in b):
						fail("sign", i, ne, nr, f"{a} vs {b}")
					else:
						fail("numbers", i, ne, nr, f"{a} vs {b}")
			bad = sorted({c for c in tr if ord(c) not in glyphs and not COLOR.match(c)})
			if bad:
				fail("glyphs", i, ne, nr, "".join(bad))
		# название: первая строка с текстом
		nm = norm(r["lines"][0]) if r["lines"] else ""
		src = ident if kind == "gem" else e["name"]
		want = {norm(clean(x)) for x in names[kind].get(src, ())}
		if want and any(re.search("[А-Яа-яЁё]", w) for w in want) and nm not in want:
			fail("name", 0, e["name"], nm, " | ".join(sorted(want)))
		rows.append((kind, ident, e["name"], nm, "OK" if len(fails) == start else "FAIL",
			",".join(sorted({f[2] for f in fails[start:]}))))
	(outDir / "items_nodes.tsv").write_text("kind\tkey\tname_en\tname_ru\tstatus\tfailed\n" + "\n".join("\t".join(r) for r in rows) + "\n", encoding="utf-8")
	(outDir / "items_failures.tsv").write_text("kind\tkey\tcheck\tline\ten\tru\tdetail\n" + "\n".join("\t".join(str(x).replace("\t", " ") for x in f) for f in fails) + "\n", encoding="utf-8")
	total, bad = Counter(r[0] for r in rows), Counter(r[0] for r in rows if r[4] == "FAIL")
	for k in sorted(total):
		print(f"{k:8} {total[k]:6} проверено, с нарушениями {bad[k]}")
	print("по проверкам:", dict(Counter((f[0], f[2]) for f in fails)))


if __name__ == "__main__":
	main()
