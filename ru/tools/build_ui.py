"""Собирает словарь интерфейса src/Russian/Data/UI.lua из TSV-файлов перевода.

Источники (более поздний перекрывает более ранний):
  ru/ui_tr/*.tsv        - перевод строк интерфейса PoB2 (seed_poe1.tsv - перенос из русской версии PoB для PoE1
                          с приведением терминов к клиенту PoE2; poe2_manual.tsv - ручной перевод строк PoB2);
  ru/ui_extra*.tsv      - дополнения, найденные проверкой покрытия (ru/tools/coverage.lua);
  ru/ui_overrides*.tsv  - ручные правки (в т.ч. укороченные подписи для тесных мест).
Формат строки: "английский<TAB>русский". Строки без перевода (ru == en) пропускаются, кроме ручных правок (ru/ui_overrides*.tsv: запрет общего перевода).
Строки, начинающиеся с "#" и не содержащие табуляции, считаются комментариями.

Запуск: python ru/tools/build_ui.py [--out путь/UI.lua]
"""

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "src" / "Russian" / "Data" / "UI.lua"


def lua_str(s):
	return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\n").replace("\r", "") + '"'


def read_tsv(path, keep_same=False):
	pairs = {}
	for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
		line = line.rstrip("\r")
		if not line or ("\t" not in line and line.startswith("#")):
			continue
		if line.count("\t") != 1:
			print(f"{path.name}:{n}: пропущена строка без одной табуляции", file=sys.stderr)
			continue
		en, ru = line.split("\t")
		if en and ru and (en != ru or keep_same):
			pairs[en] = ru
	return pairs


def main():
	ap = argparse.ArgumentParser()
	ap.add_argument("--out", type=Path, default=OUT)
	args = ap.parse_args()
	pairs = {}
	for path in sorted((ROOT / "ru" / "ui_tr").glob("*.tsv")):
		pairs.update(read_tsv(path))
	for path in sorted((ROOT / "ru").glob("ui_extra*.tsv")):
		pairs.update(read_tsv(path))
	for path in [ROOT / "ru" / "ui_overrides.tsv"] + sorted((ROOT / "ru").glob("ui_overrides_*.tsv")):
		if path.exists():
			# в ручных правках ru == en допустимо: запись запрещает общий перевод ("S" иначе подхватывает "s" = "сек.")
			pairs.update(read_tsv(path, True))
	out = ["-- Строки интерфейса PoB2. Собрано ru/tools/build_ui.py из ru/ui_tr/*.tsv, ru/ui_extra*.tsv и ru/ui_overrides*.tsv",
		"local t = {}"]
	for en in sorted(pairs):
		out.append(f"t[{lua_str(en)}]={lua_str(pairs[en])}")
	out.append("return t")
	args.out.parent.mkdir(parents=True, exist_ok=True)
	args.out.write_text("\n".join(out) + "\n", encoding="utf-8")
	print(f"Строк интерфейса: {len(pairs)}")


if __name__ == "__main__":
	main()
