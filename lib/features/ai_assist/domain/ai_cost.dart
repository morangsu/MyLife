/// 按“元 / 百万 tokens”的本地单价估算费用（仅作参考，实际以服务商账单为准）。
double estimateAiCostYuan({
  required int promptTokens,
  required int completionTokens,
  required double inputPricePerMillion,
  required double outputPricePerMillion,
}) {
  final p = promptTokens < 0 ? 0 : promptTokens;
  final c = completionTokens < 0 ? 0 : completionTokens;
  final ip = inputPricePerMillion < 0 ? 0.0 : inputPricePerMillion;
  final op = outputPricePerMillion < 0 ? 0.0 : outputPricePerMillion;
  return (p * ip + c * op) / 1000000;
}

String formatAiCostYuan(double yuan) {
  if (yuan <= 0) return '¥0.0000';
  if (yuan < 0.0001) return '<¥0.0001';
  return '¥${yuan.toStringAsFixed(4)}';
}
