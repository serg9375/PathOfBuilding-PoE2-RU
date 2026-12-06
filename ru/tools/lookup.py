"""Проверка: ru/tools/lookup.py "Chaos Orb" ... - русский перевод из Names.lua."""
import re
import sys
sys.stdout.reconfigure(encoding="utf-8")
from pathlib import Path

text = (Path(__file__).resolve().parents[2] / "src" / "Russian" / "Data" / "Names.lua").read_text(encoding="utf-8")
for q in sys.argv[1:]:
	m = re.search(r'^t\["' + re.escape(q) + r'"\]="(.*)"$', text, re.M)
	print(f"{q} -> {m.group(1) if m else None}")
