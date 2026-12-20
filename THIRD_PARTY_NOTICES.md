# 第三方组件与素材许可（Third-Party Notices）

本仓库**代码**采用 MIT 许可证（见 [LICENSE](LICENSE)）。以下随仓库分发或随 APK 打包的第三方组件、模型与素材，分别遵循其上游许可证；本项目不改变这些许可证，也不对其作任何担保。

## 随仓库分发的模型与二进制素材

| 组件 | 位置 | 来源 / 上游 | 许可证 |
|---|---|---|---|
| BGE small 中文嵌入模型（int8 ONNX） | `assets/models/bge-small-zh-int8.onnx` | `BAAI/bge-small-zh-v1.5` 的社区 int8 转换版（`Xenova/bge-small-zh-v1.5` 的 `onnx/model_int8.onnx`） | MIT（BAAI / FlagEmbedding） |
| BGE tokenizer | `assets/models/bge-tokenizer.json` | 同上 | MIT |
| PP-OCRv6 small int8 文本检测/识别模型 | `assets/models/ocr/small-int8/det.mnn`、`rec.mnn`、`dict.txt` | PaddleOCR / PaddlePaddle 的 PP-OCRv6 small int8 模型；MNN 格式由 RustO 项目提供（`rusto_flutter` 模型包） | Apache-2.0（PaddleOCR） |
| RustO 原生推理库（arm64-v8a） | `android/app/src/main/jniLibs/arm64-v8a/librusto.so` | `byrizki/rusto-rs` v0.4.1 Release 的 `rusto-android-arm64-v8a.tar.gz`（SHA256 与官方 `SHA256SUMS` 一致） | MIT（RustO）；其内置的 MNN 运行时为 Apache-2.0 |
| RustO 原生推理库（x86_64，模拟器用） | `android/app/src/main/jniLibs/x86_64/librusto.so` | `byrizki/rusto-rs` v0.4.1 Release 的 `rusto-android-x86_64.tar.gz`（SHA256 与官方 `SHA256SUMS` 一致） | MIT（RustO）；其内置的 MNN 运行时为 Apache-2.0 |
| SQLCipher 原生库（由 `sqlite3` 3.9.3 构建钩子下载） | 打包进 APK（`libsqlcipher.so`） | SQLCipher（Zetetic） | BSD-style（SQLCipher） |
| sqlite-vector 扩展库 | `android/app/src/main/jniLibs/arm64-v8a/libsqlite_vector.so`、`android/app/src/main/jniLibs/x86_64/libsqlite_vector.so`；宿主测试用 `tool/native/vector_windows_x64.dll` | [sqliteai/sqlite-vector](https://github.com/sqliteai/sqlite-vector) v1.2.0（官方 pub 包 `sqlite_vector` 1.2.0 内 `native_libraries`：`vector_android_arm64.so` / `vector_android_x64.so` / `vector_windows_x64.dll` 重命名后随仓库分发；完整许可文本见 [licenses/Apache-2.0.txt](licenses/Apache-2.0.txt)） | Apache-2.0 |
| ONNX Runtime（由 `flutter_onnxruntime` 提供） | 打包进 APK（`libonnxruntime.so`） | Microsoft ONNX Runtime | MIT |
| Flutter 引擎 / Dart SDK | 打包进 APK（`libflutter.so` 等） | Flutter / Dart 项目 | BSD-3-Clause |

> 模型和二进制文件的上游版权归各自作者所有；再分发或商用前请以上游仓库的 LICENSE 原文为准。Apache-2.0 组件（sqlite-vector、cryptography、flutter_timezone、MNN、PaddleOCR/PP-OCRv6 模型）的许可全文见 [licenses/Apache-2.0.txt](licenses/Apache-2.0.txt)。

## 运行时依赖库（主要直接依赖）

| 组件 | 用途 | 许可证 |
|---|---|---|
| `material_ui` / `go_router` / `image_picker` / `path_provider` / `flutter_localizations` | UI / 路由 / 图片选择 / 路径 / 本地化 | BSD-3-Clause（Flutter Authors） |
| `file_selector`（含 `file_selector_android` / `file_selector_ios` / `file_selector_web` / `file_selector_platform_interface` / `cross_file`） | 发票/保单重要附件（图片与 PDF）文件选择 | BSD-3-Clause（Flutter Authors） |
| `drift` / `drift_flutter` | 本地 SQLite ORM | MIT（Simon Binder） |
| `flutter_local_notifications` | 本地通知 | BSD-3-Clause（Michael Bui） |
| `timezone` / `flutter_timezone` | 时区与本地时区 | BSD-3-Clause / Apache-2.0 |
| `workmanager` | 后台周期补算任务 | MIT（vrtdev / Flutter Community） |
| `cryptography` | 备份 AES-256-GCM / PBKDF2 / Argon2id / HKDF | Apache-2.0 |
| `crypto` / `http` / `intl` / `path` | 哈希 / HTTP / 格式化 / 路径 | BSD-3-Clause（Dart 项目） |
| `flutter_onnxruntime` | BGE 向量推理 | MIT（MASIC AI）+ ONNX Runtime（MIT） |
| `rusto_flutter` / `rusto` | 本地 OCR 推理 | MIT（RustO Contributors） |
| `archive` | zip 备份 / 恢复 | MIT（Brendan Duncan） |
| `flutter_secure_storage` | 密钥/API Key/云同步令牌与口令安全存储 | BSD-3-Clause（German Saprykin） |
| `local_auth` | 生物识别/设备凭证应用锁（Android 侧使用 `FlutterFragmentActivity` 与 AppCompat 主题） | BSD-3-Clause（Flutter Authors） |
| `androidx.appcompat:appcompat` | Android AppCompat 主题（local_auth 要求） | Apache-2.0（Android Open Source Project） |
| `com.tom-roush:pdfbox-android` | 电子 PDF 文本层提取（附件识别优先文本层） | Apache-2.0（Apache PDFBox / Tom Roush） |
| `qr_flutter` / `qr` | 同步密钥二维码生成 | BSD-3-Clause（Luke Freeman / Dart QR project authors） |
| `mobile_scanner` | 同步密钥二维码扫码（相机） | BSD-3-Clause（Julian Steenbakker）；Android 端依赖 Google ML Kit Barcode Scanning（专有，受 Google ML Kit 条款约束）与 AndroidX Camera（Apache-2.0） |
| `cupertino_icons` | 图标 | MIT（Vladimir Kharlampidi） |
| 开发依赖：`drift_dev`（MIT）、`build_runner` / `flutter_lints`（BSD-3-Clause） | 代码生成 / lint | 各自包内 LICENSE |

完整依赖及锁定版本见 [pubspec.lock](pubspec.lock)；每个 Dart/Flutter 包的许可证全文随包保存在 pub 缓存 / 包归档内。应用内「关于 / 开源许可」页通过 Flutter 的 `LicenseRegistry` 汇总展示依赖许可。

## 说明

- 应用不包含任何第三方用户的个人数据；仓库内的测试记录、截图等为本地测试产物。
- 若发现遗漏的第三方署名或许可信息，请指出，我们会尽快补充。
