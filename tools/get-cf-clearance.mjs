// Opens a REAL visible Chromium window, waits for the Cloudflare challenge to
// clear on a residential IP, and stores the resulting cf_clearance cookie +
// matching User-Agent for the Python HTTP transport.
//
// A headless/automated browser is detected by Cloudflare; the headed window is
// the part that makes this work. A persistent profile keeps the Cloudflare
// trust cookies across daily runs. The window closes itself. Cookie values are
// never printed.
import { chromium } from "playwright-core";
import { writeFileSync, mkdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";

const here = path.dirname(fileURLToPath(import.meta.url));
const outFile = path.join(here, ".cf-clearance.json");
const profileDir = path.join(here, ".browser-profile");
mkdirSync(profileDir, { recursive: true });
const target = process.env.FP_COOKIE_URL || "https://flixpatrol.com/top10/streaming/albania/";

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function attempt(n) {
  const ctx = await chromium.launchPersistentContext(profileDir, {
    headless: false,
    locale: "it-IT",
    timezoneId: "Europe/Rome",
    viewport: { width: 1100, height: 760 },
    args: ["--disable-blink-features=AutomationControlled"],
  });
  try {
    await ctx.addInitScript(() => {
      Object.defineProperty(navigator, "webdriver", { get: () => undefined });
    });
    const page = ctx.pages()[0] || (await ctx.newPage());
    await page.goto(target, { waitUntil: "domcontentloaded", timeout: 90_000 });

    // A little human-like movement helps the passive checks.
    await page.mouse.move(240, 180, { steps: 8 }).catch(() => {});

    let h1 = "";
    for (let i = 0; i < 45; i++) {
      await sleep(2000);
      h1 = (await page.locator("h1").first().textContent().catch(() => "")) || "";
      if (/TOP 10 on Streaming/i.test(h1)) break;
      // After ~24s, if a Turnstile iframe is present, click its checkbox area.
      if (i === 12) {
        const frame = page.locator('iframe[src*="challenges.cloudflare.com"]').first();
        if (await frame.count().catch(() => 0)) {
          const box = await frame.boundingBox().catch(() => null);
          if (box) await page.mouse.click(box.x + 30, box.y + box.height / 2).catch(() => {});
        }
      }
      if (i % 5 === 4) await page.mouse.move(200 + i * 9, 260 + ((i * 37) % 120), { steps: 5 }).catch(() => {});
    }

    if (!/TOP 10 on Streaming/i.test(h1)) {
      throw new Error("challenge heading not reached; last h1=" + h1.trim().slice(0, 100));
    }
    const cookies = await ctx.cookies();
    const cf = cookies.find((c) => c.name === "cf_clearance");
    const ua = await page.evaluate(() => navigator.userAgent);
    if (!cf?.value) throw new Error("page loaded but cf_clearance is missing");

    writeFileSync(
      outFile,
      JSON.stringify({ value: cf.value, ua, obtainedAt: new Date().toISOString(), attempt: n }, null, 2) + "\n"
    );
    console.log("cf_clearance acquired (" + cf.value.length + " chars), attempt " + n + "; heading:", h1.trim().slice(0, 80));
  } finally {
    await ctx.close().catch(() => {});
  }
}

let lastError;
for (let n = 1; n <= 2; n++) {
  try {
    await attempt(n);
    process.exit(0);
  } catch (e) {
    lastError = e;
    console.warn("cookie attempt " + n + " failed:", e.message);
    await sleep(5000);
  }
}
console.error("Cloudflare clearance failed after retries:", lastError?.message);
process.exit(2);
