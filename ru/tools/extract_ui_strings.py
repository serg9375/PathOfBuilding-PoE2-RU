"""Собирает из исходников PoB2 строки, похожие на текст интерфейса.

Строки делятся по цветовым кодам и по "Подпись:" так же, как их режет src/Russian/Init.lua,
чтобы ключи словаря совпадали с тем, что ищется при выводе.

Запуск (из корня репозитория, где лежат src/ и ru/):
    python ru/tools/extract_ui_strings.py > ru/ui_todo.txt          # только непереведённое
    python ru/tools/extract_ui_strings.py --all > ru/ui_all.txt     # все найденные строки
Параметры: --src <каталог src> (по умолчанию ROOT/src), --tr <каталог ru> (по умолчанию ROOT/ru),
           --names <Names.lua> (строки, уже имеющиеся среди названий игры, считаются известными).
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCAN = ["Classes", "Modules", "Launch.lua", "UpdateCheck.lua", "LaunchInstall.lua", "LaunchServer.lua"]
SKIP_FILES = {"ModParser.lua", "Common.lua", "Data.lua", "ItemTools.lua", "CalcTools.lua", "StatDescriber.lua",
	"ModTools.lua", "PantheonTools.lua", "BuildSiteTools.lua", "ItemTools.lua", "TradeQueryGenerator.lua"}
SKIP_DIRS = {"Export", "Data", "Russian"}

LITERAL_RE = re.compile(r'"((?:[^"\\\n]|\\.)*)"|\'((?:[^\'\\\n]|\\.)*)\'|\[\[(.*?)\]\]', re.S)
COLOR_RE = re.compile(r"\^x[0-9A-Fa-f]{6}|\^\d")


def lua_keys(path):
	if not path or not path.exists():
		return set()
	out = set()
	for m in re.finditer(r'^\s*(?:t)?\[\s*"((?:[^"\\]|\\.)*)"\s*\]\s*=', path.read_text(encoding="utf-8"), re.M):
		try:
			out.add(bytes(m.group(1), "utf-8").decode("unicode_escape").encode("latin-1").decode("utf-8"))
		except UnicodeError:
			pass
	return out


def looks_like_ui(s):
	s = re.sub(r"(\.\.\.|…)$", "", s)  # "Manage..." - многоточие в конце допустимо
	if re.fullmatch(r"<<? ?[A-Za-z][^<>]*>?", s) or re.fullmatch(r"<[A-Za-z][^<>]*>", s):  # "<< Back", "<No skills added yet>"
		s = s.strip("<> ")
	if len(s) < 2 or not re.search(r"[A-Za-z]{2}", s):
		return False
	if re.search(r"[%][a-z\[\(]|%[sdwa]|\\[0-9]|^\^|[{}<>]|::|=>|\.lua$|^[a-z_]+$|^[A-Z_0-9]+$|^[\w.\-]*/[\w./\-]*$|\.\.", s):
		return False
	if re.fullmatch(r"[A-Za-z]+[A-Z][a-z]+\w*", s) and " " not in s:  # camelCase идентификатор
		return False
	if re.search(r"\w[.:]\w|^\s|\w\(|\t", s):  # фрагменты кода: obj.field, main:Func(, отступы
		return False
	# служебные строки: паттерны, пути, имена переменных, заголовки HTTP
	if re.search(r"\.\*|\(\.|=$|^/|\w_\w|\w,\w|^[A-Z][a-z]+-[A-Z][a-z]+$|^[A-Za-z]+\+$|^\)|^(local|return|if|elseif|for|end|else|while)\b|\s=\s|^-- |^[a-z]{1,2} |;$|\bthen$|\bdo$", s):
		return False
	return s[0].isupper() or " " in s.strip()


ESCAPES = {"n": "\n", "t": "\t", "r": "", '"': '"', "'": "'", "\\": "\\"}


def unescape(literal):
	return re.sub(r"\\(.)", lambda m: ESCAPES.get(m.group(1), m.group(0)), literal, flags=re.S)


def segments(literal):
	"""Режет литерал так же, как Init.lua: по переводам строк, цветовым кодам и "Подпись: значение"."""
	for line in unescape(literal).split("\n"):
		for part in COLOR_RE.split(line):
			body = part.strip()
			if not body:
				continue
			m = re.match(r"^(.*?):\s*(.*)$", body)
			if m and m.group(1):
				yield m.group(1).strip()
				if m.group(2):
					yield m.group(2).strip()
			else:
				yield body



def read_tsv_keys(tr_root):
	keys = set()
	files = list((tr_root / "ui_tr").glob("*.tsv")) + list(tr_root.glob("ui_extra*.tsv")) + list(tr_root.glob("ui_overrides*.tsv"))
	for tsv in files:
		for l in tsv.read_text(encoding="utf-8").splitlines():
			if "\t" in l:
				keys.add(l.split("\t")[0])
	return keys


def collect(src):
	found = {}
	files = []
	for item in SCAN:
		p = src / item
		if p.is_file():
			files.append(p)
		elif p.is_dir():
			files += sorted(p.glob("*.lua"))
	for path in files:
		if path.name in SKIP_FILES:
			continue
		text = path.read_text(encoding="utf-8", errors="replace")
		for m in LITERAL_RE.finditer(text):
			literal = next(g for g in m.groups() if g is not None)
			for seg in segments(literal):
				if looks_like_ui(seg):
					found.setdefault(seg, path.name)
	return found


def main():
	ap = argparse.ArgumentParser()
	ap.add_argument("--src", type=Path, default=ROOT / "src")
	ap.add_argument("--tr", type=Path, default=ROOT / "ru")
	ap.add_argument("--names", type=Path, default=ROOT / "src" / "Russian" / "Data" / "Names.lua")
	ap.add_argument("--all", action="store_true", help="печатать все найденные строки, не только непереведённые")
	ap.add_argument("--with-file", action="store_true", help="добавить имя файла-источника через TAB")
	args = ap.parse_args()
	found = collect(args.src)
	known = read_tsv_keys(args.tr) | lua_keys(args.names)
	missing = args.src / "Russian" / "Missing.txt"
	if missing.exists():
		for l in missing.read_text(encoding="utf-8").splitlines():
			if l:
				found.setdefault(l, "Missing.txt")
	sys.stdout.reconfigure(encoding="utf-8", newline="\n")
	for s in sorted(found):
		if args.all or s not in known:
			print(s + ("\t" + found[s] if args.with_file else ""))


if __name__ == "__main__":
	main()
