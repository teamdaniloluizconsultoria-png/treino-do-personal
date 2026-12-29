/* Prints das páginas de divulgação (telas da demonstração, dados fictícios):
     para-personais/img/  → Personal e aluno, com um logo inventado
     consultoria/img/app-*.jpg → aluno com o logo do Danilo
     para-personais/img/compartilhar.jpg → imagem que aparece ao mandar o link
   Uso: servidor local na pasta acima do repositório (python3 -m http.server 8765) e node ferramentas/prints_para_personais.js */
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const fs = require('fs'), path = require('path');
const BASE = 'http://localhost:8765/treino-do-personal/', RAIZ = path.join(__dirname, '..');
const PP = path.join(RAIZ, 'para-personais', 'img'), CO = path.join(RAIZ, 'consultoria', 'img');
const esp = ms => new Promise(r => setTimeout(r, ms));
/* logo de um Personal que não existe, só para mostrar como fica */
const LOGO_INVENTADO = async () => {
  await document.fonts.load('600 90px Num'); const c = document.createElement('canvas'); c.width = 700; c.height = 200; const x = c.getContext('2d');
  x.fillStyle = '#38BDF8'; [[8, 62, 18, 76], [32, 36, 26, 128], [64, 90, 44, 20], [114, 36, 26, 128], [146, 62, 18, 76]].forEach(r => { x.beginPath(); x.roundRect(r[0], r[1], r[2], r[3], 7); x.fill(); });
  x.transform(1, 0, -.14, 1, 24, 0); x.fillStyle = '#fff'; x.font = '600 96px Num'; x.fillText('LÉO MARTINS', 186, 118); x.fillStyle = '#38BDF8'; x.font = '600 38px Num'; x.fillText('PERSONAL TRAINER', 190, 166);
  return c.toDataURL('image/png');
};
(async () => {
  const b = await chromium.launch({ args: ['--lang=pt-BR'] });
  const nova = async (quem, marca) => {
    const c = await b.newContext({ viewport: { width: 390, height: 780 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true, locale: 'pt-BR', serviceWorkers: 'block' });
    const p = await c.newPage(); p.on('pageerror', e => { console.log('ERRO', e.message); process.exitCode = 1; });
    await p.addInitScript(() => { window.__naoAdmin = true; });
    await p.goto(BASE + '?demo=1'); await p.evaluate(() => localStorage.clear()); await p.reload(); await esp(1000);
    if (marca) { const l = marca === 'inventado' ? await p.evaluate(LOGO_INVENTADO) : marca.logo; await p.evaluate(([l, n]) => { const B = Mock.base(); B.personal.logo = l; if (n) B.personal.nome = n; Mock.salvar(); }, [l, marca.nome]); }
    await p.click('[data-act=' + quem + ']'); await esp(1400); await p.addStyleTag({ content: '#hdr-sub-wrap{display:none!important}#toast{display:none!important}' }); await p.evaluate(() => scrollTo(0, 0)); await esp(300); return p;
  };
  const foto = async (p, pasta, n, larg) => { const f = path.join(pasta, n + '.png'); await p.screenshot({ path: f });
    execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-i', f, '-vf', 'scale=' + (larg || 540) + ':-1', '-q:v', '4', f.replace('.png', '.jpg')]); fs.unlinkSync(f); };
  const personal = async () => {
    const p = await nova('demoPersonal');
    await foto(p, PP, 'inicio');
    await p.evaluate(() => { const a = D.alunos.find(x => x.nome.startsWith('Juliana')); U.tab = 'alunos'; U.aluno = a.id; render(); }); await esp(500);
    await p.evaluate(() => document.querySelector('[data-act=montarTreino]').click()); await esp(700);
    await p.evaluate(() => document.querySelector('#sheet form button[type=submit]').click()); await esp(1200);
    await foto(p, PP, 'montar');
    await p.evaluate(() => { fecharSheet(); const a = D.alunos.find(x => x.nome.startsWith('Mariana')); U.aluno = a.id; U.sub = 'avaliacao'; render(); }); await esp(600);
    await p.evaluate(() => { const e = document.querySelector('.chips'); e && e.scrollIntoView(); scrollBy(0, -70); }); await esp(400);
    await foto(p, PP, 'avaliacao');
    await p.evaluate(() => { U.tab = 'financeiro'; U.aluno = null; render(); scrollTo(0, 0); }); await esp(600);
    await foto(p, PP, 'financeiro');
  };
  /* aluno: capa, série (a 2ª, com a 1ª feita), resultado e evolução */
  const aluno = async (marca, pasta, nomes, larg) => {
    const p = await nova('demoAluno', marca);
    await foto(p, pasta, nomes.capa, larg);
    await p.click('[data-act=iniciar]'); await esp(1400);
    await p.click('#foco .pe .cheio'); await esp(300); await p.click('[data-act=descPular]'); await p.mouse.move(2, 2); await esp(900);
    await foto(p, pasta, nomes.serie, larg);
    await p.evaluate(() => { const s = abertaDe(SES.aluno_id); s.inicio = new Date(Date.now() - 47 * 6e4).toISOString();
      itensDe(s.treino_id).forEach((it, k) => { const u = ultimaVez(SES.aluno_id, it.exercicio_id, s.id), c = cargaPadrao(it, 1, [], u); for (let n = 1; n <= it.series; n++) if (!seriesDe(s.id).some(x => x.item_id === it.id && x.serie === n)) Fila.add({ tipo: 'serie', sessao: s.id, item: it.id, n, carga: c && k === 3 ? c + 5 : c, reps: parseInt(String(it.reps).split('-').pop(), 10) || null, feito: true }); });
      render(); sheetFinalizar(s.id); });
    await esp(400); await p.click('[data-act=esforco][data-v="4"]'); await p.click('[data-act=confirmarFim]'); await esp(2600);
    if (nomes.resultado) await foto(p, pasta, nomes.resultado, larg);
    await p.click('[data-act=fecharConcluido]'); await esp(500);
    await p.evaluate(() => { irAba('evolucao'); U.evoEx = D.exercicios.find(e => e.nome === 'Supino reto com barra').id; render(); }); await esp(900);
    await foto(p, pasta, nomes.evolucao, larg);
  };
  const qual = process.argv[2];
  await Promise.all([
    !qual || qual === 'pp' ? personal() : 0,
    !qual || qual === 'pp' ? aluno('inventado', PP, { capa: 'capa', serie: 'treino', resultado: 'resultado', evolucao: 'evolucao' }) : 0,
    !qual || qual === 'co' ? aluno({ logo: 'logos/danilo-luiz.png', nome: 'Danilo Luiz' }, CO, { capa: 'app-treino', serie: 'app-execucao', evolucao: 'app-evolucao' }, 520) : 0
  ]);
  /* imagem de compartilhamento (1200 × 630) */
  if (!qual || qual === 'pp') {
    const p = await (await b.newContext({ viewport: { width: 1200, height: 630 } })).newPage(), img = f => 'data:image/' + (f.endsWith('png') ? 'png' : 'jpeg') + ';base64,' + fs.readFileSync(f).toString('base64');
    await p.setContent('<body style="margin:0;width:1200px;height:630px;overflow:hidden;position:relative;background:radial-gradient(700px 420px at 12% -8%,#14532D,transparent),#0B0D11;color:#fff;font-family:Inter,-apple-system,system-ui,sans-serif">' +
      '<div style="position:absolute;left:64px;top:174px;width:590px"><div style="display:flex;align-items:center;gap:15px;font:700 30px Inter,system-ui"><img src="' + img(path.join(RAIZ, 'icon-192.png')) + '" style="width:64px;height:64px;border-radius:15px">Treino do Dia</div>' +
      '<div style="font:800 56px/1.06 Inter,system-ui;letter-spacing:-.02em;margin-top:26px">O app de treino dos seus alunos, com o seu logo</div><div style="font:400 26px/1.25 Inter,system-ui;color:#C9CDD4;margin-top:18px">Treino montado em minutos, série por série no celular. Teste grátis.</div></div>' +
      '<div style="position:absolute;left:662px;top:108px;width:250px;height:504px;border:6px solid #1E2430;border-radius:32px;overflow:hidden"><img src="' + img(path.join(PP, 'capa.jpg')) + '" style="width:250px"></div>' +
      '<div style="position:absolute;left:932px;top:150px;width:250px;height:504px;border:6px solid #1E2430;border-radius:32px;overflow:hidden"><img src="' + img(path.join(PP, 'treino.jpg')) + '" style="width:250px"></div></body>');
    await esp(500); const f = path.join(PP, 'compartilhar.png'); await p.screenshot({ path: f });
    execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-i', f, '-q:v', '4', f.replace('.png', '.jpg')]); fs.unlinkSync(f);
  }
  await b.close(); console.log('ok');
})().catch(e => { console.log('FALHA', e.message); process.exit(1); });
