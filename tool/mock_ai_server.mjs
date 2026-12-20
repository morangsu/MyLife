// 本地 OpenAI 兼容 mock 服务器（仅开发/联调用，不参与打包）：
//   node tool/mock_ai_server.mjs
// 模拟器联调：
//   adb reverse tcp:18080 tcp:18080
//   AI 设置：Base URL=http://127.0.0.1:18080、模型=deepseek-chat、API Key 任意
//   （debug 构建的 AndroidManifest 允许 cleartext HTTP；release 不允许）
// 每次请求固定返回一条 createTransaction（午饭 3000 分）动作与 usage，用于验证
// 配置保存 → HTTP 请求 → JSON 解析 → 工具白名单执行 → 撤销回滚 全链路。
import http from 'node:http';

const PORT = Number(process.env.PORT || 18080);
const server = http.createServer((req, res) => {
  let body = '';
  req.on('data', (c) => { body += c; });
  req.on('end', () => {
    let parsed = null;
    try { parsed = JSON.parse(body); } catch {}
    console.log(JSON.stringify({
      url: req.url,
      auth: req.headers.authorization || '',
      model: parsed?.model,
      messages: parsed?.messages?.length,
      lastUser: parsed?.messages?.at(-1)?.content,
    }));
    const content = JSON.stringify({
      reply: '好的，已记一笔午饭 ¥30.00。',
      actions: [{ tool: 'createTransaction', args: { kind: 'expense', amount_cents: 3000, note: '午饭', local_date: '2026-12-18' }, target_id: null }],
    });
    const resp = {
      id: 'chatcmpl-mock',
      object: 'chat.completion',
      model: parsed?.model || 'mock',
      choices: [{ index: 0, message: { role: 'assistant', content }, finish_reason: 'stop' }],
      usage: { prompt_tokens: 42, completion_tokens: 18, total_tokens: 60 },
    };
    res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify(resp));
  });
});
server.listen(PORT, '127.0.0.1', () => {
  console.log('mock OpenAI server listening on http://127.0.0.1:' + PORT);
});
