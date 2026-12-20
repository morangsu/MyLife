# 生活管理 App · HTML UI 参考

> 视觉参考 `paper_space`（纸间）的纸感设计语言；内容来自 `ui-design-spec/`（v0.8 技术设计导出的 UI 文档）。
> 覆盖「前瞻全量」：M1a 主干 + M1b 端侧模型 + M2 云端 AI，共 60 个界面/状态。

## 打开方式

直接用浏览器打开 `index.html`（纯静态，无需构建、无外部依赖、无联网）。

- 左侧：按模块分组的界面清单（G 全局 / L 记账 / R 回本 / T 待办 / J 日记 / C 信用卡 / TL 时间轴 / O OCR / A AI / S 设置）。
- 中间：手机预览（390×844），可点击底部 5 Tab 在时间轴/记账/回本/待办/日记之间切换。
- 右侧：当前界面的要点、状态、关联的 UI 设计文档链接。
- 顶栏：「全部屏幕」进入画廊视图（所有界面缩略平铺）；「深色」切换明暗主题。

## 文件

| 文件 | 内容 |
|---|---|
| `index.html` | 壳 + 全部 CSS 令牌/组件 + 交互框架 |
| `screens-1.js` | 全局 G-01~G-07、记账 L-01~L-08 |
| `screens-2.js` | 回本 R-01~R-06、待办 T-01~T-04、日记 J-01~J-03 |
| `screens-3.js` | 信用卡 C-01~C-06、时间轴 TL-01~TL-04、OCR O-01~O-07 |
| `screens-4.js` | AI 助手 A-01~A-09、设置 S-01~S-06 |

## 视觉令牌（来自 paper_space `lib/core/theme/tokens.dart`）

| 令牌 | 浅色 | 深色 |
|---|---|---|
| bg | `#EAE5DB` | `#1A1817` |
| surface | `#FFFCF6` | `#252321` |
| surface2 | `#F3EEE4` | `#2A2825` |
| surface3 | `#DFD8CB` | `#322F2B` |
| text / text2 / text3 | `#332D2A` / `#5C5149` / `#7A7069` | `#E5DED5` / `#C9C0B6` / `#998F88` |
| border / borderStrong | `#EDE4D9` / `#DBCFBF` | `#3A332E` / `#4B423B` |
| accent / accentStrong / accentSoft | `#FF7F50` / `#B4520F` / `#FFF0E6` | `#FF8A5C` / `#FFB08A` / `#3A2419` |
| success / warning / danger | `#2E7D5B` / `#8A560A` / `#B63A27` | `#4DB08A` / `#E0A94A` / `#F07A66` |
| 圆角 | sm 10 / md 14 / lg 20 / xl 28 | 同左 |
| 阴影 | `0 8px 30px rgba(0,0,0,.04)` + `0 1px 2px rgba(0,0,0,.02)` | 同结构，透明度提高 |

风格要点：暖米色纸底 + 纸纹噪点、低对比柔和阴影卡片、珊瑚橙渐变强调、悬浮玻璃底栏（圆角 24）、胶囊筛选、Material 线性图标、标题 24px w600 / 正文 14px / 辅助 12px。

## 说明

- 这是静态 UI 参考稿：所有数据为演示用 mock，按钮仅用于界面跳转（底部 Tab、返回、主题切换），不连接真实数据库 / AI / OCR。
- 文案、字段与业务规则严格对应 `ui-design-spec/` 与源《生活管理 App 技术设计文档》v0.8；未定义的交互在 `ui-design-spec/99-待确认问题.md` 中列出。
- 配色、间距、圆角取自 paper_space 设计令牌，可按需在 `index.html` 的 `:root` / `[data-theme="dark"]` 中调整。
