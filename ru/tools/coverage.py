"""Покрытие словаря Names.lua названиями из данных PoB: навыки, базы, уникальные предметы,
узлы дерева, классы и восхождения. Запуск: python ru/tools/coverage.py"""

import glob
import json
import re
import sys
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8")
ROOT = Path(__file__).resolve().parents[2]
text = (ROOT / "src" / "Russian" / "Data" / "Names.lua").read_text(encoding="utf-8")
names = {m.replace('\\"', '"') for m in re.findall(r'^t\["((?:[^"\\]|\\.)*)"\]=', text, re.M)}


def read(path):
	return Path(path).read_text(encoding="utf-8")


def cov(label, items):
	items = set(items)
	miss = sorted(i for i in items if i not in names)
	pct = 100 * (len(items) - len(miss)) / max(1, len(items))
	print(f"{label}: {len(items)} names, covered {pct:.0f}%, missing e.g. {miss[:8]}")


def scan(pattern, files, flags=re.M):
	out = []
	for f in glob.glob(str(ROOT / files), recursive=True):
		out += re.findall(pattern, read(f), flags)
	return out


cov("skills", scan(r'^\s*name = "([^"]+)"', "src/Data/Skills/*.lua"))
cov("bases", scan(r'^itemBases\["([^"]+)"\]', "src/Data/Bases/*.lua"))
uniq = []
for f in glob.glob(str(ROOT / "src/Data/Uniques/**/*.lua"), recursive=True):
	for blk in re.findall(r"\[\[\n(.*?)\n", read(f), re.S):
		uniq.append(blk.strip())
cov("uniques", uniq)
trees = sorted(glob.glob(str(ROOT / "src/TreeData/*/tree.json")))
if trees:
	tree = json.loads(read(trees[-1]))
	nodes = tree["nodes"].values() if isinstance(tree["nodes"], dict) else tree["nodes"]
	cov("tree nodes (" + Path(trees[-1]).parent.name + ")", [n["name"] for n in nodes if n.get("name")])
	cls = []
	for c in tree.get("classes", []):
		cls.append(c["name"])
		cls += [a["name"] for a in c.get("ascendancies", [])]
	cov("classes/ascendancies", cls)
cov("currency", scan(r'^\s*"([^"]+)",?\s*$', "src/Data/CurrencyNames.lua"))
