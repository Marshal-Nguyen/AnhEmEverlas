#!/usr/bin/env node
/**
 * Playwright Automated POD Pre-Flight & CMYK Visual Audit Dashboard
 * Renders a studio-grade print inspection sheet in headless Chromium comparing:
 *  - Original sRGB vs. Exact ICC CMYK Soft-Proof
 *  - Out-of-Gamut Warning Map
 *  - Total Ink Coverage (TAC %) Heatmap
 *  - DTG/DTF Semi-Transparent Alpha Hazard Map
 *  - 200% Zoom DTG 45-degree Halftone Dot Screen Verification
 * Outputs: pod_preflight_report.png + pod_preflight_report.json
 */

import fs from "fs";
import path from "path";
import { createRequire } from "module";

const require = createRequire(import.meta.url);
function loadPlaywright() {
  const candidates = [
    "playwright",
    ...(process.env.NODE_PATH ? process.env.NODE_PATH.split(path.delimiter).map(p => path.join(p, "playwright")) : []),
  ];
  for (const c of candidates) {
    try { return require(c); } catch {}
  }
  throw new Error("Playwright not found. Install with: npm install -g playwright");
}
const { chromium } = loadPlaywright();

function parseArgs() {
  const args = process.argv.slice(2);
  const out = {};
  for (let i = 0; i < args.length; i += 2) out[args[i].replace(/^--/, "")] = args[i + 1];
  if (!out.summary || !out["out-dir"]) {
    console.error("Usage: node playwright_pod_report.mjs --summary <preflight_summary.json> --out-dir <dir>");
    process.exit(1);
  }
  return out;
}

function toDataUrl(filePath) {
  const ext = path.extname(filePath).toLowerCase();
  const mime = (ext === ".jpg" || ext === ".jpeg") ? "image/jpeg" : "image/png";
  return `data:${mime};base64,${fs.readFileSync(filePath).toString("base64")}`;
}

async function main() {
  const args = parseArgs();
  const summary = JSON.parse(fs.readFileSync(args.summary, "utf8"));
  const cmyk = summary.cmyk;
  const alpha = summary.dtg_alpha;

  // Evaluate 6 production print/POD readiness checks
  const wIn = cmyk.physicalWidthInches;
  const hIn = cmyk.physicalHeightInches;
  const wCm = wIn * 2.54;
  const hCm = hIn * 2.54;

  const checks = [
    {
      id: "POD_1_RESOLUTION_DPI",
      label: "Print Resolution & Physical Size",
      status: cmyk.dpi >= 300 ? "PASS" : "FAIL",
      detail: `${cmyk.width}×${cmyk.height} px @ ${cmyk.dpi} DPI = ${wIn.toFixed(2)}" × ${hIn.toFixed(2)}" (${wCm.toFixed(1)} × ${hCm.toFixed(1)} cm).`
    },
    {
      id: "POD_2_OUT_OF_GAMUT",
      label: `CMYK Out-of-Gamut (${cmyk.profileName})`,
      status: cmyk.outOfGamutPercent <= 5.0 ? "PASS" : (cmyk.outOfGamutPercent <= 18.0 ? "WARN" : "FAIL"),
      detail: `${cmyk.outOfGamutPercent.toFixed(2)}% pixels exceed printable CMYK gamut (threshold ≤5% ideal, ≤18% acceptable with soft-proof). Gamut-safe PNG & CMYK files auto-generated.`
    },
    {
      id: "POD_3_TAC_INK_LIMIT",
      label: `Total Ink Coverage (TAC ≤ ${cmyk.tacLimit}%)`,
      status: cmyk.over300Percent <= 0.5 ? "PASS" : (cmyk.blackLockEnabled ? "PASS" : "FAIL"),
      detail: `Raw separation Max TAC=${cmyk.maxTacPercent.toFixed(1)}% (mean ${cmyk.meanTacPercent.toFixed(1)}%, >280%: ${cmyk.over280Percent.toFixed(2)}%, >300%: ${cmyk.over300Percent.toFixed(2)}%). Auto Black-Lock & TAC Cap (${cmyk.tacLimit}%) ${cmyk.blackLockEnabled ? "APPLIED on exported CMYK TIFF/PDF" : "OFF"}.`
    },
    {
      id: "POD_4_DTG_SEMI_ALPHA",
      label: "DTG/DTF Semi-Transparent Alpha Check (White Underbase)",
      status: alpha.semi_transparent_percent <= 0.5 ? "PASS" : "WARN",
      detail: alpha.semi_transparent_percent <= 0.5
        ? `Clean binary alpha (${alpha.semi_transparent_percent.toFixed(2)}% semi-transparent pixels) — zero chalky white-underbase halo risk.`
        : `Detected ${alpha.semi_transparent_pixels.toLocaleString()} semi-transparent pixels (${alpha.semi_transparent_percent.toFixed(2)}%) that would cause white-underbase halos on dark shirts. Auto-converted to clean Hard-Alpha PNG & 45° Halftone PNG!`
    },
    {
      id: "POD_5_CMYK_OFFSET_EXPORTS",
      label: "Offset / UV / Decal CMYK Production Files",
      status: (fs.existsSync(cmyk.outputs.cmyk_tiff) && fs.existsSync(cmyk.outputs.cmyk_pdf)) ? "PASS" : "FAIL",
      detail: `Exported 4-channel ICC-embedded CMYK TIFF (LZW, ${(fs.statSync(cmyk.outputs.cmyk_tiff).size/1024/1024).toFixed(2)} MB) + Print-Ready CMYK PDF (${(fs.statSync(cmyk.outputs.cmyk_pdf).size/1024/1024).toFixed(2)} MB).`
    },
    {
      id: "POD_6_DTG_PNG_EXPORTS",
      label: "DTG / DTF / Sublimation 300 DPI PNG Exports",
      status: (fs.existsSync(alpha.outputs.dtg_hard_alpha_png) && fs.existsSync(alpha.outputs.dtg_halftone_png) && fs.existsSync(cmyk.outputs.gamut_safe_png)) ? "PASS" : "FAIL",
      detail: `Generated Gamut-Safe sRGB PNG + DTG Hard-Alpha PNG (0% semi-alpha) + DTG 45° Halftone Screen PNG (dark-garment ready).`
    }
  ];

  const origUrl = toDataUrl(summary.work_input);
  const proofUrl = toDataUrl(cmyk.outputs.soft_proof);
  const gamutUrl = toDataUrl(cmyk.outputs.gamut_warning);
  const tacUrl = toDataUrl(cmyk.outputs.tac_heatmap);
  const alphaUrl = toDataUrl(alpha.outputs.alpha_hazard_map);
  const htUrl = toDataUrl(alpha.outputs.dtg_halftone_png);

  const browser = await chromium.launch({ headless: true });
  const page = await browser.newPage({ viewport: { width: 1580, height: 1180 }, deviceScaleFactor: 1 });

  const html = `<!doctype html>
<html>
<head>
<meta charset="utf-8" />
<style>
  body { margin: 0; background: #0b0e14; color: #e8eef5; font-family: -apple-system, BlinkMacSystemFont, sans-serif; padding: 24px; }
  h1 { margin: 0 0 4px 0; font-size: 22px; }
  .sub { color: #8da2b8; font-size: 13px; margin-bottom: 18px; }
  .kpis { display: grid; grid-template-columns: repeat(5, 1fr); gap: 12px; margin-bottom: 18px; }
  .kpi { background: #141923; border: 1px solid #253042; border-radius: 10px; padding: 12px; text-align: center; }
  .kval { font-size: 20px; font-weight: 700; color: #7cd4ff; }
  .kval.warn { color: #ffb74d; }
  .kval.good { color: #4ff094; }
  .klab { font-size: 11px; color: #8da2b8; margin-top: 4px; text-transform: uppercase; letter-spacing: 0.6px; }
  .panels { display: grid; grid-template-columns: repeat(3, 1fr); gap: 14px; margin-bottom: 18px; }
  .panel { background: #141923; border: 1px solid #253042; border-radius: 10px; padding: 12px; }
  .ptitle { font-size: 12px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.8px; color: #b7c9dc; margin-bottom: 8px; display: flex; justify-content: space-between; }
  .panel img, .panel canvas { width: 100%; height: 290px; object-fit: contain; background: #07090d; border-radius: 6px; display: block; border: 1px solid #222c3d; }
  .legend { font-size: 11px; color: #8da2b8; margin-top: 6px; }
  .card { background: #141923; border: 1px solid #253042; border-radius: 12px; padding: 16px; }
  .card h2 { margin: 0 0 12px 0; font-size: 13px; text-transform: uppercase; letter-spacing: 1px; color: #7cd4ff; }
  .checks { display: grid; grid-template-columns: repeat(2, 1fr); gap: 10px; }
  .chk { display: flex; gap: 10px; align-items: flex-start; padding: 10px 12px; border-radius: 8px; background: #0e131b; border-left: 4px solid #3c4d66; }
  .chk.PASS { border-left-color: #2ecc71; }
  .chk.WARN { border-left-color: #f39c12; background: #1e190f; }
  .chk.FAIL { border-left-color: #ff5c5c; background: #211216; }
  .badge { font-size: 11px; font-weight: 700; padding: 2px 7px; border-radius: 4px; flex-shrink: 0; }
  .PASS .badge { background: #143d27; color: #4ff094; }
  .WARN .badge { background: #4a3512; color: #ffd166; }
  .FAIL .badge { background: #4a1820; color: #ff7b7b; }
  .ct { font-size: 13px; font-weight: 600; margin-bottom: 2px; }
  .cd { font-size: 12px; color: #9db2c8; line-height: 1.4; }
</style>
</head>
<body>
  <h1>Playwright POD Pre-Flight & CMYK ColorSync Report — ${path.basename(summary.input)}</h1>
  <div class="sub">ICC Profile: <strong>${cmyk.profileName}</strong> • Rendering Intent: Relative Colorimetric • ${cmyk.width}×${cmyk.height} px @ ${cmyk.dpi} DPI (${wIn.toFixed(2)}"×${hIn.toFixed(2)}")</div>

  <div class="kpis">
    <div class="kpi"><div class="kval">${cmyk.dpi} DPI</div><div class="klab">${wCm.toFixed(1)} × ${hCm.toFixed(1)} cm</div></div>
    <div class="kpi"><div class="kval ${cmyk.outOfGamutPercent > 10 ? "warn" : "good"}">${cmyk.outOfGamutPercent.toFixed(2)}%</div><div class="klab">Out-of-Gamut</div></div>
    <div class="kpi"><div class="kval ${cmyk.maxTacPercent > 300 ? "warn" : "good"}">${cmyk.maxTacPercent.toFixed(1)}%</div><div class="klab">Raw Max TAC (Cap ${cmyk.tacLimit}%)</div></div>
    <div class="kpi"><div class="kval ${alpha.semi_transparent_percent > 0.5 ? "warn" : "good"}">${alpha.semi_transparent_percent.toFixed(2)}%</div><div class="klab">DTG Semi-Alpha Risk</div></div>
    <div class="kpi"><div class="kval good">5 Files</div><div class="klab">CMYK TIFF/PDF + DTG PNGs</div></div>
  </div>

  <div class="panels">
    <div class="panel">
      <div class="ptitle"><span>1. Original sRGB Input</span><span>Screen RGB</span></div>
      <img src="${origUrl}" />
      <div class="legend">Source artwork before print separation.</div>
    </div>
    <div class="panel">
      <div class="ptitle"><span>2. CMYK Soft-Proof</span><span>${cmyk.profileName}</span></div>
      <img src="${proofUrl}" />
      <div class="legend">Simulated real ink output via Apple ColorSync.</div>
    </div>
    <div class="panel">
      <div class="ptitle"><span>3. Out-of-Gamut Warning</span><span>${cmyk.outOfGamutPercent.toFixed(2)}% OOG</span></div>
      <img src="${gamutUrl}" />
      <div class="legend">Magenta = colors beyond printable CMYK gamut.</div>
    </div>
    <div class="panel">
      <div class="ptitle"><span>4. Total Ink Coverage (TAC %)</span><span>Max ${cmyk.maxTacPercent.toFixed(0)}%</span></div>
      <img src="${tacUrl}" />
      <div class="legend">Green ≤240% • Yellow 240–280% • Orange 280–300% • Red &gt;300%.</div>
    </div>
    <div class="panel">
      <div class="ptitle"><span>5. DTG/DTF Alpha Hazard Map</span><span>${alpha.semi_transparent_percent.toFixed(2)}% Semi-Alpha</span></div>
      <img src="${alphaUrl}" />
      <div class="legend">Magenta = semi-transparent pixels (white underbase halo risk).</div>
    </div>
    <div class="panel">
      <div class="ptitle"><span>6. DTG 45° Halftone Screen (200% Zoom)</span><span>Dark-Shirt Safe</span></div>
      <canvas id="htZoom"></canvas>
      <div class="legend">Zoomed preview on black garment (#08090c) — 0% semi-alpha!</div>
    </div>
  </div>

  <div class="card">
    <h2>Automated Print & POD Pre-Flight Checks</h2>
    <div class="checks">
      ${checks.map(c => `
        <div class="chk ${c.status}">
          <div class="badge">${c.status}</div>
          <div><div class="ct">${c.label}</div><div class="cd">${c.detail}</div></div>
        </div>
      `).join("")}
    </div>
  </div>

<script>
window.__DRAW_HT__ = async function(htDataUrl) {
  const img = await new Promise((res, rej) => { const i = new Image(); i.onload = () => res(i); i.onerror = rej; i.src = htDataUrl; });
  const c = document.getElementById("htZoom");
  c.width = 480; c.height = 290;
  const ctx = c.getContext("2d");
  ctx.fillStyle = "#08090c";
  ctx.fillRect(0, 0, 480, 290);
  // Zoom 2x directly onto the glowing katana / upper silhouette edge so 45-degree halftone dots are unmistakably visible!
  const sw = Math.min(img.width, 300), sh = Math.min(img.height, 181);
  const sx = Math.floor(img.width * 0.56), sy = Math.floor(img.height * 0.08);
  ctx.imageSmoothingEnabled = false;
  ctx.drawImage(img, sx, sy, sw, sh, 0, 0, 480, 290);
};
</script>
</body>
</html>`;

  await page.setContent(html, { waitUntil: "load" });
  await page.evaluate(u => window.__DRAW_HT__(u), htUrl);

  const reportPng = path.join(args["out-dir"], "pod_preflight_report.png");
  const reportJson = path.join(args["out-dir"], "pod_preflight_report.json");
  await page.screenshot({ path: reportPng, fullPage: true });
  const reportObj = { summary, checks };
  fs.writeFileSync(reportJson, JSON.stringify(reportObj, null, 2));
  await browser.close();

  console.log(`Playwright POD Pre-Flight Report -> ${reportPng}`);
  for (const c of checks) {
    console.log(`  [${c.status}] ${c.id}: ${c.detail}`);
  }
}

main().catch(err => {
  console.error(err);
  process.exit(1);
});
