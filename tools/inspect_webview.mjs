const expression = process.argv.slice(2).join(" ");
if (!expression) {
  console.error("Usage: node tools/inspect_webview.mjs <javascript-expression>");
  process.exit(2);
}

const pages = await (await fetch("http://127.0.0.1:9222/json")).json();
const pagesToInspect = pages.filter(
  (page) => page.type === "page" && page.url.includes("fight.pet.qq.com"),
);
if (!pagesToInspect.length) {
  throw new Error("No DLD WebView page found");
}

for (const page of pagesToInspect) {
  const socket = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    socket.addEventListener("open", resolve, { once: true });
    socket.addEventListener("error", reject, { once: true });
  });
  const result = await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error("DevTools timeout")), 10000);
    socket.addEventListener("message", async (event) => {
      const raw = typeof event.data === "string"
        ? event.data
        : await event.data.text();
      const message = JSON.parse(raw);
      if (message.id === 1) {
        clearTimeout(timer);
        resolve(message);
      }
    });
    socket.send(JSON.stringify({
      id: 1,
      method: "Runtime.evaluate",
      params: {
        expression,
        awaitPromise: true,
        returnByValue: true,
      },
    }));
  });
  socket.close();
  console.log(JSON.stringify({
    pageId: page.id,
    url: page.url,
    result: result.result?.result?.value,
    exception: result.result?.exceptionDetails?.text,
  }, null, 2));
}
