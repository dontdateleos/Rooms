// node tools/symbols/render.mjs : writes every symbol in set.mjs into the app's assets as a
// template PNG (192 px: up to 64 pt at 3x) with its edges roughed up, like cut paper.
// Needs Playwright's Chromium. Also writes sheet.png, every symbol at a glance.
import { SET } from "./set.mjs";
import { mkdirSync, writeFileSync, rmSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { createRequire } from "node:module";
const here = dirname(fileURLToPath(import.meta.url));
const { chromium } = createRequire(import.meta.url)("playwright");
const OUT = join(here, "../../ios/Native/Rooms/Assets.xcassets/Symbols");
const svg = (name, px) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="-6 -6 112 112" width="${px}" height="${px}" style="color:#fff">
<filter id="cut" x="-10%" y="-10%" width="120%" height="120%"><feTurbulence type="fractalNoise" baseFrequency="0.06" numOctaves="2" seed="${name.length * 7}"/><feDisplacementMap in="SourceGraphic" scale="3.2"/></filter>
<g filter="url(#cut)" fill="#fff">${SET[name]}</g></svg>`;
const b = await chromium.launch(); const p = await b.newPage({ viewport:{ width:192, height:192 } });
rmSync(OUT, { recursive:true, force:true }); mkdirSync(OUT, { recursive:true });
writeFileSync(join(OUT, "Contents.json"), JSON.stringify({ info:{ author:"xcode", version:1 }, properties:{ "provides-namespace":false } }, null, 2));
for (const name of Object.keys(SET)) {
  await p.setContent(`<body style="margin:0;background:transparent">${svg(name, 192)}</body>`);
  const png = await p.locator("svg").screenshot({ omitBackground:true });
  const dir = join(OUT, `sym-${name}.imageset`); mkdirSync(dir);
  writeFileSync(join(dir, `sym-${name}.png`), png);
  writeFileSync(join(dir, "Contents.json"), JSON.stringify({ images:[{ filename:`sym-${name}.png`, idiom:"universal" }],
    info:{ author:"xcode", version:1 }, properties:{ "template-rendering-intent":"template", "preserves-vector-representation":false } }, null, 2));
}
await p.setViewportSize({ width:1100, height:900 });
await p.setContent(`<body style="margin:0;background:#111;color:#999;font:11px system-ui;display:flex;flex-wrap:wrap;gap:6px;padding:14px">${Object.keys(SET).map(n => `<div style="width:96px;text-align:center">${svg(n, 72)}<div>${n}</div></div>`).join("")}</body>`);
await p.screenshot({ path:join(here, "sheet.png"), fullPage:true });
await b.close(); console.log(`${Object.keys(SET).length} symbols`);
