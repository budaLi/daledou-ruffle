const childProcess = require("child_process");
const fs = require("fs");

const DEVICE = "c004af1e";
const PACKAGE = "cn.daledou.assistant";
const ACCOUNT = "1364826576";

function readCookie() {
  const raw = childProcess.execFileSync(
    "adb",
    ["-s", DEVICE, "shell", "run-as", PACKAGE, "cat", "files/accounts.json"]
  );
  return JSON.parse(raw.toString("utf8"))[ACCOUNT].cookie;
}

function fetchText(path) {
  return childProcess
    .execFileSync("python", ["tools/fetch_panel_text.py", path], {
      maxBuffer: 4 * 1024 * 1024
    })
    .toString("utf8");
}

async function main() {
  const html = fs.readFileSync(
    "android/build/src/main/assets/game-panel/index.html",
    "utf8"
  );
  const script = html.match(/<script>([\s\S]*)<\/script>/)[1];
  const functions = script.slice(
    script.indexOf("function repairJson"),
    script.indexOf("const pendingRequests")
  );
  const parseResponse = new Function(
    "window",
    `${functions}; return parseResponse;`
  )({});
  const text = fetchText("/cgi-bin/petpk?cmd=updatelist");
  const data = parseResponse(text);
  console.log(
    JSON.stringify({
      result: data.result,
      item: data.item.length,
      item1: data.item1.length,
      goldScrolls: Boolean(data.gold_scroll_num)
    })
  );
}

main().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
