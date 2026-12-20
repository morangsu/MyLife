import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late JournalRepository journal;
  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    journal = JournalRepository(db, clock, TagService(db));
  });
  tearDown(() async => db.close());

  test('wordCount：CJK 每字 1，英文/数字词 1，标点空白不计', () {
    expect(JournalRepository.wordCount('你好 world 123'), 4);
    expect(JournalRepository.wordCount('hello-world'), 2);
    expect(JournalRepository.wordCount('，。！ 123 abc'), 2);
    expect(JournalRepository.wordCount(''), 0);
    expect(JournalRepository.wordCount('汉字mixed123测试'), 5);
  });

  test('currentStreak 与 longestStreak', () {
    const dates = {'2026-12-16', '2026-12-17', '2026-12-18'};
    expect(JournalRepository.currentStreak(dates, DateTime(2026, 12, 18)), 3);
    expect(JournalRepository.currentStreak(dates, DateTime(2026, 12, 19)), 3);
    expect(JournalRepository.currentStreak(dates, DateTime(2026, 12, 20)), 0);
    const gap = {'2026-12-01', '2026-12-02', '2026-12-03', '2026-12-10'};
    expect(JournalRepository.longestStreak(gap), 3);
    expect(JournalRepository.longestStreak({}), 0);
    expect(JournalRepository.longestStreak({'2026-12-01'}), 1);
  });

  test('心情/精力保存、清空与校验', () async {
    await journal.saveForDate(date: '2026-12-18', content: '今天很开心', tags: const ['日常'], mood: 'happy', energy: 4);
    var j = await journal.getByDate('2026-12-18');
    expect(j?.mood, 'happy');
    expect(j?.energy, 4);
    expect(JournalRepository.wordCount(j!.content), 5);
    await journal.saveForDate(date: '2026-12-18', content: '平淡', tags: const []);
    j = await journal.getByDate('2026-12-18');
    expect(j?.mood, isNull);
    expect(j?.energy, isNull);
    await expectLater(journal.saveForDate(date: '2026-12-19', content: 'x', mood: 'unknown'), throwsArgumentError);
    await expectLater(journal.saveForDate(date: '2026-12-19', content: 'x', energy: 0), throwsArgumentError);
    await expectLater(journal.saveForDate(date: '2026-12-19', content: 'x', energy: 6), throwsArgumentError);
  });

  test('stats / onThisDay / 草稿含心情与精力', () async {
    await journal.saveForDate(date: '2024-12-18', content: '一二三');
    await journal.saveForDate(date: '2025-12-18', content: '四五六七');
    await journal.saveForDate(date: '2026-12-16', content: 'a');
    await journal.saveForDate(date: '2026-12-17', content: 'b c');
    await journal.saveForDate(date: '2026-12-18', content: 'd', mood: 'happy', energy: 5);
    final deadId = await journal.saveForDate(date: '2026-12-15', content: '已删');
    await journal.softDelete(deadId);
    final stats = await journal.stats(DateTime(2026, 12, 18));
    expect(stats.total, 5);
    expect(stats.totalWords, 11);
    expect(stats.currentStreak, 3);
    expect(stats.longestStreak, 3);
    expect(stats.monthCount, 3);
    final onDay = await journal.onThisDay(DateTime(2026, 12, 18));
    expect(onDay.map((j) => j.localDate).toList(), ['2025-12-18', '2024-12-18']);
    await journal.saveDraft('2026-12-19', content: '', tags: const [], mood: 'tired', energy: 2);
    final d = await journal.getDraft('2026-12-19');
    expect(d?.mood, 'tired');
    expect(d?.energy, 2);
    await journal.saveDraft('2026-12-19', content: ' ', tags: const [], mood: null, energy: null);
    expect(await journal.getDraft('2026-12-19'), isNull);
  });
}
