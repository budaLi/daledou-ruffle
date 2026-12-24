/**
 * 测试命令解析逻辑（不连接 QQ）
 */

function parseCommand(text) {
  // 去掉可能的 @机器人 前缀（群聊场景）
  const cleaned = text.replace(/^@[^\s]+\s*/, "").trim();

  if (!cleaned.startsWith("#")) return null;

  const withoutHash = cleaned.slice(1);
  const spaceIdx = withoutHash.search(/\s/);

  if (spaceIdx === -1) {
    return { name: withoutHash, args: [] };
  }
  return {
    name: withoutHash.slice(0, spaceIdx),
    args: withoutHash.slice(spaceIdx + 1).trim().split(/\s+/),
  };
}

// 测试用例
const tests = [
  { input: "#帮助", expected: { name: "帮助", args: [] } },
  { input: "#乐斗", expected: { name: "乐斗", args: [] } },
  { input: "#乐斗 123456", expected: { name: "乐斗", args: ["123456"] } },
  { input: "#代玩", expected: { name: "代玩", args: [] } },
  { input: "#状态 abc123", expected: { name: "状态", args: ["abc123"] } },
  { input: "@机器人 #乐斗", expected: { name: "乐斗", args: [] } },
  { input: "@机器人 #乐斗 123456", expected: { name: "乐斗", args: ["123456"] } },
  { input: "普通消息", expected: null },
  { input: "", expected: null },
];

console.log("测试命令解析：\n");

let passed = 0;
let failed = 0;

for (const test of tests) {
  const result = parseCommand(test.input);
  const match = JSON.stringify(result) === JSON.stringify(test.expected);

  if (match) {
    console.log(`✅ "${test.input}" → ${JSON.stringify(result)}`);
    passed++;
  } else {
    console.log(`❌ "${test.input}"`);
    console.log(`   期望: ${JSON.stringify(test.expected)}`);
    console.log(`   实际: ${JSON.stringify(result)}`);
    failed++;
  }
}

console.log(`\n通过: ${passed}, 失败: ${failed}`);
process.exit(failed > 0 ? 1 : 0);