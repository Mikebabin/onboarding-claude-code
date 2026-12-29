// Opens a page in headless Chrome and fails if it is broken. No dependencies.
//
//   node scripts/drive.mjs [--url http://localhost:8000/] [--out DIR] [--size 390x844]
//                          [--dark] [--wait MS] [--steps FILE.mjs] [--allow-live]
//
// What it checks by itself: the page loads, throws no JavaScript error, logs no console
// error, every request to its own origin answers below 400 (the browser's own favicon request
// aside), and nothing is wider than the
// screen. It saves a screenshot to --out, prints what it found as JSON and exits 1 on a
// problem.
//
// For checks of your own, pass --steps: a module whose default export is
// `async (page) => {...}`. Throw to fail; whatever it returns is printed. `page` has
// js(expression), click(selector), set(selector, value), text(selector), shot(name),
// sleep(ms), width and height.
//
// Network: only what the page itself loads from --url. A --steps file can click things that
// save data, so it is refused for any URL that is not localhost unless you add --allow-live.
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const args = process.argv.slice(2);
const flag = (name, fallback) => {
  const i = args.indexOf(`--${name}`);
  return i < 0 ? fallback : args[i + 1];
};
const url = flag("url", "http://localhost:8000/");
const out = resolve(flag("out", join(tmpdir(), "drive")));
const [width, height] = flag("size", "390x844").split("x").map(Number);
const dark = args.includes("--dark");
const wait = Number(flag("wait", "2500"));
const stepsFile = flag("steps", null);
const local = /^https?:\/\/(localhost|127\.0\.0\.1|\[::1\])(:|\/|$)/.test(url);
if (stepsFile && !local && !args.includes("--allow-live")) {
  console.error("Refusing to run a --steps file against a site that is not localhost (add --allow-live if the steps only read).");
  process.exit(2);
}
const candidates = [
  process.env.CHROME,
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  "/Applications/Chromium.app/Contents/MacOS/Chromium",
  "/usr/bin/google-chrome",
  "/usr/bin/chromium",
  "/usr/bin/chromium-browser",
].filter(Boolean);
const chromePath = candidates.find((p) => existsSync(p));
if (!chromePath) {
  console.error("Chrome not found. Set CHROME to the browser's path.");
  process.exit(2);
}
mkdirSync(out, { recursive: true });

const port = 9300 + Math.floor(Math.random() * 500);
const chrome = spawn(
  chromePath,
  ["--headless=new", `--remote-debugging-port=${port}`, "--enable-unsafe-swiftshader", "--use-angle=swiftshader", "--no-first-run",
   "--hide-scrollbars", `--window-size=${width},${height}`, `--user-data-dir=${join(out, "profile-" + port)}`, "about:blank"],
  { stdio: "ignore" },
);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const problems = [];
try {
  let target;
  for (let i = 0; i < 60 && !target; i++) {
    await sleep(250);
    try {
      target = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === "page");
    } catch {}
  }
  if (!target) throw new Error(`Chrome did not start (${chromePath}).`);
  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((r) => (ws.onopen = r));
  let id = 0;
  const waiting = new Map();
  const origin = new URL(url).origin;
  let loadFailed = null;
  ws.onmessage = (m) => {
    const d = JSON.parse(m.data);
    if (d.id) waiting.get(d.id)?.(d.result ?? d.error);
    if (d.method === "Runtime.exceptionThrown") problems.push("page error: " + (d.params.exceptionDetails.exception?.description ?? d.params.exceptionDetails.text));
    if (d.method === "Runtime.consoleAPICalled" && d.params.type === "error") problems.push("console error: " + d.params.args.map((a) => a.value ?? a.description ?? "").join(" "));
    if (d.method === "Network.responseReceived" && d.params.response.url.startsWith(origin) && d.params.response.status >= 400 && !d.params.response.url.endsWith("/favicon.ico")) problems.push(`HTTP ${d.params.response.status}: ${d.params.response.url}`);
    if (d.method === "Page.javascriptDialogOpening") send("Page.handleJavaScriptDialog", { accept: true });
  };
  const send = (method, params = {}) => new Promise((r) => { waiting.set(++id, r); ws.send(JSON.stringify({ id, method, params })); });
  const js = async (e) => {
    const done = await send("Runtime.evaluate", { expression: e, awaitPromise: true, returnByValue: true });
    if (done.exceptionDetails) throw new Error("in page: " + (done.exceptionDetails.exception?.description ?? done.exceptionDetails.text));
    return done.result?.value;
  };
  const q = (selector) => `document.querySelector(${JSON.stringify(selector)})`;
  const need = (selector) => `(() => { const e = ${q(selector)}; if (!e) throw new Error("nothing matches " + ${JSON.stringify(selector)}); return e; })()`;
  const page = {
    width, height, sleep, js,
    click: (selector) => js(`${need(selector)}.click()`),
    set: (selector, v) => js(`(() => { const e = ${need(selector)}; if (e.type === "checkbox") e.checked = ${JSON.stringify(v)}; else e.value = ${JSON.stringify(v)}; for (const kind of ["input", "change"]) e.dispatchEvent(new Event(kind, { bubbles: true })); })()`),
    text: (selector) => js(`${q(selector)}?.textContent ?? null`),
    shot: async (name) => writeFileSync(join(out, `${name}-${width}${dark ? "-dark" : ""}.png`), Buffer.from((await send("Page.captureScreenshot")).data, "base64")),
  };
  await send("Runtime.enable");
  await send("Page.enable");
  await send("Network.enable");
  await send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 2, mobile: width < 800 });
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: dark ? "dark" : "light" }] });
  const nav = await send("Page.navigate", { url });
  if (nav.errorText) loadFailed = nav.errorText;
  await sleep(wait);

  const log = { url, size: `${width}x${height}` };
  if (loadFailed) {
    problems.push(`the page did not load: ${loadFailed}`);
  } else {
    log.title = await js("document.title");
    log.textLength = await js("document.body ? document.body.innerText.trim().length : 0");
    if (!log.textLength) problems.push("the page is empty");
    // Measured against the asked-for width: a phone browser zooms out to fit a wide page,
    // which makes window.innerWidth grow with it.
    const over = await js(`Math.max(document.documentElement.scrollWidth, document.body.scrollWidth) - ${width}`);
    if (over > 1) problems.push(`the page is ${over}px wider than the screen`);
    await page.shot("page");
    if (stepsFile) {
      try {
        log.steps = await (await import(pathToFileURL(resolve(stepsFile)).href)).default(page);
      } catch (error) {
        problems.push("steps failed: " + (error.message ?? error));
        await page.shot("failed");
      }
      await sleep(200); // let an error thrown by the last step arrive
    }
  }
  log.problems = problems;
  log.screenshots = out;
  console.log(JSON.stringify(log, null, 1));
  ws.close();
} catch (error) {
  console.error(String(error.stack ?? error));
  problems.push(String(error));
} finally {
  chrome.kill();
}
process.exit(problems.length ? 1 : 0);
