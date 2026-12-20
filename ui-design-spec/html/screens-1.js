registerScreens([
{
 id:'G-01', group:'全局', name:'App Shell 与底部导航', milestone:'M1a', nav:'TL-01',
 notes:'五 Tab 骨架：时间轴 / 记账 / 回本 / 待办 / 日记；设置入口在首页右上角。底栏为悬浮玻璃样式，选中项高亮。',
 states:'默认 / 平板宽屏（侧栏或图标轨，见 §2.11）',
 html: hdr('App Shell 与底部导航',{sub:'五 Tab + 首页右上角设置入口'})
  + card('<div class="row-t">一级导航（手机 5 Tab）</div><div class="chips" style="margin-top:10px;margin-bottom:0">'
    + pill('时间轴','timeline') + pill('记账','wallet') + pill('回本','repeat') + pill('待办','todo') + pill('日记','book') + '</div>')
  + card('<div class="row-t">导航行为</div><div class="row-s" style="margin-top:6px">· 选中态高亮，切换保留各 Tab 滚动位置<br>· 同一 Tab 再点回顶部<br>· 设置入口固定在首页右上角（二级页面）</div>')
  + card('<div class="row-t">宽屏适配（≥640 / ≥1024）</div><div class="row-s" style="margin-top:6px">· 640–1023：左侧图标轨（rail）<br>· ≥1024：左侧侧栏（sidebar）<br>· 列表 + 详情两栏（增强）</div>')
  + card('<div class="row-t">FAB</div><div class="row-s" style="margin-top:6px">首页右下角悬浮按钮：快速记账；长按 / 切换为 AI 助手（M2）</div>')
},
{
 id:'G-02', group:'全局', name:'系统通知（四类）', milestone:'M1a（平台注册 M1b）',
 notes:'四类通知渠道：账目/预算、待办、信用卡、订阅；各自可独立开关。文案据实：“到期当天提醒”，不承诺准点。',
 states:'正常 / 权限被拒（不显示，引导设置）',
 html: hdr('系统通知',{sub:'四类通知渠道',back:true})
  + card('<div class="li"><div class="avatar" style="background:var(--accent-soft);color:var(--accent-strong)">'+ic('todo',18)+'</div><div class="li-main"><div class="li-t">生活管理 · 待办</div><div class="li-s">现在</div></div></div><div class="row-t" style="margin-top:4px">整理房间</div><div class="row-s">截止日当天 09:00 提醒</div>')
  + card('<div class="li"><div class="avatar" style="background:var(--accent-soft);color:var(--accent-strong)">'+ic('card',18)+'</div><div class="li-main"><div class="li-t">生活管理 · 信用卡</div><div class="li-s">09:00</div></div></div><div class="row-t" style="margin-top:4px">招行信用卡账单将于 3 天后到期</div><div class="row-s">应还额 ¥3,280.50</div>')
  + card('<div class="li"><div class="avatar" style="background:var(--accent-soft);color:var(--accent-strong)">'+ic('repeat',18)+'</div><div class="li-main"><div class="li-t">生活管理 · 订阅</div><div class="li-s">09:00</div></div></div><div class="row-t" style="margin-top:4px">某订阅本期续费，请确认</div><div class="row-s">仅提醒，不会自动记账</div>')
  + card('<div class="li"><div class="avatar" style="background:var(--accent-soft);color:var(--accent-strong)">'+ic('wallet',18)+'</div><div class="li-main"><div class="li-t">生活管理 · 预算</div><div class="li-s">09:00</div></div></div><div class="row-t" style="margin-top:4px">本月餐饮预算已超支</div><div class="row-s">去记账查看详情</div>')
},
{
 id:'G-03', group:'全局', name:'回收站', milestone:'M1a',
 notes:'全局统一回收站：软删除记录保留 30 天，支持恢复 / 彻底删除（二次确认）；到期自动物理删除。',
 states:'有数据 / 空态 / 彻底删除确认',
 html: hdr('回收站',{sub:'删除的条目保留 30 天',back:true,actions:'<button class="btn ghost sm">清空</button>'})
  + card('<div class="li"><div class="avatar">'+ic('wallet',18)+'</div><div class="li-main"><div class="li-t">午饭 · 餐饮</div><div class="li-s">2026-12-18 · 剩余 28 天</div></div><div class="li-r"><button class="btn soft sm">恢复</button></div></div>'
    + '<div class="li"><div class="avatar">'+ic('todo',18)+'</div><div class="li-main"><div class="li-t">整理房间</div><div class="li-s">2026-12-15 · 剩余 25 天</div></div><div class="li-r"><button class="btn soft sm">恢复</button></div></div>'
    + '<div class="li"><div class="avatar">'+ic('book',18)+'</div><div class="li-main"><div class="li-t">12 月 12 日日记</div><div class="li-s">2026-12-12 · 剩余 22 天</div></div><div class="li-r"><button class="btn soft sm">恢复</button></div></div>')
  + '<div class="muted" style="text-align:center;padding:8px">彻底删除后不可恢复，清空前会再次确认</div>'
  + card('<div class="row-t">空态</div>' + empty('回收站是空的','删除的记录会先出现在这里，30 天后自动彻底删除','trash') + '</div>')
},
{
 id:'G-04', group:'全局', name:'全局搜索入口', milestone:'M1a（语义 M1b）',
 notes:'首页 AppBar 搜索入口；支持关键词与语义（M1b）切换，范围可选全部 / 记账 / 待办 / 日记。',
 states:'默认 / 输入中 / 无结果 / 语义不可用（置灰）',
 html: hdr('全局搜索',{back:true})
  + input('搜索账目、待办、日记…','','search')
  + '<div class="chips" style="margin-top:12px">' + pill('全部',true) + pill('记账') + pill('待办') + pill('日记') + '</div>'
  + seg(['关键词','语义 (M1b)'],0)
  + card('<div class="row-t">最近搜索</div><div class="chips" style="margin-top:10px;margin-bottom:0">' + pill('餐饮') + pill('房租') + pill('12月') + '</div>')
  + card('<div class="row-t">按标签浏览</div><div class="chips" style="margin-top:10px;margin-bottom:0">' + pill('日常','tag') + pill('工作','tag') + pill('旅行','tag') + '</div>')
},
{
 id:'G-05', group:'全局', name:'通用态（空/加载/错误/离线）', milestone:'M1a',
 notes:'每个数据屏至少覆盖：默认、空态、加载、错误、校验失败、离线、已删除、无权限/降级。',
 states:'空态 / 加载骨架 / 错误重试 / 离线横幅',
 html: hdr('通用状态',{sub:'每个数据屏都要覆盖的状态',back:true})
  + card(empty('还没有记录','点击右下按钮开始记一笔','wallet','<button class="btn primary sm">记一笔</button>'))
  + card('<div class="row-t">加载中（骨架屏）</div><div style="margin-top:10px"><div style="height:14px;width:60%;background:var(--surface2);border-radius:8px;margin-bottom:8px"></div><div style="height:14px;width:85%;background:var(--surface2);border-radius:8px;margin-bottom:8px"></div><div style="height:60px;background:var(--surface2);border-radius:14px"></div></div>')
  + card('<div style="display:flex;align-items:center;gap:12px"><div style="color:var(--danger)">'+ic('alert',22)+'</div><div style="flex:1"><div class="row-t">加载失败</div><div class="row-s">网络或数据库读取出错</div></div><button class="btn ghost sm">重试</button></div>')
  + '<div class="card accent tight" style="display:flex;align-items:center;gap:8px">'+ic('cloud',18)+'<span style="font-size:12px;color:var(--accent-strong)">离线中 · 本地功能可正常使用，AI 暂不可用</span></div>'
},
{
 id:'G-06', group:'全局', name:'撤销 Snackbar（AI 写入撤销）', milestone:'M2',
 notes:'AI 写入成功后弹出 Snackbar，提供“撤销本次 AI 写入”；撤销由用户触发，走软删 / 字段恢复（actor=user）。',
 states:'可撤销 / 撤销中 / 已撤销 / 撤销失败（转审计回滚）',
 html: hdr('记账',{sub:'AI 写入后即时撤销'})
  + card(li('wallet','午饭 · 餐饮','今天 12:30 · AI 记账','<div class="amount neg">-30.00</div>'))
  + card(li('wallet','超市采购 · 日用','今天 10:15 · 拍照','<div class="amount neg">-128.50</div>'))
  + card(li('wallet','工资 · 收入','今天 09:00 · 手动','<div class="amount pos">+8,000.00</div>'))
  + '<div class="snackbar"><span>已写入一笔：午饭 ¥30.00</span><span class="act">撤销</span></div>',
 nav:'L-01', fab: ic('plus',26)
},
{
 id:'G-07', group:'全局', name:'权限引导（通知 / 精确提醒）', milestone:'M1a',
 notes:'Android 13+ POST_NOTIFICATIONS 运行时权限；Android 12+ SCHEDULE_EXACT_ALARM 特殊权限，未授权降级为非精确调度。文案据实。',
 states:'已授权 / 未授权（降级说明）/ 被拒绝（引导设置）',
 html: hdr('通知与权限',{sub:'提醒能否送达取决于系统授权',back:true})
  + card('<div class="row-t">通知权限</div><div class="row-s" style="margin:6px 0 12px">用于待办、账单、订阅、预算提醒。拒绝后所有提醒不显示。</div><div style="display:flex;gap:8px"><button class="btn primary sm" style="flex:1">允许通知</button><button class="btn ghost sm">去系统设置</button></div>')
  + card('<div class="row-t">精确提醒（Android 12+）</div><div class="row-s" style="margin:6px 0 12px">未授权时自动降级为非精确调度，可能延迟数分钟到数十分钟。文案不承诺“准点”。</div><button class="btn soft sm block">允许精确提醒</button>')
  + card('<div class="row-t">开机后重排</div><div class="row-s" style="margin-top:6px">重启后自动重新注册尚未触发的提醒；长期不打开时下次启动 catchUp 补提醒。</div>')
},
{
 id:'L-01', group:'记账', name:'记账主页 / 账目列表', milestone:'M1a', nav:'L-01',
 notes:'按月的流水列表与汇总；汇总只统计 kind∈{income,expense}，排除 transfer（信用卡还款）。',
 states:'默认 / 空态 / 加载 / 错误 / 离线',
 fab: ic('plus',26),
 html: hdr('记账',{sub:'2026年12月',actions:'<button class="iconbtn">'+ic('search',20)+'</button><button class="iconbtn">'+ic('filter',20)+'</button>'})
  + card('<div class="grid3">' + stat('8,000.00','收入', 'var(--success)') + stat('3,425.30','支出') + stat('4,574.70','结余', 'var(--accent-strong)') + '</div>')
  + '<div class="chips">' + pill('全部',true) + pill('支出') + pill('收入') + pill('转账') + '</div>'
  + '<div class="muted" style="margin:4px 0 6px">12月18日 · 今天</div>'
  + card(li('wallet','午饭 · 餐饮','12:30 · 手动','<div style="text-align:right"><div class="amount neg">-30.00</div><div class="muted">支出</div></div>')
    + li('wallet','超市采购 · 日用','10:15 · 拍照','<div style="text-align:right"><div class="amount neg">-128.50</div><div class="muted">支出</div></div>')
    + li('wallet','工资 · 收入','09:00 · 手动','<div style="text-align:right"><div class="amount pos">+8,000.00</div><div class="muted">收入</div></div>')
    + li('card','信用卡还款 · 招行','08:40 · 转账','<div style="text-align:right"><div class="amount">3,280.50</div><div class="muted">不计收支</div></div>'))
},
{
 id:'L-02', group:'记账', name:'记一笔（录入）', milestone:'M1a（OCR 入口 M1b / AI 入口 M2）',
 notes:'收支录入主表单；方向不提供 transfer（还款走 C-05）；金额走 Money.parse，最多 2 位小数，上限 1×10^12 分。',
 states:'默认 / 校验失败 / 保存中 / 成功 / 失败重试',
 html: hdr('记一笔',{back:true})
  + seg(['支出','收入'],0)
  + '<div class="card" style="text-align:center"><div class="muted">金额</div><div class="amount big" style="margin-top:4px">¥ 0.00</div><div class="muted" style="margin-top:6px">最多 2 位小数 · 上限 100 亿元</div></div>'
  + '<div class="field"><div class="label">分类</div><div class="chips" style="margin-bottom:0">' + pill('餐饮',true) + pill('交通') + pill('日用') + pill('娱乐') + pill('更多') + '</div></div>'
  + '<div class="field"><div class="label">标签</div><div class="chips" style="margin-bottom:0">' + pill('日常','tag') + pill('+ 新建','tag') + '</div></div>'
  + '<div class="field"><div class="label">日期</div>' + input('2026-12-18','','calendar') + '</div>'
  + '<div class="field"><div class="label">备注</div>' + input('添加备注（可空）') + '</div>'
  + card('<div class="row" style="border:0;padding:0"><div><div class="row-t">设为回本项</div><div class="row-s">开启后按次数 / 时间摊薄回本</div></div><div style="width:44px;height:26px;border-radius:999px;background:var(--surface3);position:relative"><i style="position:absolute;left:3px;top:3px;width:20px;height:20px;border-radius:50%;background:var(--surface)"></i></div></div>')
  + '<div class="grid2" style="margin-bottom:12px"><button class="btn ghost sm">'+ic('camera',16)+' 拍照记账 (M1b)</button><button class="btn ghost sm">'+ic('sparkle',16)+' AI 记账 (M2)</button></div>'
  + '<button class="btn primary block">保存</button>'
},
{
 id:'L-03', group:'记账', name:'账目详情 / 编辑', milestone:'M1a',
 notes:'单条流水详情；来源 / AI 标识只读；删除为软删；退款仅对 kind=expense 开放。',
 states:'只读 / 编辑 / 校验失败 / 已删除（回收站）',
 html: hdr('账目详情',{back:true,actions:'<button class="iconbtn">'+ic('edit',18)+'</button>'})
  + '<div class="card" style="text-align:center"><div class="chips" style="justify-content:center;margin-bottom:10px">' + badge('支出') + badge('手动','accent') + '</div><div class="amount big neg">-30.00</div><div class="muted" style="margin-top:6px">餐饮 · 2026-12-18 12:30</div></div>'
  + card(row('分类','餐饮') + row('标签',pill('日常','tag') + pill('午饭','tag')) + row('备注','公司楼下') + row('来源',badge('手动','accent')) + row('记录时间','2026-12-18 12:31'))
  + '<div class="grid3" style="margin-bottom:12px"><button class="btn ghost sm">编辑</button><button class="btn soft sm">退款</button><button class="btn danger sm">删除</button></div>'
  + card('<div class="row-t">回本项</div><div class="row-s" style="margin-top:6px">若为回本流水，此处展示摊薄进度与“编辑金额”入口（修改后按新金额重算，RFC-007）。</div>')
},
{
 id:'L-04', group:'记账', name:'退款录入', milestone:'M1a',
 notes:'退款记为独立 income 流水 + refund_of_id 关联原支出；原支出不修改不删除；事务内重聚合防并发超额（RFC-006）。',
 states:'默认 / 超额校验失败 / 保存中 / 成功',
 html: hdr('退款录入',{back:true})
  + card('<div class="row-t">原支出</div><div class="row-s" style="margin-top:6px">午饭 · 餐饮 · 2026-12-18</div><div class="amount" style="margin-top:8px">-30.00</div><div class="divider"></div><div class="kv"><span class="k">已退合计</span><span class="v">0.00</span></div><div class="kv"><span class="k">剩余可退</span><span class="v" style="color:var(--accent-strong)">30.00</span></div>')
  + '<div class="field"><div class="label">退款金额</div>' + input('0.00','','wallet') + '</div>'
  + '<div class="field"><div class="label">退款日期</div>' + input('2026-12-18','','calendar') + '</div>'
  + '<div class="card accent tight"><div class="row-s" style="color:var(--accent-strong)">退款将记为一条收入并关联原支出；原支出记录保留不变。报表提供净额视图，预算不冲减。</div></div>'
  + '<button class="btn primary block">确认退款</button>'
},
{
 id:'L-05', group:'记账', name:'分类管理', milestone:'M1a',
 notes:'分类支持父子层级；只归档不物理删（RFC-025）；归档后不再出现在选择器，历史记录保留分类名。',
 states:'默认 / 空 / 新增 / 编辑 / 归档确认',
 html: hdr('分类管理',{back:true,actions:'<button class="iconbtn">'+ic('plus',20)+'</button>'})
  + card(li('wallet','餐饮','3 个子分类','<button class="btn ghost sm">归档</button>')
    + li('wallet','交通','2 个子分类','<button class="btn ghost sm">归档</button>')
    + li('wallet','日用','无子分类','<button class="btn ghost sm">归档</button>')
    + li('wallet','工资','收入分类','<button class="btn ghost sm">归档</button>'))
  + card('<div class="row-t">新增分类</div><div class="field" style="margin-top:10px">' + input('分类名称') + '</div><div class="field">' + input('父分类（可选）') + '</div><button class="btn primary sm block">保存分类</button>')
  + '<div class="muted" style="text-align:center">归档后该分类不再可选，历史记录保留分类名</div>'
},
{
 id:'L-06', group:'记账', name:'预算列表与设置', milestone:'M1a',
 notes:'月度/分类预算；接近阈值（80%）与超支各只提醒一次（budget_alerts 去抖，RFC-017）；修改上限重置去抖标记。',
 states:'默认 / 空 / 接近阈值 / 超支 / 编辑 / 校验失败',
 html: hdr('预算',{sub:'2026年12月',back:true,actions:'<button class="iconbtn">'+ic('plus',20)+'</button>'})
  + card('<div class="row"><div class="row-t">总预算</div><div class="row-r">¥5,000.00</div></div><div class="muted" style="margin:8px 0 4px">已用 ¥4,120.00 · 剩余 ¥880.00</div>' + prog(82) + '<div style="margin-top:8px">' + badge('接近预算 82%','warn') + '</div>')
  + card(li('wallet','餐饮','¥1,500.00 预算 · 已用 ¥1,620.00','<div style="text-align:right">' + badge('已超支','danger') + '</div>')
    + li('wallet','日用','¥800.00 预算 · 已用 ¥650.00','<div style="text-align:right">' + badge('接近 81%','warn') + '</div>')
    + li('wallet','交通','¥300.00 预算 · 已用 ¥120.00','<div style="text-align:right">' + badge('正常','ok') + '</div>'))
  + card('<div class="row-t">新增 / 编辑预算</div><div class="field" style="margin-top:10px"><div class="label">月份</div>' + input('2026-12','','calendar') + '</div><div class="field"><div class="label">分类（总预算留空）</div>' + input('选择分类') + '</div><div class="field"><div class="label">上限</div>' + input('0.00','','wallet') + '</div><button class="btn primary sm block">保存</button></div>')
  + '<div class="muted" style="text-align:center">修改上限将重新计算提醒（去抖标记重置）</div>'
},
{
 id:'L-07', group:'记账', name:'报表统计', milestone:'M1a',
 notes:'只统计 kind∈{income,expense}；占比用万分比整数；净额=支出−关联退款（默认毛额，可切净额）；信用卡还款按 transfer 单独汇总，与支出物理隔离。',
 states:'默认 / 空 / 加载 / 失败重试',
 html: hdr('报表统计',{sub:'2026年12月',back:true})
  + seg(['日','周','月','年'],2)
  + card('<div class="grid3">' + stat('8,000.00','收入','var(--success)') + stat('3,425.30','支出') + stat('4,574.70','结余','var(--accent-strong)') + '</div>')
  + card('<div class="row"><div class="row-t">分类占比</div><div class="row-r">' + badge('毛额','accent') + '</div></div>'
    + '<div style="margin-top:10px">' + row('餐饮','45.2%') + row('日用','28.1%') + row('交通','12.4%') + row('娱乐','14.3%') + '</div>')
  + card('<div class="row-t">净额视图</div><div class="row-s" style="margin:6px 0 8px">净支出 = 支出 − 关联退款；默认报表仍为毛额。</div><div class="kv"><span class="k">支出（毛额）</span><span class="v">3,425.30</span></div><div class="kv"><span class="k">关联退款</span><span class="v">0.00</span></div><div class="kv"><span class="k">净支出</span><span class="v" style="color:var(--accent-strong)">3,425.30</span></div>')
  + card('<div class="row-t">信用卡还款（不计收支）</div><div class="row-s" style="margin-top:6px">按 kind=transfer AND subtype=credit_card_repayment 汇总，与支出统计物理隔离。</div><div class="kv"><span class="k">本月还款</span><span class="v">3,280.50</span></div>')
},
{
 id:'L-08', group:'记账', name:'筛选与搜索', milestone:'M1a（语义 M1b）',
 notes:'条件可组合：日期范围、方向、子类型、分类、标签、来源、金额区间；语义模式复用 BGE 召回。',
 states:'默认 / 无结果 / 加载 / 失败',
 html: hdr('筛选与搜索',{back:true})
  + input('关键词 / 语义','','search')
  + '<div class="chips" style="margin-top:12px">' + pill('全部',true) + pill('2026-12') + pill('支出') + pill('餐饮') + pill('标签') + pill('手动') + '</div>'
  + card(row('日期范围','2026-12-01 ~ 12-31') + row('方向','支出') + row('子类型','普通') + row('来源','手动') + row('金额区间','0 ~ 不限'))
  + '<div class="muted" style="margin:4px 0 6px">结果（2）</div>'
  + card(li('wallet','午饭 · 餐饮','12:30 · 手动','<div class="amount neg">-30.00</div>') + li('wallet','超市采购 · 日用','10:15 · 拍照','<div class="amount neg">-128.50</div>'))
  + empty('没有符合条件的记录','试试换个关键词或清除筛选','search')
}
]);