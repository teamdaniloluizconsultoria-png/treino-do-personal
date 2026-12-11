/* Gera favicon.svg e os ícones PNG a partir do mesmo desenho do logo do index.html (rodar: node ferramentas/icones.js) */
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
(async () => {
  const raiz = path.join(__dirname, '..');
  const html = fs.readFileSync(path.join(raiz, 'index.html'), 'utf8');
  const ini = html.indexOf('function logoSvg('), fim = html.indexOf('\n}\n', ini) + 2;
  const logoSvg = new Function(html.slice(ini, fim) + '\nreturn logoSvg;')();
  fs.writeFileSync(path.join(raiz, 'favicon.svg'), logoSvg('f', false).replace(' class="pulse-clock-hand"', '') + '\n');
  const b = await chromium.launch();
  const p = await b.newPage();
  async function gera(nome, tam, margem) {
    /* ícone cheio (sem canto transparente); a versão "maskable" tem margem de segurança */
    const svg = logoSvg('i', true).replace(' class="pulse-clock-hand"', '').replace('<svg ', '<svg width="100%" height="100%" ');
    const lado = Math.round(tam * (margem ? 0.8 : 1));
    await p.setViewportSize({ width: tam, height: tam });
    await p.setContent(`<html><body style="margin:0;background:#EFEFF3;display:flex;align-items:center;justify-content:center;width:${tam}px;height:${tam}px"><div style="width:${lado}px;height:${lado}px">${svg}</div></body></html>`);
    await p.screenshot({ path: path.join(raiz, nome) });
  }
  await gera('icon-192.png', 192);
  await gera('icon-512.png', 512);
  await gera('icon-maskable-512.png', 512, true);
  await gera('apple-touch-icon.png', 180);
  await b.close();
})();
