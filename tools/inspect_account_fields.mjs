import { execFileSync } from "node:child_process";

const serial = "c004af1e";
const raw = execFileSync(
  "adb",
  [
    "-s",
    serial,
    "exec-out",
    "run-as",
    "cn.daledou.assistant",
    "cat",
    "files/accounts.json",
  ],
  { encoding: "utf8" },
);
const accounts = JSON.parse(raw);
console.log("accounts_type", Array.isArray(accounts) ? "array" : typeof accounts);
console.log(
  "accounts_keys",
  Array.isArray(accounts) ? accounts.map((_, index) => index) : Object.keys(accounts),
);
const account =
  (Array.isArray(accounts) ? accounts[0] : Object.values(accounts)[0]) || {};
console.log("account_keys", Object.keys(account));
if (!account.cookie) {
  throw new Error("No saved Cookie");
}
const qqValue = account.qq || account.uin || account.newuin || Object.keys(accounts)[0];

async function inspect(command) {
  const response = await fetch(
    `https://fight.pet.qq.com/cgi-bin/petpk?${command}`,
    {
      headers: {
        Cookie: `${account.cookie}; chrometag=1; wherefrom=31; frompage=1`,
        Referer: "https://fight.pet.qq.com/newindex.html",
        "User-Agent":
          "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
          + "AppleWebKit/537.36 (KHTML, like Gecko) "
          + "Chrome/144.0.0.0 Safari/537.36",
      },
    },
  );
  const text = new TextDecoder("gbk").decode(await response.arrayBuffer());
  const json = JSON.parse(text);
  console.log(command, "status", response.status, "keys", Object.keys(json));
  const info = Array.isArray(json.info) ? json.info : [];
  console.log("info_count", info.length);
  if (info[0]) {
    console.log("info_item_keys", Object.keys(info[0]));
    if (info[0].baseinfo) {
      console.log(
        "info_baseinfo_currency_keys",
        ["doudou", "doubi", "gooseb"].filter(
          (name) => name in info[0].baseinfo,
        ),
      );
    }
  }
  if (json.baseinfo) {
    console.log("baseinfo_keys", Object.keys(json.baseinfo));
    console.log(
      "baseinfo_currency_keys",
      ["doudou", "doubi", "gooseb"].filter(
        (name) => name in json.baseinfo,
      ),
    );
  }
}

async function inspectRaw(command) {
  const response = await fetch(
    `https://fight.pet.qq.com/cgi-bin/petpk?${command}`,
    {
      headers: {
        Cookie: `${account.cookie}; chrometag=1; wherefrom=31; frompage=1`,
        Referer: "https://fight.pet.qq.com/newindex.html",
        "User-Agent":
          "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
          + "AppleWebKit/537.36 (KHTML, like Gecko) "
          + "Chrome/144.0.0.0 Safari/537.36",
      },
    },
  );
  const text = new TextDecoder("gbk").decode(await response.arrayBuffer());
  console.log(
    command,
    "status",
    response.status,
    "characters",
    text.length,
    "start",
    JSON.stringify(text.slice(0, 180)),
  );
  try {
    JSON.parse(text);
    console.log("json_parse", "ok");
  } catch (error) {
    const match = String(error.message).match(/position (\d+)/);
    const position = match ? Number(match[1]) : -1;
    console.log(
      "json_parse",
      "error",
      error.message,
      position >= 0 ? JSON.stringify(text.slice(Math.max(0, position - 80), position + 80)) : "",
    );
  }
}

const qq = encodeURIComponent(qqValue);
await inspect(`cmd=view&kind=1&sub=1&selfuin=${qq}`);
await inspect(`cmd=visit&puin=${qq}&kind=1`);
await inspectRaw("cmd=updatelist");
