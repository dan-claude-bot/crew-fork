const { chromium } = require('playwright-core');
const OUT = process.argv[2];
(async () => {
  const browser = await chromium.launch({ executablePath: process.env.PW_CHROME });
  const ctx = await browser.newContext({ httpCredentials: { username: 'danmt', password: 'demo' }, viewport: { width: 1280, height: 900 } });
  const page = await ctx.newPage();
  page.on('dialog', d => { console.log('dialog:', d.message().split('\n')[0]); d.accept(); });
  const base = 'http://127.0.0.1:8922/';
  const member = async (box) => {
    await page.goto(base + '#/member/' + box);
    await page.waitForSelector('#sizesec .mline', { timeout: 60000 });
    await page.waitForTimeout(500);
  };
  const shotSize = async (name) => { await (await page.$('#sizesec')).screenshot({ path: `${OUT}/${name}.png` }); };
  const jobDone = async () => {
    await page.waitForSelector('#jobov', { state: 'visible', timeout: 30000 });
    await page.waitForFunction(() => { const s = document.getElementById('jobstate'); return s && /finished|FAILED/.test(s.textContent); }, null, { timeout: 180000 });
    await page.waitForTimeout(600);
  };
  const shotJob = async (name) => { await (await page.$('#jobov .logbox')).screenshot({ path: `${OUT}/${name}.png` }); };
  const closeJob = async () => { await page.click('#jobx'); };

  // 1. the builder: running, its line asks l, the box carries m — PENDING
  await member('la-familia-builder');
  await shotSize('01-builder-size-pending');
  await page.screenshot({ path: `${OUT}/00-builder-member-page.png`, fullPage: true });

  // 2. choose l, tick the graceful restart, show the plan
  await page.click('#sizesec .szopt:has(input[value="l"])');
  await page.check('#sizesec [data-k="sz-restart"]');
  await shotSize('02-builder-l-with-restart-chosen');
  await page.click('#sizesec [data-pg="size-plan"]');
  await jobDone();
  await shotJob('03-builder-plan');
  // 3. confirm: the graceful restart applies it
  await page.click('[data-jobconfirm]');
  await page.waitForTimeout(1500);
  await jobDone();
  await shotJob('04-builder-resized-with-restart');
  await closeJob();
  await member('la-familia-builder');
  await shotSize('05-builder-after');

  // 4. the reviewer: stopped, a custom size applied at once
  await member('la-familia-reviewer');
  await shotSize('06-reviewer-stopped');
  await page.click('#sizesec .szopt:has(input[value="custom"])');
  await page.fill('#sizesec [data-k="sz-cpu"]', '6');
  await page.fill('#sizesec [data-k="sz-memory"]', '12GiB');
  await page.fill('#sizesec [data-k="sz-disk"]', '80GiB');
  await page.click('#sizesec [data-pg="size-plan"]');
  await jobDone();
  await shotJob('07-reviewer-custom-plan');
  await page.click('[data-jobconfirm]');
  await page.waitForTimeout(1500);
  await jobDone();
  await shotJob('08-reviewer-custom-applied');
  await closeJob();

  // 5. a refusal: a smaller disk than the box carries
  await member('la-familia-reviewer');
  await page.click('#sizesec .szopt:has(input[value="s"])');
  await page.click('#sizesec [data-pg="size-plan"]');
  await jobDone();
  await shotJob('09-refused-smaller-disk');
  await closeJob();

  // 6. the triage member on a phone
  await page.setViewportSize({ width: 412, height: 900 });
  await member('la-familia-triage');
  await shotSize('10-triage-size-phone');
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
