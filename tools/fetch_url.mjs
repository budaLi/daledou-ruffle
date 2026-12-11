import { mkdir, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";

const [url, output] = process.argv.slice(2);
if (!url || !output) {
  console.error("Usage: node tools/fetch_url.mjs <url> <output>");
  process.exit(2);
}

const response = await fetch(url, {
  headers: {
    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/144.0.0.0",
  },
});
if (!response.ok) {
  throw new Error(`HTTP ${response.status}`);
}
const target = resolve(output);
await mkdir(dirname(target), { recursive: true });
await writeFile(target, Buffer.from(await response.arrayBuffer()));
console.log(`${target}: ${response.status}`);
