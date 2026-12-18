/* Prints da página para-personais/ (telas da demonstração, dados fictícios).
   Uso: servidor local na pasta acima do repositório (python3 -m http.server 8765) e node ferramentas/prints_para_personais.js */
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const path = require('path');
const BASE = 'http://localhost:8765/treino-do-personal/', DIR = path.join(__dirname, '..', 'para-personais', 'img');
const esp = ms => new Promise(r => setTimeout(r, ms));
(async () => {
  const b = await chromium.launch();
  const nova = async quem => {
    const c = await b.newContext({ viewport: { width: 390, height: 780 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true });
    const p = await c.newPage();
    await p.addInitScript(() => { window.__naoAdmin = true; });
    await p.goto(BASE + '?demo=1'); await p.evaluate(() => localStorage.clear()); await p.reload(); await esp(1400);
    await p.click('[data-act=' + quem + ']'); await esp(1400); await p.addStyleTag({ content: '#hdr-sub-wrap{display:none!important}' }); await p.evaluate(() => scrollTo(0, 0)); await esp(300); return p;
  };
  const foto = async (p, n) => { const f = path.join(DIR, n + '.png'); await p.screenshot({ path: f });
    execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-i', f, '-vf', 'scale=540:-1', '-q:v', '5', f.replace('.png', '.jpg')]); require('fs').unlinkSync(f); };
  let p = await nova('demoPersonal');
  await foto(p, 'inicio');
  await p.evaluate(() => { const a = D.alunos.find(x => x.nome.startsWith('Juliana')); U.tab = 'alunos'; U.aluno = a.id; render(); }); await esp(500);
  await p.evaluate(() => document.querySelector('[data-act=montarTreino]').click()); await esp(700);
  await p.evaluate(() => document.querySelector('#sheet form button[type=submit]').click()); await esp(1200);
  await foto(p, 'montar');
  await p.evaluate(() => { fecharSheet(); const a = D.alunos.find(x => x.nome.startsWith('Mariana')); U.aluno = a.id; U.sub = 'avaliacao'; render(); }); await esp(600);
  await p.evaluate(() => { const e = document.querySelector('.chips'); e && e.scrollIntoView(); scrollBy(0, -70); }); await esp(400);
  await foto(p, 'avaliacao');
  await p.evaluate(() => { U.tab = 'financeiro'; U.aluno = null; render(); scrollTo(0, 0); }); await esp(600);
  await foto(p, 'financeiro');
  p = await nova('demoAluno');
  await p.evaluate(() => document.querySelector('[data-act=iniciar]') && document.querySelector('[data-act=iniciar]').click()); await esp(900);
  await p.evaluate(() => { const s = document.querySelector('[data-act=serie]'); s && s.click(); }); await esp(3200);
  await foto(p, 'treino');
  await p.evaluate(() => { const d = document.querySelector('[data-act=descPular]'); d && d.click(); irAba('evolucao'); }); await esp(800);
  await foto(p, 'evolucao');
  await b.close(); console.log('ok');
})();
