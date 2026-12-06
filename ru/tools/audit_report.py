"""Сводка по отчёту обхода интерфейса (src/Russian/Audit.lua, ru/tools/audit_ui.ps1).

Читает <каталог>/failures.tsv, схлопывает повторы (вид + исходный текст), печатает счётчики и примеры,
пишет <каталог>/report.tsv (уникальные сбои: вид, число сцен, пример сцены, исходный текст, перевод, детали).

Запуск: python -I ru/tools/audit_report.py <каталог> [--kind ВИД[,ВИД]] [--scene префикс] [--limit N]
"""

import argparse
import collections
import csv
import sys
from pathlib import Path


def load(path):
	with path.open(encoding="utf-8", newline="") as f:
		return list(csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE))[1:]


def main():
	sys.stdout.reconfigure(encoding="utf-8")
	ap = argparse.ArgumentParser()
	ap.add_argument("dir", type=Path)
	ap.add_argument("--kind")
	ap.add_argument("--scene", default="")
	ap.add_argument("--limit", type=int, default=60)
	ap.add_argument("--exclude", default="")
	args = ap.parse_args()
	rows = [r for r in load(args.dir / "failures.tsv") if len(r) >= 6]
	groups = collections.OrderedDict()
	for scene, kind, path, en, ru, detail in (r[:6] for r in rows):
		key = (kind, en if kind not in ("OVERLAP_CONTROL", "OVERLAP_TEXT") else en + "@" + scene)
		g = groups.setdefault(key, {"kind": kind, "scenes": [], "path": path, "en": en, "ru": ru, "detail": detail})
		g["scenes"].append(scene)
	with (args.dir / "report.tsv").open("w", encoding="utf-8", newline="") as f:
		w = csv.writer(f, delimiter="\t", quoting=csv.QUOTE_NONE, escapechar="\\", lineterminator="\n")
		w.writerow(["kind", "scenes", "first_scene", "path", "en", "ru", "detail"])
		for g in groups.values():
			w.writerow([g["kind"], len(set(g["scenes"])), g["scenes"][0], g["path"], g["en"], g["ru"], g["detail"]])
	by_kind = collections.Counter(g["kind"] for g in groups.values())
	print("Уникальных сбоев по видам:")
	for k, n in sorted(by_kind.items()):
		print(f"  {k:20s} {n}")
	kinds = set(args.kind.split(",")) if args.kind else None
	excl = [e for e in args.exclude.split(",") if e]
	shown = 0
	if kinds:
		for g in groups.values():
			if g["kind"] in kinds and g["scenes"][0].startswith(args.scene) and not any(g["scenes"][0].startswith(e) for e in excl):
				print(f"[{g['kind']}] {g['scenes'][0]} x{len(set(g['scenes']))} | {g['en'][:110]!r} | {g['ru'][:80]!r} | {g['detail'][:90]}")
				shown += 1
				if shown >= args.limit:
					break


if __name__ == "__main__":
	main()
