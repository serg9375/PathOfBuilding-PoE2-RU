"""Нарезка скриншотов обхода интерфейса по областям сцен (shots.tsv) для просмотра.

Для каждой записи shots.tsv вырезает область (в единицах интерфейса PoB, масштаб берётся из размера PNG)
и сохраняет в <каталог>/crops/<файл>. Полноэкранные снимки уменьшаются до ширины 1872.
Запуск: python -I ru/tools/audit_shots.py <каталог отчёта> [--sheet N]
  --sheet N: дополнительно склеивает мелкие кадры (ширина < 700) по N штук в листы sheets/NN.png с подписями.
"""

import argparse
import csv
from pathlib import Path

from PIL import Image, ImageDraw


def main():
	ap = argparse.ArgumentParser()
	ap.add_argument("dir", type=Path)
	ap.add_argument("--sheet", type=int, default=0)
	ap.add_argument("--first", type=int, default=0, help="только записи с этого номера")
	args = ap.parse_args()
	crops = args.dir / "crops"
	crops.mkdir(exist_ok=True)
	rows = list(csv.reader((args.dir / "shots.tsv").open(encoding="utf-8", newline=""), delimiter="\t", quoting=csv.QUOTE_NONE))[1:]
	small = []
	for r in rows:
		if len(r) < 8:
			continue
		name, scene, sw, sh, x, y, w, h = r[:8]
		src = args.dir / "shots" / name
		if not src.exists():
			continue
		if int(name.split("-")[0]) < args.first:
			continue
		im = Image.open(src).convert("RGB")
		k = im.width / float(sw)
		x0, y0 = max(0, int(float(x) * k)), max(0, int(float(y) * k))
		x1, y1 = min(im.width, int((float(x) + float(w)) * k)), min(im.height, int((float(y) + float(h)) * k))
		c = im.crop((x0, y0, x1, y1))
		if c.width > 1900:
			c = c.resize((1872, int(c.height * 1872 / c.width)), Image.LANCZOS)
		c.save(crops / name)
		if c.width < 700 and args.sheet:
			small.append((name, scene, c))
	if args.sheet and small:
		sheets = args.dir / "sheets"
		sheets.mkdir(exist_ok=True)
		for i in range(0, len(small), args.sheet):
			group = small[i:i + args.sheet]
			width = max(c.width for _, _, c in group) + 8
			height = sum(c.height + 18 for _, _, c in group)
			sheet = Image.new("RGB", (width, height), (40, 40, 60))
			d = ImageDraw.Draw(sheet)
			yy = 0
			for name, scene, c in group:
				d.text((4, yy + 3), scene[:100], fill=(255, 255, 0))
				sheet.paste(c, (4, yy + 18))
				yy += c.height + 18
			sheet.save(sheets / f"{i // args.sheet + 1:02d}.png")
	print(f"Кадров: {len(rows)}, мелких: {len(small)}")


if __name__ == "__main__":
	main()
