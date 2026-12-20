> 历史项目记录（从 README 归档，包含 Round 1–153 的实现与验证流水；新文档见 README.md 与 docs/）。

# MyLife · 生活管理 App

> Flutter 实现，按《生活管理 App 技术设计文档》v0.8 与 `ui-design-spec/` 的 HTML UI 参考稿落地。
> 当前进度：**M1a 主干 + M1b（BGE 语义检索 + sqlite-vector、OCR 拍照成账与分享）+ M2（AI 安全层/云端 AI/成本防护、备份加密、SQLCipher、加密云同步）+ GitHub 调研 Top10 优化已全部实现**；已在 Android 16（API36）x86_64 模拟器实测主要流程、通知/后台、OCR、AI 全链路、备份/加密、SQLCipher、DB v1→v2 迁移与新增页面；**305 个单测（Round 61 继续拆分备份表映射/合并阶段并迁移日记编辑/分类页文案；全量 305/305 通过，含 backup_crypto_test 10 个）、analyze 0 error/0 warning**；**Round 36 安全加固：关闭系统备份、备份/云同步 KDF 升级 Argon2id、本地备份默认强制 ≥12 位口令、OCR 图片落盘 AES-256-GCM 加密、明文导出确认**。；**Round 37：云同步改用应用生成的 256-bit 高熵随机密钥 + 二维码/复制分享/扫码/粘贴导入，v3 HKDF+AES-GCM**。；**Round 38 性能优化：首帧前移（bootstrap 引导页）、数据库状态快路径/同步小文件 IO/显式路径复用、预热与锁预读并行、时间轴懒列表+并行查询、去掉底栏实时模糊、暖色启动页与 Android 12 Splash 配色**；**Round 39 性能优化：时间轴 30 天窗口分页 + 骨架屏 + 派生数据缓存 + 标签异步全量；备份/恢复/云同步（JSON/zip/加解密）与语义检索 Dart 回退迁出主 isolate（软删过滤下推 SQL）；新增 10k 合成基准与 integration_test 性能脚本**；**Round 41a/41b：增量同步（18 表字段级合并+墓碑+gid+v3 加密清单/基线/增量；启动首帧一次+10s/60s 合并自动同步；云同步页自动开关/状态/重试；手动上传重建基线/合并与覆盖恢复适配）；schemaVersion 5 附件表；发票/保单图片与 PDF 加密附件上传/下载（`media/<sha256>.bin` + `media-index.bin`）、系统查看器打开**；**Round 42 同步可靠性与附件体验优化：新设备手动恢复识别云端增量清单；自动同步仅前台运行（后台暂停、回前台补同步/重试）；图片附件应用内解密缩放预览不落明文，启动清理 PDF 预览残留**；**Round 43–46：CAS 条件写、增量基线压缩与旧对象/墓碑/媒体 blob 清理；WorkManager 后台周期增量同步 + 跨 isolate 锁；附件纳入旧版备份/合并恢复/Markdown 导出/回收站；Android PdfRenderer 应用内 PDF 预览 + OCR 文本与发票/保单字段确认应用**；**Round 40 健康模块：纯本地食物库 + 饮食/运动记录 + AI 记录工具，接入时间轴/日记/记一笔快捷入口、搜索/语义索引、备份 v3/云同步、回收站与 Markdown 导出，schemaVersion 3（v2→v3 迁移重建 CHECK）**。详见下方验证记录。
>
> 许可：代码采用 MIT（[LICENSE](LICENSE)）；模型/原生库与第三方依赖许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 快速开始

```bash
cd MyLife
flutter pub get
flutter run                 # 连接 Android 设备/模拟器
flutter test                # 271 个单测
flutter analyze             # 0 error / 0 warning
flutter build apk --debug --target-platform android-arm64
```

> 本机注意：
> - `dl.google.com` 不可达：已用用户级 `~/.gradle/init.d/mirrors.gradle` 把 google()/mavenCentral() 重写到阿里云镜像（对所有构建生效）。
> - 构建 APK 需带 `--target-platform android-arm64`：sqlite3 3.9.3 的构建钩子默认要为各 ABI 下载预编译库，本机只有 arm64 缓存且 GitHub 不可达。`librusto.so`（OCR）也只有 arm64-v8a。
> - `flutter_local_notifications` 固定 `^22.3.3`（23.x 要求 compileSdk 37，而工程/模板编译 36；与 `paper_space` 同款约束）。
> - `android/gradle.properties` 加 `kotlin.incremental=false`（本机 Kotlin 增量缓存关闭失败）。
> - Android 模拟器为 x86_64 镜像：模拟器验证用 `flutter build apk --debug --target-platform android-x64`（AVD `Pixel8_API36` 在 `D:\Android\.android\avd`，需设 `ANDROID_AVD_HOME`）；arm64 APK 用于真机/交付。
> - release 体积基线：`flutter build apk --release --target-platform android-arm64`（模板默认 debug 签名，仅本地自用；分发需配置正式签名）。
> - `android/app/src/debug/AndroidManifest.xml` 仅在 debug 构建允许 cleartext HTTP（用于 `tool/mock_ai_server.mjs` 本地 AI 联调）；release 不允许明文 HTTP。
> - SQLCipher 原生库由 `sqlite3` 3.9.3 构建钩子从 GitHub Releases 下载（`hooks.user_defines.sqlite3.source: sqlcipher`）：本机本次构建成功取得 Windows x64 `sqlcipher.dll` 与 Android arm64 `libsqlcipher.so`。

## 已实现

| 模块 | 内容 |
|---|---|
| 核心 | `Money`（int 分、解析/格式化/上限 1×10^12 分、余数分配 `Allocation`）、`Clock`/`FakeClock`、`MonthDay.clamp` 与 `nextBilling`、暖玫主题令牌（`paperLight` / `paperDark`，见主题说明）、通用组件 |
| 数据库 | Drift 24 张表对应 §5.1 DDL（CHECK 约束、部分唯一索引、循环外键），`schemaVersion = 5`（v2→v3 健康表/CHECK 重建；v3→v4 增量同步 `sync_items` 本地影子表；v4→v5 `attachments` 重要附件表并迁移既有发票图片路径） |
| 记账 | 流水列表、记一笔、详情/编辑、退款（事务内防超额）、分类管理（归档不物理删）、预算（去抖提醒）、报表（占比/净额/还款隔离） |
| 回本 | 按次数/按时间摊薄、余数分配 S(k)、打卡、改金额重算（RFC-007）、取消 |
| 待办 / 日记 | 待办 CRUD/完成/归档/改截止日重置提醒；日记一天一篇（软删后复活） |
| 信用卡 | 卡片（仅后四位）、占位账单（应还额可 NULL、短月 clamp）、编辑、还款生成 transfer（不计收支/预算）、逾期检查 |
| **订阅管理** | `/subscriptions`：订阅列表（周期/金额/下次扣费日/状态/已提醒标记）；`/subscriptions/new` 新增（金额、周/月/季/年周期、下次扣费日、分类、自动续费标记）；`SubscriptionRepository.create/renew/cancel`：新建写 expense/subtype=subscription 流水 + 附属行；「确认续费」生成新支出流水并按周期推进 `next_billing_at`（RFC-003 clamp）、重置 `remind_sent_at=NULL`；取消仅置 status=cancelled 不删历史流水；**到期仅提醒，绝不自动落账** |
| **保险管理** | `/insurance` 列表 + `/insurance/new` 新增：`InsuranceRepository` 写 `expense/subtype=insurance` 流水 + `insurances` 附属行（保单号/保险公司/保额/保障起止/备注/分类/标签，不复制金额）；校验保费/保额 >0、日期格式 YYYY-MM-DD、结束不早于开始；删除=软删流水进回收站（附属行保留）；账目详情对 `subtype=invoice` 展示发票信息（发票号/销售方/图片路径） |
| **发票管理** | `/invoices`：`InvoiceRepository`（invoices join 活跃流水，金额/日期取自流水；`watchAll` 倒序、`getByTransaction`、`update` 去空白/空串存 null/税额清空、`remove` 软删流水进回收站保留附属行）；页面支持按发票号/销售方/备注过滤、查看流水、删除确认；设置页「发票管理」入口；账目详情 `subtype=invoice` 展示发票号/销售方/图片路径 |
| 时间轴 / 标签 / 搜索 | 首页跨模块时间轴 + 标签筛选、标签重命名/删除同步、关键词搜索 + 语义检索模式 |
| 设置 / 备份 | 外观、zip 导出、两阶段 ID 重映射恢复、关于/许可 |
| 提醒与后台调度 | `CatchUpService`（账单补建/逾期/待办/订阅/预算去抖）；`LocalNotificationService`（`zonedSchedule` 精确通知，降级非精确；权限申请）；`workmanager` 周期 catchUp；启动 bootstrap；写流水触发预算通知；`/reminders` 页面 |
| 回收站 | `/trash` 统一回收站：流水/待办/日记/信用卡/账单；恢复；彻底删除（清理附属表/embedding/audit，断开循环外键）；清空 |
| 备份加密（RFC-018 / Round 36） | 默认至少 12 位口令：AES-256-GCM 加密 zip 为 `.backup`，**Argon2id（t=3, m=64 MiB / 65536 KiB, p=4，16 字节随机盐、12 字节随机 nonce）**；兼容旧 v1 PBKDF2-HMAC-SHA256（≥100k）备份解密；明文 zip 需在对话框明确勾选“仍要导出明文 zip”；错误口令/篡改/参数越界拒绝 |
| **本地加密（SQLCipher）** | `pubspec` hooks `sqlite3: source: sqlcipher`（SQLCipher 4.21.0 community，Windows 测试实测 / Android arm64 `libsqlcipher.so` 已打包）；`AppDatabase.open(cipherKey)` 经 `DriftNativeOptions.setup` 执行 `PRAGMA key`（key 转义单引号）；`DbEncryptionService` 两阶段切换状态机（plain/enabling/encrypted/disabling/disabled；默认自动启用并迁移旧明文库，显式关闭写入 disabled）：启用=ATTACH+`sqlcipher_export` 生成加密副本 `.enc.tmp` + 随机 256-bit 密钥存系统安全存储；关闭=导出明文副本 `.plain.tmp`；`resolveKeyOnStartup` 在下次启动替换主库/清 `-wal/-shm/-journal`/结算状态；副本丢失回退明文清理残留密钥、encrypted 缺密钥报错；`/settings/encryption` 页面（状态徽标、SQLCipher 版本、启用/关闭确认、重启提示）；`main()` 与 WorkManager 后台 isolate 均走 `openAppDatabase()` |
| AI 安全层（M2 基础） | `tools_registry.dart` 单一真相源（工具清单/字段白名单/`sideEffects`/`postCommitHooks`；无 delete/auth 工具）；`AiToolExecutor`（6 个写工具；字段剥离、回本金额拒绝、当天日记追加；业务+审计同事务；`enqueueEmbedding` 触发语义索引）；`AiAuditService`（筛选、回滚 create=用户软删、更新回滚前比对 `updated_at`、冲突时部分回滚）；`/ai/audit` 页面 |
| BGE 语义检索（M1b，降级路径） | 内置 `bge-small-zh-int8.onnx` + tokenizer；`BgeTokenizer`、`BgeEmbedder`（`flutter_onnxruntime`，mean pooling + L2 归一，512 维，延迟加载）；`chunkText`（断句优先、`chunk_hash` 去重）；`SemanticIndexService`（三模块索引、hash 复用向量、软删过滤、query 加 `bgeQueryPrefix`、Dart 侧余弦全量扫描）；写入后异步自动索引；`/semantic` 管理页；搜索页「语义检索」模式 |
| OCR 拍照成账（M1b） | `rusto_flutter`（Rust + MNN，PP-OCRv6 small int8，模型内置 + `librusto.so` arm64）；`OcrEngine` 后台 isolate；`ReceiptParser` 本地正则提取金额/日期/商户/发票号/税号；`OcrSaveService`（同金额+同日期查重、`transaction(source=ocr)`、发票号→`subtype=invoice` + `invoices` 行、图片私有目录相对路径）；`/ocr` 页面（票据成账/通用取字、拍照/相册、字段确认、失败重拍/手动录入）；L-02「拍照记账」入口 |
| 云端 AI 助手（M2） | `AiClient` 抽象 + `OpenAiCompatibleClient`（默认 `https://api.deepseek.com/chat/completions`、`deepseek-chat`、Bearer key、`json_object`）；`AiChatService`（系统提示红线+工具清单+JSON schema、最近 8 轮历史、`<untrusted_data>` 语义检索上下文隔离与日记可读范围、非法输出重试一次后降级、只执行注册表写工具）；**`AiCostGuard`**：输入截断（默认 1000 字符）、每分钟请求限流（默认 20 次/分钟）、无副作用回复 60 秒短缓存（含写操作的回复不缓存，避免重复执行）；**对话历史持久化**（`AiChatHistoryStore`，最近 100 条：文本 + 工具动作结果/撤销状态/待确认动作/token 用量）；**写操作二次确认开关**（RFC-014，默认关；开启后 `/ai` 先展示待执行动作，用户点「确认执行」才落库，可取消）；`AiConfigStore`（`flutter_secure_storage`）；`/ai` 对话页（快捷指令、工具结果卡片与即时「撤销」、冲突部分回滚）；`/ai/settings`（含清空对话记录）；流式输出与取消（`StreamingAiClient` + `AiCancelToken`）；token 用量统计（`AiUsageStore` 本机累计调用次数与 prompt/completion/total tokens，AI 设置页展示/清空，并可按可配置输入/输出单价本地估算费用）；Android `INTERNET` 权限 |
| **设置页 AI 分组（S-01）** | AI 总开关关闭时「AI 助手」「AI 审计日志」置灰并提示到「AI 设置」开启，AI 设置行保持可进入且副标题提示；AI 保存配置后通过 `notifyChanged` 即时刷新；`AppServices` 支持注入 `aiStore`（测试用 `MemoryKeyValueStore`） |
| **云同步（S-05，WebDAV / GitHub / Gitee）** | `/settings/cloud-sync`：`/settings/cloud-sync` 开关（默认关）、WebDAV / GitHub / Gitee 三选一配置与令牌/密码（仅存系统安全存储）；**应用生成 256-bit 高熵随机同步密钥**（`mylife-sync-key:v1:…`，只存安全存储；显示/复制/显示二维码/扫码导入/粘贴导入/重新生成）；上传前 `HKDF-SHA256 + AES-256-GCM`（v3）加密为 `.backup`；合并恢复/覆盖恢复/旧版口令恢复（兼容 v1/v2 远端备份） |
| 测试 | 305 个单测：Money、Clock/clamp、Allocation、Ledger/Refund/预算去抖/标签、Repayment、Credit、Todo/Journal、Backup 两阶段恢复与加密、CatchUp、回收站、AI 工具红线/审计回滚/对话/成本/用量/二次确认/分类建议、BGE tokenizer/语义索引/sqlite-vector、OCR 解析/查重（SHA-256/商户归一化/发票号）/成账、订阅与统计/提前提醒、保险、发票、SQLCipher、同步随机密钥/二维码校验、媒体文件加密（LocalMediaCipher）、Argon2id/旧版 PBKDF2 备份兼容、widget 回归、云同步 S-05、设置 AI 组；新增：日记草稿/心情精力/字数与连续统计、待办重复与子任务、预算历史对比与预算提醒、导出 CSV/Markdown/Beancount、应用锁、备份合并恢复、加密云同步（WebDAV/GitHub/Gitee、MockClient + 真实服务临时联调）、AI occurred_at ISO/字符串容错、GitHub Blob 回退、Gitee 空数组缺失；Round 39 新增时间轴窗口分页/旧数据回退/标签全量/加载更多 widget、备份 isolate（明文/密钥/Argon2 低参数）、语义 isolate 与 inline 一致性/扫描函数 |

## 尚未实现 / 未验证

- **云端 AI 真实 DeepSeek API 已用临时测试 Key 实测通过（2026-12-20：HTTPS + Bearer + JSON reply/actions 解析 + usage；测试 Key 仅存在于进程环境，项目内无密钥残留）**；已用本机 OpenAI 兼容 mock 服务器（`tool/mock_ai_server.mjs`）+ 模拟器实测真实 HTTP 全链路：AI 设置页保存 Base URL/模型/API Key（安全存储）、Bearer 鉴权、POST `/chat/completions`、JSON 解析、工具白名单执行 `createTransaction`、即时撤销（流水进入回收站、账目合计恢复）、mock 返回 usage；成本防护为本地截断/限流/缓存 + token 用量计数与可配置单价费用估算；撤销在对话内工具卡片上（非任意写入后全局 Snackbar）；对话历史已持久化文本、工具动作结果/撤销状态、待确认动作与 usage（Round 53），并接入 SSE 流式输出与取消。
- **OCR**：x86_64 模拟器已端到端验证（官方 RustO v0.4.1 x86_64 库，SHA256 校验通过；仓库 arm64 版与官方 arm64 release SHA256 一致）：中文小票→识别 1225ms/6 blocks→字段提取→确认成账+发票；系统分享 `ACTION_SEND image/*` 冷/热启动实测进入确认页；`flutter_deeplinking_enabled=false` 避免 data URI 误路由；**优化 1**：重复检测改为分层（同一图片 SHA-256 → 发票号 → 商户归一化+金额+日期 → 未填商户/发票号时回退金额+日期），并叠加 BGE 语义相似（≥0.62）；发票附属行存 `imageSha256` 与图片路径（无发票号但有图也存）；真实照片准确率/系统分享真机仍未系统评测；arm64 真机已用合成复杂扫描 PDF 验证（Round 47），并新增图片附件 OCR（Round 49）。
- **BGE 推理 / 语义检索**：x86_64 模拟器已验证 ONNX 运行时加载、自动索引、语义检索与 `sqlite-vector` 路径（`[perf] semantic_search_ms=768 backend=sqlite_vector hits=8`）；**优化 5**：检索增加 `entityTypes`/`excludeKey` 过滤并在 SQL 路径下推（软删 EXISTS、类型 IN、排除实体），新增 `findSimilarText` / `findSimilarToEntity`，OCR 确认页接入语义重复提示（≥0.62，失败忽略）、账目详情新增「相似流水推荐」；arm64 release 真机已验证（Round 47：sqlite-vector 重建/检索、加密库降级 Dart 余弦）；SQLCipher 加密库自动降级 Dart 余弦（S-02 兼容结论）；语义分类仍为本地启发式建议（AI 分类建议不写库）。
- **通知与后台**：模拟器已验证通知权限系统弹窗、精确闹钟（未授权降级/授权已允许）、订阅创建→重启 bootstrap 后 `dumpsys alarm` 出现 `RTC_WAKEUP`、WorkManager 周期任务注册执行、待办到期实际弹出（`NotificationRecord`，channel `mylife_reminders`/到期提醒，importance=4，文本「remind test」）；**设备重启后自动重排已验证**：`adb reboot` 后不打开 App，`ScheduledNotificationBootReceiver` 被 BOOT_COMPLETED 唤起（logcat：`Start proc … for broadcast {…ScheduledNotificationBootReceiver}`），约 10–12s 后 12 个 `RTC_WAKEUP` 提醒全部恢复（`scheduled_notifications.xml` 持久化），WorkManager 的 `RescheduleReceiver` 同样收到 BOOT_COMPLETED；无 Flutter/SQLite 错误。Doze：`dumpsys deviceidle force-idle` 下精确提醒仍可触发（见 Round 27）；真实长时间 Doze 维护窗口未长时观察。
- **SQLCipher**：Windows 测试 + Android x86_64 模拟器端到端已验证（启用→生成加密副本→待重启→重启后已加密 4.21.0 community；关闭→生成未加密副本→重启→明文；无 Flutter/SQLite 错误）；arm64 release 真机已验证（Round 47 启用/关闭/重启与数据保留；Round 52 默认开启并自动迁移旧明文库）；切换需完全重启 App 才生效（未做应用内即时切换）；加密库上的 BGE 向量检索仍为 Dart 内存余弦扫描。
- **模拟器验证发现并修复的 3 个问题**：① WorkManager 后台 isolate 冷启动与主 isolate 并发打开 DB 导致 `database is locked` → `AppDatabase.open` 启用 `shareAcrossIsolates: true`；② `setState(() => _future = _load(...))` 箭头回调返回 Future，在 debug 触发断言使列表刷新失效（时间轴/交易详情/账单/日记/回收站/回本详情/AI 审计/语义索引/标签等 10 处）→ 改为块体先取 Future 再 setState，并新增 widget 回归测试；③ 分支页 FAB（记账/回本/待办/日记）被悬浮玻璃底栏遮挡 → FAB 上移 84dp。
- **云同步（已按用户要求实现加密文件级同步；Round 37 改为随机同步密钥）**：`/settings/cloud-sync` 支持 WebDAV / GitHub / Gitee 三选一：开启开关、填写非敏感配置（普通存储）与 WebDAV 密码/Token（系统安全存储，不写入配置/日志/导出）；同步加密密钥改为应用首次打开页面自动生成的 **256-bit 高熵随机密钥**（文本/二维码 `mylife-sync-key:v1:<base64url(32B)>`，仅存安全存储 `mylife.cloud_sync.sync_key`），支持显示密钥、复制、二维码展示（`qr_flutter`）、扫码导入（`mobile_scanner` 仅接受本应用格式）、粘贴导入与重新生成；上传前在内存用 `BackupService.exportEncryptedBytesWithKey`（**HKDF-SHA256（随机 16B salt）+ AES-256-GCM（随机 12B nonce）**，容器 version 3）生成加密 `.backup` 再 PUT/Contents API 上传，远端绝不明文；支持「上传加密备份」「合并恢复」「覆盖恢复」与「旧版口令恢复（兼容 v1/v2 PBKDF2/Argon2id 远端备份）」。风险提示：同步密钥等价于云端备份钥匙，丢失无法恢复；重新生成/覆盖不会清除 GitHub/Gitee 历史提交旧密文；二维码/剪贴板为 bearer 凭证。彻底退役旧密钥需换路径/仓库或清理历史。
- **保险/发票**：保险管理与独立发票管理页（`/invoices`：列表、关键词过滤、查看流水、删除软删）已实现；发票可由 OCR 写入并在账目详情展示发票号/销售方/图片路径；发票信息编辑 UI 已实现：`/invoices` 每条含「编辑」对话框（发票号/销售方/购买方/税额/图片路径；空税额清空），保存调用 `InvoiceRepository.update` 并刷新。
- **`categories.archived_at` 列**：v0.8 DDL 未列出，为落实 RFC-025 新增。
- **性能 / 包体积基线**：**按目标 ABI 过滤插件原生库**（`android/app/build.gradle.kts` 依据 `-Ptarget-platform` 设置 `ndk.abiFilters` + `packaging.jniLibs.excludes`，去掉 `flutter_onnxruntime` 等 AAR 夹带的其他 ABI）后：release arm64 **84.0MB**（88,089,854 bytes，≤200MB 目标；仅含 arm64-v8a 原生库：`libonnxruntime.so` 28.6MB、`libflutter.so` 11.3MB、`libapp.so` 10.2MB、`libsqlcipher.so` 4.8MB、`librusto.so` 2.4MB + BGE 23.9MB + OCR 模型 16.8MB）；release x64 92.6MB（97,091,294 bytes，含 x86_64 库、`librusto.so` 与 `libsqlite_vector.so`）；debug arm64 约 184–220MB（本次重建 231,031,456 B，kernel_blob 体积随构建波动）/ debug x64 约 184MB（192,944,862 B）。release 签名支持通过 `android/key.properties`（已由 `android/.gitignore` 忽略）配置正式 keystore，缺省回退模板默认 Android Debug 签名（仅本地自用，分发需配置正式签名）。冷启动（x64 模拟器）：release 2218–2873ms、debug 约 8.0–8.8s。BGE（debug x64 模拟器）：模型加载 355ms；passage embed 5–67ms（5–22 tokens）；首次 query embed 427ms（含加载）、后续 77ms；语义检索总计 126ms（扫描 5 chunks）。Flutter 帧耗时（debug x64 模拟器 swiftshader 软件渲染）：稳态 build avg 2.6–5.3ms / p90 3.7–10.9ms、raster avg 17–43ms（软件渲染不代表真机 GPU）；`dumpsys gfxinfo` 对 Flutter 显示 0 帧，改用 debug-only `PerfFrameMonitor`（`FrameTiming`）采集。arm64 真机 GPU 帧耗时与 OCR 推理耗时未测。

## 优化项与加密云同步（本轮实现，逐项）

| # | 优化项 | 实现要点 | 单测 |
|---|---|---|---|
| 1 | OCR 查重增强 | 图片内容 SHA-256、商户归一化（去空白/标点/企业门店后缀）、发票号、金额+日期分层；语义相似叠加 | ocr_dedupe_test |
| 2 | 日记草稿自动保存 + 离开提示 | AppSettings 存 `journal_draft:<date>`；800ms 防抖 + 生命周期落盘；重进恢复；返回 PopScope 提示（继续编辑/放弃/保存并离开） | journal_draft_test |
| 3 | 订阅统计 + 提前提醒可配 | 月均/年化/周期分布/最近扣费纯函数统计；`subscription_remind_days`（0–60，默认 3）在 CatchUp 收集与 upcoming 生效；页面「提醒设置」对话框与概览卡 | subscription_stats_test |
| 4 | 待办重复 + 子任务 | `todos.repeat_rule`（daily/weekly/monthly/yearly，完成生成下一次并保留规则）；`todo_subtasks` 表与编辑页勾选/添加/删除、列表进度与重复徽标 | todo_recurring_test |
| 5 | 语义查重/推荐 + SQL 下推 | `SemanticIndexService.search` 支持 entityTypes/excludeKey；SQL 侧软删 EXISTS/类型/排除；`findSimilarText`/`findSimilarToEntity`；OCR 语义重复与账目「相似流水推荐」 | semantic_vector_test |
| 6 | 预算历史对比 + 超支通知 | `LedgerRepository.budgetHistory` 近 4 个月总预算/分类合计/支出/接近与超支数；预算页月份切换与历史对比卡；80%/100% 去抖通知与预算页提示（原有链路测试补强） | budget_history_test |
| 7 | 导出 CSV/Markdown/Beancount | `ExportService` 只读导出（活跃数据），CSV 转义、Markdown（日记/待办/流水表）、Beancount 复式分录与元数据；设置页按钮写入 `exports/` 并预览复制 | export_test |
| 8 | 日记心情/精力 + 那年今日 + 统计 | `journals.mood/energy` 校验与读写；编辑页心情/精力选择并进入草稿；列表页统计卡（累计/本月/字数/连续/最长）、那年今日与卡片心情/精力/字数 | journal_stats_test |
| 9 | AI 分类建议（只建议不直写） | `CategorySuggester` 本地只读启发式（分类名匹配/历史相似备注/常用分类）；AI `createTransaction` 不带分类时仅在回复/结果追加建议、不自动写入；新增只读工具 `suggestCategory`；沿用二次确认与审计 | ai_category_suggest_test |
| 10 | 生物识别应用锁 + 备份合并恢复 | `AppLockService`/`AppLockGate`（local_auth，开关需验证、切后台重新上锁；local_auth 3.0.4 + FlutterFragmentActivity + AppCompat 主题）；`BackupService.mergeBackup` 在临时内存库解析后按自然键合并（流水/分类/卡/账单/发票/预算/待办+子任务/日记/标签），跳过向量/AI 审计/同步状态/预算去抖；备份 schema v2 保留新字段 | app_lock_test、backup_merge_test |
| 云同步 | 加密 WebDAV / GitHub / Gitee | 见上「尚未实现/未验证」云同步条：上传前 AES-256-GCM 加密、密钥/令牌系统安全存储、上传/合并恢复/覆盖恢复 | cloud_sync_test、cloud_sync_page_test |

**性能优化（Round 38，启动速度 / 首屏 / 掉帧）**：
  - **bootstrap-first 启动**：`main()` 立即 `runApp(MyLifeBootstrapApp)`，先绘制与原生 splash 同色的暖玫引导页（首帧 12–20ms，原 94–133ms），再异步 `openAppDatabase()` + DB 预热 `SELECT 1` + 并行预读应用锁开关 + 创建 `AppServices`，完成后切入 `MyLifeApp(initialLockEnabled: …)`；`AppLockGate` 支持 `initialEnabled`，首帧不再出现黑色加载遮罩。
  - **DB 打开快路径**：`DbEncryptionService` 的加密切换状态改存非敏感状态文件 `<db>.state`（旧版安全存储状态一次性迁移），**默认明文启动不再访问系统安全存储**；状态文件读写改用同步 IO（避免冷启动首次 async `dart:io` 初始化约 70ms）；`path_provider` 解析一次并通过 `AppDatabase.open(databasePath:)` 传入 drift isolate，避免后台重复解析；预热与锁读取并行。
  - **首屏**：`TimelinePage._load` 4 个初始查询改为 `Future.wait` 并行；日期分组列表改为 `ListView.builder` 惰性构建（只实例化可视项）；`AppShell` 底栏去掉 `BackdropFilter` 实时模糊（改为高不透明度暖玻璃色 + 边框，滚动时不再逐帧重算 blur）；`NormalTheme`/`LaunchTheme` 背景改为暖玫 `launch_bg`（亮 `#F8EEE9`/暗 `#1C1618`），新增 `values-v31` & `values-night-v31` 的 `windowSplashScreenBackground`/`windowSplashScreenAnimatedIcon`，消除白屏闪烁。
  - **可测性**：新增 `PERF_LOG=true` 编译期打点（`StartupTrace`、`PerfFrameMonitor`；正常 release 常量 false，零开销、无 `[perf]` 日志，已在最终包确认 `hasPerfLog=false`）。
  - **真机测量（荣耀/Android 13 arm64，root，用户授权解锁；release 正式签名）**：启动阶段（`PERF_LOG` 测量包）：bootstrap 首帧 12–20ms、db_warmed 101–114ms、内容首帧 135–180ms、timeline_painted 210–262ms；A/B 同机冷启动 `am start -W TotalTime`：优化前 591/602/596ms（中位 ~599）→ 优化后 536/561/537ms（中位 ~549，约低 8–10%）；最终正常 release 冷启动 513/563/581/621ms（设备状态波动；无 `[perf]` 日志、无错误）。帧耗时：时间轴滚动 build avg 1.1–1.5ms、p90 2.2–2.4ms（与基线相当）；高刷测量段 raster avg 2.8–3.0ms（基线 3.3–4.2ms），首帧 raster 峰值 46.7→22ms；部分测量段设备落入 ~16.6ms 帧间隔节拍（疑刷新率/GPU 状态波动，非 build 变慢，如实记录）。清理/修复了测试机数据恢复导致的 app_flutter 目录属主问题（root 恢复数据后 chown）。
  - **验证**：`db_encryption_test` 更新（状态文件、明文快路径不访问安全存储、旧状态迁移）；`app_lock_test` 新增 `initialEnabled` 首帧测试；`dart analyze` 0 error / 0 warning、`flutter test` **219/219 通过**；APK 重建：release arm64 95,147,495 B（90.7MB）、release x64 105,223,638 B（100.3MB）、debug arm64 231,273,277 B（正式签名 `CN=MyLife`）。

**同步维护 / 后台同步 / 附件备份 / PDF 内置渲染与识别（Round 43–46）**：
  - **条件写（CAS）与删除**：`CloudObjectStorage` 新增 `CloudObjectRecord` 版本读取、`writeObjectCas`、`deleteObject`；WebDAV 用 ETag + `If-Match`（412 冲突）、DELETE；GitHub/Gitee 用 Contents API `sha`（冲突返回 false）、DELETE；无版本能力的存储回退写后回读校验。增量 manifest 与媒体索引写入均走 CAS 重试；`cloud_object_storage_test` 覆盖 WebDAV/GitHub/Gitee 条件写与删除。
  - **基线压缩与清理**：`IncrementalSyncEngine` 默认超过 200 条 delta 或 4 MB 时自动压缩：生成新 generation 基线（唯一文件名 `base-<gen>-<deviceId>.bin`），CAS 替换 manifest（失败安全回退、不破坏本地状态），成功后清理旧基线/旧 delta 与本地已删 `sync_items` 墓碑，并重置游标；手动 `resetBaseline()` 也清理旧代对象；新增压缩多设备测试（达到阈值→gen2→第二设备接入→继续增量）。
  - **媒体 GC 与墓碑保留**：`SyncMediaService` 媒体索引走 CAS；墓碑对应且不再被 active 条目引用的 `media/<sha256>.bin` 自动删除；默认保留墓碑 180 天（`tombstoneRetention` 可配）后清理索引墓碑、本地已删附件行与无引用本地文件，防止离线设备复活与无限增长；测试覆盖删除后 blob 回收与 0 保留期清理。
  - **后台同步（WorkManager）**：新增 `mylife.periodic.sync` 周期任务（15 分钟、需网络），后台 isolate 打开数据库后仅在自动同步与云同步开启时执行增量+媒体同步；`CloudSyncService` 三个同步入口加跨 isolate 文件锁 `mylife_cloud_sync.lock`，防止前台自动同步与后台任务并发；`background_sync_test` 覆盖开启执行与关闭跳过。
  - **附件进入备份/导出/回收站**：`BackupService` 旧全量备份包含 `attachments` 元数据与 `attachment_files`（base64 明文随加密备份，仅加密容器内保存）；导入后按新设备密钥重新加密落盘；合并恢复经临时附件目录复制文件并去重；Markdown 导出新增「重要附件」元数据表（CSV/Beancount 保持原结构）；回收站新增 `attachment` 类型（恢复/彻底删除/清空），彻底删除流水时清理归属附件与无引用文件；新增备份导入/合并、Markdown、回收站测试。
  - **PDF 内置渲染与 OCR 识别**：Android `MainActivity` 新增 `mylife/pdf_render` 通道（`PdfRenderer` 按页渲染 PNG、限制应用私有目录路径、页面宽高上限）；新增 `PdfRenderService` 与 `PdfPreviewDialog`（应用内逐页缩放/翻页预览，关闭即删除临时解密 PDF，不再依赖系统查看器）；PDF 附件行新增「识别」：首屏渲染 PNG → 现有 `OcrEngine` → `DocumentFieldParser` 提取发票号码/销售方/购买方/税额或保单号/保险公司/保额/保障期间 → 确认对话框后写入当前发票/保单（`InsuranceRepository.update` 新增），不自动提交；解析器单测与 PDF 预览 widget 测试（mock 通道）通过。
  - **验证（Round 43–46）**：`dart analyze lib test tool` **0 error/0 warning**；本轮新增 10 个测试（增量压缩、WebDAV 条件写、GitHub/Gitee 条件写、字段解析 3 个、后台同步 2 个、附件备份/导出/回收站、PDF 预览 widget）；本轮重跑 **261 个测试全部通过**（含 `cloud_sync_test` 5 回归；`backup_crypto_test` 10 个未改算法未重跑；项目累计 **271**）；**release arm64 APK 95,933,387 字节（约 91.5 MB）构建成功；经 root 安装到 Android 13 arm64 手机（普通 `pm install` 偶发超时，使用 `su -c "pm install -r"` 成功，包更新时间已核对），冷启动 418 ms，无 flutter:E/AndroidRuntime:E 错误，MainActivity 前台**。
  - **真实云端端到端验证（补齐外部验证项）**：使用临时测试资源分别对 坚果云 WebDAV / GitHub 私有测试仓库 / Gitee 私有测试仓库 运行了 `tool/live_cloud_e2e_test.dart`（凭据仅通过进程环境变量传入，不写入仓库/配置/测试文件，不打印到日志）：双设备 bootstrap→B 拉取（日记/流水/发票/图片+PDF 附件）→ B 修改回传 A→ A 删除图片附件墓碑传播 B，三个服务全部通过。实测发现坚果云 WebDAV 在父目录不存在时读取返回 409（非 404），已在 `WebDavStorage` 读/下载按不存在处理并补充单测。临时 GitHub/Gitee 私有仓库已通过 API 删除（204）；WebDAV 测试文件已清理，但坚果云 WebDAV 删除顶层空目录返回 403，空目录 `mylife-e2e-20261219163514` 留在坚果云根目录需网页端手动删除。
  - **真机点击级验证（补齐）**：在 Android 13 arm64 手机上实际完成：设置→发票管理→附件添加→系统文件选择器（DocumentsUI）选择中文发票 PDF→加密保存为 `attach_<sha>.pdf`→应用内 PDF 预览（渲染中文页面、1/1 页码、关闭后临时预览文件删除）→PDF「识别」（OCR 正确识别发票号码 87654321/销售方/购买方/税额）→「应用识别字段」成功后发票卡片与数据库字段更新；测试期间发现并修复 Android 原生 `pdf_render` 通道路径校验未包含 `app_flutter` 导致预览报 bad_args 的真实 bug（已重新构建安装）；WorkManager 两个周期任务已注册到系统并强制运行成功（`cmd jobscheduler run -f`，无错误；15 分钟自然周期未等待）；测试数据为临时注入，完成后已用备份恢复手机原数据并清理测试附件/PDF。
  - **手机 UI 真实云账号同步验证（WebDAV/坚果云）**：通过 adb 在手机云同步页开启开关并用 `input text` 输入 WebDAV 地址/远端路径/用户名/密码→保存配置→点击「立即同步增量」：界面显示“上次同步：2026-12-20 01:24（上传 1 条）”，远端真实出现 `base-1.bin`/`manifest.bin`/`media-index.bin`/`media/`；随后点击「上传加密备份」：远端出现 v3 加密全量 `latest.backup`（53,366 字节）并重建 generation 2（`base-2.bin`，旧 `base-1.bin` 经真实 WebDAV DELETE 清理成功）。测试完成后已清除手机端测试云配置/WebDAV 密码（保留原有同步密钥与媒体密钥）、清理数据库 `sync_items` 与 `app_settings` 的 `sync.%` 元数据，确认云同步页恢复“未开启”且用户数据行数不变（3 流水/1 发票/1 附件）。远端测试目录 `mylife-ui-20261220` 的 `latest.backup` 与 `.d` 内容均已经 WebDAV 删除，但坚果云 WebDAV 对顶层空目录 DELETE 返回 403，空目录留在坚果云根目录（连同之前的 `mylife-e2e-20261219163514` 空目录），需网页端手动删除。
  - **尚需人工/外部验证项**：WorkManager 15 分钟自然周期触发未实际等待；手机端 UI 仅实际验证 WebDAV（GitHub/Gitee 的 UI 表单与保存逻辑共用同一路径，真实双设备 E2E 已在主机侧覆盖）；备份为明文 zip 时附件文件也会以明文随包（与数据库明文导出同等级），加密 `.backup`/云同步仍为密文；PDF OCR 仅本地规则，扫描件复杂排版准确率未系统评估。
**data/domain 用户可见中文异常/提示复核与迁移（Round 153）**：
  - 复核范围：`lib/features/**/data/*.dart` 与 `domain/*.dart` 中 24 个含中文文件、255 条非注释中文代码行；区分用户可见异常/提示与领域词库、解析规则、AI 系统提示/工具 schema。
  - 在 `AppStrings` 增加无 `BuildContext` 的数据层翻译入口 `AppStrings.trData(zh)`，由本地化 delegate 同步当前语言；补充约 106 条英文映射。
  - 迁移 18 个数据/服务文件中的用户可见异常与提示：AI client/stream、chat transport/actions、tool executor（health/ledger/parsing/timeline）、audit/rollback、cost guard、category suggester、credit repository writes、health repository（diet writes/extras/foods/writes）；相关 library 根文件补充 `AppStrings` import/part 可见性。
  - 保留中文：食物/运动目录等领域词库、OCR 解析规则/关键词、AI 系统提示词与工具 schema（供模型使用，不作为页面 UI 文案）。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**六子代理批量拆分剩余大文件（Round 152）**：
  - 设置/预算组：`settings_page.dart` 309→93、`budgets_page.dart` 365→65、`cloud_sync_page_sections.dart` 280→6（主体移至 `cloud_sync_page_sections_body.dart`）。
  - 日记/AI UI 组：`journal_list_page.dart` 298→84、`journal_edit_page.dart` 341→137、`ai_settings_page.dart` 296→90、`ai_audit_page.dart` 280→128、`ai_chat_page.dart` 300→194。
  - 账目/信用卡/回本 UI 组：`bill_detail_page.dart` 324→113、`repayment_detail_page.dart` 344→90、`subscription_list_page.dart` 328→82、`transaction_edit_page.dart` 248→73、`transaction_detail_page.dart` 273→109、`ledger_page_sections.dart` 288→131（再拆 `ledger_page_transaction_list.dart`）。
  - 待办/健康/备份 UI 组：`todo_edit_page.dart` 313→85、`food_library_page.dart` 315→66、`health_home_page.dart` 245→65、`backup_page.dart` 255→47。
  - AI/加密/同步服务组：`ai_audit_service.dart` 316→97、`ai_client.dart` 358→151、`db_encryption_service.dart` 349→221、`sync_media_service_sync.dart` 245→40（阶段移至 `sync_media_service_sync_phases.dart`）。
  - 解析/仓库服务组：`catch_up_service.dart` 331→77、`timeline_repository.dart` 317→186、`backup_crypto.dart` 285→169、`document_field_parser.dart` 239→46、`recycle_bin_repository.dart` 267→123；`incremental_sync_engine.dart` 186 行已为编排/转发骨架，跳过。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**子代理并行拆分（Round 151）**：
  - UI 组：`ledger_page.dart` 429→159 行（新增 `ledger_page_sections.dart`，拆出概览卡/流水列表/_TxnRow）；`timeline_page.dart` 388→139 行（新增 `timeline_page_sections.dart`，拆出 `_buildBody`、骨架/行组件）。
  - 数据/服务组：`backup_service_export.dart` 108→49 行（新增 `backup_service_export_data.dart`，拆出各表快照/附件编码）；`semantic_index_service.dart` 147→70 行（新增 `semantic_index_service_math.dart`，拆出静态数学工具与顶层 `scanEmbeddingCandidates`，保留静态 API 转发）。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**搜索页结果区 UI 拆分（Round 150）**：
  - 将 `search_page.dart` 的关键词结果区与语义结果区构建方法拆到 part 文件 `search_page_sections.dart`（扩展 `SearchPageSections`），主类保留同名转发；UI 内 `setState` 改为页面 `applyState`。
  - `search_page.dart` 由约 338 行降至 127 行，保留状态字段、构建与入口转发。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**交易详情页状态动作拆分（Round 149）**：
  - 将 `transaction_detail_page.dart` 的刷新、详情加载、相似检索与删除动作拆到 part 文件 `transaction_detail_page_actions.dart`（扩展 `TransactionDetailPageActions`），主类保留同名转发与 dispose（生命周期方法保留在 State 类），新增 `applyState` 供扩展回调 `setState`。
  - `transaction_detail_page.dart` 由约 330 行降至 267 行。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**AI 对话页发送流程再拆分（Round 148）**：
  - 将 `ai_chat_page_actions.dart` 的发送主流程（约 91 行）拆到新的 part/扩展 `ai_chat_page_send.dart`（`AiChatPageSendActions`），页面 `_send` 转发改为指向新扩展。
  - `ai_chat_page_actions.dart` 由约 256 行降至 166 行。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**附件 OCR 识别流程再拆分（Round 147）**：
  - 将 `attachment_section_actions.dart` 的 OCR 识别流程（131 行）拆出到新的 part/扩展 `attachment_section_recognition.dart`（`AttachmentSectionRecognition`），页面 `_recognize` 转发改为指向新扩展；其余选择/打开/字段应用/删除动作仍保留在原 actions part。
  - `attachment_section_actions.dart` 由约 314 行降至 184 行。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**云同步存储 GitHub/Gitee 实现拆分（Round 146）**：
  - 将 `cloud_sync_storage.dart` 的 GitHub/Gitee 存储实现类分别拆到 `cloud_sync_storage_github.dart`、`cloud_sync_storage_gitee.dart`，并在 `cloud_sync_service.dart` 声明新 part；原文件保留 `CloudStorage` 抽象与 WebDAV 实现。
  - `cloud_sync_storage.dart` 由约 341 行降至 110 行。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**饮食编辑页食物选择弹窗拆分（Round 145）**：
  - 将 `diet_edit_page.dart` 的食物选择底部弹窗（`_FoodPickerSheet` 及其 State）拆到 part 文件 `diet_edit_page_picker.dart`，并在页面声明 part；同一 library 私有访问保持不变。
  - `diet_edit_page.dart` 由约 301 行降至 198 行。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**OCR 扫描页 UI 区块拆分（Round 144）**：
  - 将 `receipt_scan_page.dart` 的主内容、图片预览与确认表单 UI 拆到 part 文件 `receipt_scan_page_sections.dart`（扩展 `ReceiptScanPageSections`），主类保留同名转发；UI 内 `setState` 改为页面 `applyState`。
  - `receipt_scan_page.dart` 由约 303 行降至 109 行，保留状态字段、构建与入口转发。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**运动编辑页状态动作拆分（Round 143）**：
  - 将 `exercise_edit_page.dart` 的日期切换、消耗重算、预设选择、保存与删除等状态动作拆到 part 文件 `exercise_edit_page_actions.dart`（扩展 `ExerciseEditPageActions`），主类保留同名转发并新增 `applyState`；扩展内静态 `_fmt` 限定 `_ExerciseEditPageState._fmt`。
  - `exercise_edit_page.dart` 由约 276 行降至 179 行，保留构建与输入 UI。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**时间轴页状态动作拆分（Round 142）**：
  - 将 `timeline_page.dart` 的刷新、滚动加载、首屏/更早记录加载、标签筛选与派生重建等状态动作拆到 part 文件 `timeline_page_actions.dart`（扩展 `TimelinePageActions`），主类保留同名转发并新增 `applyState`；修正 part/export 指令顺序。
  - `timeline_page.dart` 由约 499 行降至 388 行，保留构建、骨架与行组件 UI。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**记账首页状态动作拆分（Round 141）**：
  - 将 `ledger_page.dart` 的刷新、月份切换与总览加载动作拆到 part 文件 `ledger_page_actions.dart`（扩展 `LedgerPageActions`），主类保留同名转发并新增 `applyState` 供扩展回调 `setState`。
  - `ledger_page.dart` 由约 462 行降至 429 行；主要构建/概览 UI 仍保留在页面。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**交易编辑页状态动作拆分（Round 140）**：
  - 将 `transaction_edit_page.dart` 的初始化、分类刷新/管理、日期选择与保存动作拆到 part 文件 `transaction_edit_page_actions.dart`（扩展 `TransactionEditPageActions`），主类保留同名转发并新增 `applyState` 供扩展回调 `setState`。
  - `transaction_edit_page.dart` 由约 349 行降至 248 行，保留构建与输入 UI。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**搜索页状态动作拆分（Round 139）**：
  - 将 `search_page.dart` 的关键词/语义检索查询、运行搜索、模式切换与结果打开动作拆到 part 文件 `search_page_actions.dart`（扩展 `SearchPageActions`），主类保留同名转发并新增 `applyState` 供扩展回调 `setState`。
  - `search_page.dart` 由约 419 行降至 338 行，保留构建与搜索结果 UI。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**饮食编辑页状态动作拆分（Round 138）**：
  - 将 `diet_edit_page.dart` 的已有记录加载、日期切换、营养填充、数量联动、选食物、保存与删除等状态动作拆到 part 文件 `diet_edit_page_actions.dart`（扩展 `DietEditPageActions`），主类保留同名转发并新增 `applyState`；扩展内静态 `_fmt` 限定 `_DietEditPageState._fmt`。
  - `diet_edit_page.dart` 由约 434 行降至 301 行，保留构建与食物选择弹窗等 UI。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**OCR 扫描页状态动作拆分（Round 137）**：
  - 将 `receipt_scan_page.dart` 的分类加载、分类管理打开、选图、OCR 识别、字段确认落库与提示等状态动作拆到 part 文件 `receipt_scan_page_actions.dart`（扩展 `ReceiptScanPageActions`），主类保留同名转发并新增 `applyState` 供扩展回调 `setState`。
  - `receipt_scan_page.dart` 由约 461 行降至 303 行，保留构建与预览/确认 UI。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**AI 对话页状态动作拆分（Round 136）**：
  - 将 `ai_chat_page.dart` 的配置刷新、历史恢复、持久化、发送/取消、确认/撤销/标记撤销、选字段、滚动/提示等状态动作拆到 part 文件 `ai_chat_page_actions.dart`（扩展 `AiChatPageActions`），主类保留同名转发并新增 `applyState` 供扩展回调 `setState`。
  - `ai_chat_page.dart` 由约 535 行降至 298 行，保留构建、气泡与弹窗等 UI。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**附件区状态动作拆分（Round 135）**：
  - 将 `attachment_section.dart` 的选择/打开/OCR 识别/字段完整性/字段应用/删除等状态动作拆到 part 文件 `attachment_section_actions.dart`（扩展 `AttachmentSectionActions`），主类保留同名转发并新增 `applyState` 供扩展回调 `setState`。
  - `attachment_section.dart` 由约 497 行降至 197 行；保留构建、加载/提示/大小文本与 OCR 结果弹窗。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**备份合并交易附属/卡账单阶段拆分（Round 134）**：
  - 将 `backup_merge_phases.dart` 后段的交易附属合并与卡/交易/账单阶段拆到 part 文件 `backup_merge_phases_data.dart`，并在 `backup_service.dart` 声明新 part。
  - `backup_merge_phases.dart` 由约 475 行降至 264 行，保留分类/标签/健康/待办日记/附件预算合并阶段。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**信用卡仓库写入/汇总拆分（Round 133）**：
  - 将 `credit_repository.dart` 的卡片创建/更新、账单汇总/确保/手动创建/更新、还款与状态重算方法拆到 part 文件 `credit_repository_writes.dart`（扩展 `CreditRepositoryWrites`），主类保留同名转发。
  - `credit_repository.dart` 由约 268 行降至 49 行，仅保留数据模型、构造、字段与转发。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**信用卡仓库查询/软删辅助拆分（Round 132）**：
  - 将 `credit_repository.dart` 的卡片/账单监听、按 ID 查询、还款合计、逾期检查与软删除辅助方法拆到 part 文件 `credit_repository_helpers.dart`（扩展 `CreditRepositoryHelpers`），主类保留同名转发。
  - `credit_repository.dart` 由约 318 行降至 268 行；卡片/账单写入与 recompute 等剩余方法仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**云同步服务增量同步/上传/恢复拆分（Round 131）**：
  - 将 `cloud_sync_service.dart` 的增量同步、完整上传与云端恢复主流程拆到 part 文件 `cloud_sync_service_sync.dart`（扩展 `CloudSyncServiceSync`），主类保留同名转发。
  - `cloud_sync_service.dart` 由约 319 行降至 170 行；其余准备/媒体同步等辅助仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**云同步服务密钥管理拆分（Round 130）**：
  - 将 `cloud_sync_service.dart` 的同步密钥读取/生成/文本获取/导入/旋转方法拆到 part 文件 `cloud_sync_service_keys.dart`（扩展 `CloudSyncServiceKeys`），主类保留同名转发；修正 part/export 指令顺序。
  - `cloud_sync_service.dart` 由约 358 行降至 319 行；增量同步/上传/恢复等主流程仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**备份导入映射后段拆分（Round 129）**：
  - 将 `backup_import_mappers_data.dart` 的账单回填、待办/日记/健康与向量导入阶段再拆到 part 文件 `backup_import_mappers_post.dart`，并在 `backup_service.dart` 声明新 part。
  - `backup_import_mappers_data.dart` 由约 307 行降至 170 行；导入映射已拆为原始账号/健康阶段、分类/交易阶段与后段回填/健康/向量阶段。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**备份导入映射阶段拆分（Round 128）**：
  - 将 `backup_import_mappers.dart` 后半部分（预算/标签/分类卡/交易附属/账单回填/待办日记健康/向量阶段）拆到新 part 文件 `backup_import_mappers_data.dart`，并用 `backup_service.dart` 声明新 part；原 mappers 保留日记/健康/待办子任务/附件/审计同步映射。
  - `backup_import_mappers.dart` 由约 527 行降至 220 行。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**（本机高负载耗时约 6 分钟）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**AI 对话服务发送主流程拆分（Round 127）**：
  - 将 `ai_chat_service.dart` 的同步发送与流式发送主流程拆到 part 文件 `ai_chat_service_transport.dart`（扩展 `AiChatServiceTransport`），主类保留同名转发。
  - `ai_chat_service.dart` 由约 273 行降至 44 行，仅保留构造、字段与转发。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**（本机高负载耗时约 6 分钟）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**AI 对话服务动作/提示词拆分（Round 126）**：
  - 将 `ai_chat_service.dart` 的回复收尾、工具动作执行、建议/分类提示、系统提示词与上下文消息构建方法拆到 part 文件 `ai_chat_service_actions.dart`（扩展 `AiChatServiceActions`），主类保留同名转发。
  - `ai_chat_service.dart` 由约 392 行降至 273 行；同步/流式发送方法仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**OCR 保存服务操作拆分（Round 125）**：
  - 将 `ocr_save_service.dart` 的文件哈希、重复候选查找、文档目录、图片落盘与票据保存方法拆到 part 文件 `ocr_save_service_operations.dart`（扩展 `OcrSaveOperations`），主类保留同名转发；扩展内 `normalizeMerchant` 显式限定 `OcrSaveService.*`。
  - `ocr_save_service.dart` 由约 220 行降至 93 行，保留模型、构造与商户名标准化静态 helper。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**健康仓库自定义食物/运动写入拆分（Round 124）**：
  - 将 `health_repository.dart` 的自定义食物保存、运动日志创建与更新方法拆到 part 文件 `health_repository_writes.dart`（扩展 `HealthRepositoryWrites`），主类保留同名转发。
  - `health_repository.dart` 由约 194 行降至 **66 行**，主要保留数据模型、构造、字段与转发。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**健康仓库饮食写入拆分（Round 123）**：
  - 将 `health_repository.dart` 的饮食日志创建与更新方法拆到 part 文件 `health_repository_diet_writes.dart`（扩展 `HealthRepositoryDietWrites`），主类保留同名转发。
  - `health_repository.dart` 由约 285 行降至 194 行；自定义食物/运动写入等剩余方法仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**健康仓库目标/食物库读取拆分（Round 122）**：
  - 将 `health_repository.dart` 的目标读取/保存、食物库列表查询、按名查找、自定义食物删除方法拆到 part 文件 `health_repository_foods.dart`（扩展 `HealthRepositoryFoods`），主类保留同名转发；扩展内静态常量显式限定 `HealthRepository.*`。
  - `health_repository.dart` 由约 390 行降至 285 行；饮食/运动写入等剩余方法仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**健康仓库日志查询/软删拆分（Round 121）**：
  - 将 `health_repository.dart` 的饮食/运动按 ID/日期读取与软删除方法拆到 part 文件 `health_repository_logs.dart`（扩展 `HealthRepositoryLogs`），主类保留同名转发。
  - `health_repository.dart` 由约 390 行降至 362 行；目标/食物/饮食/运动写入等剩余方法仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**健康仓库汇总/校验拆分（Round 120）**：
  - 将 `health_repository.dart` 的日汇总/运动日汇总/周汇总方法拆到 part 文件 `health_repository_extras.dart` 的 `HealthRepositorySummaries` 扩展，主类保留同名转发；静态参数校验 helper（日期/餐次/来源/数值等）拆为同 part 顶层函数。
  - `health_repository.dart` 由约 487 行降至 390 行；目标/食物/饮食/运动写入等剩余方法仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**同步媒体服务主同步流程拆分（Round 119）**：
  - 将 `sync_media_service.dart` 的主同步流程 `sync`（快照/上传/下载/墓碑/索引合并）整体拆到 part 文件 `sync_media_service_sync.dart`（扩展 `SyncMediaSync`），主类保留同名转发；扩展内静态常量/helper 显式限定 `SyncMediaService.*`。
  - `sync_media_service.dart` 由约 327 行降至 **89 行**，仅保留数据模型、构造、入口转发与辅助转发。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**账目仓库交易创建/更新拆分（Round 118）**：
  - 将 `ledger_repository.dart` 的交易创建与更新方法拆到 part 文件 `ledger_repository_transactions.dart`（扩展 `LedgerRepositoryTransactions`），主类保留同名转发，并将拆分时误移的分类/预算/查询/退款转发统一放回主类。
  - `ledger_repository.dart` 由约 234 行进一步降至 117 行，仅保留数据模型、构造、转发与少量审计/快照辅助。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**账目仓库退款/统计方法拆分（Round 117）**：
  - 将 `ledger_repository.dart` 的退款创建与已退金额统计方法拆到 part 文件 `ledger_repository_refunds.dart`（扩展 `LedgerRepositoryRefunds`），主类保留同名转发；同时修正拆分后转发方法的归属（分类/预算转发保留在主类）。
  - `ledger_repository.dart` 进一步减小；交易创建/更新与审计快照等仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**账目仓库查询与软删恢复拆分（Round 116）**：
  - 将 `ledger_repository.dart` 的月份监听、近期监听、按 ID 查询、软删除与恢复方法拆到 part 文件 `ledger_repository_queries.dart`（扩展 `LedgerRepositoryQueries`），主类保留同名转发。
  - `ledger_repository.dart` 由约 329 行降至 303 行；交易创建/更新/退款与审计快照等仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**账目仓库预算方法与提醒检查拆分（Round 115）**：
  - 将 `ledger_repository.dart` 的预算历史、预算监听、分类支出、预算 upsert/删除、预算提醒检查方法拆到 part 文件 `ledger_repository_budget.dart`（扩展 `LedgerRepositoryBudget`），主类保留同名转发。
  - `ledger_repository.dart` 由约 485 行降至 329 行；交易写入/退款等剩余方法仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**账目仓库月度汇总/分类管理拆分（Round 114）**：
  - 将 `ledger_repository.dart` 的月度汇总、分类支出统计、信用卡还款合计、分类监听、分类新增/重命名/归档方法拆到 part 文件 `ledger_repository_helpers.dart`（扩展 `LedgerRepositoryHelpers`），主类保留同名转发（含新增的 `watchCategories` 转发）。
  - `ledger_repository.dart` 由约 554 行降至 485 行；交易写/退款、预算、提醒等剩余方法仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**语义索引服务公共搜索入口拆分（Round 113）**：
  - 将 `semantic_index_service.dart` 的向量扩展初始化与公共搜索入口（`search`/`findSimilarText`/`findSimilarToEntity`）拆到 part 文件 `semantic_index_service_api.dart`（扩展 `SemanticIndexApi`），主类保留同名转发与索引转发；扩展内 `f32FromBytes` 显式限定 `SemanticIndexService.*`。
  - `semantic_index_service.dart` 由约 202 行降至 141 行；剩余静态工具函数与 top-level 回退扫描函数保留。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**同步媒体服务清理/下载辅助拆分（Round 112）**：
  - 将 `sync_media_service.dart` 的过期墓碑判断、过期墓碑清理、本地已删行清理、附件明文下载方法拆到 part 文件 `sync_media_service_cleanup.dart`（扩展 `SyncMediaCleanup`），主类保留同名转发；扩展内静态常量/helper 显式限定 `SyncMediaService.*`。
  - `sync_media_service.dart` 由约 377 行降至 327 行；主同步流程 `sync` 仍较大，可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**同步媒体服务索引/映射辅助拆分（Round 111）**：
  - 将 `sync_media_service.dart` 的索引加解密/解码、远端索引读取、owner GID/localId 映射、活跃/等价判断辅助方法拆到 part 文件 `sync_media_service_helpers.dart`（扩展 `SyncMediaHelpers`），主类保留同名转发；扩展内静态常量/helper 显式限定 `SyncMediaService.*`。
  - `sync_media_service.dart` 由约 439 行降至 377 行；主同步流程 `sync` 仍较大，可继续按阶段拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**语义索引服务向量检索阶段拆分（Round 110）**：
  - 将 `semantic_index_service.dart` 的向量检索调度、sqlite-vector 路径与 Dart 余弦回退方法拆到 part 文件 `semantic_index_service_search.dart`（扩展 `SemanticIndexSearch`），主类保留同名转发；扩展内 `f32ToBytes` 显式限定 `SemanticIndexService.*`。
  - `semantic_index_service.dart` 由约 338 行降至 202 行；剩余公共搜索入口与静态工具函数仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**（本机高负载耗时约 5.5 分钟）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**语义索引服务文本构建/索引阶段拆分（Round 109）**：
  - 将 `semantic_index_service.dart` 的实体文本构建、单实体索引、全量重建、向量数量统计、可索引实体计数方法拆到 part 文件 `semantic_index_service_indexing.dart`（扩展 `SemanticIndexIndexing`），主类保留同名转发；扩展内静态 helper 显式限定 `SemanticIndexService.*`。
  - `semantic_index_service.dart` 由约 499 行降至 338 行；剩余搜索/向量检索/工具函数仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**AI 工具执行器日记/待办处理拆分（Round 108）**：
  - 将 `ai_tool_executor.dart` 的日记创建、待办创建、待办更新处理方法拆到 part 文件 `ai_tool_executor_timeline.dart`（扩展 `AiToolExecutorTimeline`），主类保留同名转发。
  - `ai_tool_executor.dart` 由约 306 行降至 148 行，仅保留执行入口、审计与转发；`_audit`/execute 主流程仍留在主文件。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**（本机高负载耗时约 5.5 分钟）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**AI 工具执行器账目/预算处理拆分（Round 107）**：
  - 将 `ai_tool_executor.dart` 的交易创建、交易金额修改、预算 upsert 处理方法拆到 part 文件 `ai_tool_executor_ledger.dart`（扩展 `AiToolExecutorLedger`），主类保留同名转发。
  - `ai_tool_executor.dart` 由约 466 行降至 306 行；剩余日记/待办处理器仍待继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**（本机高负载耗时约 6 分钟）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**AI 工具执行器解析 helper 拆分（Round 106）**：
  - 将 `ai_tool_executor.dart` 的静态参数解析/校验 helper（整数/小数/日期/健康日期/文本/标签/非负校验）拆到 part 文件 `ai_tool_executor_parsing.dart` 顶层函数；健康处理器改为直接调用顶层 helper。
  - `ai_tool_executor.dart` 由约 545 行降至 466 行；交易/预算/日记/待办处理器仍待继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**AI 工具执行器健康处理拆分（Round 105）**：
  - 将 `ai_tool_executor.dart` 的饮食/运动记录写入处理方法拆到 part 文件 `ai_tool_executor_health.dart`（扩展 `AiToolExecutorHealth`），主类保留同名转发；扩展内静态 helper 显式限定 `AiToolExecutor.*`。
  - `ai_tool_executor.dart` 由约 704 行降至 545 行；剩余交易/预算/日记/待办处理与解析 helper 仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。

**增量同步引擎规范化/自然键查找拆分（Round 104）**：
  - 将 `incremental_sync_engine.dart` 的原始行规范化、规范表构建、远端行归一、本地行映射、自然键生成、自然键匹配查找拆到 part 文件 `incremental_sync_engine_query.dart`（扩展 `IncrementalSyncEngineQuery`），主类保留同名转发；`_eq` 保留为主类静态转发，扩展内 `_k` 显式限定 `IncrementalSyncEngine._k`。
  - `incremental_sync_engine.dart` 由约 300 行降至 **185 行**；剩余同步主流程/设备 ID 解析等可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**增量同步引擎表结构/本地行读写拆分（Round 103）**：
  - 将 `incremental_sync_engine.dart` 的表结构加载、原始行读取、本地键计算、本地行读写/删除、列规范化等方法拆到 part 文件 `incremental_sync_engine_rows.dart`（扩展 `IncrementalSyncEngineRows`），主类保留同名转发与 `_k`/影子记录转发；扩展内私有 helper 随方法一起迁移，静态常量/helper 显式限定 `IncrementalSyncEngine.*`。
  - `incremental_sync_engine.dart` 由约 396 行降至约 300 行；剩余同步主流程、设备 ID 解析、规范化/自然键查找等仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**增量同步引擎本地差异/发布/压缩拆分（Round 102）**：
  - 将 `incremental_sync_engine.dart` 的本地差异计算、增量发布、manifest 追加、自动压缩与清单压缩方法拆到 part 文件 `incremental_sync_engine_publish.dart`（扩展 `IncrementalSyncEnginePublish`），主类保留同名转发；扩展内静态常量/helper 显式限定 `IncrementalSyncEngine.*`。
  - `incremental_sync_engine.dart` 由约 554 行降至 **396 行**；剩余本地行/规范化/自然键查找等大块仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**增量同步引擎远端增量应用拆分（Round 101）**：
  - 将 `incremental_sync_engine.dart` 的远端增量应用与单条 op 应用方法拆到 part 文件 `incremental_sync_engine_apply.dart`（扩展 `IncrementalSyncEngineApply`），主类保留同名转发；扩展内静态 helper 显式限定 `IncrementalSyncEngine.*`。
  - `incremental_sync_engine.dart` 由约 739 行降至 554 行；剩余本地行/规范化/发布/本地差异等大块仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**增量同步引擎基线阶段拆分（Round 100）**：
  - 将 `incremental_sync_engine.dart` 的基线快照、bootstrap、基线加载、字段比较与基线应用方法拆到 part 文件 `incremental_sync_engine_base.dart`（扩展 `IncrementalSyncEngineBase`），主类保留同名转发；扩展内静态常量/helper 显式限定 `IncrementalSyncEngine.*`。
  - `incremental_sync_engine.dart` 由约 912 行降至 739 行；剩余本地行/规范化/应用增量/发布等大块仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**增量同步引擎影子记录持久化拆分（Round 99）**：
  - 将 `incremental_sync_engine.dart` 的影子记录持久化方法（重载/初始化/插入/保存/改 GID/改本地键）拆到 part 文件 `incremental_sync_engine_items.dart`（扩展 `IncrementalSyncEngineItems`），主类保留同名转发与静态 `_k` 转发；扩展内静态调用显式限定为 `IncrementalSyncEngine.*`。
  - `incremental_sync_engine.dart` 由约 981 行降至 912 行；剩余本地行/规范化/应用增量/基线加载等大块仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**（本机高负载耗时约 6 分钟）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**增量同步引擎动作拆分（Round 98）**：
  - 将 `incremental_sync_engine.dart` 的手动重置基线、远端整体覆盖恢复、游标读写、设置写入、JSON 加解密方法拆到 part 文件 `incremental_sync_engine_ops.dart`（扩展 `IncrementalSyncEngineOps`），主类保留同名转发；扩展内静态常量显式限定为 `IncrementalSyncEngine.*`。
  - `incremental_sync_engine.dart` 由约 1095 行降至 981 行；其余大块方法（本地行/规范化/应用增量/基线加载等）仍可继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**云同步页主体 UI 拆分（Round 97）**：
  - 将 `cloud_sync_page.dart` 的 `build` 主体 UI 拆到 part 文件 `cloud_sync_page_sections.dart`（扩展 `CloudSyncPageSections.buildPageImpl`），页面保留 `build` 转发；UI 内 `setState` 回调改为页面 `applyState`，避免 protected 访问告警。
  - `cloud_sync_page.dart` 由约 370 行降至 **98 行**；UI 卡片/表单已整体拆出，后续可继续按卡片细拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**剩余校验异常文案迁移（Round 96）**：
  - 将账单到期日格式/信用卡账单日与还款日校验、饮食/运动数字字段校验异常文案迁移到 `AppStrings.tr`，`app_strings.dart` 补充 4 条英文映射；此前已清除 AI/附件/PDF/健康/账单页已知残留动态文案。
  - 至此功能页 presentation 层已知残留中文（除注释/原生/非页面代码）已全部纳入 `AppStrings.tr`；仍待复核其它目录字符串与优先继续拆 cloud_sync UI。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**AI/附件/健康/账单动态文案迁移（Round 95）**：
  - 将 AI 对话用量/AI 写入二次确认、AI 设置用量与估算费用、附件大小/识别进度/删除同步说明/识别结果与置信度、PDF 打开/渲染失败、账单还款金额错误与删除按钮、饮食营养摘要、运动消耗估算提示等剩余动态文案迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 仍有少量无 context 的表单校验异常文案（账单/卡/饮食/运动）保留中文，后续再处理。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份导入向量阶段拆分（Round 94）**：
  - 在 `backup_import_mappers.dart` 新增 `importEmbeddingsPhase`，将向量按实体 ID 映射重写并插入从 `backup_service_import_merge.dart` 拆出；主导入流程调用 helper。
  - `backup_service_import_merge.dart` 由约 128 行降至 102 行；backup 导入主流程各表阶段均已拆成 helper，主流程只保留事务编排与结果汇总。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份导入待办/日记/健康阶段拆分（Round 93）**：
  - 在 `backup_import_mappers.dart` 新增 `importTodosJournalsHealthPhase`，将待办、日记、健康（食物库/饮食/运动）、待办子任务导入及去重/ID 映射从 `backup_service_import_merge.dart` 拆出，主导入流程调用 helper。
  - `backup_service_import_merge.dart` 由约 157 行降至 128 行；剩余向量阶段仍待拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份导入账单/关联回填阶段拆分（Round 92）**：
  - 在 `backup_import_mappers.dart` 新增 `importBillsAndBackfillPhase`，将账单导入与第二遍交易退款/账单关联、账单还款关联回填从 `backup_service_import_merge.dart` 拆出，返回 dangling 关联计数；主导入流程接收并继续用于恢复结果汇总。
  - `backup_service_import_merge.dart` 由约 203 行降至 157 行；剩待办/日记/健康/子任务/向量等阶段。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份导入交易/附属表阶段拆分（Round 91）**：
  - 在 `backup_import_mappers.dart` 新增 `importTransactionsAndExtrasPhase`，将交易两遍导入（关联列先置 NULL）及回本项/使用日志/订阅/保险/发票映射从 `backup_service_import_merge.dart` 拆出，主导入流程调用 helper。
  - `backup_service_import_merge.dart` 由约 282 行降至 203 行；导入主流程中的账单/关联回填/待办/日记/健康/向量/子任务等阶段仍待继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份导入分类/信用卡阶段拆分（Round 90）**：
  - 在 `backup_import_mappers.dart` 新增 `importCategoriesAndCardsPhase`，将分类两遍 parentId 回填与信用卡导入从 `backup_service_import_merge.dart` 拆出，主导入流程调用 helper 并继续使用 catMap/cardMap。
  - `backup_service_import_merge.dart` 由约 315 行降至 282 行；导入主流程中的交易/附属表/账单关联回填/待办/日记/健康/向量等阶段仍待继续按表拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份导入预算/标签阶段拆分（Round 89）**：
  - 在 `backup_import_mappers.dart` 新增 `importBudgetsPhase`、`importTagsPhase`，将预算/预算提醒（categoryId 映射）与标签字典插入从 `backup_service_import_merge.dart` 拆出，主导入流程调用 helper。
  - `backup_service_import_merge.dart` 由约 338 行降至 315 行；导入主流程中的分类/卡/交易/附属表/账单/待办/日记/健康/向量等映射阶段仍待继续按表拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份导入 AI 审计/同步状态阶段拆分（Round 88）**：
  - 在 `backup_import_mappers.dart` 新增 `importAuditAndSyncStatePhase`，将 AI 审计日志与同步状态的实体 ID 映射重写/插入阶段从 `backup_service_import_merge.dart` 拆出；主导入流程调用 helper。
  - `backup_service_import_merge.dart` 由约 403 行降至 338 行；导入主流程中交易/附属/预算/待办/标签等映射阶段仍待继续按表拆 helper。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**云同步动态状态文案迁移（Round 87）**：
  - 将 `cloud_sync_page.dart` 中剩余的动态状态文案（自动同步关闭/正在同步/同步失败/网络或配置错误/本地更改待同步/上次同步/上传合并冲突数量/尚未自动同步）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 云同步页主要静态+动态状态文案已完成迁移；其它页面剩余动态/长说明文案仍待继续。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份导入附件阶段拆分（Round 86）**：
  - 在 `backup_import_mappers.dart` 新增 `importAttachmentsPhase`，将重要附件从备份明文重新加密落盘、交易 ownerId 映射与附件行插入从 `backup_service_import_merge.dart` 拆出；主导入流程调用 helper。
  - `backup_service_import_merge.dart` 由约 433 行降至 403 行；导入主流程的 AI 审计/同步状态等阶段仍可继续拆小。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**云同步页状态动作拆分（Round 85）**：
  - 将 `cloud_sync_page.dart` 的状态动作（加载/保存/开关/复制密钥/清除配置/冲突弹窗触发/时间格式化/配置读取等）拆到 part 文件 `cloud_sync_page_actions.dart`（扩展 `CloudSyncPageActions`），页面保留同名转发方法与 `applyState` 辅助；页面由约 551 行降至 365 行。
  - 修复拆分后 `applyState` 递归导致的 StackOverflow（现由页面 State 的 `applyState` 调 `setState`）；云同步页测试与全量测试均通过。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份合并卡/账单/交易阶段拆分（Round 84）**：
  - 在 `backup_merge_phases.dart` 新增 `mergeCardsTransactionsBills`，将卡去重合并、交易去重合并、账单去重合并及退款/还款关联回填从 `backup_service_merge.dart` 拆出，返回计数与 `txnMap`；主合并流程调用 helper 并继续后续阶段。
  - `backup_service_merge.dart` 由约 193 行降至 78 行，现在只保留流程编排与结果汇总；其余阶段均已拆为 helper。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,348,023 B**。
**备份合并交易附属阶段拆分（Round 83）**：
  - 在 `backup_merge_phases.dart` 新增 `mergeTransactionExtras`，将回本项、使用日志、订阅、保险、发票按交易映射去重合并从 `backup_service_merge.dart` 拆出，返回新增发票计数；主合并流程调用 helper 并累加。
  - `backup_service_merge.dart` 由约 258 行降至 193 行；合并流程中剩余的分类之后的卡/账单/交易阶段仍待继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**备份合并附件/预算阶段拆分（Round 82）**：
  - 在 `backup_merge_phases.dart` 新增 `mergeAttachmentsBudgets`，将交易附件去重持久化与预算按（月份/分类）去重合并从 `backup_service_merge.dart` 拆出，返回 added/skipped 计数记录；主合并流程调用 helper 并累加计数。
  - `backup_service_merge.dart` 由约 302 行降至 258 行；合并流程中剩余的分类之后的交易附属/卡/账单/交易阶段仍待继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**备份合并待办/子任务/日记阶段拆分（Round 81）**：
  - 在 `backup_merge_phases.dart` 新增 `mergeTodoJournalData`，将待办、子任务、日记的按内容/日期去重合并从 `backup_service_merge.dart` 拆出，返回 added/skipped 计数记录；主合并流程只调用 helper 并累加计数。
  - `backup_service_merge.dart` 由约 366 行降至 302 行；其余合并阶段（分类/标签之后、待办之前的卡/账单/交易附属/预算/附件等）仍待继续拆。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**备份合并健康阶段拆分（Round 80）**：
  - 将合并恢复中的健康数据阶段（食物库/饮食/运动按内容去重合并）从 `backup_service_merge.dart` 拆到 `backup_merge_phases.dart` 的 `mergeHealthData`（返回 added/skipped 计数记录），主合并流程只调用 helper 并累加计数；`backup_service_merge.dart` 约由 446 行降至 366 行。
  - 合并剩余阶段（分类/标签之后、健康之前的交易附属/预算/待办/日记等）仍待继续拆成 phase helper；附件与动态文案等也待补齐。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**附件与 PDF 预览文案迁移（Round 79）**：
  - 将 `attachment_section.dart`、`pdf_preview_dialog.dart` 的主要静态可见文案（重要附件区、添加/打开/识别/删除、PDF 翻页/关闭/预览说明、OCR 识别中/取消/失败、确认字段/应用识别字段、删除附件确认等）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 附件页部分动态文件大小/置信度/字段摘要提示仍保留中文，后续继续补齐。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**回本（还款）模块文案迁移（Round 78）**：
  - 将 `repayment_list_page.dart`、`repayment_new_page.dart`、`repayment_detail_page.dart` 的主要静态可见文案（回本列表/筛选/空状态/进度标签、新建回本项表单、关联支出、摊薄模式、打卡/编辑金额/取消回本确认、回本详情、徽章与按钮等）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 回本模块部分动态进度/金额分期摘要（已用/已过/开始于/每期计划等）仍保留中文，后续继续补齐。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**（本机高负载下耗时约 6.5 分钟）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**提醒与回收站页文案迁移（Round 77）**：
  - 将 `reminders_page.dart`、`recycle_bin_page.dart` 的主要可见文案（通知/精确提醒权限说明、权限结果提示、提醒规则标题、周期任务说明、立即检查按钮、彻底删除/清空回收站确认、回收站空状态、剩余天数/恢复/删除等）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 提醒页长规则列表、部分动态检查结果与回收站动态副标题剩余部分仍保留中文，后续继续补齐；还款/附件预览等页面也待迁移。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**搜索与标签页文案迁移（Round 76）**：
  - 将 `search_page.dart`、`tags_page.dart` 的主要静态可见文案（全局搜索/关键词/语义检索切换、搜索提示、模块标签、语义检索不可用/空状态、标签重命名/新建/删除确认、使用次数、空状态等）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 搜索结果的动态摘要/分类文本与部分动态提示仍保留中文，后续继续补齐；提醒/回收站/还款等页面也待迁移。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**云同步主页面文案迁移（Round 75）**：
  - 将 `cloud_sync_page.dart` 的页面标题/说明、云同步开关与状态、同步密钥卡片与按钮、服务配置表单字段、加密说明、保存配置、自动/后台同步卡片、冲突卡片、上传与恢复按钮、清除配置确认等主要可见文案迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 云同步页动态同步状态行（自动同步状态/上次同步详情等）仍有部分中文插值未迁移；后续继续补齐。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**（本机高负载下耗时约 6 分钟）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**云同步密钥/恢复操作与冲突弹窗文案迁移（Round 74）**：
  - 将 `cloud_sync_key_actions.dart`、`cloud_sync_restore_actions.dart`、`sync_conflict_dialog.dart` 的二维码/密钥导入/粘贴/重新生成、上传/合并恢复/覆盖恢复/旧版口令、恢复完成/失败、冲突字段/保留版本等文案迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射；`cloud_sync_page.dart` 增加 AppStrings import。
  - 云同步主页面 `cloud_sync_page.dart` 的表单/开关/密钥卡片/状态说明等 60+ 条文案仍待下一轮迁移。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**AI 对话页文案迁移（Round 73）**：
  - 将 `ai_chat_page.dart` 的标题/副标题、工具提示、引导说明、快捷提问、输入提示、取消/发送、思考/取消状态、取消生成占位、待确认写入/确认执行、撤销/已撤销、内容修改弹窗等主要静态可见文案迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - AI 对话页的用量/费用动态行、部分动态错误文本仍待继续；云同步页与设置剩余子页也待继续迁移。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**AI 设置/审计页文案迁移（Round 72）**：
  - 将 `ai_settings_page.dart`、`ai_audit_page.dart` 的主要静态可见文案（AI 开关/可读范围/写操作二次确认、后端配置、单价与 API Key 提示、用量统计说明、设置说明、保存/清空按钮、审计日志筛选、空状态、回滚/部分回滚/放弃等）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - AI 设置页的动态用量行/估算费用行以及 AI 对话页文案仍待继续迁移；AI 审计的部分动态详情仍保留中文。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**设置子页文案迁移（Round 71）**：
  - 将 `db_encryption_page.dart`、`about_page.dart`、`semantic_index_page.dart`、`sync_key_scan_page.dart` 的主要静态可见文案（本地加密标题/状态徽章/按钮、关于/开源许可、语义索引标题/指标/说明/重建按钮、扫码页标题/权限提示等）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 加密页部分长说明/动态状态文案、语义页动态模型/后端明细节、扫码页带错误码动态提示仍保留中文，后续继续补齐。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1 --timeout 120s` **305/305 通过**（本机并行/默认 30s 超时下 Argon2 备份测试偶发超时，放宽超时后通过）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**OCR 扫描页文案迁移（Round 70）**：
  - 将 `receipt_scan_page.dart` 的主要可见文案（拍照记账/通用取字标题与说明、票据成账/通用取字切换、拍照/相册、识别中/失败状态、重拍/手动录入、可编辑识别文本、字段标签、分类候选、确认成账、重复提示与错误提示等）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - OCR 页仍有部分动态相似度/字段摘要等插值文案保留中文，后续继续补齐。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub --concurrency=1` **305/305 通过**（并行模式偶发测试超时）；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**备份页文案迁移（Round 69）**：
  - 将 `backup_page.dart` 的导出/恢复备份弹窗、加密说明、密码字段、明文 zip 确认、错误提示、导出/恢复/合并状态与空状态等主要可见文案迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 备份页主要文案已迁移；OCR 页、云同步页、AI 页与设置子页等仍待继续。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**；全量 `flutter test --no-pub` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**保险与发票页文案迁移（Round 68）**：
  - 将 `insurance_list_page.dart`、`insurance_new_page.dart`、`invoice_list_page.dart` 的主要静态可见文案（保险列表/新增表单、保费/保额/保单号/保障期间、删除确认、发票编辑弹窗、发票空状态、搜索与操作按钮等）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 订阅/保险/发票仍有部分动态错误/摘要插值文案保留中文；后续继续补齐。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**（91 条 info lint）；全量 `flutter test --no-pub` 首次受并行资源影响出现备份加密测试失败，**重跑 305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**订阅页文案迁移（Round 67）**：
  - 将 `subscription_list_page.dart`、`subscription_new_page.dart` 的主要静态可见文案（提醒设置弹窗、订阅/续费/取消按钮、空状态、概览指标、表单字段与提示等）迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 订阅列表中的部分动态确认/倒计时/状态插值文案仍保留中文，后续继续补齐。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**（91 条 info lint）；全量 `flutter test --no-pub` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**交易编辑/详情页文案迁移（Round 66）**：
  - 将 `transaction_edit_page.dart`、`transaction_detail_page.dart` 的主要可见文案（退款录入/编辑账目/记一笔、方向/金额/分类/标签/日期/备注、回本项、快捷入口、交易详情字段、退款/删除、发票信息、来源标签、相似流水推荐等）迁移到 `AppStrings.tr`；`app_strings.dart` 补充英文映射。
  - 记账模块的记账首页、分类、预算、报表、交易编辑/详情页文案已迁移；交易编辑中的个别动态错误/相似度摘要与保存状态文案仍保留中文。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**（91 条 info lint）；全量 `flutter test --no-pub` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**食物库页文案迁移（Round 65）**：
  - 将 `food_library_page.dart` 的标题/说明、我的自定义食物/内置参考食物分组、空状态、删除确认、编辑/删除/新增工具提示、自定义食物表单字段与提示、保存/取消按钮等迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 健康模块列表页与饮食/运动编辑页、食物库页文案已迁移；食物库表单内部仍有个别动态营养摘要/错误提示未逐字迁移。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**（91 条 info lint）；全量 `flutter test --no-pub` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**健康饮食/运动编辑页文案迁移（Round 64）**：
  - 将 `diet_edit_page.dart`、`exercise_edit_page.dart` 的标题、表单标签/提示、食物选择器、空状态、删除确认、保存/删除按钮等主要可见文案迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射（含运动名称/时长/消耗/距离等）。
  - 食物库页 `food_library_page.dart`、记账交易编辑/详情页、订阅/保险/发票/OCR/云同步/备份及设置子页仍待继续迁移。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**（91 条 info lint）；全量 `flutter test --no-pub` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**预算页文案迁移（Round 63）**：
  - 将 `budgets_page.dart` 的新增/编辑预算弹窗、月份/分类选择、上限表单、空状态、历史对比、状态徽章与删除/刷新等主要可见文案迁移到 `AppStrings.tr`，`app_strings.dart` 补充英文映射。
  - 记账模块中记账首页、分类页、报表页、预算页文案已迁移；支出/收入编辑页与详情页仍待迁移。
  - **验证**：`dart analyze lib test tool` **0 error / 0 warning**（91 条 info lint）；全量 `flutter test --no-pub` **305/305 通过**；release arm64 APK 重建并安装到 vivo 真机成功，APK 大小 **102,282,487 B**。
**继续迁移记账/报表等页面与备份阶段拆分（Round 62）**：
  - **文案迁移**：继续将记账首页（`ledger_page.dart`）、报表页（`reports_page.dart`）以及本批次中未提交的日记编辑页/分类页等主要可见文案迁移到 `AppStrings.tr`；`app_strings.dart` 补充对应英文映射。
  - **备份拆分**：按业务表映射与恢复阶段继续拆分 backup 导入/合并实现（`backup_import_mappers.dart`、`backup_merge_phases.dart`），主流程保留转发/调用，既有 API 不变。
  - **验证**：`dart analyze lib test tool` 0 error / 0 warning；全量 `flutter test --no-pub` 305/305 通过（首次运行受并行资源影响有备份加密测试超时，重跑通过）。
  - **待继续**：预算页、健康编辑/食物库、订阅/保险/发票/OCR/云同步/备份等页面文案；备份剩余业务表合并阶段和 cloud_sync 页面剩余 UI 拆分。
**日记编辑/分类页文案迁移（Round 61）**：
  - 说明：本轮实际改动为日记编辑页与分类页文案；备份表映射/合并阶段拆分已在 Round 60 提交，以下前两条为上一轮回顾。
  - **备份导入表映射**：新增 part `backup_import_mappers.dart`，拆出 `insertImportedJournal` / `insertImportedHealth` / `insertImportedTodoSubtask`；导入主流程由 509 行降至约 433 行。
  - **备份合并阶段**：新增 part `backup_merge_phases.dart`，拆出 `mergeCategories` / `mergeTags`；合并主流程由 469 行降至约 446 行。其余业务表合并仍待继续按阶段拆。
  - **文案迁移**：新增 `journal_edit_page.dart`（标题/弹窗/标签/提示/保存按钮等）与 `categories_page.dart`（新增/重命名/归档/空状态/提示等）到 `AppStrings.tr`；此前已完成待办编辑与日记详情。**仍未迁移**：记账/预算/报表、健康饮食/运动/食物库编辑、订阅、保险、发票、OCR、云同步、备份等页面。
  - **验证**：全量 `flutter test --no-pub` **305/305 通过**、`dart analyze lib test tool` **0 error / 0 warning**（91 条 info lint）；release arm64 APK 重建并安装到 vivo 真机成功。
**备份按表/阶段继续拆分与待办/日记详情文案迁移（Round 60）**：
  - **备份导入按业务表映射拆分**：新增 part 文件 `backup_import_mappers.dart`，将日记、食物库/饮食/运动、待办子任务的导入行映射拆为 `insertImportedJournal` / `insertImportedHealth` / `insertImportedTodoSubtask`；`backup_service_import_merge.dart` 由 509 行降至约 433 行，仅保留导入阶段流程。
  - **备份合并按阶段拆分**：新增 part 文件 `backup_merge_phases.dart`，将分类与标签合并拆为 `mergeCategories` / `mergeTags`；`backup_service_merge.dart` 469 行降至约 446 行，其余业务表合并仍待继续拆。
  - **文案迁移**：新增 `todo_edit_page.dart`、`journal_view_page.dart` 的主要可见文案到 `AppStrings.tr`；此前已迁移应用外壳、设置、健康首页/设置/饮食运动列表、信用卡列表/账单/编辑/账单详情、时间轴、待办列表、日记列表。**仍未迁移**：记账/预算/分类/报表、日记编辑页、健康饮食/运动/食物库编辑页、订阅、保险、发票、OCR、云同步、备份等页面。
  - **验证**：全量 `flutter test --no-pub` **305/305 通过**、`dart analyze lib test tool` **0 error / 0 warning**（91 条 info lint）；release arm64 APK 重建并安装到 vivo 真机成功。
**继续拆分云同步上传/恢复并迁移信用卡编辑/账单详情文案（Round 59）**：
  - **云同步页继续拆分**：将 `_upload`、`_cloudRestore`、`_legacyRestore`、`_performRestore` 拆到 part 文件 `cloud_sync_restore_actions.dart`（扩展 `CloudSyncRestoreActions`），页面保留同名转发方法；`cloud_sync_page.dart` 由约 640 行降至 **551 行**。此前二维码/密钥导入/重置已拆到 `cloud_sync_key_actions.dart`，同步冲突对话框已拆到 `sync_conflict_dialog.dart`。
  - **文案迁移**：新增 `card_edit_page.dart`、`bill_detail_page.dart` 的主要可见文案（标题、表单标签、弹窗、状态、提示与按钮）到 `AppStrings.tr`；补了对应英文断言。**仍未迁移**：记账/预算/分类/报表、待办编辑、日记编辑/详情、健康饮食/运动/食物库编辑、订阅、保险、发票、OCR、云同步、备份等页面。
  - **备份导入/合并**：导入实现（`backup_service_import_merge.dart`）与合并实现（`backup_service_merge.dart`）已分别独立，按阶段/业务表进一步拆分仍待继续。
  - **验证**：全量 `flutter test --no-pub` **305/305 通过**、`dart analyze lib test tool` **0 error / 0 warning**（91 条 info lint）；release arm64 APK 重建并安装到 vivo 真机成功（本次启动时间未采集，设备锁屏）。
**继续拆分备份/云同步与健康列表文案迁移（Round 58）**：
  - **备份导入/合并再拆分**：`backup_service_import_merge.dart` 只保留两阶段导入（`BackupImportMergeOps`）；`mergeBackupImpl` 拆到独立 part 文件 `backup_service_merge.dart`（`BackupMergeOps`），`backup_service.dart` 仍约 60 行并保留公开转发方法，API 不变。
  - **云同步页继续拆分**：将同步密钥二维码/导入/重置操作（`_showQr`、`_confirmImportKey`、`_scanImport`、`_pasteImport`、`_regenerateKey`）拆到 part 文件 `cloud_sync_key_actions.dart`（扩展 `CloudSyncKeyActions`），`cloud_sync_page.dart` 由 766 行降至约 640 行；页面保留同名转发方法，setState 通过 `applyState` 辅助方法调用。二维码/恢复/上传等剩余大段仍待继续拆。
  - **文案迁移**：新增 `diet_list_page.dart`、`exercise_list_page.dart` 的标题、统计、空状态与按钮文案到 `AppStrings.tr`；此前已迁移应用外壳、设置页、健康首页/设置、信用卡列表/账单、时间轴、待办列表、日记列表。**限制**：记账、待办/日记/健康饮食/运动/食物库编辑页、信用卡编辑/账单详情、订阅、保险、发票、OCR、云同步、备份等页面仍为中文，国际化仍未覆盖全应用。
  - **验证**：全量 `flutter test --no-pub` **305/305 通过**、`dart analyze lib test tool` **0 error / 0 warning**（90 条 info lint）；release arm64 APK 重建并安装到 vivo 真机，启动 675ms。
**继续拆分大文件与主功能列表文案迁移（Round 57）**：
  - **backup_service.dart**：将大段 `importBackup` / `mergeBackup` 拆到 part 文件 `backup_service_import_merge.dart`（约 974 行），主服务保留公开转发方法；`backup_service.dart` 主文件现约 60 行（字段/构造/转发/静态小工具），导出逻辑仍在 `backup_service_export.dart`。**注意**：导入/合并实现本身仍是约 43KB 的单文件，后续可继续按两阶段恢复/各业务表映射拆成更小 helper。
  - **incremental_sync_engine.dart**：内部模型类继续放在 part 文件 `incremental_sync_engine_models.dart`。
  - **cloud_sync_service.dart**：将 `CloudStorage`、WebDAV / GitHub / Gitee 存储实现拆到 part 文件 `cloud_sync_storage.dart`（约 14.6KB），主服务由 846 行降至 356 行；既有 import 仍可访问存储类。
  - **cloud_sync_page.dart**：将同步冲突详情对话框抽到 part 文件 `sync_conflict_dialog.dart`，页面由 795 行降至 766 行；二维码/密钥/恢复等大段仍留在页面，后续继续拆。
  - **文案迁移**：`AppStrings.tr` 新增时间轴、待办列表、日记列表所需翻译；已迁移 `timeline_page.dart`、`todo_list_page.dart`、`journal_list_page.dart` 的主要可见文案；此前已迁移健康首页/健康设置/信用卡列表/账单列表。**限制**：记账、待办编辑、日记编辑/详情、健康明细/食物库/编辑页、信用卡编辑/账单详情、订阅、保险、发票、OCR、云同步、备份等页面仍为中文，国际化仍未覆盖全应用。
  - **验证**：全量 `flutter test --no-pub` **305/305 通过**、`dart analyze lib test tool` **0 error / 0 warning**（89 条 info lint）；release arm64 APK 重建并安装到 vivo 真机，启动 753ms。
**大文件拆分与健康/信用卡文案迁移（Round 56）**：
  - **backup_service.dart 拆分**：将 `backupDir`、`listBackups`、`_dump`、`exportBackup`、`exportEncryptedBytesWithKey/exportEncryptedBytes` 的实现拆到 part 文件 `backup_service_export.dart`（约 108 行），主服务保留同名转发方法，既有调用方 API 不变；主文件由 1121 行降至 1017 行。
  - **incremental_sync_engine.dart 拆分**：将内部数据结构 `_ColMeta / _TableSchema / _Item / _ItemUpdate / _LocalDiff / _UnresolvedReference` 拆到 part 文件 `incremental_sync_engine_models.dart`，保持同一 library 的私有访问不变。
  - **功能页国际化迁移**：`AppStrings` 增加 `tr(中文源文)` 映射；已迁移健康首页、健康设置页、信用卡列表页、信用卡账单列表页的主要可见文案（标题、按钮、字段标签、空状态、状态徽章与提示）到 `AppStrings`。**限制**：健康明细/食物库/编辑页、信用卡编辑/账单详情页，以及记账、待办、日记、时间轴、订阅、保险、发票、OCR、云同步、备份等页面仍为中文，国际化只完成了增量批次，未完成全应用迁移。
  - **验证**：全量 `flutter test --no-pub` **305/305 通过**、`dart analyze lib test tool` **0 error / 0 warning**（89 条 info lint）；release arm64 APK 重建并安装到 vivo 真机，启动 705ms。
**健康/信用卡深度、核心双语、平板/无障碍与云同步拆分（Round 55）**：
  - **健康深度**：`HealthTargets` 新增可选身高（AppSettings `health.height_cm`），支持 BMI 与按中国成人 BMI 参考范围的分类；健康设置页可填写身高；健康首页新增近 7 天概览（有饮食记录天数、日均摄入、运动合计、热量未超目标天数）与 BMI 卡片，并给热量进度/7 日概览增加 Semantics 标签。
  - **信用卡深度**：`CreditRepository.cardSummary` 汇总单卡账单数、最近应还、待还合计、累计已还；信用卡列表展示待还/已还以及额度使用率、可用额度与进度条，并监听全局 revision 刷新。
  - **国际化基础**：新增 `AppStrings`（zh/en 轻量本地化，带 delegate）；`AppSettingsService` 持久化 `ui.language`（system/zh/en，默认 system）；`MaterialApp` 根据 `AppServices.language` 切换 locale。应用外壳五个 Tab 与**设置页全部核心文案**已双语，设置页新增语言选择（跟随系统 / 简体中文 / English）。**限制**：其它功能页仍为中文，后续继续迁移；本轮未宣称全应用完成国际化。
  - **平板/无障碍**：`AppShell` 在宽度 >=1200dp 使用左侧 NavigationRail（带 tooltip 与主导航 Semantics），手机宽度保持底部 NavigationBar；导航、健康热量进度/7 日概览、信用卡额度进度补充语义标签。仅用 widget 测试验证 1280dp 宽屏布局，未在真实平板设备上做视觉走查；无障碍仅覆盖已标注区域，未做完整 TalkBack 审计。
  - **大文件拆分**：将 `CloudSyncConfig` 与 `CloudSyncStore`（约 150 行）从 846 行的 `cloud_sync_service.dart` 拆到 `cloud_sync_store.dart`，原文件 import+export 保持既有调用方 API 不变；后续可继续拆 sync 存储实现与页面。
  - **测试与构建**：新增健康 BMI/目标持久化、信用卡摘要、语言偏好/英文外壳/宽窄屏布局/设置页英文切换等 6 个测试；全量 `flutter test --no-pub` **305/305 通过**、`dart analyze lib test tool` **0 error / 0 warning**（89 条 info lint）。release arm64 APK 重建并安装到 vivo 真机，启动 757ms，SQLCipher 仍为 encrypted 状态。
**同步冲突详情、PDF 文本层、英文票据解析与 OCR 评测工具（Round 54）**：
  - **同步冲突详情**：`SyncConflict` 记录表/主键/gid/冲突字段/胜出方/本地与远端 rev/远端设备/时间；增量引擎的字段冲突与删除-编辑冲突均写入 `SyncReport.conflictDetails`；`CloudSyncStore.saveLastConflicts/loadLastConflicts` 持久化最近一次同步冲突；云同步页展示“最近同步冲突（N）”卡片和详情对话框（字段、保留本机/远端、版本）。引擎与云同步页单测已覆盖。
  - **PDF 文本层提取**：原生通道新增 `extractText`（PDFBox-Android 2.0.27.0，Apache-2.0），最多 5 页、最多 20000 字符；`AttachmentSection` 对 PDF 先提取文本层，字段完整时直接弹出识别结果、不渲染页面、不跑 OCR，否则回退 OCR；扫描件空文本层仍走原 OCR 流程。R8 为可选 JP2 解码器添加 `-dontwarn com.gemalto.jp2.**`，第三方声明已补充。
  - **PDF 真机验证**：用仅含 2pt 文本层的合成英文发票 PDF（渲染后 OCR 不可读）在 vivo 真机附件识别，成功提取发票号码 INV-2026-0042、购买方 Acme Trading Ltd.、销售方 Bright Office Supply Inc.、税额 13.00 元，且未走 OCR；随后删除测试附件并恢复加密数据库备份（恢复后 state=encrypted）。release arm64 APK 大小 102,151,415 B；安装后启动 586ms、恢复后启动 509ms。本地测试 PDF 与备份均已清理。
  - **多语言（中英双语）OCR 字段解析**：`DocumentFieldParser` 增加英文发票/保单标签支持（Invoice No/Number、Bill To/Buyer、Seller/Vendor、Tax、Subtotal/Total、Policy No、Insurer、Coverage Amount、Policy Period 等），新增 3 个英文解析单测。注意：当前内置 RustO 模型仅覆盖中英字符集，日/韩/俄等其它语言没有随包模型，离线识别仍需额外的兼容模型包；本轮未声称已支持其它语种。
  - **OCR 票据照片评测集**：新增 `tool/ocr_eval_corpus.py` 与 `tool/OCR_EVAL_README.md`，生成 4 个照片风格合成用例（旋转/透视/阴影/模糊/噪声/JPEG），输出 `ground_truth.json` 到被 gitignore 的 `build/ocr_eval_photos`；真实票据照片不出现在仓库，需本地放入并按 schema 录制结果，因此本轮没有真实照片准确率数字。生成器已实际运行通过。
  - **测试**：全量 `flutter test --no-pub` **299/299 通过**、`dart analyze lib test tool` **0 error / 0 warning**（89 条 info lint）。
**AI 流式输出、取消、费用估算与动作/撤销历史持久化（Round 53）**：
  - **SSE 流式与取消**：新增 `StreamingAiClient` 与 `OpenAiCompatibleClient.stream`，请求 `stream:true` + `stream_options.include_usage`，解析 `data:` SSE 的 content 增量与末尾 usage，并兼容服务端忽略流式返回整包；`AiCancelToken` 触发 `http.Client.close()` 中止请求。服务层输出 `AiChatStreamDelta / AiChatStreamDone / AiChatStreamCancelled` 事件；取消时保留部分文本并标记“（已取消生成）”，不执行工具写入、不记录用量。
  - **流式回复提取**：`extractPartialReplyText` 从流式累积 JSON 中解析 `reply`（处理未闭合字符串与常见转义），UI 逐段追加显示；完成后仍用完整 JSON 解析工具动作。格式类错误且尚未输出文本时最多重试一次；已输出后不重复请求。
  - **费用估算**：`AiConfig` 增加可编辑输入/输出单价（元/百万 tokens，默认 2.0/3.0，可按服务商账单修改）；新增 `estimateAiCostYuan` / `formatAiCostYuan`；AI 设置页显示累计估算费用，对话气泡显示单次 tokens 与估算费用。
  - **动作/撤销历史持久化**：`AiChatHistoryEntry` 保存文本之外的动作结果（auditId/实体/已撤销标记）、待确认动作、fallback 与 usage；聊天页重启后恢复工具卡片、待确认卡片与撤销按钮；撤销成功后标记“（已撤销）”并持久化，不再重复显示撤销；确认执行/取消待确认也会落盘。
  - **测试与验证（Round 53）**：新增 `test/ai_stream_cost_test.dart` 7 个测试（partial 提取、SSE 解析、SSE 取消、service 流式工具执行、service 取消不写入、费用估算/配置持久化、动作/待确认/usage 历史往返）；全量 `flutter test --no-pub` **295/295 通过**、`dart analyze lib test tool` **0 error / 0 warning**（85 条 info lint）。release arm64 APK 重建并 root 安装到 vivo 真机，启动 TotalTime 809ms；加密数据库仍为 encrypted 状态。本轮使用模拟 SSE/HTTP 覆盖流式链路，未再次调用真实 DeepSeek 流式 API。
**SQLCipher 默认开启与明文库自动迁移（Round 52）**：
  - **默认加密策略**：`DbEncryptionService` 在 `plain` / 状态文件缺失时自动启用 SQLCipher：无数据库文件 → 生成 256-bit 密钥并标记 `encrypted`；已有明文 SQLite 库 → 启动时在同一迁移锁内用 SQLCipher `ATTACH + sqlcipher_export` 生成 `.enc.tmp`、校验加密文件头、保存密钥、两阶段替换主库并保留 `user_version`；异常或非明文 SQLite 文件头时停止迁移，避免损坏数据。
  - **显式关闭持久化**：新增 `stateDisabled`；用户在加密设置页关闭后重启替换为明文并写入 `disabled`，下次启动不会自动重新加密，可手动重新启用；`DbEncryptionPage` 支持 disabled 文案/徽标/启用按钮。
  - **并发与恢复**：`resolveKeyOnStartup` 增加 `.lock` 文件锁；enabling 缺副本/密钥时清理残留并重新默认加密；encrypted 缺密钥仍抛错。
  - **测试**：新增“无库默认生成密钥并标记 encrypted”“已有明文库自动升级并保留数据、文件头非 SQLite”“显式关闭后保持明文”测试；全量 `flutter test --no-pub` **288/288 通过**、`dart analyze lib test tool` **0 error / 0 warning**。
  - **真机升级验证**：在已有明文化的 vivo Android 13 arm64 真机上安装新 release APK，首次启动自动迁移成功：`my_life.sqlite.state=encrypted`、数据库文件头非 SQLite、安全存储出现 `mylife.db.key`、`.enc.tmp` 已清理；启动后时间轴原有 3 流水 / 1 待办 / 1 日记 / 1 发票仍可见，无崩溃。迁移前的明文备份仅在本地临时保存，验证后已删除。
  - **分支策略**：后续改动默认提交并推送至 `pending` 分支，验证后再合并到 `main`。
**Gitee 认证加固、后台重试与 OCR 置信度（Round 51）**：
  - **Gitee 令牌移出 URL/请求体**：`GiteeStorage` 改用 `Authorization: token ...` 请求头，Content/blobs 读取不再带 `access_token` 查询参数，上传/条件写/删除的 JSON 请求体也移除 `access_token`；相关测试断言请求头正确且 URL/body 不含令牌。
  - **后台同步失败改为可重试**：`reminderBackgroundDispatcher` 的周期同步分支在失败时返回 `false`；WorkManager Android 将 `false` 映射为 `Result.retry`（此前始终返回 `true`，失败被当成成功而不重试）。成功仍返回 `true`，失败原因继续写入后台诊断。
  - **OCR 置信度提示**：识别结果对话框新增平均置信度展示（多页取所有成功页 block 平均值）；低于 80% 显示「识别置信度较低（xx%），请重点核对字段」。widget 测试覆盖高置信度与低置信度提示。
  - **验证（Round 51）**：`flutter test --no-pub` **286/286 全通过**、`dart analyze lib test tool` **0 error / 0 warning**；release arm64 APK **96,031,951 字节**重建并 root 安装，启动 TotalTime 803ms，无新增崩溃。
**AI 隐私、重试语义与 CI（Round 50）**：
  - **AI 可读范围细分**：`AiConfig` 新增 `healthReadable`（默认 true 保持兼容）；关闭后 `AiChatService` 会过滤语义上下文里的饮食/运动片段，与原有 `journalReadable`（过滤日记）共同控制发送给云端的本地上下文；AI 设置页新增「AI 可读范围：允许读取健康/饮食/运动记录」开关并持久化。
  - **AI 错误重试语义**：`AiClientException` 新增 `retryable`；仅格式类错误（非法 JSON / 缺少 content）自动重试一次，403/401 鉴权失败、429 限流/额度、5xx、超时、网络失败及非法 Base URL 不再自动重试，避免重复请求和重复计费；新增测试覆盖健康上下文过滤与非重试路径。
  - **CI 接入**：新增 `.github/workflows/ci.yml`，在私有仓库 GitHub Actions 的 `windows-latest` 上使用 Flutter 3.50.3 执行 `flutter pub get`、`dart analyze lib test tool`、`flutter test --no-pub`。
  - **验证（Round 50）**：`flutter test --no-pub` **286/286 全通过**、`dart analyze lib test tool` **0 error / 0 warning**；release arm64 APK 重建后 root 安装到 vivo 真机，启动 TotalTime 860ms，无新增崩溃；GitHub 仓库 `morangsu/MyLife` 已确认为 private、main 分支已推送；CI 工作流已提交，但本账号 GitHub Actions 当前被 GitHub 拒绝启动（提示 recent account payments have failed / spending limit 需调整），因此尚无法在 Actions 上实际验证。
**安全与成熟度加固（Round 49）**：
  - **传输安全策略**：新增 `lib/core/security/url_safety.dart`，AI Base URL 与 WebDAV 地址默认只允许 HTTPS；仅 `localhost` / `127.0.0.1` / `::1` 允许 HTTP 用于本机联调。`AiSettingsPage`、`OpenAiCompatibleClient`、`CloudSyncService._storageFor` 和云同步页保存入口均校验；AI 客户端新增 401/403、429、5xx、超时与网络连接失败的可读错误。
  - **云同步超时保护**：`CloudSyncService` 的 WebDAV/GitHub/Gitee 存储统一使用 `_CloudHttpClient` 包装，请求超时 30 秒，超时 / Socket / ClientException 映射为 `CloudSyncException`，避免同步永久卡在“同步中”。
  - **应用锁防截屏**：Android `MainActivity` 新增 `mylife/security` 通道，应用锁开启时设置 `FLAG_SECURE`、关闭时清除；Flutter `ScreenSecurity` 随 `AppLockGate` 状态同步，避免最近任务缩略图与截屏泄露账务/日记。
  - **图片附件 OCR**：`AttachmentSection` 现在对发票/保单的图片附件同样显示「识别」，临时解密后走同一 OCR/字段解析/确认写入流程，完成后清理明文预览；新增 widget 测试验证字段提取与临时文件清理。
  - **真实 DeepSeek API 联调**：使用临时环境变量中的测试 Key 调用真实 `https://api.deepseek.com/chat/completions`，验证 HTTPS + Bearer 鉴权、JSON `reply/actions` 解析与 usage 返回（测试输出 `usage_total=77`）；Key 未写入项目/测试文件/README，临时测试文件已删除。**请立即到 DeepSeek 控制台删除/吊销本次测试 Key**。
  - **验证（Round 49）**：`flutter test --no-pub` **285/285 全通过**、`dart analyze lib test tool` **0 error / 0 warning**；最终 release arm64 APK 构建并 root 安装到 vivo 真机（启动 TotalTime 1051ms），无新增崩溃。真实票据照片评测、GitHub/Gitee 手机 UI 表单逐项点击、自然周期后台成功更新远端、云同步冲突 UI、健康/信用卡功能深度与大型文件拆分为后续项。
**体验与可靠性优化（Round 48）**：
  - **后台周期同步可观测与周期任务补回**：`runBackgroundCloudSync` 执行前写入 `sync.bg_last_attempt_at`，成功后写入 `sync.bg_last_success_at` 并清空错误，失败写入截断后的 `sync.bg_last_error` 后继续抛出；`BackgroundSyncDiagnostics` 封装读写/清理，云同步页新增「后台周期同步（WorkManager）」卡片显示最近尝试/成功/错误及「尚无后台同步记录」空态。`MyLifeApp` 回到前台调用 `ReminderCoordinator.ensureBackgroundRegistered()` 重新确认两个 15 分钟周期任务（`ExistingPeriodicWorkPolicy.update`）；真机验证：切后台期间作业 #119/#120 保留，回前台后为 #121/#122 且 `Minimum latency` 仍约 11m25s（保留原计时，未重置 15 分钟窗口）。
  - **Release JNI/混淆回归测试**：新增 `test/release_hardening_test.dart`，断言 `proguard-rules.pro` 含 `ai.onnxruntime.**` keep/native 成员规则、Gradle release 挂载 `proguard-rules.pro`，并在 release mapping 存在时逐行校验 `ai.onnxruntime.**` 类名未被改写（跳过 R8 合成的 `$$ExternalSyntheticLambda` 类）；测试通过。
  - **多页 PDF OCR 进度、取消与提前停止**：`AttachmentSection` 新增可选 `renderer`/`recognizer` 注入与 `maxRecognizePages`（默认 5）；识别过程显示「正在识别第 N/M 页…」并可点「取消」（显示「正在取消…」），达到完整字段（发票四字段 / 保单五字段）即提前停止后续页，最终统一清理临时 PDF/PNG；新增两个 widget 测试：封面+发票两页提前停止（仅渲染/识别第 0、1 页）与慢 OCR 进度+取消（不进入第 2 页、清理临时文件）。
  - **云同步隐私与清理**：同步密钥默认显示掩码（「显示密钥 / 隐藏密钥」切换），二维码弹窗及复制密钥后 60 秒若剪贴板仍是该密钥则自动清空；云同步页新增「清除同步配置与凭据」危险操作（二次确认，关闭云同步并删除 WebDAV 密码 / GitHub / Gitee 令牌 / 旧版口令 / 上次上传时间，保留同步密钥与远端加密文件）；`CloudSyncStore.clearConfigAndSecrets()` 单测与 widget 测试验证后台诊断卡片、掩码、确认清除及同步密钥保留。
  - **解析器 lint 清理**：动态 RegExp 改用 Dart 字符串插值，消除 5 条 `prefer_interpolation_to_compose_strings`。
  - **验证（Round 48）**：`flutter test --no-pub` **280/280 全通过**、`dart analyze lib test tool` **0 error / 0 warning**；最终 release arm64 APK **96,031,951 字节（约 91.6 MB）**安装到 vivo Android 13 arm64 真机；真机复核：云同步页同步密钥在无障碍树中不可见（显示掩码）、「后台周期同步（WorkManager）」卡片显示「尚无后台同步记录」、回前台后周期任务 #121/#122 仍注册（保留原计时），语义检索「餐饮」仍返回 4 条命中、无崩溃。真实 DeepSeek API、GitHub/Gitee 手机 UI 表单与自然周期成功更新远端仍待后续验证。
**arm64 release 补验与修复（Round 47）**：
  - **BGE / sqlite-vector release 崩溃修复**：vivo Android 13 arm64 真机 release 包点击「重建语义索引」出现原生崩溃 `Fatal signal 6 (SIGABRT)`，logcat 为 `JNI DETECTED ERROR IN APPLICATION: java_class == null ... GetMethodID ... convertToTensorInfo / convertOrtValueToONNXValue / OrtSession.run`。根因是 release 构建的 R8 混淆/裁剪了 `ai.onnxruntime.**`，而 flutter_onnxruntime 1.10.0 / onnxruntime-android 1.28.0 的 Java/JNI 桥按类名反射访问；新增 `android/app/proguard-rules.pro`（`-keep class ai.onnxruntime.** { *; }` 与 native 成员保留），并在 `android/app/build.gradle.kts` release 构建类型追加 `proguardFiles("proguard-rules.pro")`。修复后 release 真机语义索引页显示「检索后端：sqlite-vector 扩展（SQL 全量扫描，失败自动降级 Dart 余弦）」，重建索引成功（5 chunks / 5 活跃实体，约 3.1s 含 UI 轮询开销，无崩溃）；语义检索「餐饮」返回 3 条命中（账目 #3 0.42、日记 #1 0.40、账目 #1 0.40）。
  - **SQLCipher release 真机复验**：设置→本地加密→启用→生成加密副本→完全停止并重启 App 后状态 `encrypted`，数据库文件头非 SQLite（`3f 18 9e b1 ...`），SQLCipher 引擎 4.21.0 community，用户数据保留（3 流水 / 1 待办 / 1 日记 / 1 发票 / 1 附件）；加密库打开时语义索引页显示「Dart 内存余弦（降级）」，重建索引（5 chunks）与「餐饮」语义检索（5 条命中）均成功，无 `file is not a database` 或原生崩溃。再关闭加密→重启后状态 `plain`、文件头恢复 `SQLite format 3`、数据保留、语义索引后端恢复 sqlite-vector。测试后已恢复原备份。
  - **复杂扫描 PDF OCR 与字段解析修复**：生成含倾斜、轻模糊、噪点、表格与印章的合成扫描发票/保险单 PDF（虚构主体与金额）并在真机 release 通过 DocumentsUI 附件→识别完整走通；PP-OCRv6 对中文正文识别准确，发现 `DocumentFieldParser` 两个真实规则缺陷：① 电子发票「购买方信息 / 销售方信息」标题后另起一行「名称：X」被误提为「信息」；② 表头「税额」与列数字分行导致税额漏提。解析器改为标题块+单行标签提取买卖方名称，税额按显式标签、合计行金额列（金额/税额两个数值）、价税合计（小写）减去不含税金额兜底提取，并新增 3 个真实排版回归测试。
  - **多页 PDF 识别**：`AttachmentSection._recognize` 由固定第 1 页改为最多 5 页逐页渲染+OCR（每页临时 PNG 与解密 PDF 统一清理），识别结果合并页面分隔文本后解析字段；真机用「第 1 页封面 + 第 2 页电子发票」两页扫描 PDF 实测，对话框显示两页 OCR 文本并正确给出：发票号码 24312000000123456789、销售方 北京云帆商贸有限公司、购买方 上海星河科技有限公司、税额 13.00 元。
  - **WorkManager 15 分钟自然周期验证（部分完成）**：手机前台启动并保持进程存活时，WorkManager 两个周期任务（提醒 catchUp 与 `mylife.periodic.sync`，均为 900000ms = 15 分钟）在约 15 分钟后触发并完成重排（WorkManager DB 的 `last_enqueue_time` 更新为 02:15:50，随后系统作业 #109/#110 以约 15 分钟最小延迟重新入队）。该自然周期后台同步指向临时本机 WebDAV 服务，但测试服务已随测试进程退出，未产生远端写入，因此「自然周期→成功远端更新」未得到证明；应用切到后台后下一窗口未见作业再次触发（jobscheduler 中该包作业消失，系统 stopped=false，疑被厂商后台策略清理）。
  - **本机 WebDAV 增量同步实测（手动触发）**：用运行中的本机 WebDAV（adb reverse tcp:18080）+ 手机云同步页「立即同步增量」验证同一配置链路成功：UI 显示「上次同步：2026-12-20 02:18（上传 4 条）」，服务端依次记录 MKCOL/PUT：`base-1.bin`（4142B）、`manifest.bin`（264B）、`media-index.bin`（1940B）、`media/6727…ca13.bin`（44144B）并回读媒体索引，均为加密容器。
  - **收尾清理**：测试结束后用手机备份完整恢复 `app_flutter`/`shared_prefs`/`databases`（状态 plain、文件头 SQLite、3 流水/1 待办/1 日记/1 发票/1 附件、4 条向量；同步配置与临时密码已清除、保留原媒体/同步密钥），冷启动 686ms；已删除测试 PDF、临时备份 tar、本机测试服务/数据与截图等临时产物。**尚未完成项**：真实 DeepSeek API（无可用 API Key）、GitHub/Gitee 手机 UI 表单逐项点击、自然周期成功更新远端（设备后台策略限制）。
  - **验证（Round 47）**：`flutter test --no-pub` **274/274 全通过**（含 backup_crypto_test 10 个）、`dart analyze lib test tool` **0 error / 0 warning**；最终 release arm64 APK **96,031,691 字节（约 91.6 MB）**，root 安装到 vivo Android 13 arm64 真机并完成上述 release 真机验证。
**同步可靠性与附件体验优化（Round 42）**：
  - **新设备手动恢复识别增量**：`CloudSyncService.restoreFromCloud()` 不再仅凭本机 `sync.generation` 决定路径；现在读取云端 `manifest.bin` 并用同步密钥解密校验（`proto=1`、`generation`、`baseFile`），有效则直接走增量合并/覆盖恢复（清空 18 张表+`sync_items` 后加载基线+全部增量，并重建媒体），新设备未启动过自动同步也能手动「合并恢复 / 覆盖恢复」；无 manifest、旧版口令或校验失败回退旧全量/旧版逻辑。
  - **自动同步前后台门控**：`MyLifeApp` 实现 `WidgetsBindingObserver`，只有 `AppLifecycleState.resumed` 才允许自动同步；后台暂停消抖/退避计时器但保留脏标与待重试标记，回到前台立即补同步或重试（失败退避仍 30s/2m/5m/15m）；前台消抖 10s / 最长 60s 不变。
  - **附件预览安全与体验**：图片附件打开改为应用内内存解密 + `InteractiveViewer` 缩放/拖动预览，不写明文临时文件、不调用系统查看器；PDF 仍解密到私有预览后经 `FileProvider` 系统查看；应用首帧清理上次遗留的 `docs/preview` 明文，`writePreview` 仅保留当前一份；`AttachmentSection` 改用 `material_ui` 并安全查找 `ScaffoldMessenger`。
  - **验证（Round 42）**：`dart analyze lib test tool` **0 error/0 warning**；新增 4 个测试（`auto_sync_coordinator_test` +2：后台暂停消抖/计时器与回前台补同步、失败退避遇后台暂停回前台重试；`incremental_cloud_sync_test` +1：全新设备直接手动合并/覆盖恢复识别增量清单；`attachment_section_test` 1：图片应用内解密预览且不生成明文预览；`media_sync_test` 补启动清理预览断言）；本轮重跑 **251 个测试全部通过**（含 `cloud_sync_test` 5 回归；`backup_crypto_test` 10 个未改算法未重跑；累计 261）；**release arm64 APK 95,802,315 字节（约 91.4 MB）构建成功并 `pm install -r` 升级安装到 Android 13 arm64 测试机，冷启动 597 ms，无 flutter:E/AndroidRuntime:E 错误，MainActivity 前台**。
  - **仍未完成/未验证**：真机文件选择器/PDF 系统查看/真实云端自动同步未点击级验证；自动同步仅前台（未接 WorkManager 后台任务）；远端无真正 CAS，基线压缩与旧 delta/墓碑/媒体 blob GC 未实现；PDF 仍不做文本提取/字段自动填充/内置渲染/OCR；附件不进入旧全量 `.backup`、导出与回收站。
**增量同步与重要附件（Round 41b：自动同步 + 手动上传/恢复兼容 + 发票/保单图片/PDF）**：
  - **自动同步**：`AutoSyncCoordinator` 在应用首帧后（`app.dart` post-frame）自动同步一次；监听 `AppServices.revision` 的本地更改只打脏标，按 10s 消抖/最长 60s 强制触发（`Timer`，单飞锁），失败按 30s/2m/5m/15m 退避重试；启动/自动同步要求云同步总开关已开启（未开启/配置不全直接跳过）；远端合入（`appliedOps>0`）时在抑制自身监听下 `revision` 自增刷新页面，不反向再触发同步；`AppServices.dispose` 取消监听/计时器。仅应用进程存活期间的前台自动同步；未接 WorkManager 后台任务，也未监听网络变化（失败靠退避）。
  - **云同步页**：新增「自动同步（增量）」卡片：开关（存 `app_settings.sync.auto_enabled`，默认开）、状态（同步中/上次同步（上传/合并/冲突数）/待同步/失败原因）、「立即同步增量」/「重试」；保留原「上传加密备份 / 合并恢复 / 覆盖恢复 / 旧版口令恢复」。
  - **手动上传/恢复与增量兼容**：`CloudSyncService.syncIncremental()` 首次无 manifest 时先读取旧全量 `.backup`，用当前同步密钥合并进本地再建立增量基线（防止覆盖旧数据；旧版口令 v1/v2 备份仍走旧恢复入口）；`upload()` 仍写旧全量 `.backup`，若本机已启用增量则同时 `resetBaseline()` 提升 generation 发布新基线并同步媒体；`restoreFromCloud(merge:true)` 启用增量后走 `engine.sync()`（拉取远端增量 + 发布本地差异），`merge:false` 走 `overwriteFromRemote()`（清空 18 张业务表与 `sync_items` 后加载远端基线+全部增量，并清空本地附件元数据后重放媒体索引）；服务层 `_syncBusy` 让自动/手动互斥，并发时提示稍候；无增量初始化/旧版口令/无 manifest 时保持原 legacy 行为。
  - **schema v5 附件**：新增 `attachments`（owner_type invoice/insurance、owner_id=transaction_id、sha256、file_name、mime、size_bytes、local_path、deleted_at、created_at、updated_at；索引 owner_type+owner_id）；v4→v5 创建该表并把既有 `invoices.image_path` 迁移为附件记录（PNG/JPEG/PDF 按扩展名设 mime；旧库无 invoices 表的局部测试库跳过）；`BackupService.schemaVersion` 仍为 3，附件通过媒体同步而非旧全量备份。
  - **本地加密与媒体同步**：`AttachmentService` 用 `LocalMediaCipher`（设备密钥 AES-256-GCM，`MLFILE1`）加密保存到应用私有 `images/attach_<sha256>.<ext>`；只接收 `image/jpeg|png|webp` 与 `application/pdf`；`SyncMediaService` 将附件明文以同步密钥 v3 容器加密上传到 `<P>.d/media/<sha256>.bin`（内容寻址去重），元数据加密写入 `<P>.d/media-index.bin`（按 invoice/insurance 所属交易流水 gid 标识，墓碑软删传播），下载后用设备密钥重新加密落地；索引并发写入采用“读-合并-写-回读校验”最多 3 次；已删除附件仅写墓碑，远端 blob/本地文件不做 GC；其它图片/临时文件永不上传；视频/音频/Word 等未支持。
  - **发票/保单 UI 与 PDF**：新增 `AttachmentSection` 嵌入 `/invoices` 与 `/insurance` 列表卡片：`file_selector` 选择图片或 PDF（>20 MB 二次确认）、添加/列出/打开/删除（软删）；`MainActivity` 新增 `mylife/file_open` 通道 + `FileProvider`（`<applicationId>.fileprovider`，`res/xml/file_paths.xml`）；打开时解密到应用私有 `docs/preview`（清理旧预览明文，保留当前一份），由系统 `ACTION_VIEW` 选择器打开；**PDF 首版仅附件级加密保存/同步/系统查看，不做文本提取、发票字段自动填充、内置渲染或 PDF OCR**。`file_selector 1.1.0` 及 Android/iOS/Web/平台接口/cross_file 经 `pub.flutter-io.cn` 拉取，许可登记进 `THIRD_PARTY_NOTICES.md`（BSD-3-Clause）；`pubspec.lock` 的 hosted URL 已随镜像变为 `pub.flutter-io.cn`。
  - **验证（41b）**：`dart analyze lib test tool` **0 error/0 warning**；本轮新增 10 个测试（`auto_sync_coordinator_test` 6：启动一次/消抖合并/最长窗口/云开关关闭/退避重试/远端刷新不反触/开关与 syncNow；`incremental_cloud_sync_test` 2：WebDAV Mock 端到端首次基线/第二设备/增量；手动合并/覆盖（增量清单）与上传重建 generation 2；`media_sync_test` 2：本地附件加密/去重/读取/软删恢复，跨设备只上传发票/保单附件到 `media/<sha>`+墓碑删除传播+重复同步幂等）；本轮重跑 247 个测试全部通过（含 `cloud_sync_test` 5 回归；`backup_crypto_test` 10 个未改算法未重跑；项目累计 257）；**release arm64 APK 构建成功（约 91.6 MB）并 `pm install -r` 升级安装到 Android 13 arm64 测试机，冷启动 589 ms，无 flutter:E/AndroidRuntime:E 错误，MainActivity 前台**；真机未做文件选择/系统查看器/真实云同步端到端点击验证（无可用真实远端凭据，auto sync 默认在云配置开启时生效），也未在设备上做 PDF/图片附件实际同步。
  - **限制/未实现**：manifest/媒体索引无真正 CAS（WebDAV/Gitee/GitHub 通过写入后回读校验+重试，冲突时可能抛“请重试”）；增量基线压缩/旧 delta 清理与墓碑/已删媒体 blob GC 未实现；附件不进入旧版 `.backup` 全量包，也不进入导出/回收站；预览明文临时文件位于应用私有目录，打开一次后只保留最近一份；`file_selector` 系统文件选择器与 FileProvider 打开未做真机交互验证；离线本地备份恢复不含媒体；PDF OCR/字段提取未实现。
**增量同步（Round 41a：数据引擎已实现；自动同步/UI/附件 PDF 由 41b 接入）**：
  - **目标/进度**：按已确认需求实现「多设备冲突合并 + 手动上传恢复保留 + 自动同步（启动一次、更改消抖）+ 重要媒体（图片/PDF）同步」的分阶段方案。**本轮完成 41a 数据引擎与协议**；尚未接入 `AppServices` 自动触发、云同步页面状态、手动按钮新语义，也未实现 `attachments`/PDF/保单图片媒体同步（41b）；当前最终 APK 仍为 Round 40，不含增量同步入口。
  - **schema v4**：`tables.dart` 新增 `SyncItems`（`entity_type/local_key/gid/base_json/rev/state/synced_at`，主键 `(entity_type, local_key)`，`gid` 唯一）；`database.dart` `schemaVersion 3→4`，`if (from < 4) createTable(syncItems)`；`sync_items` 仅本机使用、不进入备份/导出（`BackupService.schemaVersion` 仍 3）。
  - **云对象存储**：新增 `cloud_object_storage.dart` 的 `CloudObjectStorage { readObject(name), writeObject(name, bytes) }`；`WebDavStorage`/`GitHubStorage`/`GiteeStorage` 实现派生路径 `<配置路径>.d/<name>`（WebDAV 先 MKCOL 逐级建目录，GitHub/Gitee 复用 Contents API path/sha，旧 `download/upload` 行为保持）。
  - **增量协议与引擎**：新增 `lib/features/sync/domain/sync_models.dart`、`lib/features/sync/data/sync_table_registry.dart`、`lib/features/sync/data/incremental_sync_engine.dart`：远端 `manifest.bin`/`base-<gen>.bin`/`delta-<gen>-<device>-<seq>.bin` 全部用同步密钥 v3 容器（HKDF-SHA256 + AES-256-GCM）加密；18 张业务表（交易/分类/回本/订阅/保险/发票/信用卡/账单/预算/预算提醒/待办/子任务/日记/标签/食物/饮食/运动/用量）参与同步；引用列在规范行中转为全局 ID，落地时按本机 `sync_items` 重映射；首次无 manifest 时上传基线，新设备加载基线并按自然键匹配本地旧数据（含唯一回退键，避免改名/改备注后重复），本地差异随后作为 delta 发布；每轮同步只上传变化的行（字段级 `changed` + 完整规范行）与 manifest，不重传基线。
  - **冲突合并**：字段级三方合并（本地相对 `base_json` 改动 vs 远端 `changed`/差异）；不同字段并发修改直接合并；同字段冲突按 `(rev, deviceId)` 字典序决胜（逻辑版本 rev，不依赖设备时钟；平局 deviceId 较大者胜）；物理删除 vs 本地编辑同样按 `(rev, deviceId)` 决胜，编辑胜出时保留并再发布会复活；自然键并发新建（同名分类等）选 `min(gid)` 作为收敛 gid，并强制再发布使双方采用同一 gid；合并结果会在同一轮重新计算 diff 并发布。**尚未实现**：增量基线代次压缩/墓碑 GC、旧远端全量 v3 自动并入（将在 41b 包装层处理）、旧数据改名后与非唯一回退键的极端情况（多候选时放弃匹配）。
  - **验证（41a）**：`dart analyze lib test tool` **0 error / 0 warning**；新增 9 个测试：`incremental_sync_test.dart` 6 个（基线初始化/第二设备加载与引用重映射/仅 delta 上传、并发不同字段合并、同字段冲突收敛、删除 vs 编辑保留并收敛、同名分类 gid 收敛、已有旧数据按自然键接入并上传差异）、`cloud_object_storage_test.dart` 3 个（WebDAV MKCOL/PUT/GET、GitHub path/ref、Gitee POST/GET）；非慢测试 **232 个一次通过**（上一轮 223 + 9；`cloud_sync_test` 5/5 回归通过；`backup_crypto_test` 10 个未改算法本轮未重跑）；`health_migration_test` 增加 v4 创建 `sync_items` 断言。本轮未重建 APK（引擎尚未接入 UI/启动流程）。
  - **下一步 41b**：接入 `CloudSyncService`/`AppServices`；启动后自动同步一次 + `notifyChanged` 脏标记消抖 10s / 最长 60s + 单飞锁/退避重试；云同步页自动同步开关与状态；手动上传重置增量基线、手动合并/覆盖恢复适配增量清单并兼容旧 v3；`attachments` 表 + 发票/保单图片与 PDF 选择/系统打开/加密同步（`file_selector` 经 pub 国内镜像拉取，需登记许可）；之后 41c 可选 PDF 文本提取/OCR。
**健康模块：饮食记录 + 运动记录 + AI 记录（Round 40）**：
  - **范围与入口（按用户确认）**：纯本地食物库（内置 47 种常见食物每 100g 参考值 + 自定义食物；不联网、不接 Open Food Facts），入口为时间轴页头与日记页头「健康」图标、记一笔页「其他支出新建」中的「饮食记录 / 运动记录」；**不新增底部 Tab**。新增 `/health`（今日摄入/目标进度/运动/近 7 天汇总）、`/health/diet` 与 `/health/diet/new` / `/health/diet/edit/:id`、`/health/exercise` 与 `/health/exercise/new` / `/health/exercise/edit/:id`、`/health/foods`、`/health/settings`。
  - **数据与迁移（schemaVersion 3）**：新增 `Foods` / `DietLogs` / `ExerciseLogs` 三表（软删、标签、source/aiGenerated、日期索引）；`embeddings.entity_type` 与 `ai_audit_logs.entity_type` CHECK 扩展 `diet`/`exercise`，v2→v3 迁移重命名+重建两表并保留既有行；`HealthRepository`（食物库、饮食/运动 CRUD、每日/7 日汇总、目标与体重设置）接入 `AppServices` 并挂 `onEmbeddingNeeded`；内置食物与运动预设为本地 Dart 常量（14 个运动预设的 MET 参考值）。
  - **估算与快照**：饮食从食物库选食物+份量后自动计算 kcal/蛋白/碳水/脂肪（可手动修改）；日志保存营养快照，修改或删除食物库不影响历史；运动消耗 = MET × 体重(kg) × 时长(h)（体重在健康设置中调整，可手动覆盖消耗）；全部标注“估算/仅供参考，不构成医疗或营养建议”。
  - **AI 工具（纳入 Phase 1）**：注册 `createDietEntry` 与 `createExerciseEntry`（白名单字段，自动剥离 `id`/`source`/`deleted_at` 等禁止字段，写入与 `ai_audit_logs` 同事务，标签同步，postCommit 触发向量化，沿用写操作二次确认）；内置/自定义食物按名称+份量自动估算，运动按预设 MET+体重自动估算或接受手动消耗；`AiAuditService` 支持回滚（软删进入回收站）；AI 审计页实体筛选新增饮食/运动。
  - **跨模块集成**：时间轴 30 天窗口分页加入饮食/运动条目（点击直达编辑，支持未来项/旧数据加载）；全局关键词搜索（饮食/运动分组）与语义检索（BGE 索引/检索纳入 diet/exercise 实体）；Markdown 导出增加「饮食记录」「运动记录」表（CSV/Beancount 保持原格式）；备份 schema v3：导出/恢复/合并包含食物/饮食/运动（导入旧 v1/v2 备份缺表按空兼容，合并按内容去重并重映射食物 ID）；回收站支持 `food`/`diet`/`exercise` 的软删→恢复/彻底删除；云同步复用加密备份整体流程；食物库软删同样进入回收站。
  - **验证**：`dart analyze lib test tool` 0 error / 0 warning；`flutter test` 合计 **238/238 通过**（47 个非慢文件 **223** 个测试一次通过；`cloud_sync_test` 5/5、`backup_crypto_test` 10/10 单独运行通过，后者本轮慢跑约 4.5 分钟，属纯 Dart Argon2id JIT 波动）。新增 6 个测试文件 11 个测试：`health_repository_test`、`health_ai_tools_test`、`health_integration_test`（时间轴/语义索引/备份导出-加密导入-合并去重/回收站）、`health_migration_test`（真实 SQLite v2→v3 迁移并保留旧向量/审计行，验证新 CHECK 接受 diet/exercise）、`health_pages_test`、`health_flow_widget_test`（健康饮食流程：空态→新建→选内置食物自动估算→保存→列表显示）；`backup_test` 的版本过高拒绝用例更新为 `schema_version: 4`。本轮无新增在线依赖/下载。
  - **真机升级冒烟（Android 13 arm64，正式签名，保留原测试数据）**：最终 release APK `build/app/outputs/flutter-apk/app-release.apk`（**95,538,495 B，约 91.1MB**）；root `pm install -r` 覆盖安装 Round 39 版本后首次启动 `TotalTime 840ms`、`flutter:E`/`AndroidRuntime:E` 无错误、前台聚焦 `MainActivity` 正常。**未在真机上手动逐页点测健康页/新增记录/AI 实际联调**（仅完成主机 223+15 单测、构建与升级启动冒烟）；健康 UI 交互由 widget/流程测试覆盖，AI 真实模型调用与新增工具对话需真机配置 API Key 后验证。
  - **限制/后续**：食物参考值与 MET 估算为粗略参考，内置项为少量常用项（无专人维护在线库），可在食物库添加自定义；暂不含动作组数/次数/重量细分、饮水、围度/体重趋势、健康平台/Health Connect、拍照识别营养标签；用户主动开启 AI 时，语义检索上下文可能包含健康条目（作为不可信上下文隔离，不自动发送）；备份/云同步为整体加密，健康数据敏感性沿用现有本地优先策略；未新增任何外部数据源或在线下载。
**性能优化（Round 39，窗口分页 / 重计算隔离 / 性能基线）**：
  - **时间轴窗口分页 + 骨架屏 + 派生缓存**：新增 `lib/features/timeline/data/timeline_repository.dart`（`TimelineRepository`/`TimelinePageData`/`TimelineEntry`），首屏只查最近 30 天 + 未来日期（未来待办等），空窗自动回退到最近有数据的日期窗口；`loadOlder` 以 30 天窗口向过去分页，跨模块空档自动跳到下一个有数据日期；`loadAllTags` 只投影 `tags_json` 列异步补全标签（不阻塞首屏）。`TimelinePage` 改为显式状态管理：加载时显示静态骨架屏（`timeline_skeleton` 打点）；标签集合/筛选/日期分组只在数据或筛选变化时重算；滚动接近底部或点击「加载更早记录」增量加载（按 `type:id` 去重合并）；已加载范围内无匹配标签且 `hasMore` 时提示继续加载更早记录。`AppServices` 增加 `timeline` 仓储（`lib/app/app_scope.dart`）；保留 `timeline_load_start/queries_done/loaded/painted` 打点。
  - **重计算移出主 isolate**：新增 `lib/features/settings/data/backup_codec.dart`（`buildBackupZipSync`/`decodeBackupZipSync` 纯函数 + `encodeBackupInIsolate`/`decodeBackupInIsolate` 的 `Isolate.run` 包装）；`BackupService.exportBackup/exportEncryptedBytesWithKey/exportEncryptedBytes/importBackup` 的 JSON 序列化、zip 压缩/解压、Argon2id/AES-GCM 全部在后台 isolate 执行（容器格式/密码学参数/错误语义不变；`mergeBackup` 复用 `importBackup`），备份页「处理中…」期间 UI 保持响应。`SemanticIndexService` 的 Dart 余弦回退改为 SQL 侧下推软删/类型/排除过滤，向量扫描在行数 ≥ `fallbackIsolateThreshold`（默认 64，可注入测试）时经 `Isolate.run` 执行（`scanEmbeddingCandidates` 纯函数）；移除三表全量 `_activeEntityKeys` 加载。
  - **性能基线与工具**：新增 `tool/round39_benchmark_test.dart`（主机基准：1 万条流水全量 vs 窗口分页、1 万条备份 isolate 打包/密钥加解密、1 万×512 维语义扫描）；新增 `tool/app_perf_test.dart` + `tool/integration_test_driver.dart`（真机/模拟器 profile 模式运行命令：`flutter drive --driver=tool/integration_test_driver.dart --target=tool/app_perf_test.dart --profile -d <device>`，用内存库 2400 条采集时间轴滚动 `watchPerformance` 帧耗时摘要，不触碰正式库数据）；`pubspec.yaml` dev_dependencies 增加 `integration_test`（Flutter SDK，`flutter pub get --offline` 本地解析成功，无新增外部下载；`PUB_HOSTED_URL=https://pub.flutter-io.cn` 已验证页面可达，作为后续新增包镜像预案）。
  - **主机基准（Windows 主机，`flutter test --no-pub tool/round39_benchmark_test.dart`，非真机）**：1 万条流水全量加载 `old_full_load` 83.0 / 33.5 / 36.7ms → 窗口首屏 `window_initial` 7.6 / 1.7 / 1.4ms（300 行，hasMore=true，缩量约 10–50 倍）；窗口分页加载全部 1 万行共 34 页 55.1ms；`load_all_tags` 30.3 / 22.5ms（异步、不阻塞首屏）；备份 isolate（1 万条表数据）zip 43/32ms、同步密钥加密 43/37ms、解密 44/42ms；语义回退扫描 1 万×512 维 10ms。
  - **真机测量（Android 13 arm64，root，用户授权唤醒解锁；release 正式签名；保留原测试数据）**：`PERF_LOG` 测量包 5 次冷启动 `am start -W TotalTime`：675ms（安装后首次）、509、530、492、501ms（后 4 次中位 509ms）；run2 完整打点：bootstrap_first_frame 17ms、db_warmed 92ms、timeline_load_start 141ms、timeline_skeleton 142ms、first_frame 151ms、timeline_queries_done/timeline_loaded 168ms、timeline_painted 195ms（**首屏数据等待较 Round 38 的 186–256ms / 210–262ms 缩短，骨架屏先于数据 9ms 出现**）；安装后首启 run0 较慢（db_warmed 208ms、loaded 261ms、painted 415ms，冷态）。最终正常 release（无 `PERF_LOG`）6 次冷启动：797ms（安装后首次）、570、587、546、537、540ms（后 5 次中位 546ms）；`hasPerfLog=false`、无 `flutter:E`/`AndroidRuntime:E` 错误、前台聚焦正常。设备/系统启动波动大、样本量有限，仅作同机参考。
  - **验证**：`dart analyze lib test tool` 0 error / 0 warning；全量 `flutter test` **227/227 通过**（212 个测试在 41 个非慢文件中一次通过；`cloud_sync_test` 5/5、`backup_crypto_test` 10/10 因纯 Dart Argon2id 的 JIT 耗时偶发变慢，单独以 `--timeout 3m` 运行通过；此前全量 219）。新增测试：`timeline_pagination_test`（30 天窗口边界/未来项/跨模块/软删/标签全量/旧数据回退/4 页加载不重不漏）、`timeline_pagination_widget_test`（首屏只显示最近窗口 + 点击「加载更早记录」出现旧记录）、`backup_isolate_test`（明文 zip/同步密钥 v3/Argon2id 低参数 isolate 往返与错误语义）、`semantic_isolate_test`（isolate 与 inline 结果一致、类型/排除/软删过滤、扫描函数最高分 chunk/阈值/limit）。最终 APK：`build/app/outputs/flutter-apk/app-release.apk`（arm64，90.8MB，正式签名 `CN=MyLife`）。
  - **限制/未验证**：① `tool/app_perf_test.dart` 的 `flutter drive --profile` 真机/模拟器运行未执行（本机 `flutter test` 报 integration_test 插件未检测；为避免 debug/profile 包替换真机正式签名 App 及影响现有数据，本轮未在真机安装 profile 测试包），需在 AVD 或独立设备上运行；② 时间轴窗口分页固定 30 天/页，稀疏历史数据可能需多次「加载更早记录」（后续可考虑每页最少条数自动扩展）；标签筛选作用于已加载范围，旧标签结果需继续加载更早；③ 双重 `MaterialApp`（bootstrap → MyLifeApp）合并、其他 Tab 首开尖峰、RepaintBoundary/图片解码微优化、真机备份 Argon2id 绝对耗时（本机 JIT 波动大，未作为结论）与原生 KDF 评估留待后续；④ 本轮未新增在线下载/模型/外部依赖（integration_test 来自 Flutter SDK）；后续若新增包或按需下载模型，优先国内镜像并验证可达性与校验，`pub.flutter-io.cn` 已验证可达（Gradle 镜像沿用既有阿里云/腾讯配置）；⑤ 含 `integration_test` dev 依赖时，`flutter build apk` **不要加 `--no-pub`**（或先重新生成插件注册表）：release 构建会过滤 dev 插件；若沿用非 release 生成的 `GeneratedPluginRegistrant.java` 会报 `dev.flutter.plugins.integration_test` 包不存在；本轮最终包已用正常 `flutter build apk --release` 重建。
**云同步随机密钥 + 扫码分享（Round 37）**：
  - **密钥**：`SyncKeyCodec` 定义 `mylife-sync-key:v1:<base64url(32 字节，无填充)>`；`CloudSyncService.ensureSyncKey` 首次生成并只存安全存储；`importSyncKey`（容忍空白/换行、严格校验前缀/版本/长度/规范编码）、`rotateSyncKey`（重新生成，带确认与旧密文提示）；`syncKeyText` 读取展示。
  - **加密容器 v3**：`BackupCrypto.encryptWithKey/decryptWithKey`：256-bit 同步密钥经 `HKDF-SHA256`（随机 salt 16B，info 域分隔）+ `AES-256-GCM`（随机 nonce 12B）；header `version=3,kdf=hkdf-sha256,cipher=aes-256-gcm`；旧 v1 PBKDF2 / v2 Argon2id 仍通过口令 API 解密；`BackupService.importBackup/mergeBackup` 新增 `key` 参数、`exportEncryptedBytesWithKey`；`CloudSyncService.upload/restoreFromCloud` 使用同步密钥，`restoreFromCloud(legacyPassphrase: …)` 兼容旧口令远端备份。
  - **页面与分享**：`/settings/cloud-sync` 显示密钥（分组展示）、「显示二维码」「复制密钥」「扫码导入」「粘贴导入」「重新生成」；新增 `/settings/cloud-sync/scan`（`mobile_scanner` 7.5.1，仅相机扫码 QR，接收 `mylife-sync-key:v1:` 才返回，错误权限显示提示）；`qr_flutter` 4.1.0 生成二维码；导入替换前确认；剪贴板/二维码/丢失/历史提交风险文案已提示。
  - **依赖与许可**：新增 `mobile_scanner 7.5.1`（BSD-3-Clause；Android 端依赖 Google ML Kit Barcode Scanning 专有库 + CameraX，受 ML Kit 条款约束）、`qr_flutter 4.1.0`（BSD-3-Clause）、`qr 3.0.3`（BSD-3-Clause），`THIRD_PARTY_NOTICES.md` 与 `licenses/BSD-3-Clause.txt` 已补。
  - **验证**：新增 `sync_key_codec_test`（生成/编码/空白容忍/非法拒绝）；`backup_crypto_test` 增加 v3 往返/随机盐/错密钥/篡改/API 隔离；`cloud_sync_test` 全部改为随机密钥流程（确保生成/轮换/导入；WebDAV/GitHub/Gitee v3 加密上传 + 合并/覆盖 + 错误密钥拒绝；旧口令 v2 `legacyPassphrase` 兼容）；`cloud_sync_page_test` 验证密钥展示/二维码弹窗/粘贴导入/字段与按钮；`dart analyze` 0 error / 0 warning、`flutter test` **217/217 通过**。构建成功：release arm64 95,143,675 B（90.7MB）、release x64 105,088,746 B（100.2MB）、debug arm64 231,261,924 B；**未实测真机扫码/相机权限弹窗**（手机处于锁屏，不擅自解锁）。

**安全加固（Round 36，按安全评审的高收益项）**：
  - **关闭 Android 系统备份**：`AndroidManifest.xml` 增加 `android:allowBackup="false"`、`android:fullBackupContent="false"`、`android:dataExtractionRules="@xml/data_extraction_rules"`；新增 `res/xml/data_extraction_rules.xml` 对 cloud-backup 与 device-transfer 均排除 root/file/database/sharedpref/external；`aapt2 dump xmltree` 已在 arm64 release APK 确认三项标志生效。
  - **备份/云同步 KDF 升级 Argon2id**：`BackupCrypto` 新容器 version 2：`Argon2id(t=3, m=64 MiB=65536 KiB, p=4)` 派生 256-bit 密钥 + AES-256-GCM（16B salt、12B nonce、独立 mac）；仍支持解密旧 v1 `pbkdf2-hmac-sha256`（≥100k）备份；校验版本/KDF/参数上下界（内存 19456–262144 KiB、并行度 1–16、迭代 1–10）拒绝畸形容器；本机基准 64MiB/t3/p4 派生 284ms。
  - **口令与明文导出策略**：本地备份默认要求 ≥12 位密码，仅当用户勾选「仍要导出明文 zip（不推荐）」才允许明文；云同步口令最少 12 位（同步相关文案同步更新）；CSV/Markdown/Beancount 导出前新增明文警告确认对话框。（注：Round 37 起云同步不再使用用户口令，改为应用生成 256-bit 随机密钥）。
  - **OCR 图片落盘加密**：新增 `lib/core/security/local_media_cipher.dart`：AES-256-GCM + 随机 256-bit 设备密钥（仅存系统安全存储 `mylife.media.key`），容器格式 `MLFILE1`(7B)‖nonce(12B)‖mac(16B)‖ciphertext；`OcrSaveService` 新保存的票据图片改为 `images/ocr_<ts>.<ext>.enc`（原图 SHA-256 仍用于查重）；旧版已保存的明文 `images/*.jpg` 不自动迁移（需用户自行清理或后续迁移）。
  - **保留的既有设计**：SQLCipher 仍以系统安全存储里的 256-bit 随机密钥（无需 Argon2id 派生）；多设备 HPKE/X-Wing 信封、Keystore 用户认证绑定密钥、1 MiB 分块流式加密暂未实施（等真正多设备需求/库成熟）。
  - **验证**：`backup_crypto_test` 更新（v2 参数/往返/错误口令/篡改/参数越界/畸形容器/旧 v1 兼容）；新增 `local_media_cipher_test`（往返/随机 nonce/篡改/错密钥/格式校验）；`ocr_dedupe_test` 断言保存图片为 `.enc` 且可解密回原图；`dart analyze` 0 error / 0 warning、`flutter test` **215/215 通过**；重建 APK：release arm64 88,156,358 B（84.1MB）、release x64 97,157,798 B（92.7MB）、debug arm64 231,031,535 B。真机未复测手机端 Argon2id 耗时/旧图片迁移（如实标注）。

**首页信息层次与记一笔整合（Round 35）**：① **日记页三层区分**——「日记总览」强调色卡（连续徽章 + 累计/总字数/最长连续大数字 + 本月/连续说明）、「那年今日」次级底色回忆卡、浅色「日记记录 · 共 N 篇 · 按日期倒序」分组标题，条目改为日期徽章（日/月/心情 emoji）+ 日期/周几/精力/字数/摘要/标签胶囊；② **记账页统计卡整合**——月份切换（上/下月、日历图标、本月徽章）移入统计卡顶部，中段收入/支出/结余，底部新增「预算 / 订阅 / 保险」小统计（预算金额+已用且超支/接近着色、订阅月均+活跃数、本月保险金额+笔数），点击分别进入预算/订阅/保险页；记账快捷胶囊精简为分类/报表/信用卡/发票；③ **记一笔页整合支出新建**——新增「其他支出新建」卡：拍照记账（`/ocr`）、AI 记账（`/ai`，替换原 M2 占位提示）、订阅（`/subscriptions/new`）、保险（`/insurance/new`）；分类「新建/管理分类」保留。验证：`test/navigation_shortcuts_test.dart` 扩展为两项用例（含预置预算 100000 分/订阅 4300 每月/保险 12000 的统计断言与切月后「未设预算」「本月 0 笔」断言）；`dart analyze` 0/0、`flutter test` **211/211 通过**；真机（arm64）验证记账页显示「2026年12月 本月 / 预算 未设预算 / 订阅 ¥86.00/月 1 个活跃 / 保险 ¥0.00 本月 0 笔」、日记页显示「日记总览｜连续 1 天｜累计 1 篇｜总字数 4｜最长连续 1 天」与日期徽章条目、记一笔页「其他支出新建」四按钮可点击（订阅→新增订阅），无错误；预览 `build/ledger_summary_preview.png`、`build/journal_list_preview.png`、`build/edit_quick_expense_preview.png`；正式签名 release arm64 88,090,214 B（84.0MB）/ x64 97,091,654 B（92.6MB）。

**布局与入口调整（Round 34）**：底部五 Tab 顺序改为 `记账 / 回本 / 时间轴（居中，默认页） / 待办 / 日记`（`lib/app/app_shell.dart` 的 `_dests` 与 `lib/app/router.dart` 的五个 `StatefulShellBranch` 同步，`initialLocation` 仍为 `/timeline`）；把原来只能在设置里添加/管理的入口前移到业务页：记账页快捷胶囊新增「订阅 / 保险 / 发票」（与预算/分类/报表/信用卡并列），记一笔页与 OCR 确认页的分类区新增「新建分类 / 管理分类」按钮（进入 `/categories`，返回后自动刷新候选），搜索页新增「标签管理」胶囊；设置页原有入口保留，不破坏旧路径。GitHub 参考（2026-12 调研）：`flow-mn/flow`（535★）、`musabagab/Money-Manager-Expenses-tracker-app`（135★）、`devaldaki3/BudgetBudy`（105★）、`nafishahmeddev/fintracker`（104★）等 Flutter 记账项目的布局普遍以首页/总览为核心 Tab、在交易列表页直接放新增与分类等快捷入口，设置页只留偏好与系统项，因此采用「时间轴居中 + 内容入口回到记账/搜索页」。验证：新增 `test/navigation_shortcuts_test.dart`（Tab 顺序与默认选中、记账页订阅入口可跳转、记一笔页分类入口可跳转）；`dart analyze` 0 error / 0 warning、`flutter test` **210/210 通过**；真机（arm64）验证 Tab 中心点 x=132/336/**540**/744/948 顺序正确、记账页出现订阅/保险/发票、记一笔页出现「新建分类」，无错误（预览 `build/nav_ledger_preview.png`）；正式签名 release arm64（88,089,930 B / 84.0MB）、x64（97,091,370 B / 92.6MB）重建并通过 `apksigner` `CN=MyLife` 校验。

**界面主题（Round 33，暖玫 / Warm Rose Blush）**：把原与「复习 App」同色的米橙纸感主题改为温暖亲切的**暖玫粉 + 奶油杏**配色（保留同一套 `PaperColors` 令牌与明暗双主题）：亮色 `bg #F8EEE9 / surface #FFFBF8 / text #3D2C2B / accent #BC5469（白字对比 ≥4.5） / accentStrong #8E3548 / accentSoft #FCE9EB / accent2 #E9A5A0`，暗色 `bg #1C1618 / surface #272022 / accent #E58A9C / accentStrong #F6BCC5 / onAccent #241417`，成功/警告/危险同步调为暖调鼠尾草绿/蜂蜜棕/暖红；改动集中在 `lib/core/theme/tokens.dart`，其余页面全部通过 `PaperTheme` 令牌自动跟随（应用锁深色遮罩保持中性）。验证：`dart analyze` 0/0、`flutter test` **209/209 通过**；arm64 调试包安装到真机冷启动 3694ms 正常显示新主题无错误（预览截图 `build/theme_preview_warm_rose.png`）；正式签名 release arm64（84.0MB）/x64（92.6MB）已用 `CN=MyLife` 重建并通过 `apksigner` 校验。

**数据库升级**：schemaVersion 2；`onUpgrade` 创建 `app_settings`、`todo_subtasks` 并新增 `invoices.image_sha256`、`todos.repeat_rule`、`journals.mood/energy`（模拟器旧 v1 库启动迁移成功）。**新增依赖**：`local_auth` 3.0.4、`androidx.appcompat:appcompat:1.7.0`（主题改为 AppCompat）；`THIRD_PARTY_NOTICES` 已更新。

## 目录结构（feature-first）

```
lib/
├── app/                 # AppScope 组合根、App、外壳（5 Tab 悬浮玻璃底栏）、go_router 路由
├── core/                # clock / money / database / tags / theme
├── features/
│   ├── ledger/ repayment/ todo/ journal/ credit/ subscription/ insurance/ invoice/ timeline/
│   ├── notifications/   # catchUp + 本地通知/WorkManager + 页面
│   ├── recycle_bin/     # 回收站
│   ├── ai_assist/       # AI 安全层 + 云端对话（client/config/cost guard/usage/chat service + /ai /ai/settings /ai/audit）
│   ├── semantic/        # BGE 向量 + 语义检索 + /semantic 管理页
│   ├── ocr/             # OCR 引擎/字段提取/查重成账 + /ocr 页面 + 系统分享接收（share_intent_service）
│   └── settings/        # 设置 / 备份（zip + 加密 .backup）/ 本地加密 / 云同步说明页 / 关于
└── main.dart
assets/models/           # BGE 与 OCR 模型（内置）
android/app/src/main/jniLibs/arm64-v8a/librusto.so   # OCR 原生库（arm64）
android/app/src/main/jniLibs/x86_64/librusto.so      # OCR 原生库（x86_64，模拟器用，官方 v0.4.1 release）
android/app/src/main/jniLibs/{arm64-v8a,x86_64}/libsqlite_vector.so  # sqlite-vector v1.2.0 扩展（Apache-2.0）
tool/native/vector_windows_x64.dll  # sqlite-vector 宿主测试库（Apache-2.0）
lib/core/security/local_media_cipher.dart  # OCR 图片落盘 AES-256-GCM 加密（设备密钥存安全存储）
lib/app/bootstrap_app.dart  # 启动引导页：首帧后异步开库/预热/预读应用锁
lib/app/app_lock.dart     # 应用锁服务/闸门（local_auth）
lib/core/database/app_settings_service.dart  # AppSettings 键值设置
lib/features/settings/data/export_service.dart / cloud_sync_service.dart  # 导出与加密云同步
docs/GITHUB_RESEARCH.md  # GitHub 同类项目调研与优化方向
licenses/Apache-2.0.txt  # Apache-2.0 组件许可全文
tool/mock_ai_server.mjs  # 本地 OpenAI 兼容 mock 服务器（开发联调）
LICENSE / THIRD_PARTY_NOTICES.md  # MIT 许可与第三方许可清单
test/                    # 单测（内存 SQLite + FakeClock + FakeEmbedder/FakeAiClient）
ui-design-spec/          # UI 设计文档 + HTML 参考稿
```


## 正式签名（Release）


> **本项目已生成正式签名**（Round 32）：`android/key.jks` + `android/key.properties`（均被 `.gitignore` 忽略，不随仓库分发；口令随机生成且仅存在本机文件）；alias `mylife`；证书 DN `CN=MyLife, OU=Mobile, O=MyLife, L=Local, ST=Local, C=CN`；证书 SHA-256 `eab6dc05b04d1a53419c82281fd303d3ee128261f07e6d645d9940c1a11bfdb4`；release arm64/x64 均用此签名（`apksigner verify --print-certs` 通过）。请立即把 `.jks` 与 `key.properties` 备份到安全位置（丢失后无法再对已发布应用签名升级），不要提交 Git 或发给他人。
1. 生成 keystore（**不要提交 keystore 与密码到仓库**）：

```bash
keytool -genkeypair -v -keystore my-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias mylife
```

2. 在 `android/key.properties`（已被 `android/.gitignore` 忽略）写入：

```properties
storePassword=<你的 store 密码>
keyPassword=<你的 key 密码>
keyAlias=mylife
storeFile=<keystore 绝对路径或相对 android/ 的路径>
```

3. 构建：`flutter build apk --release --target-platform android-arm64`。
   - 存在 `android/key.properties` → 使用其中配置的 release keystore 签名；
   - 不存在 → 回退 Android Debug 签名（仅本地自用，不可用于正式分发/上架）。
## 验证记录

- `flutter test`：161/161 通过。
- `flutter analyze`：0 error / 0 warning（仅 info 级 lint）。
- `flutter build apk --debug --target-platform android-arm64`：成功（含 SQLCipher 4.21.0 community `libsqlcipher.so` arm64、`librusto.so`、`libsqlite_vector.so`、local_auth）；`build/app/outputs/flutter-apk/app-debug.apk`（约 184–220MB，本次 231,031,456 B）。另有 x64 模拟器验证包 `build/app/outputs/flutter-apk/app-debug-x64.apk`（约 184MB，192,944,862 B）。
- `flutter build apk --release --target-platform android-arm64`：成功，当前 **84.0MB**（88,089,854 B；初版 135.7MB，ABI 过滤后见 Round 17；含 SQLCipher/OCR/sqlite-vector 原生库与 BGE/OCR 模型；模板默认 debug 签名）；`android-x64` release 当前 **92.6MB**（97,091,294 B，初版 137.8MB，另存 `app-release-x64.apk`）。
- **Android 16（API36）x86_64 模拟器 release 运行**：安装 release x64 包，冷启动 `am start -W` TotalTime 2374ms，首页正常，设置→云同步（可选）页渲染默认关闭/双条件未满足/规则说明，无 Flutter 错误。
- **Android 16（API36）x86_64 模拟器通知/提醒验证**：提醒与权限页（通知权限/精确提醒/立即检查）渲染正常；点击「允许通知」触发系统权限弹窗并授权成功；「允许精确提醒」打开系统 Alarms & reminders 页，未授权时提示降级；`appops` 授权后状态变为「已允许」；通过 UI 创建订阅（¥15.00/每月/2026-12-19）→ 重启 App 后 `dumpsys alarm` 显示 `RTC_WAKEUP` 精确提醒已注册；`dumpsys jobscheduler` 显示 WorkManager 周期任务已注册。
- **Android 16（API36）x86_64 模拟器端到端业务流程**：待办新建 `buy milk` → 勾选完成后从「未完成」移入「已完成」；日记写入 `hello world` 后列表显示 `2026-12-18 | hello world`；AI 助手无 Key 发送 `hello` 后重启 App，对话历史仍恢复显示（历史持久化）；记账删除 `music ¥15.00` → 回收站显示「剩余 30 天」→ 点恢复后回收站清空、记账合计回到 ¥57.50；时间轴跨模块展示订阅支出、已记流水、已完成待办（`buy milk | 已完成`）与日记；全程无 Flutter 错误。
- **Android 16（API36）x86_64 模拟器云端 AI 全链路（本地 OpenAI 兼容 mock 服务器）**：`adb reverse tcp:18080 tcp:18080` + `tool/mock_ai_server.mjs`；在 AI 设置页将 Base URL 改为 `http://127.0.0.1:18080`、API Key `sk-test` 并保存（显示「API Key 已保存在本机安全存储」）；AI 助手点「午饭 30」→ mock 收到 `POST /chat/completions`（`Authorization: Bearer sk-test`、model `deepseek-chat`、7 条 messages、末条 user 为「午饭 30」）→ 回复「好的，已记一笔午饭 ¥30.00。」并执行 `createTransaction` → 点「撤销」提示「已撤销 AI 创建的流水（进入回收站）」→ 记账合计回到 ¥57.50；无 Flutter 错误。
- **性能基线采集（Android 16 x86_64 模拟器）**：debug x64 冷启动 8.0–8.8s、release x64 冷启动 2218ms；BGE 模型加载 355ms、passage embed 5–67ms、首次 query embed 427ms（含加载）/后续 77ms、语义检索 126ms（5 chunks，5 hits）；debug 构建 `PerfFrameMonitor` 采集 12 段 60+ 帧滚动/切页：稳态 build avg 2.6–5.3ms、p90 3.7–10.9ms、raster avg 17–43ms（swiftshader 软件渲染，不代表真机 GPU）。
- **包体积优化验证（Round 17）**：`build.gradle.kts` 按 `target-platform` 过滤 ABI 后，arm64 release 从 135.7MB 降至 **82.8MB**（-52.9MB），x64 release 从 137.8MB 降至 88.4MB（后加入 x86_64 `librusto.so` 与 `libsqlite_vector.so` 现为 91.6MB），debug 从 ~253/273MB 降至 ~184MB；APK 内 `lib/` 仅保留目标 ABI（arm64 release 仅 `arm64-v8a` 57.6MB；x64 release 仅 `x86_64`）。x64 release 包在模拟器安装、冷启动（2873ms）、时间轴显示既有数据、无 Flutter 错误。
- **Android 16（API36）x86_64 模拟器备份端到端（Round 18）**：设置→数据与备份→导出备份（明文）→ 生成 `app_flutter/backups/mylife_backup_20261218_174205.zip`（16,797 B）并在应用内列出；删除 `music ¥15.00` 流水后记账合计 ¥42.50；在应用内点「恢复」→ 提示「恢复完成：4 条流水、0 张卡、0 张账单、1 条待办、1 篇日记」→ 记账合计恢复 ¥57.50。再以密码 `pw123` 导出 `.backup`（17,004 B，AES-256-GCM）→ 删除 `music` 后带密码恢复成功（合计恢复 ¥57.50）；错误密码拒绝由单测覆盖（UI 提示未在本次 dump 中捕获）。全程无 Flutter 错误。备份页说明文案已更新为「可设密码加密为 .backup（AES-256-GCM + PBKDF2）」。
- **Android 16（API36）x86_64 模拟器待办到期通知（Round 19）**：待办页新建 `remind test`，通过日期/时间选择器（文本输入模式）设截止 `2026-12-18 17:52` → 重启 App 后 `dumpsys alarm` 出现对应 `RTC_WAKEUP` 精确闹钟（ScheduledNotificationReceiver）→ 到点（17:52:00.237）系统通知栏出现 `NotificationRecord`：`pkg=io.github.mylife.my_life id=100004`、channel `mylife_reminders`（到期提醒）、importance=4、文本「remind test」、带系统通知声音与点击启动 PendingIntent；其余订阅提醒（次日 09:00）仍在 alarm 列表中。
- **Android 16（API36）x86_64 模拟器回本端到端（Round 20）**：回本 tab → 新建回本项 → 选择既有支出 `music ¥15.00`（按次数，默认 N=10）→ 创建后列表显示「0, music | 进行中 | 按次数 · 已用 0/10 次 | 已回本 0.00 | 剩余 15.00 | 总额 ¥15.00」；详情显示「按次数 | 进行中 | 15.00」「已回本 S(0) 0.00 / 剩余 15.00 / 进度 0/10 次」、每期计划第1期 1.50；点「打卡」→ 弹窗「记录一次使用」→ 确认后显示「已回本 S(1) 1.50 / 剩余 13.50 / 进度 1/10 次」、使用日志「2026-12-18 17:56」；无 Flutter 错误。
- **Android 16（API36）x86_64 模拟器信用卡端到端（Round 21）**：设置→信用卡→添加卡片（发卡行 BankA / 别名 TestCard / 后四位 1234 / 额度 5000）→ 卡片列表显示「TestCard | 生效中 | BankA · ···· 1234 | 额度 ¥5,000.00 | 账单日 / 还款日 每月 5 日 / 25 日」；进入卡片账单页「生成本月占位账单」→「2026-12 账期 | 待还 | 到期 2026-12-25 | 应还额 | 待填写」；账单详情→编辑账单填应还额 200→显示 ¥200.00；去还款（金额预填 200.00）→ 确认 → 状态「已还」、累计已还 ¥200.00、还款历史「2026-12-18 · 转账还款 200.00」、提示「还款已记录（转账，不计收支）」；记账合计保持 收入 ¥0.00 / 支出 ¥57.50 / 结余 ¥0.00（transfer 不计收支），转账筛选可见；无 Flutter 错误。另：还款金额非法（如 200.00200）时 SnackBar 已由原始 `FormatException` 文本改为「还款金额无效：最多 2 位小数」（记账页同类错误改为「金额或日期无效：…」）。
- **Android 16（API36）x86_64 模拟器预算与报表端到端（Round 22）**：记账→预算→新增预算（总预算、上限 100）→ 列表显示「57, 总预算 | 正常 | 已用 ¥57.50 / ¥100.00」并可删除；记账→报表→显示「收入 ¥0.00 / 支出 ¥57.50 / 结余 ¥0.00」「分类占比：未分类 100.0% 57.50」「净额视图：支出（毛额）57.50 / 关联退款 0.00 / 净支出 57.50」「信用卡还款（不计收支）：本月还款 200.00」；切到「净额」视图显示一致（无退款时毛额=净额）；无 Flutter 错误。
- **Release 签名配置验证（Round 23）**：`android/app/build.gradle.kts` 支持读取 `android/key.properties`（`storePassword/keyPassword/keyAlias/storeFile`）。无该文件时 `flutter build apk --release --target-platform android-arm64` 成功（82.8MB，apksigner 显示 `CN=Android Debug`）；用临时测试 keystore + 临时 key.properties 构建，apksigner 显示 `CN=MyLife Test Signing, O=MyLife, C=CN`，验证后已删除临时 key.properties/keystore 并回退默认签名重建。未持有用户正式 keystore。
- **Android 16（API36）x86_64 模拟器重启重排（Round 24）**：重启前 12 个提醒 alarm（订阅 2026-12-19 09:00 等）；`adb reboot` 后不打开 App，`ScheduledNotificationBootReceiver` 被 BOOT_COMPLETED 唤起并恢复 12 个 `RTC_WAKEUP` alarm（首次等待 6s 未恢复、等待约 10–12s 后恢复，软件模拟器启动较慢）；`scheduled_notifications.xml` 已持久化；WorkManager `RescheduleReceiver` 收到 BOOT_COMPLETED。
- **Android 16（API36）x86_64 模拟器 OCR 拍照成账端到端（Round 25）**：下载并校验官方 RustO v0.4.1 `rusto-android-x86_64.tar.gz`（SHA256 匹配 `SHA256SUMS`；仓库 arm64 `librusto.so` 与官方 arm64 release SHA256 一致）放入 `jniLibs/x86_64/`；用 Pillow 生成中文小票图推送至相册 → 记一笔→拍照记账→相册选图 → 本地 OCR「1225 ms · 6 blocks」→ 确认页提取「金额 ¥35.50 / 日期 2026-12-18 / 商户 超市购物小票 / 发票号 12345678」→「确认成账」→ 账目详情「支出 | 拍照 | -35.50 | 未分类 · 2026-12-18 12:00」+「发票信息：发票号 12345678 / 销售方 超市购物小票 / 图片 images/ocr_1797589047513.png」；无 Flutter 错误。
- **Android 16（API36）x86_64 模拟器 AI 二次确认/确认执行/撤销/审计端到端（Round 26）**：AI 设置开启「AI 总开关」+「AI 写操作二次确认」并保存；AI 助手点底部快捷指令「午饭 30」→ mock 收到 `POST /chat/completions`（Bearer sk-test、deepseek-chat）→ 回复「好的，已记一笔午饭 ¥30.00。」并显示「AI 想要执行 1 项写入（二次确认已开启）· createTransaction」+「取消/确认执行」（此时未落库）→ 点「确认执行」→ 显示「已执行 createTransaction」+「撤销」→ 点「撤销」提示「已撤销 AI 创建的流水（进入回收站）」；AI 审计日志页显示最新 `create | transaction #15 | 2026-12-18 18:26 | amount_cents = 3000 | actor: ai`（带「回滚」按钮）；无 Flutter 错误。
- **Android 16（API36）x86_64 模拟器 Doze 下提醒触发（Round 27）**：新建待办 `doze test` 截止 18:30 → 重启 bootstrap 后 9 个 `RTC_WAKEUP` 闹钟 → `dumpsys deviceidle force-idle` 进入深度 Doze（`get deep` = IDLE）→ 到点后通知仍正常发出（`android.title=待办到期`、`android.text=doze test`），整个等待期间保持 `IDLE`（`exactAllowWhileIdle`）；测试后 `unforce`。另新增 [LICENSE](LICENSE)（MIT）与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)（BGE/PP-OCRv6/RustO/SQLCipher/ONNX Runtime 与直接依赖许可清单）。
- **最终核验（Round 28）**：`flutter test` 161/161；`dart analyze` 0 error / 0 warning；四个变体 APK 均为最新源码构建并核对内容（release arm64 86,853,408 B / release x64 95,774,731 B / debug arm64 192,913,288 B / debug x64 192,913,178 B；均含 `librusto.so`、`libsqlcipher.so`、BGE 模型）；仓库内无 `key.properties` / `*.jks` / `*.keystore`；`MyLife/` 非 git 仓库（未执行提交）；release x64 包模拟器冒烟：安装成功、冷启动 TotalTime 2269ms、首页显示 OCR 流水「超市购物小票 -35.50」与「信用卡还款 转账 200.00」、记一笔→拍照记账页正常渲染、无 Flutter 错误。
- **遗留补齐 + GitHub 调研（Round 29）**：① sqlite-vector v1.2.0 官方 x86_64/arm64 原生库入库（Apache-2.0，`licenses/Apache-2.0.txt`）；`AppDatabase` 未加密路径启用 auto-extension + `SemanticIndexService` SQL 全量扫描（`vector_init` COSINE normalized=1），加密 SQLCipher 路径自动降级 Dart 余弦；模拟器实测 `backend=sqlite_vector`、`/semantic` 页显示后端；`semantic_vector_test` 验证与 Dart 余弦排序/分数一致、过滤软删、`reindexAll` 后可用。② 系统分享接收图片（冷/热启动）模拟器实测进入 OCR 确认页；关闭 Flutter 默认深链避免 `data` URI 误路由。③ `/invoices` 增加编辑发票信息对话框（调用 `InvoiceRepository.update`），模拟器实测打开编辑（5 字段预填）→ 销售方改 `NewSeller` 保存 → 提示「发票信息已更新」、卡片显示 `NewSeller | 12345678 | ¥35.50 · 2026-12-18 | 超市购物小票`。④ `flutter test` 163/163、`dart analyze` 0 error/0 warning；APK 重建：release arm64 87,000,747 B（83.0MB）、release x64 96,002,187 B（91.6MB）、debug arm64 230,999,848 B、debug x64 192,913,254 B。⑤ 调研文档 [docs/GITHUB_RESEARCH.md](docs/GITHUB_RESEARCH.md)。
- **Top10 优化 + 加密云同步（Round 30）**：逐项实现并单测覆盖（见上方「优化项与加密云同步」表），`flutter test` **205/205 通过**、`dart analyze` 0 error / 0 warning；重建四个 APK（release arm64 84.0MB / 88,089,854 B、release x64 92.6MB / 97,091,294 B、debug arm64/x64 约 184MB）。模拟器实测：旧 v1 数据库启动自动迁移 v2 成功（原时间轴流水仍在）、设置页「导出 CSV/Markdown/Beancount」与「云同步」入口出现、云同步页渲染（开关/WebDAV/GitHub/Gitee/加密说明）、预算页显示月份切换与「预算历史对比（近 4 个月）」，无 Flutter 错误。未做真机/真实云服务/真实生物识别联调。
- **arm64 真机验证（Android 13 / SDK 33，arm64-v8a，1080×2400，root；全程未重启手机；仅对本 App 调试包操作，root 仅用于把生成的测试小票拷入 App cache 与读取数据库文件头）**：
- **真实服务联调 + 正式签名（Round 32）**：
  - **正式签名**：生成 `android/key.jks`（RSA 2048，有效期 10000 天，alias `mylife`，CN=MyLife）+ `android/key.properties`（随机口令，均未打印、未写入文档）；`flutter build apk --release` 重建 arm64（88,089,854 B / 84.0MB）与 x64（97,091,294 B / 92.6MB），`apksigner verify --print-certs` 均为 `CN=MyLife, OU=Mobile, O=MyLife, L=Local, ST=Local, C=CN`，SHA-256 `eab6dc05b04d1a53419c82281fd303d3ee128261f07e6d645d9940c1a11bfdb4`。
  - **真实服务联调**（临时 Flutter 集成测试在宿主机用真实 HTTPS 跑 `CloudSyncService`/`AiChatService`；凭据经环境变量传入，测试文件与临时目标文件已删除，未写入仓库/App/日志）：
    - **WebDAV（坚果云）**：校验 PROPFIND 207 / MKCOL 201 / PUT 201 / GET 200 / DELETE 204；App 上传加密备份 1038 B；合并恢复（1 条流水 + 1 篇日记）与覆盖恢复均成功；错误同步口令抛 `FormatException` 且不破坏数据；远端测试文件已 DELETE（204），空文件夹删除 403 待手动清理。
    - **GitHub 私有仓**：创建私有测试仓并上传加密备份 1037 B；**发现问题**：真实 Contents API 返回的 `content` 解码长度（1539）与 `size`（1037）不一致，导致恢复时报「备份缺少 data.json」→ 修复 `GitHubStorage.download`：校验 `size` 不一致时回退 `GET /git/blobs/{sha}` 取原始字节；修复后合并/覆盖恢复均成功；测试文件已 DELETE，私有仓库因 token 无 `delete_repo` 权限未删（手动删除）。
    - **Gitee 私有仓**：创建私有测试仓并上传加密备份 1036 B；**发现问题**：文件缺失时 Contents API 返回 HTTP 200 空数组 `[]` 而非 404 → 修复 `GiteeStorage._meta` 将空数组视为缺失（POST 创建 / 带 sha PUT 更新）；合并/覆盖恢复成功；测试仓库已通过 API 删除（204）。
    - **DeepSeek 真实 API**：`/chat/completions` 返回「好的，已为你记录今天的午餐支出 30 元。」；工具 `createTransaction` 执行成功（流水 `expense 3000 午餐 source=ai`、审计 `actor=ai`、用量 `requests=1 prompt=592 completion=68 total=660`）；**发现问题**：首次调用模型把 `occurred_at` 输出为字符串/ISO 日期，被严格整数校验拒绝（`occurred_at 必须为整数`）→ 修复 `AiToolExecutor` 兼容毫秒整数/数字字符串/ISO 日期时间、拒绝非法字符串；系统提示明确 `occurred_at` 可省略（仅给 `local_date`）；新增 `ai_occurred_at_test`。
  - 新增单测（GitHub Blob 回退、Gitee 空数组、AI occurred_at 容错）后全量 **209/209 通过**，`dart analyze` 0 error / 0 warning。
  - **凭据清理提醒**：测试用 GitHub token / Gitee token / DeepSeek API Key / 坚果云密码未被写入任何文件或设备，建议测试完立即在对应平台撤销/删除；同时手动删除 GitHub 私有测试仓库与坚果云 `mylife_sync_test` 空文件夹。
  - 安装 `app-debug.apk`（arm64）：首次冷启动 5129ms、二次 4098ms，首页正常，无 Flutter 错误。
  - **OCR arm64**：`ACTION_SEND` 分享合成小票（App cache `file://`）→ `[ocr] 2458 ms · 6 blocks` → 确认页提取 金额 ¥35.50 / 日期 2026-12-18 / 商户「超市购物小票」/ 发票号 12345678；滚动后点「确认成账」→ 账目详情「支出 | 拍照 | -35.50 + 发票信息」，首页时间轴显示；期间一次点按钮坐标落在 (0,0)（按钮在屏外）未触发。
  - **SQLCipher arm64**：启用本地加密 → 生成加密副本 → 重启 App 时首次失败 `SqliteException(26): while opening the database, automatic extension loading failed: file is not a database`；**根因**：`openAppDatabase()` 无条件调用 `ensureSqliteVectorLoaded()`，而 SQLite `sqlite3_auto_extension` 是进程级 C 全局注册，在加密库 `sqlite3_open` 时早于 setup 的 `PRAGMA key` 执行；**修复**：仅未加密时注册（`db_encryption_service.dart`），重建安装后恢复正常。验证：已加密文件头 `e8 71 f3 c3 bc ba 37 1f 7e 76 19 d9 ae 68 a0 e6`（非 SQLite 明文头），状态页「已加密 | SQLCipher 引擎：4.21.0 community」，OCR 流水在加密库上写入并在 App 重启后仍可见；关闭加密→重启 App→文件头 `53 51 4c 69 74 65 20 66 6f 72 6d 61 74 20 33 00`（`SQLite format 3`），数据保留，无错误。数据库路径为 `<app>/app_flutter/my_life.sqlite`（drift_flutter 默认）。
  - **BGE / sqlite-vector arm64**：语义索引页显示「检索后端：sqlite-vector 扩展…」，重建索引 2 chunks / 2 活跃实体，`bge_embed_ms=67 tokens=23`、`23 tokens=17`；登录英文备注流水 `coffee` 后语义检索：`bge_embed_ms=128 tokens=22`、`semantic_search_ms=153 backend=sqlite_vector hits=2`（结果 `#2 0.44 支出 ¥12.00` / `#1 0.42 支出 ¥35.50 超市购物小票`）。
  - **真实 GPU 帧耗时**（debug，`PerfFrameMonitor` 多段）：`avg_build_ms=3.24–11.48 / p90 5.86–17.52`，`avg_raster_ms=3.43–9.60 / p90 5.32–16.13 / max 7.37–32.09`（转场时 build 较高；稳态 raster 3–10ms）；一次 `frames=67 avg_build_ms=5.76 p90 5.86 avg_raster_ms=8.25 p90 10.36`。
  - 修复后重建四个 APK：release arm64 88,089,854 B（84.0MB）、release x64 97,091,294 B（92.6MB）、debug arm64 231,031,456 B、debug x64 192,944,862 B；`flutter test` 205/205、`dart analyze` 0 error / 0 warning。测试结束后 App 保留在测试机（本地测试数据、未加密状态）。
- **Android 16（API36）x86_64 模拟器（Pixel8_API36，headless）已验证**：冷启动约 3–5s；时间轴/设置/本地加密/语义索引页面渲染（uiautomator + 截图 OCR）；SQLCipher 启用→重启→已加密、关闭→重启→明文全流程；记一笔 ¥30.00 与 ¥12.50 → 记账合计 ¥42.50、时间轴即时刷新两条；BGE 自动索引 2 chunks 且语义检索页返回 2 条账目命中（相似度 0.51 / 0.49）；AI 助手页无 Key 发送后显示降级提示、AI 设置页（开关/后端/用量统计 0 次）正常；WorkManager 周期任务执行无错误。
- **未验证**：真实 OCR 照片准确率（仅用合成小票）、真实长时间 Doze、真实生物识别/设备密码弹窗（未改动测试机锁屏）；正式签名 keystore 需你自行备份（已生成并验证）。

