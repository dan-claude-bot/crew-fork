/* fleet-floor/test/transition.js — a box CHANGES STATE while its console is open.
 *
 *   node transition.js <url> <user> <pass>
 *
 * Every other page test enters a console, reads it, and leaves within a single
 * poll — so the console has only ever been tested as a snapshot. The thing an
 * operator actually does is stand in one and watch, which means the live-update
 * path (applyFleet -> populateDash while VIEW==="room") is the least-tested
 * code in the page and the place the pinned-focus logic now lives.
 *
 * The specific failure this looks for: a box goes down under an open console
 * and the console keeps its running-session timer, its queue and its green
 * vitals. That is the phantom-box bug's sibling — the box still exists, but
 * what is on screen stopped being true about it.
 */
const { chromium } = require('playwright-core');

const CHROME = process.env.PW_CHROME
  || process.env.HOME + '/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome';
const [, , url, USER, PASS] = process.argv;

let failed = 0;
const ok = (name, cond, detail = '') => {
  console.log(`  ${cond ? 'ok  ' : 'FAIL'} ${name}${!cond && detail ? '  — ' + String(detail).slice(0, 170) : ''}`);
  if (!cond) failed++;
};

(async () => {
  const browser = await chromium.launch({
    executablePath: CHROME, args: ['--no-sandbox', '--disable-dev-shm-usage'],
  });
  const ctx = await browser.newContext({
    viewport: { width: 1600, height: 1000 },
    httpCredentials: { username: USER, password: PASS },
  });
  const page = await ctx.newPage();
  page.on('dialog', (d) => d.accept());
  const pageErrors = [];
  page.on('pageerror', (e) => pageErrors.push(e.message));

  await page.goto(url, { waitUntil: 'load' });
  await page.waitForTimeout(3500);
  ok('transition: page starts LIVE', (await page.locator('.demo-badge.live').count()) > 0);

  // Find a box the collector currently calls "working" — it will have an open
  // session, so there is a running timer to go stale.
  const target = await page.evaluate(async () => {
    const r = await fetch(location.origin + '/api/fleet');
    const u = (await r.json()).units.filter((x) => x.state === 'working');
    return u.length ? u[0].box : null;
  });
  ok('transition: found a working box to watch', !!target, target || 'none working');
  if (!target) { await browser.close(); process.exit(failed ? 1 : 0); }

  /* Walk the floor to that box's console — by its GRID index, which since #204
     is not its /api/fleet index. The payload carries every roster member and
     the grid draws only the deployed ones, so a box declared after a hidden one
     sits one cell to the left of where the payload puts it, and clicking
     `cell[payloadIndex]` opens a neighbour. Filter here exactly as the page
     does: `hired === 'no'` and nothing else. */
  const roster = await page.evaluate(async () => {
    const r = await fetch(location.origin + '/api/fleet');
    return (await r.json()).units.filter((u) => u.hired !== 'no').map((u) => u.box);
  });
  /* Scroll to the target rather than assuming it is on screen. Which box is
     "working" depends on what ran before this test, so a fixed assumption here
     makes the test fail for reasons that have nothing to do with the page —
     it did exactly that once, on cell 8 at x=1668. The layout comes from
     FLOORDEV.grid(), the floor's own geometry, so this cannot drift when the
     grid does; the floor scrolls vertically now and the hook reflects that. */
  /* The cell is the one the PAGE draws the target in, read off its own grid
     (FLOORDEV.grid names each cell's box). The payload above is read a moment
     after the page drew from its own snapshot, and with the churn collector
     polling every few seconds the two can be one poll apart — the race this
     test kept losing by one cell (ff-idle for ff-working). Wait for the page's
     snapshot to hold the target, then click where the page put it. */
  /* Past sixteen seats the Call shows squads (#930): ask for the grid of
     seats, the way an operator does, so the cells below exist. */
  if (await page.locator('#gridtog').isVisible().catch(() => false)
      && (await page.locator('#gridtog').getAttribute('aria-pressed')) !== 'true') {
    await page.click('#gridtog'); await page.waitForTimeout(400);
  }
  let g = await page.evaluate(() => window.FLOORDEV.grid());
  for (let i = 0; i < 40 && !g.cell.some((cl) => cl.box === target); i++) {
    await page.waitForTimeout(500);
    g = await page.evaluate(() => window.FLOORDEV.grid());
  }
  const idx = g.cell.findIndex((cl) => cl.box === target);
  ok('transition: the page draws the target box', idx >= 0,
     `${target} not among ${g.cell.map((cl) => cl.box).join(',')} (payload: ${roster.join(',')})`);
  const vh = await page.evaluate(() => window.innerHeight);
  const centreOf = (gr) => ({ x: gr.cell[idx].x + gr.tw / 2, y: gr.cell[idx].y + gr.th / 2 });
  let c = centreOf(g);
  if (c.y > vh - 170) {
    await page.mouse.move(700, Math.min(vh - 170, 400));
    await page.mouse.wheel(0, g.totalH + 2000);     // pin the camera to the far end
    await page.waitForTimeout(1200);
    g = await page.evaluate(() => window.FLOORDEV.grid());
    c = centreOf(g);
  }
  ok('transition: target cell is reachable', c.y > 80 && c.y < vh - 170,
     `cell ${idx} at y=${Math.round(c.y)} with cam=${Math.round(g.cam)}`);
  await page.mouse.click(c.x, c.y);
  await page.waitForTimeout(900);

  const before = await page.evaluate(() => ({
    box: document.getElementById('c-target').textContent.replace('▸ MESSAGE ', '').trim(),
    state: document.getElementById('modelabel').textContent.trim(),
    current: document.getElementById('w-current').textContent.replace(/\s+/g, ' '),
    pause: document.getElementById('a-pause').textContent.trim(),
    hasTimer: !!document.getElementById('cur-el'),
  }));
  ok('transition: console is open on the working box', before.box === target, `${before.box} vs ${target}`);
  ok('transition: it shows a running session', before.hasTimer && before.state === 'WORKING',
     `state=${before.state} timer=${before.hasTimer}`);

  // Take the box down THROUGH THE APP, which is how an operator would, and
  // then just keep standing there.
  const offReply = await page.evaluate(async (name) => {
    const r = await fetch(location.origin + '/api/command', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'power-off', box: name }),
    });
    return r.status + ' ' + (await r.text()).slice(0, 400);
  }, target);
  console.log(`  (powered off ${target}; staying in its console) — ${offReply}`);

  // Wait for the page to poll and re-render the room it is standing in.
  let updated = false;
  for (let i = 0; i < 24; i++) {
    await page.waitForTimeout(2500);
    const st = await page.evaluate(() =>
      document.getElementById('modelabel').textContent.trim());
    if (st !== 'WORKING') { updated = true; break; }
  }
  ok('transition: the open console notices the box went down', updated,
     'still WORKING after 60s');

  const after = await page.evaluate(() => ({
    view: document.body.className,
    box: document.getElementById('c-target').textContent.replace('▸ MESSAGE ', '').trim(),
    state: document.getElementById('modelabel').textContent.trim(),
    current: document.getElementById('w-current').textContent.replace(/\s+/g, ' '),
    vitals: document.getElementById('w-vitals').textContent.replace(/\s+/g, ' '),
    pause: document.getElementById('a-pause').textContent.trim(),
    hasTimer: !!document.getElementById('cur-el'),
  }));

  ok('transition: stays on the same box', after.box === target, `${after.box} vs ${target}`);
  // The running-session timer must be GONE: a counter still ticking up for a
  // box that is off is the most convincing wrong thing the console can show.
  ok('transition: the running-session timer is gone', !after.hasTimer, after.current);
  /* #898: a box taken down from the console is STOPPED by the operator —
     held, and the host tick does not start it until Start — so the calm
     state the console shows is the hold's own word, never the SILENT alarm
     and never ASLEEP (the tick's own sleep, which it would wake). A box that
     stops ANSWERING while it should be up is still offline/SILENT. */
  ok('transition: it says STOPPED, the operator\'s hold', /STOPPED/.test(after.current + ' ' + after.state) && !/SILENT/.test(after.current + ' ' + after.state),
     `state=${after.state} current=${after.current}`);
  ok('transition: it says WHY', /stopped|unreachable|crew up|paused|cron|host tick wakes|Start lifts it/i.test(after.current + ' ' + after.vitals),
     after.current);
  /* The Pause label names the ACTION the click will send, not the box's
     liveness: a powered-off box is not paused, so the click still sends
     `pause` and the label stays "Pause". Asserting "Resume" here was encoding
     the very bug the review panel flagged. */
  const isPaused = await page.evaluate(async (name) => {
    const r = await fetch(location.origin + '/api/fleet');
    const u = (await r.json()).units.find((x) => x.box === name);
    return u ? !!u.paused : null;
  }, target);
  ok('transition: the Pause label still names its action',
     /Resume/.test(after.pause) === !!isPaused,
     `paused=${isPaused} label=${after.pause}`);
  ok('transition: no page errors during the transition', pageErrors.length === 0,
     pageErrors.slice(0, 2).join(' | '));

  await page.screenshot({ path: (process.env.SHOT_DIR || '/tmp') + '/transition-after.png' });

  // Put it back, so a re-run starts from the same fleet.
  await page.evaluate(async (name) => {
    await fetch(location.origin + '/api/command', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'power-on', box: name }),
    });
  }, target);

  await browser.close();
  console.log(`  -- transition: ${failed ? failed + ' failed' : 'all ok'}`);
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.error('TRANSITION HARNESS ERROR:', e.message); process.exit(2); });
