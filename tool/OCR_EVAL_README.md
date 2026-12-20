# OCR 票据照片评测集

本目录用于在**不把用户隐私票据提交进仓库**的前提下评测 OCR 与字段解析。

## 数据集分层

- `tool/ocr_eval_corpus.py`：生成确定性的**照片风格合成票据**（旋转/透视/阴影/模糊/噪声/JPEG 压缩），并输出 `ground_truth.json` 与图片；默认输出到仓库 `build/ocr_eval_photos/`（已被 .gitignore 忽略）。
- `tool/ocr_eval_real/`（本地自建，不入库）：把真实票据照片放在该目录，并按 `ground_truth.json` 的 schema 写 `ground_truth.json`。仓库不包含任何真实个人票据图片。

## 本地运行

```powershell
python tool/ocr_eval_corpus.py
```

然后用 App 的 OCR 入口（系统分享图片到 MyLife，或 OCR 页选图）逐张识别，按 `ground_truth.json` 记录每张图的可读性、识别字段与是否需人工修正。当前仓库提供生成器、语料 schema 与流程；真实票据照片的准确率统计需在你本机用真实照片补跑，仓库不声称已有真实照片评测结果。

## 评测字段

- 票据：`merchant` / `local_date` / `invoice_no` / `amount_cents`
- 发票：`invoice_no` / `buyer` / `seller` / `tax_cents`
- 保单：`policy_no` / `insurer` / `coverage_cents` / 保障期间

## 说明

- 合成用例主要防止 OCR/解析回归（尤其是旋转、阴影、模糊、噪声、中英文混用）。
- 真实照片评测仅在本地进行，不上传、不入库、不写入日志。
