import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/features/semantic/data/bge_tokenizer.dart';

void main() {
  late BgeTokenizer tokenizer;

  setUpAll(() {
    final raw = File('assets/models/bge-tokenizer.json').readAsStringSync();
    tokenizer = BgeTokenizer(BgeVocabulary.fromJsonString(raw));
  });

  test('词表加载：CLS/SEP/UNK 与常见 token', () {
    expect(tokenizer.vocabulary.cls, 101);
    expect(tokenizer.vocabulary.sep, 102);
    expect(tokenizer.vocabulary.vocab.containsKey('[CLS]'), isTrue);
    expect(tokenizer.vocabulary.vocab.length, greaterThan(20000));
  });

  test('编码：[CLS] ... [SEP]，中文逐字、英文 WordPiece', () {
    final e = tokenizer.encode('你好 hello world!');
    expect(e.ids.first, 101);
    expect(e.ids.last, 102);
    expect(e.attentionMask.length, e.ids.length);
    expect(e.attentionMask.every((x) => x == 1), isTrue);
    expect(e.ids.length, greaterThan(4));
  });

  test('空文本 → [CLS, SEP]', () {
    expect(tokenizer.encode('').ids, [101, 102]);
  });

  test('超长文本截断到 512 token', () {
    final text = List.filled(1500, '中').join();
    final e = tokenizer.encode(text);
    expect(e.ids.length, 512);
    expect(e.ids.first, 101);
    expect(e.ids.last, 102);
  });

  test('未知字符映射到 UNK 或拆分为已知片段，不抛异常', () {
    final e = tokenizer.encode('😀 𠀀 xyzzy');
    expect(e.ids.first, 101);
    expect(e.ids.last, 102);
    expect(e.ids.length, greaterThanOrEqualTo(2));
  });
}
