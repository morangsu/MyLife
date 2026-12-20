import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

const Map<String, String> _zh = {
  'nav.ledger': '记账',
  'nav.profit': '回本',
  'nav.timeline': '时间轴',
  'nav.todo': '待办',
  'nav.journal': '日记',
  'settings.title': '设置',
  'settings.appearance': '外观',
  'settings.system': '跟随系统',
  'settings.light': '浅色',
  'settings.dark': '深色',
  'settings.language': '语言',
  'settings.langSystem': '跟随系统',
  'settings.langZh': '简体中文',
  'settings.langEn': 'English',
  'settings.section.ledger': '记账与分类',
  'settings.section.ledgerSub': '分类 / 预算 / 报表',
  'settings.budget': '预算',
  'settings.budgetSub': '月度与分类预算',
  'settings.reports': '报表统计',
  'settings.reportsSub': '收支 / 占比 / 净额',
  'settings.credit': '信用卡',
  'settings.creditSub': '卡片 / 账单 / 还款',
  'settings.subs': '订阅管理',
  'settings.subsSub': '到期仅提醒 / 确认续费才入账',
  'settings.ins': '保险管理',
  'settings.insSub': '保费支出 + 保单信息 / 保额 / 保障期间',
  'settings.inv': '发票管理',
  'settings.invSub': 'OCR 识别的发票 / 发票号 / 销售方 / 税额',
  'settings.reminders': '提醒与权限',
  'settings.remindersSub': '通知权限 / 精确提醒 / 立即检查',
  'settings.trash': '回收站',
  'settings.trashSub': '30 天内可恢复 / 彻底删除',
  'settings.tags': '标签管理',
  'settings.tagsSub': '重命名 / 删除同步',
  'settings.data': '数据与备份',
  'settings.dataSub': '导出 / 恢复本地备份',
  'settings.appLock': '应用锁',
  'settings.appLockOn': '已开启：启动 / 切回需生物识别或设备密码',
  'settings.appLockOff': '未开启：启动 App 时验证生物识别或设备密码',
  'settings.ai': 'AI 助手',
  'settings.aiSubOn': '对话记账 / 整理 / 写日记 / 检索 · 可撤销',
  'settings.aiSubOff': 'AI 未启用（到 AI 设置开启）',
  'settings.aiSettings': 'AI 设置',
  'settings.aiSettingsSubOn': '开关 / 后端 / 模型 / API Key / 可读范围',
  'settings.aiSettingsSubOff': 'AI 未启用 · 在此开启',
  'settings.aiAudit': 'AI 审计日志',
  'settings.aiAuditSub': '记录 AI 写入 / 回滚（按字段白名单与副作用）',
  'settings.semantic': '语义索引',
  'settings.semanticSub': 'BGE 端侧向量 · 重建索引',
  'settings.encryption': '本地加密',
  'settings.encryptionSub': 'SQLCipher · 密钥由系统安全存储托管',
  'settings.cloud': '云同步',
  'settings.cloudSub': 'WebDAV / GitHub / Gitee · 上传前加密',
  'settings.about': '关于 / 开源许可',
  'settings.aboutSub': '版本与许可',
  'settings.exportTitle': '导出（只读）',
  'settings.exportCsv': '导出 CSV',
  'settings.exportMd': '导出 Markdown',
  'settings.exportBc': '导出 Beancount',
  'settings.exportNote': '写入应用文档 exports/ 并弹出预览，可复制全文；仅含活跃数据，不含回收站。',
  'settings.aiDisabledSnack': 'AI 未启用，可到「AI 设置」开启',
};

const Map<String, String> _en = {
  'nav.ledger': 'Ledger',
  'nav.profit': 'Payback',
  'nav.timeline': 'Timeline',
  'nav.todo': 'To-do',
  'nav.journal': 'Journal',
  'settings.title': 'Settings',
  'settings.appearance': 'Appearance',
  'settings.system': 'System',
  'settings.light': 'Light',
  'settings.dark': 'Dark',
  'settings.language': 'Language',
  'settings.langSystem': 'System',
  'settings.langZh': '简体中文',
  'settings.langEn': 'English',
  'settings.section.ledger': 'Ledger & Categories',
  'settings.section.ledgerSub': 'Categories / Budgets / Reports',
  'settings.budget': 'Budgets',
  'settings.budgetSub': 'Monthly and category budgets',
  'settings.reports': 'Reports',
  'settings.reportsSub': 'Income / expenses / net',
  'settings.credit': 'Credit Cards',
  'settings.creditSub': 'Cards / statements / repayments',
  'settings.subs': 'Subscriptions',
  'settings.subsSub': 'Due reminders / record only after renewal',
  'settings.ins': 'Insurance',
  'settings.insSub': 'Premiums + policy, coverage, period',
  'settings.inv': 'Invoices',
  'settings.invSub': 'OCR invoices / number / seller / tax',
  'settings.reminders': 'Reminders & Permissions',
  'settings.remindersSub': 'Notifications / exact alarms / check now',
  'settings.trash': 'Recycle Bin',
  'settings.trashSub': 'Restore within 30 days / delete forever',
  'settings.tags': 'Tags',
  'settings.tagsSub': 'Rename / delete and sync',
  'settings.data': 'Data & Backup',
  'settings.dataSub': 'Export / restore local backup',
  'settings.appLock': 'App Lock',
  'settings.appLockOn': 'On: biometrics or device PIN on launch / resume',
  'settings.appLockOff': 'Off: verify biometrics or device PIN on launch',
  'settings.ai': 'AI Assistant',
  'settings.aiSubOn': 'Chat bookkeeping / organize / journal / search · undoable',
  'settings.aiSubOff': 'AI is off (enable in AI Settings)',
  'settings.aiSettings': 'AI Settings',
  'settings.aiSettingsSubOn': 'Toggle / backend / model / API Key / readable scope',
  'settings.aiSettingsSubOff': 'AI is off · enable here',
  'settings.aiAudit': 'AI Audit Log',
  'settings.aiAuditSub': 'AI writes / rollbacks (field allowlist and side effects)',
  'settings.semantic': 'Semantic Index',
  'settings.semanticSub': 'On-device BGE vectors · rebuild index',
  'settings.encryption': 'Local Encryption',
  'settings.encryptionSub': 'SQLCipher · key managed by secure storage',
  'settings.cloud': 'Cloud Sync',
  'settings.cloudSub': 'WebDAV / GitHub / Gitee · encrypted before upload',
  'settings.about': 'About / Open Source Licenses',
  'settings.aboutSub': 'Version and licenses',
  'settings.exportTitle': 'Export (read-only)',
  'settings.exportCsv': 'Export CSV',
  'settings.exportMd': 'Export Markdown',
  'settings.exportBc': 'Export Beancount',
  'settings.exportNote': 'Writes to the app documents exports/ folder and opens a preview; active data only, recycle bin excluded.',
  'settings.aiDisabledSnack': 'AI is disabled; enable it in AI Settings',
};

/// 轻量本地化：应用外壳与设置页核心文案；其它页面仍使用中文，后续逐步迁移。
class AppStrings {
  final Locale locale;
  final Map<String, String> _values;
  const AppStrings._(this.locale, this._values);

  static const AppStrings zh = AppStrings._(Locale('zh', 'CN'), _zh);
  static const AppStrings en = AppStrings._(Locale('en'), _en);
  static const LocalizationsDelegate<AppStrings> delegate = _AppStringsDelegate();

  static AppStrings of(BuildContext context) {
    return Localizations.of<AppStrings>(context, AppStrings) ?? zh;
  }

  String t(String key) => _values[key] ?? _zh[key] ?? key;
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'zh' || locale.languageCode == 'en';

  @override
  Future<AppStrings> load(Locale locale) {
    return SynchronousFuture<AppStrings>(locale.languageCode == 'en' ? AppStrings.en : AppStrings.zh);
  }

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppStrings> old) => false;
}
