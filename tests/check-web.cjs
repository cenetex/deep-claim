// Serve the exported files locally, then verify a real WebGL frame and keyboard
// input. The HUD's BOOM button changes from ready to cooldown when E is pressed.
const assert = require("node:assert/strict");
const { createServer } = require("node:http");
const { createReadStream } = require("node:fs");
const { join, extname } = require("node:path");
const { chromium } = require("playwright");

const root = process.argv[2] || "dist/blazium/web";
const types = { ".html": "text/html", ".wasm": "application/wasm", ".js": "text/javascript", ".png": "image/png" };
const server = createServer((req, res) => {
  if (!/^\/index[.\w-]*$/.test(req.url)) return res.writeHead(404).end();
  res.setHeader("Content-Type", types[extname(req.url)] || "application/octet-stream");
  createReadStream(join(root, req.url)).on("error", () => res.writeHead(404).end()).pipe(res);
});

// Read the composited frame without changing the engine's WebGL options.
async function dock(page) {
  const { width, height } = page.viewportSize();
  const png = await page.screenshot({
    clip: { x: width / 2, y: height - 45, width: width / 2, height: 32 },
    timeout: 30000
  });
  return page.evaluate(async data => {
    const image = await createImageBitmap(await (await fetch("data:image/png;base64," + data)).blob());
    const { width, height } = image;
    const context = new OffscreenCanvas(width, height).getContext("2d");
    context.drawImage(image, 0, 0);
    image.close();
    const pixels = context.getImageData(0, 0, width, height).data;
    let ready = 0, disabled = 0;
    for (let i = 0; i < pixels.length; i += 4) {
      const near = (r, g, b) => Math.abs(pixels[i] - r) + Math.abs(pixels[i + 1] - g) + Math.abs(pixels[i + 2] - b) < 12;
      if (near(0x61, 0x23, 0x29)) ready++;
      if (near(0x18, 0x17, 0x20)) disabled++;
    }
    return { ready, disabled };
  }, png.toString("base64"));
}

async function waitForButton(page, expected, timeout) {
  const deadline = Date.now() + timeout;
  let last;
  do {
    last = await dock(page);
    if (last[expected] > 1000 && (expected !== "disabled" || last.ready < 100)) return;
    await page.waitForTimeout(100);
  } while (Date.now() < deadline);
  throw Error("BOOM did not become " + expected + ": " + JSON.stringify(last));
}

async function main() {
  await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
  const browser = await chromium.launch({
    executablePath: process.env.CHROMIUM_PATH, args: ["--enable-unsafe-swiftshader"]
  });
  try {
    const page = await browser.newPage({ viewport: { width: 640, height: 844 } });
    const errors = [];
    page.on("pageerror", err => errors.push(err.message));
    await page.goto("http://127.0.0.1:" + server.address().port + "/index.html");
    await page.locator("#status").waitFor({ state: "detached", timeout: 120000 });
    await waitForButton(page, "ready", 20000);
    await page.locator("#canvas").focus();
    await page.keyboard.press("e");
    await waitForButton(page, "disabled", 15000);
    assert.deepEqual(errors, []);
    console.log("ok: exported Web build rendered and E started BOOM cooldown");
  } finally {
    await browser.close();
  }
}

main().catch(err => { console.error(err); process.exitCode = 1; }).finally(() => server.close());
