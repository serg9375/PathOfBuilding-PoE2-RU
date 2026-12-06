"""Эталон для аудита дерева: названия и тексты статов каждого пассивного узла так, как их
рисует сам клиент PoE2 (таблицы PassiveSkills + описания статов passive_skill_stat_descriptions.csd,
английский и русский вариант). Результат: ru/cache/audit/tree_oracle.json (stringId -> данные узла).
Запуск: python -I ru/tools/audit_oracle.py"""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import datlib  # noqa: E402

OUT = datlib.CACHE / "audit"


def build():
	en, ru = datlib.Table("passiveskills"), datlib.Table("passiveskills", "ru")
	stats = datlib.Table("stats")
	statIds = stats.column("Id")
	descs = datlib.parse_csd("passive_skill_stat_descriptions.csd")
	index = {}
	for d in descs:
		for s in d["stats"]:
			index.setdefault(s, []).append(d)
	valueCols = [c for c in (f"Stat{i}Value" for i in range(1, 8)) if c in en.offsets]
	result = {}
	for row in range(en.rows):
		sid = en.get(row, "Id")
		ids = [statIds[i] for i in en.get(row, "Stats")]
		vals = [en.get(row, valueCols[i]) if i < len(valueCols) else 0 for i in range(len(ids))]
		node = {"name_en": en.get(row, "Name"), "name_ru": ru.get(row, "Name"), "stats": ids, "values": vals,
			"en": [], "ru": [], "groups": [], "problems": [], "notes": [], "flavour_ru": ru.get(row, "FlavourText")}
		byId = dict(zip(ids, vals))
		used = set()
		for sidx in ids:
			if sidx in used:
				continue
			cands = index.get(sidx)
			if not cands:
				node["notes"].append(f"no description for {sidx}")  # скрытый стат: клиент ничего не показывает
				used.add(sidx)
				continue
			desc = cands[-1]  # описание из самого специфичного файла идёт последним
			values = [byId.get(s, 0) for s in desc["stats"]]
			used.update(desc["stats"])
			group = {"stats": desc["stats"], "file": desc["file"], "en": [], "ru": []}
			for lang, key in (("English", "en"), ("Russian", "ru")):
				try:
					text = datlib.render(desc, lang, values)
				except ValueError as e:
					node["problems"].append(f"handler {e} in {sidx}")
					continue
				if text is None:
					node["problems"].append(f"{lang}: no line for {sidx}={values}")
				else:
					node[key].extend(text.split("\n"))
					group[key] = text.split("\n")
			node["groups"].append(group)
		result[sid] = node
	return result


def main():
	OUT.mkdir(parents=True, exist_ok=True)
	result = build()
	(OUT / "tree_oracle.json").write_text(json.dumps(result, ensure_ascii=False), encoding="utf-8")
	print(len(result), "узлов")
	# самопроверка: английский эталон против tree.json
	root = datlib.ROOT / "src" / "TreeData"
	for ver in sorted(p.name for p in root.iterdir() if (p / "tree.json").exists()):
		tree = json.loads((root / ver / "tree.json").read_text(encoding="utf-8"))["nodes"]
		same = diff = missing = 0
		samples = []
		for n in tree.values():
			o = result.get(n.get("stringId"))
			if not o:
				missing += 1
				continue
			mine = [l for s in n.get("stats", []) for l in s.split("\n")]
			if sorted(mine) == sorted(o["en"]) and n.get("name") == o["name_en"]:
				same += 1
			else:
				diff += 1
				if len(samples) < 6:
					samples.append((n["stringId"], n.get("name"), o["name_en"], mine, o["en"], o["problems"]))
		print(ver, "совпало", same, "расхождений", diff, "нет в dat", missing)
		for s in samples:
			print("  ", s)


if __name__ == "__main__":
	main()
