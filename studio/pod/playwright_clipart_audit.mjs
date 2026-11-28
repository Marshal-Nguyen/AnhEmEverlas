#!/usr/bin/env node
/**
 * playwright_clipart_audit.mjs — Headless Chromium visual & quantitative audit report
 * for Anatomical Auto-Fit, Stray-Pixel Sanitization, Dual-Background Cutout QA, and Z-Order verification.
 */
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
let playwright;
for (const candidate of [
  'playwright',
  ...(process.env.NODE_PATH ? process.env.NODE_PATH.split(path.delimiter).map(p => path.join(p, 'playwright')) : []),
]) {
  try { playwright = require(candidate); break; } catch {}
}
if (!playwright) {
  console.error('Playwright not found. Install with: npm install -g playwright');
  process.exit(1);
}

const outDir = process.argv[2] || path.resolve(path.dirname(new URL(import.meta.url).pathname), '..', 'outputs', 'clipart-fit-audit');
const reportJson = JSON.parse(fs.readFileSync(path.join(outDir, 'audit_report.json'), 'utf8'));

function toDataURI(filePath) {
  if (!fs.existsSync(filePath)) return '';
  const ext = path.extname(filePath).toLowerCase() === '.png' ? 'image/png' : 'image/jpeg';
  return `data:${ext};base64,${fs.readFileSync(filePath).toString('base64')}`;
}

const whiteSheet = toDataURI(path.join(outDir, 'audit_16jobs_autofit_white.jpg'));
const blackSheet = toDataURI(path.join(outDir, 'audit_16jobs_autofit_black.jpg'));
const calSheet = toDataURI(path.join(outDir, 'calibrated_v2_all16_hats.jpg'));

const rowsHtml = reportJson.checks.map(c => `
  <tr>
    <td><strong>${c.label}</strong></td>
    <td>Skin ${String(c.skin).padStart(3, '0')}</td>
    <td>${c.hat_cranium_ratio ? `${Math.round(c.hat_scale * 100)}% (${c.hat_cranium_ratio}× cran)` : '—'}</td>
    <td class="${c.hat_fit_ok ? 'pass' : 'fail'}">${c.hat_fit_ok ? 'PASS' : 'FAIL'}</td>
    <td class="${c.stray_ok ? 'pass' : 'fail'}">${c.stray_ok ? '0 stray' : 'STRAY'}</td>
    <td class="${c.skin_ok ? 'pass' : 'fail'}">${c.skin_ok ? 'LOCKED' : 'MISMATCH'}</td>
    <td class="${c.ok ? 'pass' : 'fail'}">${c.ok ? 'PASS' : 'FAIL'}</td>
  </tr>
`).join('');

const html = `<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8" />
<style>
  * { box-sizing: border-box; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; }
  body { margin: 0; padding: 28px; background: #0d1016; color: #eef2f8; }
  .header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 20px; border-bottom: 1px solid #252b38; padding-bottom: 14px; }
  h1 { margin: 0; font-size: 22px; letter-spacing: -0.3px; }
  .badge { background: ${reportJson.failed === 0 ? '#126b3d' : '#8b1e24'}; color: #fff; padding: 6px 14px; border-radius: 999px; font-weight: 700; font-size: 13px; }
  .grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 16px; margin-bottom: 20px; }
  .card { background: #151923; border: 1px solid #262d3d; border-radius: 12px; padding: 14px; }
  .card h2 { margin: 0 0 10px 0; font-size: 14px; color: #9fb2cc; text-transform: uppercase; letter-spacing: 0.5px; }
  .card img { width: 100%; border-radius: 8px; display: block; }
  table { width: 100%; border-collapse: collapse; font-size: 12px; }
  th, td { padding: 7px 10px; border-bottom: 1px solid #232a38; text-align: left; }
  th { color: #8da0bc; font-weight: 600; background: #10141d; }
  .pass { color: #3be082; font-weight: 700; }
  .fail { color: #ff5d6c; font-weight: 700; }
</style>
</head>
<body>
  <div class="header">
    <div>
      <h1>Clipart Anatomical Auto-Fit & Adversarial Visual Audit</h1>
      <div style="color:#8da0bc;font-size:12px;margin-top:4px;">16 Gender × Job Composites · Head↔Hat Cranium Scaling · Brow Clearance · Stray-Pixel Scrubbing · Dual-Backdrop QA</div>
    </div>
    <div class="badge">${reportJson.passed} / ${reportJson.total_jobs} PASS</div>
  </div>
  <div class="grid2">
    <div class="card">
      <h2>1. Dual-Backdrop Cutout QA — Bright White (#F5F7FA)</h2>
      <img src="${whiteSheet}" />
    </div>
    <div class="card">
      <h2>2. Dual-Backdrop Cutout QA — Jet Black (#05070A)</h2>
      <img src="${blackSheet}" />
    </div>
  </div>
  <div class="grid2">
    <div class="card">
      <h2>3. 200% Zoom Head ↔ Hat Anatomical Fit (Young & Old × Man & Woman)</h2>
      <img src="${calSheet}" />
    </div>
    <div class="card">
      <h2>4. Quantitative Fit & Integrity Matrix (All 16 Jobs)</h2>
      <table>
        <thead><tr><th>Character / Job</th><th>Skin</th><th>Auto-Fit Hat</th><th>Brow/Fit</th><th>Stray Px</th><th>Skin Lock</th><th>Status</th></tr></thead>
        <tbody>${rowsHtml}</tbody>
      </table>
    </div>
  </div>
</body>
</html>`;

const browser = await playwright.chromium.launch({ headless: true });
const page = await browser.newPage({ viewport: { width: 1800, height: 1520 }, deviceScaleFactor: 1 });
await page.setContent(html, { waitUntil: 'load' });
const outPng = path.join(outDir, 'playwright_clipart_autofit_report.png');
await page.screenshot({ path: outPng, fullPage: true });
await browser.close();
console.log('Saved Playwright Audit Report:', outPng);
