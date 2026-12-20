registerScreens([
{
 id:'R-01', group:'回本', name:'回本列表', milestone:'M1a', nav:'R-01',
 notes:'回本项与进度概览；进度条用 u/N 比例，已回本金额用余数分配 S(k) 派生（不重复记账）。',
 states:'默认 / 空 / 加载 / 错误',
 fab: ic('plus',26),
 html: hdr('回本',{sub:'消费摊薄 · 不重复记账'})
  + seg(['进行中','已完成','已取消','全部'],0)
  + card(li('wallet','相机 · 数码','按次数 · 已用 4/12 次','<div style="text-align:right"><div class="amount">1,666.34</div><div class="muted">/ 4,999.00</div></div>')
    + '<div style="margin-top:10px">' + prog(33) + '</div><div class="muted" style="margin-top:6px">剩余 3,332.66</div>')
  + card(li('wallet','耳机 · 数码','按时间 · 已过 3/12 月','<div style="text-align:right"><div class="amount">299.75</div><div class="muted">/ 1,199.00</div></div>')
    + '<div style="margin-top:10px">' + prog(25) + '</div><div class="muted" style="margin-top:6px">剩余 899.25</div>')
  + card(li('wallet','键盘 · 数码','按次数 · 已用 30/30 次','<div style="text-align:right">' + badge('已完成','ok') + '</div>'))
  + '<div class="muted" style="text-align:center">空态：还没有回本项，去记账时勾选“设为回本项”或点右下新建</div>'
},
{
 id:'R-02', group:'回本', name:'回本详情', milestone:'M1a',
 notes:'展示金额 A、模式、已回本 S(k)、剩余、每期计划与使用日志；by_uses 打卡，by_time 随时间推进。',
 states:'active / done / cancelled',
 html: hdr('回本详情',{back:true,actions:'<button class="iconbtn">'+ic('edit',18)+'</button>'})
  + '<div class="card" style="text-align:center"><div class="chips" style="justify-content:center;margin-bottom:8px">' + badge('按次数','accent') + badge('进行中','info') + '</div><div class="amount big">4,999.00</div><div class="muted" style="margin-top:4px">相机 · 数码 · 2026-06-01 开始</div></div>'
  + card('<div class="grid2">' + stat('1,666.34','已回本 S(4)','var(--accent-strong)') + stat('3,332.66','剩余') + '</div><div style="margin-top:12px">' + prog(33) + '</div><div class="muted" style="margin-top:6px">进度 4 / 12 次（百分比用 u/N，不参与金额计算）</div>')
  + card('<div class="row-t">每期计划（余数分配）</div><div class="chips" style="margin-top:10px;margin-bottom:0">' + pill('第1期 417.00') + pill('第2期 417.00') + pill('第3期 417.00') + pill('第4期 417.00') + pill('…') + '</div>')
  + card('<div class="row-t">使用日志</div><div class="row-s" style="margin-top:6px">2026-12-18 12:00 · 日常使用<br>2026-12-10 09:20 · 拍照<br>2026-11-28 15:00 · 旅行</div>')
  + '<div class="grid3" style="margin-bottom:12px"><button class="btn primary sm">打卡</button><button class="btn ghost sm">编辑金额</button><button class="btn danger sm">取消回本</button></div>'
},
{
 id:'R-03', group:'回本', name:'新建回本项', milestone:'M1a',
 notes:'关联一笔已有 expense（1:1），不复制金额；模式 by_uses / by_time，N/M≥1。',
 states:'默认 / 校验失败 / 保存成功',
 html: hdr('新建回本项',{back:true})
  + '<div class="field"><div class="label">关联支出</div>' + input('相机 · 4,999.00 · 2026-06-01','','search') + '</div>'
  + '<div class="field"><div class="label">摊薄模式</div>' + seg(['按次数','按时间'],0) + '</div>'
  + '<div class="field"><div class="label">预计使用次数 N</div>' + input('12') + '</div>'
  + '<div class="field"><div class="label">开始日期</div>' + input('2026-12-18','','calendar') + '</div>'
  + '<div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">回本项不改变记账金额，只跟踪使用进度；预计次数 / 月数需 ≥1。</div></div>'
  + '<button class="btn primary block">创建回本项</button>'
},
{
 id:'R-04', group:'回本', name:'打卡', milestone:'M1a',
 notes:'每次打卡一条 usage_logs；u>N 置 done，已回本封顶 A，超额只记日志不加金额。',
 states:'默认 / 保存中 / 成功 / 超额提示',
 overlay:'<div class="overlay"></div><div class="sheet"><div class="sheet-handle"></div><div class="row-t" style="margin-bottom:10px">记录一次使用</div><div class="field"><div class="label">使用时间</div>'+input('2026-12-18 12:00','','calendar')+'</div><div class="field"><div class="label">备注（可空）</div>'+input('日常使用')+'</div><div class="grid2"><button class="btn ghost">取消</button><button class="btn primary">打卡</button></div></div>',
 html: hdr('回本详情',{back:true})
  + '<div class="card" style="text-align:center"><div class="amount big">4,999.00</div><div class="muted" style="margin-top:4px">相机 · 按次数 · 4/12</div></div>'
  + card('<div class="grid2">' + stat('1,666.34','已回本') + stat('3,332.66','剩余') + '</div><div style="margin-top:12px">' + prog(33) + '</div>')
  + '<div class="muted" style="text-align:center;padding:10px">弹出底部打卡面板（见覆盖层）</div>'
},
{
 id:'R-05', group:'回本', name:'编辑金额确认', milestone:'M1a',
 notes:'仅用户可改 repayable 金额（AI 不可改，RFC-007）；同事务按新 A 重算 S(k)/剩余/status，并写 audit(actor=user)。',
 states:'默认 / 校验失败 / 确认中 / 成功',
 overlay:'<div class="overlay"></div><div class="dialog"><div class="row-t" style="margin-bottom:6px">编辑回本金额</div><div class="row-s" style="margin-bottom:12px">修改将按新金额重算回本进度、剩余与状态，并写入审计。</div><div class="field"><div class="label">新金额</div>'+input('4,999.00','','wallet')+'</div><div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">金额已改，回本进度将按新金额重算；若达到 N 则自动置为已完成。</div></div><div class="grid2"><button class="btn ghost">取消</button><button class="btn primary">确认修改</button></div></div>',
 html: hdr('回本详情',{back:true})
  + '<div class="card" style="text-align:center"><div class="amount big">4,999.00</div><div class="muted" style="margin-top:4px">相机 · 按次数 · 4/12</div></div>'
  + card('<div class="grid2">' + stat('1,666.34','已回本') + stat('3,332.66','剩余') + '</div><div style="margin-top:12px">' + prog(33) + '</div>')
},
{
 id:'R-06', group:'回本', name:'取消回本', milestone:'M1a',
 notes:'用户手动置 cancelled（如原支出被退款）；摊薄进度冻结，usage_logs 保留；AI 不自动改。',
 states:'确认 / 成功',
 overlay:'<div class="overlay"></div><div class="dialog"><div class="row-t" style="margin-bottom:6px">取消回本项？</div><div class="row-s" style="margin-bottom:12px">取消后摊薄进度冻结，使用日志保留，可随时回看。此操作不会删除关联账目。</div><div class="grid2"><button class="btn ghost">再想想</button><button class="btn danger">确认取消</button></div></div>',
 html: hdr('回本详情',{back:true})
  + '<div class="card" style="text-align:center"><div class="amount big">4,999.00</div><div class="muted" style="margin-top:4px">相机 · 按次数 · 4/12</div></div>'
  + card('<div class="grid2">' + stat('1,666.34','已回本') + stat('3,332.66','剩余') + '</div>')
},
{
 id:'T-01', group:'待办', name:'待办列表', milestone:'M1a', nav:'T-01',
 notes:'基础清单 + 截止日 + 到期提醒；V1 不做重复 / 优先级 / 子任务 / 项目分组。',
 states:'默认 / 空 / 加载 / 错误',
 fab: ic('plus',26),
 html: hdr('待办',{actions:'<button class="iconbtn">'+ic('search',20)+'</button>'})
  + seg(['未完成','已完成','已归档'],0)
  + card('<div class="li"><div class="avatar" style="background:transparent;border:2px solid var(--border-strong)"></div><div class="li-main"><div class="li-t">整理房间</div><div class="li-s" style="color:var(--danger)">已逾期 · 2026-12-17 09:00</div><div class="chips" style="margin-top:6px;margin-bottom:0">' + pill('生活','tag') + '</div></div></div>'
    + '<div class="li"><div class="avatar" style="background:transparent;border:2px solid var(--border-strong)"></div><div class="li-main"><div class="li-t">交水电费</div><div class="li-s">2026-12-20 09:00</div></div></div>'
    + '<div class="li"><div class="avatar" style="background:transparent;border:2px solid var(--border-strong)"></div><div class="li-main"><div class="li-t">回复邮件</div><div class="li-s">无截止日</div><div class="chips" style="margin-top:6px;margin-bottom:0">' + pill('工作','tag') + '</div></div></div>')
},
{
 id:'T-02', group:'待办', name:'新建 / 编辑待办', milestone:'M1a',
 notes:'标题必填；截止日填则用于提醒；修改 due_at 同事务将 reminded 置 NULL 并重排通知。',
 states:'默认 / 校验失败（标题为空）/ 保存中 / 成功',
 html: hdr('新建待办',{back:true})
  + '<div class="field"><div class="label">标题</div>' + input('例如：交水电费') + '</div>'
  + '<div class="field"><div class="label">截止日</div>' + input('2026-12-20 09:00','','calendar') + '</div>'
  + '<div class="field"><div class="label">标签</div><div class="chips" style="margin-bottom:0">' + pill('生活','tag') + pill('+ 新建','tag') + '</div></div>'
  + '<div class="field"><div class="label">备注</div>' + input('可空') + '</div>'
  + '<div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">截止日当天 09:00 提醒（未获精确权限则可能略有延迟）；改截止日会重置提醒。</div></div>'
  + '<button class="btn primary block">保存</button>'
},
{
 id:'T-03', group:'待办', name:'完成 / 归档', milestone:'M1a',
 notes:'勾选=完成（done=1），Snackbar 可撤销；归档=显式软删进回收站（源文档“完成→归档”拆两步，见 99 待确认 #3）。',
 states:'完成 / 撤销完成 / 归档确认',
 html: hdr('待办',{sub:'已完成 2 项'})
  + seg(['未完成','已完成','已归档'],1)
  + card('<div class="li"><div class="avatar" style="background:var(--accent-soft);color:var(--accent-strong)">'+ic('check',18)+'</div><div class="li-main"><div class="li-t" style="text-decoration:line-through;color:var(--hint)">交水电费</div><div class="li-s">完成于 2026-12-18</div></div><button class="btn ghost sm">归档</button></div>'
    + '<div class="li"><div class="avatar" style="background:var(--accent-soft);color:var(--accent-strong)">'+ic('check',18)+'</div><div class="li-main"><div class="li-t" style="text-decoration:line-through;color:var(--hint)">回复邮件</div><div class="li-s">完成于 2026-12-17</div></div><button class="btn ghost sm">归档</button></div>')
  + '<div class="snackbar"><span>已完成「交水电费」</span><span class="act">撤销</span></div>',
 nav:'T-01'
},
{
 id:'T-04', group:'待办', name:'提醒与权限', milestone:'M1a（平台注册 M1b）',
 notes:'提醒 domain 逻辑与去抖在 M1a（FakeClock 单测）；真机平台注册与 Doze 校准在 M1b/M2。',
 states:'已授权 / 未授权（降级说明）/ 被拒绝',
 html: hdr('待办提醒',{back:true})
  + card('<div class="row-t">提醒规则</div><div class="row-s" style="margin-top:6px">· 截止日当天 09:00 本地时间，仅一次<br>· 未获精确闹钟权限时降级为非精确，可能延迟<br>· 修改截止日会重置提醒并重新调度</div>')
  + card('<div class="row"><div><div class="row-t">通知权限</div><div class="row-s">POST_NOTIFICATIONS（Android 13+）</div></div>' + badge('未授权','warn') + '</div><div style="margin-top:10px"><button class="btn primary sm block">去授权</button></div>')
  + card('<div class="row"><div><div class="row-t">精确提醒</div><div class="row-s">SCHEDULE_EXACT_ALARM（Android 12+）</div></div>' + badge('未授权','warn') + '</div><div style="margin-top:10px"><button class="btn soft sm block">允许精确提醒</button></div>')
  + '<div class="muted" style="text-align:center">文案据实：到期当天提醒，不承诺准点</div>'
},
{
 id:'J-01', group:'日记', name:'日记列表 / 日历', milestone:'M1a', nav:'J-01',
 notes:'一天一篇，按 local_date 唯一；纯文字；日历打点 + 列表视图切换。',
 states:'默认 / 空 / 加载 / 错误',
 fab: ic('plus',26),
 html: hdr('日记',{actions:'<button class="iconbtn">'+ic('search',20)+'</button>'})
  + card('<div class="row"><div class="row-t">2026年12月</div><div class="row-r">' + ic('chevronLeft',16) + ' ' + ic('chevronRight',16) + '</div></div><div class="cal" style="margin-top:10px">'
    + ['一','二','三','四','五','六','日'].map(w=>'<span class="wd">'+w+'</span>').join('')
    + ['1','2','3','4','5','6','7','8','9','10','11','12','13','14','15','16','17','18','19','20','21','22','23','24','25','26','27','28','29','30','31'].map((d,i)=>'<span class="d '+(d==='18'?'on':'')+' '+(['3','10','12','15','18'].includes(d)?'has':'')+'">'+d+'</span>').join('') + '</div>')
  + seg(['日历','列表'],0)
  + card(li('book','2026-12-18 · 今天','今天把记账和回本都整理了一遍…','') + li('book','2026-12-15','周末去了书店，买了两本书…',''))
},
{
 id:'J-02', group:'日记', name:'日记编辑', milestone:'M1a（AI 草稿 M2）',
 notes:'纯文字编辑；该日已有日记则打开已有（覆盖编辑，不新建）；AI 生成草稿按钮 M2 启用。',
 states:'默认 / 保存中 / 成功 / 该日已有 / 离线可用',
 html: hdr('写日记',{back:true,actions:'<button class="btn soft sm">AI 草稿 (M2)</button>'})
  + '<div class="card" style="min-height:220px"><div class="muted" style="margin-bottom:8px">2026-12-18 · 星期五</div><div style="font-size:15px;line-height:1.9">今天把记账和回本都整理了一遍。中午吃了面，下午去了书店，晚上准备早点休息。</div></div>'
  + '<div class="field"><div class="label">标签</div><div class="chips" style="margin-bottom:0">' + pill('日常','tag') + pill('+ 新建','tag') + '</div></div>'
  + '<div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">一天一篇：该日已有日记将打开并覆盖编辑，不会重复新建。</div></div>'
  + '<button class="btn primary block">保存</button>'
},
{
 id:'J-03', group:'日记', name:'日记查看', milestone:'M1a',
 notes:'只读查看；source=ai 显示“AI 生成”标识；可编辑或删除（软删）。',
 states:'默认 / 已删除（回收站）',
 html: hdr('日记',{back:true,actions:'<button class="iconbtn">'+ic('edit',18)+'</button><button class="iconbtn">'+ic('trash',18)+'</button>'})
  + card('<div class="row"><div class="row-t">2026-12-18 · 星期五</div>' + badge('手动','accent') + '</div><div class="divider"></div><div style="font-size:15px;line-height:1.9">今天把记账和回本都整理了一遍。中午吃了面，下午去了书店，晚上准备早点休息。</div><div class="chips" style="margin-top:14px;margin-bottom:0">' + pill('日常','tag') + '</div>')
  + card('<div class="row"><div class="row-t">AI 生成示例</div>' + badge('AI 生成','accent') + '</div><div class="row-s" style="margin-top:6px">由 AI 生成，可编辑或删除；删除由用户触发，不算 AI 删除。</div>')
}
]);