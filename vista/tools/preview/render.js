// node tools/preview/render.js presets.json outdir [time] [--single name,name] [--size WxH]
// Renders a contact sheet of every preset (and optional full-size singles) with headless Chromium + WebGL.
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
(async () => {
  const [presetsFile, outDir, timeArg] = process.argv.slice(2).filter(a => !a.startsWith('--'));
  const time = parseFloat(timeArg || '12');
  const singles = (process.argv.find(a => a.startsWith('--single=')) || '').replace('--single=', '').split(',').filter(Boolean);
  const sizeArg = (process.argv.find(a => a.startsWith('--size=')) || '--size=960x540').replace('--size=', '').split('x').map(Number);
  const presets = JSON.parse(fs.readFileSync(presetsFile, 'utf8'));
  fs.mkdirSync(outDir, { recursive: true });
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  const page = await browser.newPage();
  page.on('console', m => console.log('page:', m.text()));
  await page.goto('file://' + path.resolve(__dirname, 'preview.html'));
  const frag = fs.readFileSync(path.resolve(__dirname, 'scene.frag'), 'utf8');
  const status = await page.evaluate(src => setup(src), frag);
  if (status !== 'ok') { console.error(status); process.exit(1); }
  const save = (name, url) => fs.writeFileSync(path.join(outDir, name), Buffer.from(url.split(',')[1], 'base64'));
  const t0 = Date.now();
  save('sheet.png', await page.evaluate(([p, t]) => sheet(p, t, 4, 400, 225), [presets, time]));
  for (const id of singles) {
    const pr = presets.find(p => p.id === id || p.name === id);
    if (pr) save(pr.id + '.png', await page.evaluate(([p, t, w, h]) => single(p, t, w, h), [pr, time, sizeArg[0], sizeArg[1]]));
  }
  console.log(`rendered in ${((Date.now() - t0) / 1000).toFixed(1)} s`);
  await browser.close();
})();
