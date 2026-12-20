# GitHub 同类型项目调研与优化方向

> **状态更新（2026-12-18）**：Top10 优化与加密云同步（WebDAV / GitHub / Gitee，上传前 AES-256-GCM 加密）已全部实现，详见 README「优化项与加密云同步」与验证记录。
>
> 调研日期：2026-12-18。方法：GitHub Search API（按 star 排序，关键词见各表）、抓取候选项目 README 片段（raw.githubusercontent.com `/HEAD/README.md`）。star 数为抓取当时值；未逐一通读全部源码，仅据 README/描述与已知公开特性提炼，落地前请再核对对应版本。

## 1. 调研范围与候选项目

| 模块 | 搜索关键词 | 代表性项目（★ / 语言） | 说明 |
|---|---|---|---|
| 记账 / 预算 / 报表 | `personal finance app flutter`、`flutter expense tracker budget`、`budget app self-hosted`、`beancount plain text accounting` | [Actual Budget](https://github.com/actualbudget/actual)（Node/TS，local-first 同步）、[Cashew](https://github.com/jameskokoska/Cashew)（Flutter + Drift + Firebase）、[Sossoldi](https://github.com/RIP-Comm/sossoldi)（1416★ Flutter，净值/投资/税）、[OpenBudgeteer](https://github.com/TheAxelander/OpenBudgeteer)（981★ 桶预算）、[Ocular](https://github.com/simonwep/ocular)（586★）、[BudgetBee](https://github.com/budgetbee/budgetbee)（644★）、[budgie](https://github.com/kailiang0120/budgie)（64★ Flutter+Drift+Gemini）、[waterfly-iii](https://github.com/dreautall/waterfly-iii)（748★ Firefly III 客户端）、[flow](https://github.com/flow-mn/flow)（535★）、[beancount-io](https://github.com/bex-co/beancount-io)（1437★ 纯文本复式账本 + AI） | 直接同类；Cashew 与 MyLife 技术栈最接近（Flutter+Drift） |
| 订阅管理 | `subscription tracker`、`flutter subscription tracker` | [Wallos](https://github.com/ellite/Wallos)（9012★ 自托管订阅追踪）、[Sub-Track](https://github.com/ketanchoyal/Sub-Track)（48★ Flutter）、[Subara](https://github.com/DevOpen-io/Subara-Subscription-Manager)（7★ Flutter） | 专精订阅；Wallos 功能面最完整 |
| 信用卡 | `credit card reminder flutter` | [card_alert](https://github.com/pawanmaurya-dev/card_alert)（Flutter）、[CardDue](https://github.com/Mahekdabhi/CardDue)（Flutter PWA） | 都很小（0★），说明「信用卡账单提醒」细分且开源供给少 |
| 待办 | `tasks.org todo app` | [Tasks.org](https://github.com/tasks/tasks)（Android 开源待办，GitHub 搜索因未鉴权限流未取到 star；其 Release 页 README 可达）、[todo.txt-to-Tasks.org-converter](https://github.com/tallishpaul/todo.txt-to-Tasks.org-converter) | 待办专精项目；Tasks.org 为 CalDAV 生态代表 |
| 日记 | `journal diary app flutter`、`usememos memos`、`joplin notes` | [Jotsy](https://github.com/CikeSeven/jotsy)（273★ Flutter 离线日记）、[Memos](https://github.com/usememos/memos)（自托管 memo，MCP/API）、[Joplin](https://github.com/laurent22/joplin)（57682★ 加密同步笔记）、[star_book](https://github.com/hashirshoaeb/star_book)（158★ 心情日记） | Jotsy 功能清单极具参考价值 |
| OCR / 票据 | `receipt parser ocr` | [ReceiptManager/receipt-manager-app](https://github.com/ReceiptManager/receipt-manager-app)（218★ Dart）、[receipt-parser-server](https://github.com/ReceiptManager/receipt-parser-server)（102★ Python）、[CORD](https://github.com/clovaai/cord)（票据数据集）、[AIReceiptParser](https://github.com/JustCabaret/AIReceiptParser)（47★ OCR+GPT） | 专精票据解析与成账 |
| 语义检索 / 本地 AI | `sqlite vector`（pub.dev/GitHub 已知）、`on-device ai assistant android flutter`、`actual budget ai` | [sqlite-vector](https://github.com/sqliteai/sqlite-vector)（已集成，Apache-2.0）、[sqlite-vec](https://github.com/asg017/sqlite-vec)、[actual-ai](https://github.com/sakowicz/actual-ai)（560★ AI 分类流水）、[actual-mcp](https://github.com/s-stefanov/actual-mcp)（309★）、[nomad](https://github.com/varun875/nomad)（llama.cpp 本地助手） | 本地向量与 AI 记账方向 |
| 回本 / 使用成本 | `cost per use tracker`、`cost per wear` | 仅零散个人项目：`Tristinsorrells1/Cost-Per-Wear`（1★）、`torykling/cost-per-wear`（1★）、`tameika/cost-per-wear`（1★） | 几乎无成熟开源竞品，属差异化功能；可借鉴 Wallos 的统计/提醒模式 |

> 注：GitHub Search API 未鉴权限流导致个别查询（`Tasks.org tasks android`）返回 403，未继续重试；其余候选均来自实际搜索返回。

## 2. 各模块观察与优化方向

### 2.1 记账 / 预算 / 报表
**同类做得好的点（来自 README）**
- Cashew：自定义预算周期（月/周/日/一次性旅行预算）、**按分类设置预算限额**、过去预算历史查看与对比、消费/储蓄目标（把流水计入目标）。项目基于 Flutter + Drift（与 MyLife 同栈）。
- Actual Budget：local-first + 轻量同步，使多设备变更可流动；生态有 actual-ai（AI 自动分类）与 actual-mcp。
- Sossoldi：净值（Net Worth）、投资、税、多账户。
- beancount-io：纯文本复式账本 + 报表 + AI agent 可读写的账本；可导出/读入结构化文本。
- OpenBudgeteer：桶预算（Bucket Budgeting）。
- budgie：Flutter + Drift + Gemini 的本地优先智能预算。
- MyLife 现状：开销收入转账、分类预算去抖、毛额/净额报表、信用卡还款隔离、回本计算均已有；预算仅「总预算 + 分类预算」单周期。

**优化方向（按建议优先级）**
| 优先级 | 方向 | 借鉴来源 | 说明 / 工作量 |
|---|---|---|---|
| P1 | 预算周期可选（月/周/自定义一次性预算）与历史月份快照对比 | Cashew | 需要 budgets 周期字段与报表查询；中等（M） |
| P1 | 预算超支/接近限额的主动通知（如 80%/100%） | Cashew / 通用 | 复用本地通知 + 预算去抖；小（S） |
| P1 | 分类自动建议：AI 只产出分类建议（人类确认后才写），复用现有确认开关与审计 | actual-ai / budgie | 只读工具 + UI 建议；中等（M），不破红线 |
| P2 | 储蓄/消费目标（把流水或手动存入计入目标进度） | Cashew | 新表 + 页面；中等（M），超出 v0.8，需先更新设计 |
| P2 | 多币种与账户（净值视图） | Sossoldi / Wallos | 涉及金额模型与汇率，改动大（L），需设计确认 |
| P2 | 复式/科目导出（Beancount/CSV 导出） | beancount-io | 只读导出，低风险（S） |

### 2.2 订阅管理
**同类做得好的点（Wallos README）**
- 订阅 logo 自动搜索/上传、自定义分类与币种、汇率换算、统计、多通道通知（email/discord/pushover/telegram/gotify/webhook）、支付日历、移动端 App 与 API。
- MyLife 现状：到期只提醒不自动入账、确认续费生成流水并推进周期（跨月 clamp）、取消后保留历史；无 logo、无年度摊销/统计视图、提醒提前量固定。

**优化方向**
| 优先级 | 方向 | 说明 / 工作量 |
|---|---|---|
| P1 | 订阅统计：月支出、年化支出、按分类/卡片占比、即将到期日历 | 纯查询+页面；小（S） |
| P1 | 提醒提前天数可配置 + 到期当天多次/多级提醒 | 复用现有通知与去重；小（S） |
| P2 | 订阅图标：首字母/颜色主题（离线）或用户选图；避免联网抓 logo 的隐私面 | 小（S） |
| P2 | 试用期/暂停/跳过本期、按年/月/季周期成本折算 | 需 subscriptions 字段；中（M） |

### 2.3 信用卡
**同类做得好的点**
- card_alert / CardDue：卡片管理 + 还款提醒（与 MyLife 现有的卡面、账单日/还款日、占位账单、还款 transfer 一致）；共同点是都很轻。
- 可参考的行业惯例：额度使用率、免息期提示、最低还款/分期（后两者涉及利息计算）。

**优化方向**
| 优先级 | 方向 | 说明 / 工作量 |
|---|---|---|
| P1 | 额度使用率进度条与已用额度提醒（如 >80%） | 已有 credit_limit 字段；小（S） |
| P2 | 账单周期/免息期可视（消费日→账单日→还款日） | 小（S） |
| P2 | 分期/最低还款计算器（明确不计入本账本收支，只做提示） | 中等（M），需设计确认 |

### 2.4 待办（Tasks.org）
**同类做得好的点（公开特性）**
- 重复任务（RRULE）、子任务/层级、标签与过滤器、时间/地点提醒、CalDAV 同步、自定义排序、日历视图、自然语言快速录入。
- MyLife 现状：标题/备注/截止日提醒/完成/归档/标签；无重复、无子任务、无优先级/过滤。

**优化方向**
| 优先级 | 方向 | 说明 / 工作量 |
|---|---|---|
| P1 | 重复待办（日/周/月/年，完成后生成下一次，保留完成历史） | 需 todos 规则字段 + 完成逻辑；中（M） |
| P1 | 子任务（checklist 或父子关系）+ 进度 | 新表或 parentId；中（M） |
| P2 | 自然语言日期解析（“明天 9 点”等）与快速添加 | 纯本地 parser；小-中（S/M） |
| P2 | 优先级 + 过滤/排序视图（今天/逾期/全部） | 小（S） |

### 2.5 日记（Jotsy / Memos / star_book）
**同类做得好的点（Jotsy README 明确列出）**
- 富文本（23 工具）、多图/视频/录音附件、天气定位与地址精度、心情/精力、补写过去日期自动列当天照片、草稿自动保存（新建与编辑均自动保存）、日记模板（含变量占位符）、日记本/章节/归档/回收站/多选、字数统计、日历（农历/节假日/纪念日）、那年今日、趋势与标签云、时间胶囊、生物识别应用锁、ZIP 完整备份（AES-256 + 可选密码）、WebDAV/S3/网盘备份、多格式导出（Markdown/PDF/EPUB/Word/CSV）、从其他日记/笔记 App 合并或覆盖导入。
- Memos：极简单条 memo + 时间线 + 标签 + 分享控制 + API/MCP。
- MyLife 现状：纯文本一天一篇、软删复活 + 回收站、时间轴、标签、关键词/语义搜索、备份/加密。

**优化方向**
| 优先级 | 方向 | 说明 / 工作量 |
|---|---|---|
| P1 | 编辑草稿自动保存 + 离开前提示（防丢稿） | 小（S），体验收益高 |
| P1 | 心情/精力（emoji + 档位）与「那年今日」、连续记录统计 | 新字段 + 查询；小-中（S/M） |
| P1 | 图片附件（本地私有目录、备份包含）与 Markdown 导出 | 需备份/恢复路径支持；中（M） |
| P2 | 日记模板与日历月视图（可先不做农历/节假日） | 中（M） |
| P2 | 生物识别应用锁（当前仅 SQLCipher 加密 + 系统安全存储） | 需 local_auth 依赖与降级；中（M） |
| P2 | 合并导入（当前恢复为覆盖式）/ 导出 Markdown 供 Obsidian 使用 | 中（M） |

### 2.6 OCR 拍照成账（ReceiptManager 等）
**同类做得好的点**
- ReceiptManager：App 端解析 + 可选解析服务端、票据列表与统计、识别结果可修正、商店/商品归类；AIReceiptParser：OCR 后接 LLM 结构化。
- MyLife 现状：RustO PP-OCRv6 本地识别 + 规则提取（金额/日期/商户/发票号）+ 同金额同日启发式查重 + 成账写入发票；x86_64 官方库端到端已验证；系统分享已接入；重复图片/商品行项目未解析。

**优化方向**
| 优先级 | 方向 | 说明 / 工作量 |
|---|---|---|
| P1 | 重复票据判定增强：图片内容 SHA-256 + 商户名归一化 + 金额/日期组合 | 低风险，纯本地；小（S），解决当前 OCR 查重粗粒度 |
| P1 | 商户别名/常去商户学习（用户修正后记住映射） | 本地表；小-中（S/M） |
| P2 | 小票行项目解析（商品/数量/单价/税额）与分类候选 | 规则+模型难度高；中-大（M/L） |
| P2 | 多图批量导入/连拍与队列识别 | 需识别队列与进度；中（M） |
| P2 | 识别置信度低时的高亮提示与一键重拍（已有重拍，可细化字段级） | 小（S） |

### 2.7 语义检索 / 本地 AI
**同类做得好的点**
- sqlite-vector（已接入）：普通表 BLOB + `vector_init`/`vector_full_scan`，支持 COSINE、量化（INT8/TurboQuant）与低内存扫描（默认 30MB 上限）。
- actual-ai：交易自动分类（LLM 输出类别）；actual-mcp / Memos MCP：把应用数据以工具形式开放给 AI（只读/受控）。
- beancount-io：AI agent 直接操作账本（高风险，需要审计）。

**优化方向**
| 优先级 | 方向 | 说明 / 工作量 |
|---|---|---|
| P1 | 语义查重/相似流水与相似日记推荐（用真实 embedding 替代 OCR 启发式） | 复用 embeddings 表；小-中（S/M） |
| P1 | 检索 SQL 下推：按实体类型/日期过滤 + 每实体去重放 SQL，减少 Dart 侧扫描 | 改查询 SQL；小（S） |
| P2 | 向量量化（`vector_quantize`）与容量增大后的内存/耗时监控 | 需数据量与基准；中（M） |
| P2 | 语义分类建议（只建议、确认后写） | 复用二次确认与审计；中（M） |
| P2 | MCP / 本地 API 暴露（只读优先） | 安全评审与设计变更；中（M） |

### 2.8 回本 / 使用成本
- 开源竞品极少（cost-per-wear/cost-per-use 仅 1★ 实验项目），MyLife 的 `S(k)` 摊薄与余数分配已比公开项目完整，属差异化点。
- 可借鉴 Wallos：**统计图表 + 到期/闲置提醒 + 分类/币种视图**。
- 优化方向：P1 回本进度图表与「已回本/回本中/闲置 N 天」列表；P2 转卖残值与回收成本；P2 单件使用记录（每次使用的日期/场景）以支撑 by_time 更细粒度。

### 2.9 备份 / 同步 / 隐私
- Jotsy：ZIP 全量备份 + 可选密码 AES-256 + WebDAV/S3/网盘 + 合并/覆盖两种导入。
- Actual / Joplin：local-first + 同步/端到端加密；MyLife 已实现 zip 两阶段恢复 + AES-256-GCM/PBKDF2 加密 `.backup`、SQLCipher，且「恢复」目前为覆盖式替换（先导出当前库再替换，可回退）。
- 优化方向：P1 导出 CSV/Markdown/Beancount（只读，便于外部工具与迁移）；P2 恢复支持「合并」模式并给出冲突预览；P2 可选 WebDAV/自托管同步（须等 RFC-019 服务端组件与用户明确决定，当前按 RFC-024 V1 仅保留 S-05 说明页）。

## 3. 建议的下一步清单（Top 10）

1. **OCR 查重增强**（图片 SHA-256 + 商户归一化）——S，直接补齐当前短板。
2. **日记草稿自动保存 + 离开提示**——S，Jotsy 验证的高频体验点。
3. **订阅统计/年化成本 + 提醒提前量可配**——S，Wallos 核心价值。
4. **待办重复（日/周/月/年）+ 子任务**——M，Tasks.org 最高频进阶需求。
5. **语义相似查重/推荐（真实 embedding）+ SQL 过滤下推**——S/M，复用现有 sqlite-vector。
6. **预算周期/历史对比 + 超支通知**——M，Cashew 验证的预算体验。
7. **导出 CSV / Markdown / Beancount**——S，beancount-io / Jotsy 的迁移友好性。
8. **心情/精力 + 那年今日 + 字数/连续记录统计**——S/M，Jotsy/Memos 增强日记留存。
9. **AI 分类建议（只建议不直写，沿用二次确认+审计）**——M，actual-ai / budgie 思路。
10. **生物识别应用锁 + 恢复「合并」模式**——M，Jotsy/Sossoldi 隐私与迁移体验。

> 边界说明：以上为调研建议，不改变 v0.8 已定的架构、金额分存储、AI 红线（不执行账号/登录/密钥/授权/删除）与云同步 RFC-024 V1 决策；涉及新表/新字段或新依赖的项需先更新设计文档再实现。sqlite-vector 已在本轮接入（见 README「验证记录」）。
