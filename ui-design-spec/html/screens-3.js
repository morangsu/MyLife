registerScreens([
{
 id:'C-01', group:'信用卡', name:'卡片列表', milestone:'M1a',
 notes:'信用卡属记账子类型；只存后四位，不存完整卡号；展示账单日/还款日与最近账期状态。',
 states:'默认 / 空 / 加载 / 错误',
 fab: ic('plus',26),
 html: hdr('信用卡',{sub:'卡片与账单',back:true})
  + card('<div class="row"><div><div class="row-t">招行信用卡</div><div class="row-s">··· ···· ···· 3821</div></div>' + badge('待还','info') + '</div><div class="divider"></div><div class="kv"><span class="k">额度</span><span class="v">50,000.00</span></div><div class="kv"><span class="k">账单日 / 还款日</span><span class="v">每月 5 日 / 25 日</span></div><div class="kv"><span class="k">最近账期</span><span class="v">2026-12 · 待还</span></div>')
  + card('<div class="row"><div><div class="row-t">工行信用卡</div><div class="row-s">··· ···· ···· 0917</div></div>' + badge('已还','ok') + '</div><div class="divider"></div><div class="kv"><span class="k">账单日 / 还款日</span><span class="v">每月 12 日 / 次月 2 日</span></div>')
  + '<div class="muted" style="text-align:center">不存完整卡号 · 账单金额请按银行账单填写</div>'
},
{
 id:'C-02', group:'信用卡', name:'新建 / 编辑卡片', milestone:'M1a',
 notes:'发卡行、别名、后四位（可选）、账单日、还款日、额度（可选）、提前提醒天数；账单日/还款日 clamp 到月末（§5.6）。',
 states:'默认 / 校验失败 / 保存中 / 成功',
 html: hdr('新建卡片',{back:true})
  + '<div class="field"><div class="label">发卡行</div>' + input('招商银行') + '</div>'
  + '<div class="field"><div class="label">别名</div>' + input('招行信用卡') + '</div>'
  + '<div class="field"><div class="label">卡号后四位（可选）</div>' + input('3821') + '</div>'
  + '<div class="grid2"><div class="field"><div class="label">账单日（1–31）</div>' + input('5') + '</div><div class="field"><div class="label">还款日（1–31）</div>' + input('25') + '</div></div>'
  + '<div class="field"><div class="label">额度（可选）</div>' + input('50,000.00','','wallet') + '</div>'
  + '<div class="field"><div class="label">提前提醒天数</div>' + input('3') + '</div>'
  + '<div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">仅保存后四位用于识别，不存储完整卡号；每月第 N 日遇短月自动取月末。</div></div>'
  + '<button class="btn primary block">保存卡片</button>'
},
{
 id:'C-03', group:'信用卡', name:'账单列表', milestone:'M1a',
 notes:'按账期列出占位账单；应还额可空（显示“待填写”）；每账期自动建占位账单，金额由用户手动填写。',
 states:'默认 / 空 / 加载 / 错误',
 fab: ic('plus',26),
 html: hdr('招行信用卡 · 账单',{sub:'··· ···· ···· 3821',back:true})
  + card('<div class="row"><div><div class="row-t">2026-12 账期</div><div class="row-s">到期 2026-12-25</div></div>' + badge('待还','info') + '</div><div class="divider"></div><div class="kv"><span class="k">应还额</span><span class="v" style="color:var(--accent-strong)">3,280.50</span></div>')
  + card('<div class="row"><div><div class="row-t">2026-11 账期</div><div class="row-s">到期 2026-11-25</div></div>' + badge('已还','ok') + '</div><div class="divider"></div><div class="kv"><span class="k">应还额</span><span class="v">2,980.00</span></div>')
  + card('<div class="row"><div><div class="row-t">2027-01 账期</div><div class="row-s">到期 2027-01-25</div></div>' + badge('待还','info') + '</div><div class="divider"></div><div class="kv"><span class="k">应还额</span><span class="v" style="color:var(--hint)">待填写</span></div>')
  + '<div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">账单金额请按银行账单填写，App 不会自动汇总您的信用卡消费。</div></div>'
},
{
 id:'C-04', group:'信用卡', name:'账单详情 / 编辑', milestone:'M1a',
 notes:'应还额/最低还款可空且拒 0/负（RFC-027）；NULL 不参与 paid 判定；改到期日重置 remind_sent_at；累计已还 = SUM transfer。',
 states:'默认（应还额可空）/ 编辑 / 已还 / 逾期',
 html: hdr('账单详情',{back:true,actions:'<button class="iconbtn">'+ic('edit',18)+'</button>'})
  + card('<div class="row"><div class="row-t">2026-12 账期</div>' + badge('待还','info') + '</div><div class="divider"></div><div class="kv"><span class="k">应还额</span><span class="v" style="color:var(--accent-strong)">3,280.50</span></div><div class="kv"><span class="k">最低还款</span><span class="v">328.05</span></div><div class="kv"><span class="k">到期日</span><span class="v">2026-12-25</span></div><div class="kv"><span class="k">累计已还</span><span class="v">0.00</span></div>')
  + card('<div class="row-t">还款历史</div><div class="row-s" style="margin-top:6px">暂无还款流水。部分还款可多次，每次一条 transfer。</div>')
  + '<div class="field"><div class="label">应还额（可留空）</div>' + input('3,280.50','','wallet') + '</div>'
  + '<div class="field"><div class="label">最低还款（可留空）</div>' + input('328.05','','wallet') + '</div>'
  + '<div class="field"><div class="label">到期日</div>' + input('2026-12-25','','calendar') + '</div>'
  + '<div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">应还额未填时可先保存占位账单；逾期将自动标记；应还额为 NULL 时不参与“已还”判定。</div></div>'
  + '<button class="btn primary block">去还款</button>'
},
{
 id:'C-05', group:'信用卡', name:'还款确认', milestone:'M1a',
 notes:'确认还款才生成 transfer 流水（subtype=credit_card_repayment），不计收支/预算；同事务更新账单指针与状态。',
 states:'默认 / 校验失败 / 保存中 / 成功 / partial / paid',
 overlay:'<div class="overlay"></div><div class="sheet"><div class="sheet-handle"></div><div class="row-t" style="margin-bottom:10px">确认还款</div><div class="field"><div class="label">还款金额</div>'+input('3,280.50','','wallet')+'</div><div class="field"><div class="label">还款时间</div>'+input('2026-12-18 13:00','','calendar')+'</div><div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">还款记为转账，不计入支出统计与预算；部分还款可多次，累计达到应还额自动标记已还。</div></div><div class="grid2"><button class="btn ghost">取消</button><button class="btn primary">确认还款</button></div></div>',
 html: hdr('账单详情',{back:true})
  + card('<div class="row"><div class="row-t">2026-12 账期</div>' + badge('待还','info') + '</div><div class="divider"></div><div class="kv"><span class="k">应还额</span><span class="v">3,280.50</span></div><div class="kv"><span class="k">到期日</span><span class="v">2026-12-25</span></div>')
  + '<button class="btn primary block">去还款</button>'
},
{
 id:'C-06', group:'信用卡', name:'逾期与提醒展示', milestone:'M1a（平台注册 M1b）',
 notes:'到期前 remind_days 天 09:00 提醒；逾期自动置 overdue（每日检查一次，仅提醒一次）；改到期日重置提醒。',
 states:'正常 / 即将到期 / 已逾期 / 已还',
 html: hdr('账单详情',{back:true})
  + card('<div class="row"><div><div class="row-t">2026-11 账期</div><div class="row-s">到期 2026-11-25</div></div>' + badge('已逾期','danger') + '</div><div class="divider"></div><div class="kv"><span class="k">应还额</span><span class="v">2,980.00</span></div><div class="kv"><span class="k">累计已还</span><span class="v">0.00</span></div>')
  + card('<div class="row-t">系统通知预览</div><div class="li" style="margin-top:8px;border:0;padding:0"><div class="avatar" style="background:var(--accent-soft);color:var(--accent-strong)">'+ic('card',18)+'</div><div class="li-main"><div class="li-t">生活管理 · 信用卡</div><div class="li-s">某卡账单将于 3 天后到期（应还额若已填则显示）</div></div></div>')
  + card('<div class="row-t">提醒规则</div><div class="row-s" style="margin-top:6px">· 到期前 3 天 09:00 本地时间，仅一次<br>· 改到期日同事务将 remind_sent_at 置 NULL 并重排<br>· 逾期每日检查一次，仅提醒一次<br>· 文案据实，不承诺准点</div>')
},
{
 id:'TL-01', group:'时间轴', name:'首页时间轴', milestone:'M1a', nav:'TL-01',
 notes:'跨模块聚合：按 local_date 分组，混排账目/待办/日记；不做对象级外键；按标签筛选。',
 states:'默认 / 空 / 加载 / 错误 / 离线',
 fab: ic('plus',26),
 html: hdr('时间轴',{sub:'2026年12月18日 · 星期五',actions:'<button class="iconbtn">'+ic('search',20)+'</button><button class="iconbtn">'+ic('settings',20)+'</button>'})
  + '<div class="chips">' + pill('全部',true) + pill('日常','tag') + pill('工作','tag') + pill('+ 筛选','filter') + '</div>'
  + '<div class="muted" style="margin:2px 0 6px">今天</div>'
  + card(li('wallet','午饭 · 餐饮','12:30 · 支出','<div class="amount neg">-30.00</div>')
    + li('todo','整理房间','已逾期 · 待办','<span style="color:var(--danger)">未完成</span>')
    + li('book','2026-12-18 日记','今天把记账和回本…',''))
  + '<div class="muted" style="margin:2px 0 6px">昨天</div>'
  + card(li('wallet','超市采购 · 日用','18:20 · 支出','<div class="amount neg">-128.50</div>') + li('wallet','工资 · 收入','09:00 · 收入','<div class="amount pos">+8,000.00</div>'))
},
{
 id:'TL-02', group:'时间轴', name:'标签管理', milestone:'M1a',
 notes:'tags 字典与 tags_json 双写；重命名/删除走 TagService，同事务批量替换/移除所有实体中的旧名，禁止游离标签。',
 states:'默认 / 空 / 重命名 / 删除确认',
 html: hdr('标签管理',{back:true,actions:'<button class="iconbtn">'+ic('plus',20)+'</button>'})
  + card(li('tag','日常','使用 12 次','<button class="btn ghost sm">重命名</button><button class="btn ghost sm">删除</button>')
    + li('tag','工作','使用 5 次','<button class="btn ghost sm">重命名</button><button class="btn ghost sm">删除</button>')
    + li('tag','旅行','使用 3 次','<button class="btn ghost sm">重命名</button><button class="btn ghost sm">删除</button>'))
  + card('<div class="row-t">重命名标签</div><div class="field" style="margin-top:10px">' + input('新名称') + '</div><div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">重命名会同步更新所有使用该标签的记录。</div></div><button class="btn primary sm block">确认重命名</button></div>')
},
{
 id:'TL-03', group:'时间轴', name:'全局搜索', milestone:'M1a（语义 M1b）',
 notes:'关键词与语义模式切换；范围可选全部/记账/待办/日记；语义模式走 BGE 召回。',
 states:'默认 / 输入中 / 加载 / 无结果 / 语义不可用',
 html: hdr('全局搜索',{back:true})
  + input('搜索账目、待办、日记…','','search')
  + seg(['关键词','语义 (M1b)'],0)
  + '<div class="chips">' + pill('全部',true) + pill('记账') + pill('待办') + pill('日记') + '</div>'
  + card('<div class="row-t">最近搜索</div><div class="chips" style="margin-top:10px;margin-bottom:0">' + pill('餐饮') + pill('房租') + pill('12月') + '</div>')
  + '<div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">支持按标签/关键词搜索；语义搜索需端侧模型（M1b）。</div></div>'
},
{
 id:'TL-04', group:'时间轴', name:'检索结果', milestone:'M1a（语义 M1b）',
 notes:'结果按实体类型分组，命中高亮；语义模式展示召回片段并回表取详情。',
 states:'默认 / 无结果 / 加载 / 错误',
 html: hdr('搜索结果',{sub:'“餐饮” · 3 条',back:true})
  + input('餐饮','','search')
  + '<div class="muted" style="margin:8px 0 6px">记账</div>'
  + card(li('wallet','午饭 · 餐饮','今天 12:30 · 手动','<div class="amount neg">-30.00</div>') + li('wallet','晚餐 · 餐饮','昨天 19:10 · 手动','<div class="amount neg">-68.00</div>'))
  + '<div class="muted" style="margin:8px 0 6px">日记</div>'
  + card(li('book','2026-12-18','…中午吃了面…',''))
  + card('<div class="row-t">语义片段（M1b）</div><div class="row-s" style="margin-top:6px">召回 chunk：“今天把记账和回本都整理了一遍…” — 点击回表查看完整记录。</div>')
},
{
 id:'O-01', group:'OCR', name:'拍照 / 相册入口', milestone:'M1b',
 notes:'拍照记账 / 相册选择 / 系统分享接收（图片→OCR）；图像预处理后台 isolate。',
 states:'默认 / 无权限 / 选择中 / 取消',
 html: hdr('拍照记账',{sub:'仅在本机识别，不影响离线使用',back:true})
  + '<div class="card" style="text-align:center;padding:34px 18px"><div style="width:74px;height:74px;border-radius:22px;background:var(--accent-soft);color:var(--accent-strong);display:grid;place-items:center;margin:0 auto 12px">'+ic('camera',32)+'</div><div class="row-t">对准票据拍照</div><div class="row-s" style="margin-top:6px">支持拍照或从相册选择；字段提取纯本地，不上云</div><div class="grid2" style="margin-top:18px"><button class="btn primary">'+ic('camera',16)+' 拍照</button><button class="btn ghost">'+ic('image',16)+' 相册</button></div></div>'
  + card('<div class="row-t">裁剪 / 旋转</div><div class="row-s" style="margin-top:6px">选图后可裁剪、旋转，再进入识别。</div>')
  + '<div class="muted" style="text-align:center">系统分享接收的图片也会进入此流程</div>'
},
{
 id:'O-02', group:'OCR', name:'识别进度', milestone:'M1b',
 notes:'后台 isolate 执行：预处理 → OCR → 字段提取 → BGE 分类；~0.9s/页；可取消。',
 states:'进行中 / 完成→O-03 / 失败→O-07 / 取消',
 html: hdr('识别中',{sub:'本地处理 · 约 1 秒/页',back:true})
  + card('<div style="height:160px;border-radius:14px;background:var(--surface2);display:grid;place-items:center;color:var(--hint)">'+ic('image',36)+'</div><div style="margin-top:16px">' + prog(62) + '</div><div class="muted" style="margin-top:8px;text-align:center">字段提取中…</div>')
  + card(row('图像预处理','完成') + row('OCR 取字','完成') + row('字段提取','进行中') + row('BGE 分类','等待'))
  + '<button class="btn ghost block">取消</button>'
},
{
 id:'O-03', group:'OCR', name:'字段确认', milestone:'M1b',
 notes:'低置信度字段留空待确认；金额走 Money.parse；分类给候选可改；确认后映射 transaction + 发票附属表并写 audit(source=ocr)。',
 states:'默认 / 字段缺失 / 校验失败 / 确认中 / 成功→O-05',
 html: hdr('确认票据信息',{sub:'识别结果仅供参考，请核对',back:true})
  + card('<div style="height:120px;border-radius:12px;background:var(--surface2);display:grid;place-items:center;color:var(--hint)">'+ic('image',30)+' · 原图缩略</div>')
  + '<div class="field"><div class="label">金额 ' + badge('低置信度','warn') + '</div>' + input('128.50','','wallet') + '</div>'
  + '<div class="field"><div class="label">日期</div>' + input('2026-12-18','','calendar') + '</div>'
  + '<div class="field"><div class="label">商户</div>' + input('某某超市') + '</div>'
  + '<div class="field"><div class="label">发票号 / 税号</div>' + input('待补填') + '</div>'
  + '<div class="field"><div class="label">分类候选（可改）</div><div class="chips" style="margin-bottom:0">' + pill('日用',true) + pill('餐饮') + pill('其他') + '</div></div>'
  + '<button class="btn primary block">确认成账</button>'
},
{
 id:'O-04', group:'OCR', name:'重复票据提示', milestone:'M1b',
 notes:'BGE 相似度检测；疑似重复时提示，用户选择“仍然记一笔 / 查看已有”。',
 states:'无重复 / 疑似重复 / 用户忽略',
 overlay:'<div class="overlay"></div><div class="dialog"><div class="row-t" style="margin-bottom:6px">可能重复录入</div><div class="row-s" style="margin-bottom:12px">发现一条相似记录：超市采购 · 日用 · 128.50 · 2026-12-18</div><div class="grid2"><button class="btn ghost">查看已有</button><button class="btn primary">仍然记一笔</button></div></div>',
 html: hdr('确认票据信息',{back:true})
  + card('<div class="row-t">字段确认</div><div class="row-s" style="margin-top:6px">金额 128.50 · 日期 2026-12-18 · 商户 某某超市 · 分类 日用</div>')
  + '<div class="muted" style="text-align:center">确认时触发相似度检测</div>'
},
{
 id:'O-05', group:'OCR', name:'成账结果', milestone:'M1b',
 notes:'成功提示 + 生成账目摘要；可查看详情 / 继续拍下一张 / 完成；source=ocr。',
 states:'成功 / 部分字段待补',
 html: hdr('识别完成',{back:true})
  + '<div class="card" style="text-align:center;padding:30px 18px"><div style="width:64px;height:64px;border-radius:20px;background:var(--accent-soft);color:var(--accent-strong);display:grid;place-items:center;margin:0 auto 12px">'+ic('check',30)+'</div><div class="row-t">已生成一笔账目</div><div class="row-s" style="margin-top:6px">来源：拍照 · 超市采购 · 日用</div><div class="amount big neg" style="margin-top:12px">-128.50</div></div>'
  + card(li('wallet','超市采购 · 日用','2026-12-18 · 拍照','<div class="amount neg">-128.50</div>'))
  + '<div class="grid3"><button class="btn ghost sm">继续拍</button><button class="btn soft sm">查看详情</button><button class="btn primary sm">完成</button></div>'
},
{
 id:'O-06', group:'OCR', name:'通用取字结果', milestone:'M1b',
 notes:'非票据场景 OCR 文本可编辑后保存到日记 / 备注；不自动记账。',
 states:'默认 / 编辑 / 保存成功 / 无文字',
 html: hdr('取字结果',{sub:'通用拍照取字',back:true})
  + card('<div style="height:110px;border-radius:12px;background:var(--surface2);display:grid;place-items:center;color:var(--hint)">'+ic('image',30)+' · 原图</div>')
  + '<div class="field"><div class="label">识别文本（可编辑）</div><div class="card flat" style="min-height:120px;background:var(--surface2)"><div style="font-size:13px;line-height:1.8">会议纪要：本周完成记账模块与回本进度页面设计，下周开始写 HTML 参考。</div></div></div>'
  + '<div class="grid3"><button class="btn ghost sm">存入日记</button><button class="btn ghost sm">存入备注</button><button class="btn primary sm">复制</button></div>'
  + '<div class="muted" style="text-align:center;margin-top:10px">识别文本可编辑后保存，不会自动记账</div>'
},
{
 id:'O-07', group:'OCR', name:'失败兜底', milestone:'M1b',
 notes:'OCR 无结果或字段全空时转手动录入，不阻塞流程。',
 states:'识别失败 / 无文字 / 转手动',
 html: hdr('识别失败',{back:true})
  + empty('没识别到有效内容','可重拍，或直接手动录入；失败不会阻塞流程','alert','<div class="grid2" style="width:240px"><button class="btn ghost">重拍</button><button class="btn primary">手动录入</button></div>')
  + card('<div class="row-t">转手动录入</div><div class="row-s" style="margin-top:6px">进入 L-02 记一笔，可保留原图为附件（可选）。</div>')
}
]);