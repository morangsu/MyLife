#!/usr/bin/env python3
"""Generate photo-style receipt/invoice OCR evaluation images with ground truth.

These are synthetic photo-style cases (perspective/rotation/shadow/blur/noise/JPEG) meant
to exercise the on-device OCR + parser pipeline without shipping personal documents.
Real photos must stay local (privacy) and can use the same ground_truth.json schema.
"""
import argparse
import json
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont


def _font(size, bold=False):
    candidates = [
        Path(r"C:\Windows\Fonts") / ("msyhbd.ttc" if bold else "msyh.ttc"),
        Path(r"C:\Windows\Fonts") / "simhei.ttf",
        Path("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"),
        Path("/System/Library/Fonts/PingFang.ttc"),
    ]
    for p in candidates:
        if p.exists():
            try:
                return ImageFont.truetype(str(p), size)
            except Exception:
                pass
    return ImageFont.load_default()


def _base_document(case):
    img = Image.new("RGB", (1000, 1400), "white")
    d = ImageDraw.Draw(img)
    title_font = _font(46, True)
    body_font = _font(32)
    y = 80
    d.text((70, y), case["title"], fill="black", font=title_font)
    y += 90
    for line in case["lines"]:
        d.text((70, y), line, fill="black", font=body_font)
        y += 62
    return img


def _photo_effect(img, effect, seed):
    rnd = random.Random(seed)
    if effect == "clean":
        return img
    if effect == "shadow":
        img = img.rotate(-2.5, expand=True, fillcolor="white", resample=Image.Resampling.BICUBIC)
        shade = Image.new("L", img.size, 0)
        dd = ImageDraw.Draw(shade)
        w, h = img.size
        dd.polygon([(int(w * 0.55), 0), (w, 0), (w, h), (int(w * 0.25), h)], fill=95)
        shade = shade.filter(ImageFilter.GaussianBlur(35))
        dark = Image.new("RGB", img.size, (35, 30, 25))
        return Image.composite(dark, img, shade)
    if effect == "blur_noise":
        img = img.filter(ImageFilter.GaussianBlur(1.1))
        px = img.load()
        for _ in range(18000):
            x = rnd.randrange(img.width)
            y = rnd.randrange(img.height)
            r, g, b = px[x, y]
            n = rnd.randint(-22, 22)
            px[x, y] = (max(0, min(255, r + n)), max(0, min(255, g + n)), max(0, min(255, b + n)))
        return img
    if effect == "perspective":
        w, h = img.size
        shear = 0.045
        img = img.transform((int(w * 1.06), int(h * 1.04)), Image.Transform.AFFINE,
                            (1, shear, -0.03 * w, 0.015, 1, -0.01 * h),
                            resample=Image.Resampling.BICUBIC, fillcolor="white")
        img = img.rotate(3.0, expand=True, fillcolor="white", resample=Image.Resampling.BICUBIC)
        return img
    return img


CASES = [
    {
        "id": "zh_receipt_clean",
        "doc_kind": "receipt",
        "language": "zh",
        "title": "星河便利店",
        "lines": ["商户：星河便利店", "日期：2026-12-18", "发票号码：12345678", "矿泉水 ¥3.00", "面包 ¥12.50", "合计 ¥35.50"],
        "effects": ["clean"],
        "ground_truth": {"merchant": "星河便利店", "local_date": "2026-12-18", "invoice_no": "12345678", "amount_cents": 3550},
    },
    {
        "id": "zh_receipt_shadow",
        "doc_kind": "receipt",
        "language": "zh",
        "title": "云帆生活超市",
        "lines": ["商户：云帆生活超市", "日期：2026-12-19", "发票号码：20261219001", "牛奶 ¥12.00", "鸡蛋 ¥18.00", "水果 ¥56.00", "合计 ¥86.00"],
        "effects": ["shadow"],
        "ground_truth": {"merchant": "云帆生活超市", "local_date": "2026-12-19", "invoice_no": "20261219001", "amount_cents": 8600},
    },
    {
        "id": "zh_invoice_skew",
        "doc_kind": "invoice",
        "language": "zh",
        "title": "电子发票（普通发票）",
        "lines": ["发票号码：24312000000123456789", "购买方信息", "名称：上海星河科技有限公司", "销售方信息", "名称：北京云帆商贸有限公司", "合计金额 ¥100.00", "税额 ¥13.00", "价税合计 ¥113.00"],
        "effects": ["perspective"],
        "ground_truth": {"invoice_no": "24312000000123456789", "buyer": "上海星河科技有限公司", "seller": "北京云帆商贸有限公司", "tax_cents": 1300},
    },
    {
        "id": "en_invoice_blur",
        "doc_kind": "invoice",
        "language": "en",
        "title": "INVOICE",
        "lines": ["Invoice No: INV-2026-0042", "Bill To: Acme Trading Ltd.", "Seller: Bright Office Supply Inc.", "Subtotal: 100.00", "Tax: 13.00", "Total: 113.00"],
        "effects": ["blur_noise"],
        "ground_truth": {"invoice_no": "INV-2026-0042", "buyer": "Acme Trading Ltd.", "seller": "Bright Office Supply Inc.", "tax_cents": 1300},
    },
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=None, help="output directory (default: <repo>/build/ocr_eval_photos)")
    args = ap.parse_args()
    root = Path(__file__).resolve().parents[1]
    out = Path(args.out) if args.out else root / "build" / "ocr_eval_photos"
    images = out / "images"
    images.mkdir(parents=True, exist_ok=True)
    manifest = []
    for ci, case in enumerate(CASES):
        for ei, effect in enumerate(case["effects"]):
            img = _photo_effect(_base_document(case), effect, ci * 100 + ei)
            name = case["id"] + ("_" + effect if len(case["effects"]) > 1 else "") + ".jpg"
            path = images / name
            img.save(path, "JPEG", quality=84 if effect != "clean" else 94)
            manifest.append({
                "id": case["id"] + "_" + effect,
                "image": str(path.relative_to(out)).replace("\\", "/"),
                "doc_kind": case["doc_kind"],
                "language": case["language"],
                "effects": [effect],
                "ground_truth": case["ground_truth"],
                "source": "synthetic-photo-style",
            })
    (out / "ground_truth.json").write_text(json.dumps({"cases": manifest}, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"generated {len(manifest)} cases in {out}")


if __name__ == "__main__":
    main()
