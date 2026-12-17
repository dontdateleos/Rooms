/* A walk through the demo, failing on anything that breaks.

   Opens ?demo on a phone-sized screen, goes to every tab and every room section, opens
   the sheets people use most, and fails if the page throws, if a screen comes up empty,
   or if an expected control is missing. It doesn't judge how anything looks — it
   catches the push that would have left the app broken on your phone.

     node tests/smoke.js                 # expects the site on http://127.0.0.1:8934
     BASE=http://localhost:3000 node tests/smoke.js
     CHROMIUM=/path/to/chromium node tests/smoke.js   # use an existing browser */
const { chromium } = require("playwright");
const BASE = (process.env.BASE || "http://127.0.0.1:8934").replace(/\/$/, "");

(async () => {
  const browser = await chromium.launch(process.env.CHROMIUM ? { executablePath:process.env.CHROMIUM } : {});
  const failures = [];
  for (const scheme of ["dark", "light"]) {
    const page = await browser.newPage({ viewport:{ width:390, height:844 }, colorScheme:scheme });
    const errors = [];
    page.on("pageerror", e => errors.push(String(e)));
    const step = async (name, fn) => {
      try { await fn(); } catch (e) { failures.push(`[${scheme}] ${name}: ${e.message.split("\n")[0]}`); } };
    /* a tab can carry a count ("Rooms 3"), so a trailing number still matches.
       real taps, not element.click(): a tap has to get past whatever is on top of the
       button, and a script click doesn't — that difference once hid a demo nobody could tap */
    const tap = async (sel, text) => {
      const at = text ? page.locator(sel, { hasText:new RegExp(`^\\s*${text}\\s*(\\d+\\+?)?\\s*$`) }) : page.locator(sel);
      try { await at.first().click({ timeout:4000 }); }
      catch (e) { /* a picture of what was on screen, for the taps that only fail now and then */
        if (process.env.SMOKE_SHOTS) await page.screenshot({ path:`${process.env.SMOKE_SHOTS}/failed-${scheme}-${sel.replace(/[^a-z0-9]+/gi, "_")}.png` }).catch(() => {}); throw new Error(`couldn't tap ${sel}${text ? ` "${text}"` : ""}: ${(String(e.message).split("\n").find(l => /intercepts|not visible|not stable|outside of the viewport/.test(l)) || e.message.split("\n")[0]).replace(/\x1b\[\d+m/g, "").trim()}`); } };
    const expect = async (sel, what) => { if (!(await page.$(sel))) throw new Error(`missing ${what || sel}`); };
    const wait = ms => page.waitForTimeout(ms);
    /* the back gesture is how a sheet closes on a phone, so it's how the walk closes them */
    const closeSheet = async () => { await page.evaluate(() => history.back()); await wait(450);
      if (await page.$("#sheet.on:not(.out)")) throw new Error("the sheet didn't close"); };

    await page.addInitScript(s => { try { localStorage.setItem("rooms.prefs", JSON.stringify({ theme:s })); } catch {} }, scheme);
    const isV5 = async () => !!(await page.$("html.tabs5"));
    const tab = async name => { const v5 = await isV5();
      if (v5 && name === "Queue") return tap("nav button", "Library");
      if (v5 && name === "Journal") return tap("nav button", "Library");
      if (v5 && name === "You") return tap("#meBtn");
      /* a room is a filter on Feed now */
      if (v5 && name === "Rooms") { await tap("nav button", "Feed"); await wait(900); return tap('#tab-people .ffilt [data-ff^="room:"]'); }
      /* pillars only: Stacks is the Lists tab */
      if (v5 && name === "Stacks" && await page.$("html.pillars")) return tap('nav button[data-tab="clubs"]');
      if (!v5 && name === "Journal") return tap("nav button", "Queue");
      return tap("nav button", name); };
    await step("load the demo", async () => {
      await page.goto(`${BASE}/index.html?demo`, { waitUntil:"domcontentloaded", timeout:20000 }); await wait(1800);
      await expect("nav button[data-tab]", "the tab bar"); });

    await step("rooms", async () => { await tab("Rooms"); await wait(1500);
      await expect("#feedPick", "the room title");
      /* the new look: the room's people and talk, and a row for Charts that has its own way back */
      if (await isV5()) { await expect("#tab-doors .ffilt", "Feed's filter");
        /* pillars only: Charts is switched off, so there may be no rows to open */
        if (!(await page.locator('.rlink[data-rsecbtn="charts"]').count())) return;
        await tap('.rlink[data-rsecbtn="charts"]'); await wait(900);
        await expect('#feedBody[data-sec="charts"]', "the charts"); await tap(".rlback"); await wait(700);
        await expect('#feedBody[data-sec="talk"]', "back in the room"); return; }
      await expect(".roomsecs", "the room sections");
      /* Year only shows while the awards are on (December and January) */
      for (const sec of ["Play", "Charts", "Year", "Talk"]) { if (sec === "Year" && !(await page.locator("[data-rsecbtn]", { hasText:/^\s*Year/ }).count())) continue;
        await tap("[data-rsecbtn]", sec); await wait(900); }
      await expect("#roomGames .card", "the games"); });
    await step("feed", async () => { await tab("Feed"); await wait(1500);
      await expect("#pplFol .slip", "the people you follow");
      /* pillars only: the Feed is just your people */
      if (await page.locator("#pplAll").count()) await expect("#pplAll .slip", "everyone else");
      /* the new look has no faces, so no story rings */
      if (await isV5()) return;
      await expect("#storyRow .sbub.fresh", "a ring with something new");
      await tap("#storyRow .sbub.fresh"); await wait(600); await expect("#storyV .sv-body h2", "the story");
      const first = await page.locator("#storyV .sv-body h2").innerText();
      await page.mouse.click(330, 420); await wait(500);
      if ((await page.locator("#storyV .sv-body h2").innerText()) === first) throw new Error("tapping the story didn't move on");
      await tap("#storyV .sv-x"); await wait(500);
      if (await page.$("#storyV")) throw new Error("the story didn't close"); });
    await step("room picker", async () => { await tab("Rooms"); await wait(1200); await tap("#feedPick"); await wait(500); await expect("[data-fp]", "rooms to pick"); await closeSheet(); });
    await step("room menu", async () => { await tap("#roomMenu"); await wait(500); await expect("#roomSeats", "the members"); await closeSheet(); });
    await step("bell", async () => { await tap("#bellBtn"); await wait(500); await expect("#noteBody", "the bell's list"); await closeSheet(); });
    await step("diary and ranked", async () => { await tab("Journal"); await wait(700); await tap("#libBar [data-lib='archive']"); await wait(900); await expect(".drow, .dtile", "the diary");
      await tap('#cabPager [data-place]:nth-child(2)'); await wait(900); await expect(".drow, .dtile", "the diary for one medium");
      await tap('#cabPager [data-place]'); await wait(700);
      await tap("#libBar [data-lib='ranked']"); await wait(900); await expect(".archcard", "your rankings");
      await tap("#libBar [data-lib='archive']"); await wait(700); await expect(".drow, .dtile", "back to the diary"); });
    await step("play: five clues and party games", async () => { if (await isV5()) return; /* no games in the new look */ await tab("Rooms"); await wait(1200);
      await tap('[data-rsecbtn="play"]'); await wait(2500); await expect('#playHub [data-ph="clues"]', "the Play hub"); await expect(".pg", "a party game");
      await tap('#playHub [data-ph="clues"]'); await wait(1200); await expect(".clu-list li.on", "the first clue"); await closeSheet();
      /* a game's own card opens under the Play cards when you tap its row */
      await tap('#playHub [data-ph="party"]'); await wait(600); await tap("#pgStart"); await wait(600); await expect("[data-pk]", "the party games to pick from"); await tap("#pkNo"); await wait(400);
      await tap('[data-rsecbtn="talk"]'); await wait(600); });
    await step("stacks", async () => { await tab("Stacks"); await wait(1200);
      /* pillars only: one page of lists, recommended first */
      if (await page.$("#ltBody")) { await expect(".lt-rec", "a recommended list"); await expect(".lt-row", "a list row");
        await tap(".lt-rec"); await wait(900); await expect(".tlitems", "a list's things"); await closeSheet(); return; }
      await expect("#stackPager", "the stacks page");
      await expect(".stk", "a stack"); await tap('#stackPager [data-place="yours"]'); await wait(900);
      if (!(await page.locator("#stackPager button.on").innerText()).toLowerCase().includes("yours")) throw new Error("couldn't move to your stacks");
      await tap(".stk"); await wait(900); await expect(".tlitems", "a stack's things"); await closeSheet();
      await tap('#stackPager [data-place="popular"]'); await wait(700); });
    await step("shelf", async () => { await tab("Stacks"); await wait(700);
      /* Library comes back to the side you left it on */
      await tab("Queue"); await wait(900); await expect("#tab-archive.on", "the archive, where Library was left");
      await tap("#libBar [data-lib='shelf']"); await wait(900); await expect("#shelfGrid .cell", "shelf posters"); });
    /* the classic look has a Tonight card in the room; the new look has the bar along the
       bottom, and the wheel lives on Queue's Up next */
    await step("tonight", async () => { await tab("Rooms"); await wait(1200);
      if (await page.$("html.v2")) { if (!(await isV5())) await expect("#nowBar .nb-done", "what you're on, in the bar");
        await tab("Queue"); await wait(900); await tap("#spinOpen"); }
      else { await expect("#tonight", "the tonight card"); await tap("#tonightSpin"); }
      await wait(700); if (!(await page.$("#sheet.on"))) throw new Error("Can't decide? didn't open the wheel"); await closeSheet();
      await tab("Rooms"); await wait(1200); });
    await step("swipe between tabs", async () => {
      /* a real drag: down, a run of moves, up — the page follows the finger, so a
         start and an end with nothing between would never get going */
      const swipe = async dx => { await page.evaluate(async dx => { const m = document.querySelector("main"), y = 600;
        const t = x => new Touch({ identifier:1, target:m, clientX:x, clientY:y });
        const fire = (type, x) => m.dispatchEvent(new TouchEvent(type, { touches:type === "touchend" ? [] : [t(x)], changedTouches:[t(x)], bubbles:true, cancelable:true }));
        fire("touchstart", 200);
        for (let i = 1; i <= 8; i++) { fire("touchmove", 200 + dx * i / 8); await new Promise(r => setTimeout(r, 16)); }
        fire("touchend", 200 + dx); }, dx); await wait(900); };
      /* a short drag settles back where it was */
      await page.evaluate(async () => { const m = document.querySelector("main"), y = 600;
        const t = x => new Touch({ identifier:1, target:m, clientX:x, clientY:y });
        const fire = (type, x) => m.dispatchEvent(new TouchEvent(type, { touches:type === "touchend" ? [] : [t(x)], changedTouches:[t(x)], bubbles:true, cancelable:true }));
        fire("touchstart", 200); for (let i = 1; i <= 6; i++) { fire("touchmove", 200 - i * 8); await new Promise(r => setTimeout(r, 120)); } fire("touchend", 152); });
      await wait(700); await expect("#tab-doors.on", "Rooms still, after a short drag");
      if (await page.$("section.incoming")) throw new Error("a peeking tab was left behind");
      await swipe(-160); if (await page.$("html.pillars")) await expect("#tab-clubs.on", "Lists after a swipe left"); else if (await isV5()) await expect("#tab-shelf.on, #tab-archive.on", "Library after a swipe left"); else await expect("#tab-people.on", "Feed after a swipe left");
      await swipe(160); await expect("#tab-doors.on", "Rooms after a swipe back"); });
    await step("hold library to spin", async () => { await tab("Stacks"); await wait(600);
      const b = page.locator('nav button[data-tab="library"]'); const box = await b.boundingBox();
      await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2); await page.mouse.down(); await wait(650); await page.mouse.up(); await wait(700);
      if (!(await page.$("#sheet.on"))) throw new Error("holding Library didn't open the wheel");
      if (await page.$("#tab-shelf.on, #tab-archive.on")) throw new Error("the hold also switched tabs");
      await closeSheet(); });
    await step("lists, makers and series", async () => { await tab("Rooms"); await wait(1200);
      /* the room's stacks are in Stacks, under Friends */
      await tab("Stacks"); await wait(1200);
      if (await page.$("#ltBody")) { await tap(".lt-row"); await wait(900); await expect(".tlitems .tlitem", "a list's things"); await closeSheet(); }
      else { await tap('#stackPager [data-place="friends"]'); await wait(900); await expect(".stk", "a stack from your people");
        await tap(".stk"); await wait(900); await expect(".tlitems .tlitem", "a list's things"); await closeSheet();
        await tap('#stackPager [data-place="popular"]'); await wait(500); }
      await tab("Rooms"); await wait(1200);
      if (!(await isV5())) { await tap('[data-rsecbtn]', "Talk"); await wait(700); }
      await tap('#feedBody [data-work="film:1"]'); await wait(1200);
      await tap("#wMore"); await wait(500); await tap('[data-more="list"]'); await wait(800); await expect("[data-addl]", "your lists to add it to"); await closeSheet();
      await tap('#feedBody [data-work="film:1"]'); await wait(1200);
      await tap(".whead [data-creator]"); await wait(1200); await expect(".crgrid .crw", "the director's films"); await closeSheet(); });
    await step("your page", async () => { if (await isV5()) await tab("You"); else await tap("#meBtn"); await wait(1200); const cog = (await isV5()) ? "#ytCog" : "#tasteCog"; await expect(cog, "settings");
      await tap(cog); await wait(900); await expect("#nlSw", "the newsletter switch"); await tap("#nlSw"); await wait(700);
      await expect("#nlSw.on", "the newsletter switch on"); await tap("#nlSw"); await wait(700);
      await expect("#ppSw", "the public page switch"); await tap("#ppSw"); await wait(700);
      await expect("#ppSw.on", "the public page switch on"); await expect("#ppCopy", "the public page link"); await tap("#ppSw"); await wait(700);
      if (await page.$("#ppCopy")) throw new Error("the public page link stayed after switching off");
      await closeSheet(); });
    await step("log something", async () => { await tap("#add"); await wait(700);
      if (!(await page.$("#sheet.on"))) throw new Error("the + button didn't open anything"); await closeSheet(); });

    for (const e of errors) failures.push(`[${scheme}] page error: ${e}`);
    await page.close(); }
  await browser.close();
  if (failures.length) { console.error(`✗ ${failures.length} problem(s):\n  ` + failures.join("\n  ")); process.exit(1); }
  console.log("✓ every tab and sheet opened without an error, in dark and light");
})().catch(e => { console.error(e); process.exit(1); });
