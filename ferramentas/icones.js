/* Gera os ícones PNG do app a partir do favicon.svg (rodar: node ferramentas/icones.js) */
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
(async () => {
  const raiz = path.join(__dirname, '..');
  const svg = fs.readFileSync(path.join(raiz, 'favicon.svg'), 'utf8');
  const b = await chromium.launch();
  const p = await b.newPage();
  async function gera(nome, tam, mascara) {
    /* ícone cheio (sem cantos transparentes): fundo claro + logo; versão maskable com margem de segurança */
    const esc = mascara ? 0.72 : 1;
    await p.setViewportSize({ width: tam, height: tam });
    await p.setContent(`<html><body style="margin:0;background:#F2F2F7;display:flex;align-items:center;justify-content:center;width:${tam}px;height:${tam}px">
      <div style="width:${tam * esc}px;height:${tam * esc}px">${svg.replace('<svg ', '<svg width="100%" height="100%" ')}</div></body></html>`);
    await p.screenshot({ path: path.join(raiz, nome) });
  }
  await gera('icon-192.png', 192);
  await gera('icon-512.png', 512);
  await gera('icon-maskable-512.png', 512, true);
  await gera('apple-touch-icon.png', 180);
  await b.close();
})();
