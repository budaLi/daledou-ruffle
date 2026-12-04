const fs = require("fs");
const path = require("path");

const panelPath = path.join(
  __dirname,
  "..",
  "android",
  "build",
  "src",
  "main",
  "assets",
  "game-panel",
  "index.html"
);
const html = fs.readFileSync(panelPath, "utf8");
const match = html.match(/<script>([\s\S]*)<\/script>/);
if (!match) {
  throw new Error("game-panel script block not found");
}
const source = match[1];
new Function(source);

const eventHandlers = new Set(
  [...html.matchAll(/\bon(?:click|input|change)="([A-Za-z_$][\w$]*)\s*\(/g)]
    .map(match => match[1])
);
const functions = new Set(
  [...source.matchAll(/\bfunction\s+([A-Za-z_$][\w$]*)\s*\(/g)]
    .map(match => match[1])
);
const missingHandlers = [...eventHandlers].filter(name => !functions.has(name));
if (missingHandlers.length) {
  throw new Error(`missing event handlers: ${missingHandlers.join(", ")}`);
}

const requiredApiFragments = [
  "cmd=calender",
  "cmd=dailytask",
  "cmd=calender&op=gettortsh",
  "cmd=dailygift",
  "cmd=callback&subtype=3",
  "cmd=liveness",
  "cmd=exchange&subtype=12",
  "cmd=weekgiftbag&sub=0",
  "cmd=task&sub=1",
  "cmd=task&sub=4"
];
for (const fragment of requiredApiFragments) {
  if (!source.includes(fragment)) {
    throw new Error(`missing API fragment: ${fragment}`);
  }
}

console.log("panel-js-syntax-ok");
