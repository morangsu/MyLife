import '../clock/clock.dart';
import 'database.dart';

/// 全局本机键值设置（AppSettings 表）；只存偏好，不存密钥/令牌。
class AppSettingsService {
  final AppDatabase db;
  final Clock clock;
  AppSettingsService(this.db, this.clock);

  static const String languageKey = 'ui.language';
  static const String subscriptionRemindDaysKey = 'subscription_remind_days';
  static const int defaultSubscriptionRemindDays = 3;
  static const int maxSubscriptionRemindDays = 60;

  Future<String?> get(String key) async {
    final row = await (db.select(db.appSettings)..where((s) => s.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> set(String key, String value) async {
    await db.into(db.appSettings).insertOnConflictUpdate(AppSettingsCompanion.insert(
          key: key,
          value: value,
          updatedAt: clock.now().millisecondsSinceEpoch,
        ));
  }

  Future<void> delete(String key) async {
    await (db.delete(db.appSettings)..where((s) => s.key.equals(key))).go();
  }

  Future<int?> getInt(String key) async {
    final v = await get(key);
    if (v == null) return null;
    return int.tryParse(v);
  }

  Future<bool> getBool(String key, {bool defaultValue = false}) async {
    final v = await get(key);
    if (v == null) return defaultValue;
    return v == 'true' || v == '1';
  }

  Future<void> setBool(String key, bool value) => set(key, value ? 'true' : 'false');

  /// 界面语言：system / zh / en（未知值降级为 system）。
  Future<String> language() async {
    final v = await get(languageKey);
    return v == 'zh' || v == 'en' ? v! : 'system';
  }

  Future<void> setLanguage(String code) async {
    final v = code == 'zh' || code == 'en' ? code : 'system';
    await set(languageKey, v);
  }

  /// 订阅到期提前提醒天数（0–60，默认 3）。
  Future<int> subscriptionRemindDays() async {
    final v = await getInt(subscriptionRemindDaysKey) ?? defaultSubscriptionRemindDays;
    return v.clamp(0, maxSubscriptionRemindDays);
  }

  Future<void> setSubscriptionRemindDays(int days) async {
    if (days < 0 || days > maxSubscriptionRemindDays) throw ArgumentError('提前天数需在 0–60 之间');
    await set(subscriptionRemindDaysKey, '$days');
  }
}
