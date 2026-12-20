registerScreens([
{
 id:'A-01', group:'AI 助手', name:'AI 助手入口', milestone:'M2',
 notes:'云端 AI 是主角，但账号与权限操作（登录/密钥/授权/权限/删除）绝不由 AI 执行；AI 不注册任何 delete 工具。',
 states:'默认 / 输入中 / 生成中（流式）/ 失败回退 / AI 已关闭',
 html: hdr('AI 助手',{sub:'记账 · 检索 · 整理 · 写日记',back:true})
  + '<div class="bubble-row"><div class="bubble ai">你好，我可以帮你记账、整理账目、检索记录、写日记草稿。登录、授权、删除等操作请你自己完成。</div></div>'
  + '<div class="bubble-row"><div class="bubble user">午饭 30</div></div>'
  + '<div class="bubble-row"><div class="bubble ai">好的，将记为：支出 · 餐饮 · ¥30.00 · 今天。确认后写入并可撤销。</div></div>'
  + '<div class="chips" style="margin-top:10px">' + pill('记一笔') + pill('查一下本月餐饮') + pill('写今天的日记') + pill('整理账目') + '</div>'
  + '<div class="chat-input"><div class="input" style="flex:1">' + ic('sparkle',16) + '<span class="ph">和 AI 说点什么…</span></div><button class="btn primary sm">发送</button></div>'
  + '<div class="muted" style="text-align:center;margin-top:10px">AI 可关闭；可读范围与审计在设置中管理</div>'
},
{
 id:'A-02', group:'AI 助手', name:'AI 建议卡片', milestone:'M2',
 notes:'建议卡展示要点与依据片段；采纳后按类型进入落库确认；引用片段可回溯。',
 states:'默认 / 生成中 / 已采纳 / 已忽略',
 html: hdr('AI 建议',{back:true})
  + card('<div class="row"><div class="row-t">本月餐饮预算提醒</div>' + badge('AI 建议','accent') + '</div><div class="row-s" style="margin-top:8px">本月餐饮已用 108%，超出预算 ¥120.00。建议下周减少外食 2 次。</div><div class="divider"></div><div class="row-s">依据：本月餐饮支出 1,620.00 / 预算 1,500.00</div><div class="grid2" style="margin-top:12px"><button class="btn ghost sm">忽略</button><button class="btn primary sm">采纳</button></div>')
  + card('<div class="row-t">整理建议</div><div class="row-s" style="margin-top:8px">发现 3 笔“日用”可归入“超市采购”。</div><div class="grid2" style="margin-top:12px"><button class="btn ghost sm">忽略</button><button class="btn soft sm">查看依据</button></div>')
  + '<div class="muted" style="text-align:center">建议仅供参考，采纳后才会写入</div>'
},
{
 id:'A-03', group:'AI 助手', name:'AI 写日记草稿', milestone:'M2',
 notes:'根据当天时间轴生成草稿，可编辑后保存；source=ai；当天已有日记则追加/合并，不新建（RFC-021）。',
 states:'生成中 / 草稿预览 / 保存成功 / 该日已有（合并追加）',
 html: hdr('AI 日记草稿',{sub:'2026-12-18',back:true})
  + card('<div class="row-t">当天时间轴摘要</div><div class="row-s" style="margin-top:6px">记账 3 笔 · 待办 2 项 · 回本打卡 1 次</div>')
  + '<div class="field"><div class="label">草稿（可编辑）</div><div class="card flat" style="min-height:180px;background:var(--surface2)"><div style="font-size:14px;line-height:1.9">今天记了 3 笔账，整理了一下回本进度。晚上准备早点休息，明天记得交水电费。</div></div></div>'
  + '<div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">草稿由 AI 生成，保存前可自由修改；当天已有日记时追加合并，不重复新建。</div></div>'
  + '<div class="grid2"><button class="btn ghost">重新生成</button><button class="btn primary">保存到日记</button></div>'
},
{
 id:'A-04', group:'AI 助手', name:'AI 记账确认', milestone:'M2',
 notes:'仅允许白名单字段：kind∈{expense,income}、amount_cents、category_id、tags_json、note、occurred_at、local_date；subtype 固定 plain；禁 transfer/关联字段/复杂子类型（RFC-016）。',
 states:'解析中 / 预览 / 已落库（撤销）/ 校验失败 / 二次确认开启',
 overlay:'<div class="overlay"></div><div class="sheet"><div class="sheet-handle"></div><div class="row-t" style="margin-bottom:10px">确认 AI 记账</div><div class="kv"><span class="k">方向</span><span class="v">支出</span></div><div class="kv"><span class="k">金额</span><span class="v">¥30.00</span></div><div class="kv"><span class="k">分类</span><span class="v">餐饮</span></div><div class="kv"><span class="k">日期</span><span class="v">2026-12-18</span></div><div class="kv"><span class="k">备注</span><span class="v">午饭</span></div><div class="card accent tight" style="margin-top:10px"><div class="row-s" style="color:var(--accent-strong)">AI 将记一笔，可撤销；白名单之外的字段会被剥离。</div></div><div class="grid2"><button class="btn ghost">取消</button><button class="btn primary">确认落库</button></div></div>',
 html: hdr('AI 助手',{back:true})
  + '<div class="bubble-row"><div class="bubble user">午饭 30</div></div>'
  + '<div class="bubble-row"><div class="bubble ai">已解析为：支出 · 餐饮 · ¥30.00 · 今天。请确认。</div></div>'
  + card('<div class="row-t">结构化字段预览</div><div class="kv"><span class="k">kind</span><span class="v">expense</span></div><div class="kv"><span class="k">amount_cents</span><span class="v">3000</span></div><div class="kv"><span class="k">subtype</span><span class="v">plain</span></div>')
},
{
 id:'A-05', group:'AI 助手', name:'AI 检索结果', milestone:'M2',
 notes:'端侧 BGE 召回 + 云端归纳；答案附引用片段并可回表；只上传召回片段（隐私最小化）。',
 states:'检索中 / 有结果 / 无结果 / 失败回退端侧检索',
 html: hdr('AI 检索',{back:true})
  + card('<div class="row-t">答案</div><div class="row-s" style="margin-top:8px;color:var(--text2)">你本月餐饮支出为 ¥1,620.00，超过预算 ¥120.00。其中 3 笔来自“午饭”。</div>')
  + '<div class="muted" style="margin:4px 0 6px">引用片段</div>'
  + card(li('wallet','午饭 · 餐饮','2026-12-18 · ¥30.00','') + li('wallet','午饭 · 餐饮','2026-12-17 · ¥32.00','') + li('wallet','午饭 · 餐饮','2026-12-16 · ¥28.00',''))
  + '<div class="muted" style="text-align:center">答案基于以上片段，点击查看原记录</div>'
},
{
 id:'A-06', group:'AI 助手', name:'撤销本次 AI 写入', milestone:'M2',
 notes:'AI 写入成功后 Snackbar 提供“撤销”；撤销由用户触发，走既有回滚流程（软删/字段恢复，actor=user），不算 AI delete。',
 states:'可撤销 / 撤销中 / 已撤销 / 撤销失败（转 A-08）',
 html: hdr('AI 助手',{back:true})
  + '<div class="bubble-row"><div class="bubble user">午饭 30</div></div>'
  + '<div class="bubble-row"><div class="bubble ai">已记一笔：支出 · 餐饮 · ¥30.00。</div></div>'
  + card('<div class="row"><div class="row-t">午饭 · 餐饮</div>' + badge('AI','accent') + '</div><div class="row-s" style="margin-top:6px">2026-12-18 12:30 · 来源 AI</div><div class="amount neg" style="margin-top:8px">-30.00</div>')
  + '<div class="snackbar"><span>已写入一笔：午饭 ¥30.00</span><span class="act">撤销</span></div>'
},
{
 id:'A-07', group:'AI 助手', name:'AI 审计日志', milestone:'M2',
 notes:'记录 AI 每次写入（before/after 快照、action、entity_type、来源）；支持按来源筛选与回滚；action 不含 delete。',
 states:'默认 / 空 / 加载 / 失败',
 html: hdr('AI 审计日志',{sub:'可追溯、可回滚',back:true})
  + '<div class="chips">' + pill('全部',true) + pill('create') + pill('update') + pill('账目') + pill('日记') + '</div>'
  + card('<div class="li"><div class="avatar">'+ic('sparkle',18)+'</div><div class="li-main"><div class="li-t">create · 账目</div><div class="li-s">2026-12-18 12:31 · 午饭 · ¥30.00</div></div><button class="btn soft sm">回滚</button></div>'
    + '<div class="li"><div class="avatar">'+ic('sparkle',18)+'</div><div class="li-main"><div class="li-t">update · 日记</div><div class="li-s">2026-12-18 21:10 · 追加段落</div></div><button class="btn soft sm">回滚</button></div>'
    + '<div class="li"><div class="avatar">'+ic('sparkle',18)+'</div><div class="li-main"><div class="li-t">create · 待办</div><div class="li-s">2026-12-17 09:00 · 交水电费</div></div><button class="btn soft sm">回滚</button></div>')
  + card('<div class="row-t">回滚规则</div><div class="row-s" style="margin-top:6px">按 audit 的 before_json 恢复；恢复前比对当前 updated_at/version，若已被修改则提示部分回滚或放弃，不静默覆盖。</div>')
},
{
 id:'A-08', group:'AI 助手', name:'回滚确认', milestone:'M2',
 notes:'回滚前比对版本；被后续修改过则提示“内容已被修改，部分回滚或放弃”，列出可恢复字段由用户确认。',
 states:'可完整回滚 / 需部分回滚 / 冲突放弃 / 成功',
 overlay:'<div class="overlay"></div><div class="dialog"><div class="row-t" style="margin-bottom:6px">回滚这次 AI 写入</div><div class="row-s" style="margin-bottom:12px">该内容在 AI 写入后已被修改。可选部分回滚（仅恢复仍匹配的字段）或放弃，不会静默覆盖你的编辑。</div><div class="card flat" style="background:var(--surface2)"><div class="row"><div class="row-t">amount_cents</div><span class="muted">可恢复</span></div><div class="row"><div class="row-t">note</div><span class="muted">已被修改</span></div><div class="row"><div class="row-t">tags_json</div><span class="muted">可恢复</span></div></div><div class="grid2" style="margin-top:14px"><button class="btn ghost">放弃</button><button class="btn primary">部分回滚</button></div></div>',
 html: hdr('AI 审计日志',{back:true})
  + card('<div class="li"><div class="avatar">'+ic('sparkle',18)+'</div><div class="li-main"><div class="li-t">create · 账目</div><div class="li-s">2026-12-18 12:31 · 午饭 · ¥30.00</div></div><button class="btn soft sm">回滚</button></div>')
},
{
 id:'A-09', group:'AI 助手', name:'AI 设置', milestone:'M2',
 notes:'AI 总开关、可读范围、二次确认（默认关）、撤销提示、审计入口；账号与密钥仅用户操作，AI 不可代做。',
 states:'默认 / 保存成功 / 未配置 key',
 html: hdr('AI 设置',{back:true})
  + card('<div class="row"><div><div class="row-t">AI 总开关</div><div class="row-s">关闭则不联网调用 AI</div></div>' + badge('开','accent') + '</div>'
    + '<div class="row"><div><div class="row-t">AI 可读范围</div><div class="row-s">如“日记不参与 AI 检索”</div></div>' + badge('全参与') + '</div>'
    + '<div class="row"><div><div class="row-t">AI 写操作二次确认</div><div class="row-s">每次写入前确认（默认关）</div></div>' + badge('关') + '</div>'
    + '<div class="row"><div><div class="row-t">写入后撤销提示</div><div class="row-s">Snackbar 提供“撤销本次 AI 写入”</div></div>' + badge('开','accent') + '</div>')
  + card('<div class="row-t">成本与隐私</div><div class="row-s" style="margin-top:6px">AI 会上传召回片段用于整理/检索；可在设置关闭。账号与密钥请自行配置（AI 不可代做）。</div>')
  + card('<div class="row-t">审计入口</div><div class="row-s" style="margin-top:6px">查看 AI 每次写入记录与回滚。</div><button class="btn soft sm block" style="margin-top:10px">打开 AI 审计日志</button></div>')
},
{
 id:'S-01', group:'设置', name:'设置首页', milestone:'M1a',
 notes:'分组：通用 / AI 助手（M2）/ 数据与备份 / 隐私与权限 / 关于。',
 states:'默认 / AI 未启用时 AI 组置灰',
 html: hdr('设置',{back:true})
  + card(row('AI 助手','<span class="muted">M2</span>') + row('数据与备份','>') + row('隐私与权限','>') + row('关于 / 开源许可','>'))
  + card('<div class="row-t">通用</div><div class="row-s" style="margin-top:6px">外观 / 字号 / 导航顺序等（参考 paper_space 可调项）</div>')
},
{
 id:'S-02', group:'设置', name:'本地加密', milestone:'M1a',
 notes:'SQLCipher 可选开关；密钥由系统 Keystore 托管，AI 不可触达；加密×向量不兼容时自动降级本地扫描并提示。',
 states:'明文 / 加密 / 切换中 / 降级提示',
 html: hdr('本地加密',{back:true})
  + card('<div class="row"><div><div class="row-t">数据库加密</div><div class="row-s">开启后数据库文件加密（SQLCipher）</div></div>' + badge('关') + '</div>')
  + card('<div class="row-t">密钥托管</div><div class="row-s" style="margin-top:6px">密钥由系统安全存储（Keystore）托管，AI 不可触达（红线）。</div>')
  + card('<div class="row-t">加密模式下的检索</div><div class="row-s" style="margin-top:6px">若加密库无法加载向量扩展，将自动切换为本地内存扫描，并在 UI 提示“加密模式下检索走本地扫描”。</div>')
},
{
 id:'S-03', group:'设置', name:'备份导出', milestone:'M1a',
 notes:'zip（data.json + images/）；默认明文但导出前必须明示敏感并确认；可选 AES-256-GCM 密码加密为 .backup；schema_version 写入。',
 states:'默认 / 明文确认中 / 导出中 / 成功 / 失败',
 html: hdr('导出备份',{back:true})
  + card('<div class="row"><div><div class="row-t">设置密码（可选）</div><div class="row-s">AES-256-GCM；PBKDF2 ≥100k 迭代 + 随机 salt</div></div>' + badge('关') + '</div>')
  + card('<div class="row-t">明文导出提示</div><div class="row-s" style="margin-top:6px">此备份含敏感数据且未加密，请妥善保管。</div>')
  + card(row('保存位置','App 私有目录') + row('分享到外部','二次提示'))
  + '<button class="btn primary block">导出备份</button>'
  + '<div class="muted" style="text-align:center;margin-top:10px">含 data.json + images/；有密码时输出 .backup</div>'
},
{
 id:'S-04', group:'设置', name:'恢复导入', milestone:'M1a',
 notes:'读 schema_version → 按需迁移 → 两阶段 ID 重映射（关联列先置 NULL → 建映射 → 第二遍回填），同一事务，失败整体回滚。',
 states:'默认 / 需密码 / 版本过低（迁移）/ 版本过高（拒绝）/ 缺版本（按 v1）/ 恢复中 / 成功 / 失败回滚 / 悬空 FK 告警',
 html: hdr('恢复备份',{back:true})
  + card('<div class="row-t">选择备份文件</div><div class="field" style="margin-top:10px">' + input('data.zip / backup.backup','','upload') + '</div><div class="row-s">支持明文 zip 与加密 .backup</div>')
  + card('<div class="row-t">恢复流程</div><div class="row-s" style="margin-top:6px">1. 读取 schema_version<br>2. 低于当前 → 按迁移链逐级升级；高于当前 → 拒绝并提示升级 App；缺失 → 按 v1 尝试<br>3. 两阶段 ID 重映射：关联列先置 NULL 插入 → 建旧→新 ID 映射 → 第二遍 UPDATE 回填<br>4. 同一事务，失败整体回滚；映射不到置 NULL 并告警（禁止悬空外键）</div>')
  + '<button class="btn primary block">开始恢复</button>'
  + '<div class="card accent tight" style="margin-top:12px"><div class="row-s" style="color:var(--accent-strong)">恢复报告示例：成功恢复 128 条记录；3 条关联无法映射已置空并告警。</div></div>'
},
{
 id:'S-05', group:'设置', name:'云同步（可选，默认关）', milestone:'M2（可选）',
 notes:'V1 不承诺云同步；仅当用户主动开启且 RFC-019 最小服务端组件落地后才启用；version=服务端逻辑版本，updated_at=服务端权威时间；冲突按 RFC-008 裁决。',
 states:'关闭（默认）/ 前置条件未满足（置灰说明）/ 开启中 / 冲突待处理 / 同步中 / 错误',
 html: hdr('云同步',{back:true})
  + card('<div class="row"><div><div class="row-t">云同步</div><div class="row-s">默认关闭</div></div>' + badge('关') + '</div><div class="card accent tight" style="margin-top:10px"><div class="row-s" style="color:var(--accent-strong)">V1 不承诺云同步；仅在服务端组件就绪且你主动开启后启用。</div></div>')
  + card('<div class="row-t">登录 / 账号</div><div class="row-s" style="margin-top:6px">由用户自行操作；AI 不可代做（红线）。</div><button class="btn soft sm block" style="margin-top:10px">登录</button>')
  + card('<div class="row-t">冲突处理</div><div class="row-s" style="margin-top:6px">按 RFC-008 裁决；败方变更进入“冲突待处理”提示用户，不静默丢弃。</div>')
  + card('<div class="row-t">前置门禁</div><div class="row-s" style="margin-top:6px">最小服务端组件（version/权威时间发生器 + 唯一写入口）未落地前保持关闭。</div>')
},
{
 id:'S-06', group:'设置', name:'关于 / 开源许可', milestone:'M1a',
 notes:'版本号、MIT 协议、第三方依赖许可（Apache-2.0 等 NOTICE）、隐私说明。',
 states:'默认',
 html: hdr('关于',{back:true})
  + card('<div style="text-align:center;padding:10px"><div class="logo" style="width:56px;height:56px;border-radius:18px;font-size:24px;margin:0 auto 10px">生</div><div class="row-t">生活管理 App</div><div class="muted" style="margin-top:4px">版本 0.1.0 · MIT 开源</div></div>')
  + card(row('开源协议','MIT') + row('第三方依赖许可','Apache-2.0 等') + row('隐私说明','>'))
  + '<div class="muted" style="text-align:center">第三方依赖许可见列表；分发时保留 LICENSE / NOTICE</div>'
}
]);