/* Treino do Dia — grava as telas dos tutoriais em vídeo (dados fictícios da demonstração).
   Uso: servidor local na pasta acima do repositório (python3 -m http.server 8765) e
        node ferramentas/videos/gravar.js [id]   → ferramentas/videos/saida/<id>/NN.png + roteiro.json
   Depois: python3 ferramentas/videos/montar.py (voz + vídeo). Veja LEIA-ME.md. */
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const BASE = process.env.BASE || 'http://localhost:8765/treino-do-personal/';
const SAIDA = path.join(__dirname, 'saida');
const esperar = ms => new Promise(r => setTimeout(r, ms));
const TELAS = require('./telas_celular.js')(BASE + 'icon-192.png');

/* ---------- ajudantes usados nos roteiros ---------- */
async function entrar(p, quem) {
  await p.goto(BASE + '?demo=1'); await p.evaluate(() => localStorage.clear());
  await p.addInitScript(() => { window.__naoAdmin = true; window.open = () => {}; });
  await p.goto(BASE + '?demo=1'); await esperar(1500);
  if (quem) { await p.click('[data-act=' + (quem === 'aluno' ? 'demoAluno' : 'demoPersonal') + ']'); await esperar(1300); }
}
const clicar = async (p, sel) => { await p.locator(sel).first().click(); await esperar(700); };
const js = (p, f, a) => p.evaluate(f, a);
const rolarSheet = (p, y) => p.evaluate(y => { const s = document.querySelector('.sheet-panel'); if (s) s.scrollTop = y; }, y);
const rolarAte = (p, sel) => p.evaluate(sel => {
  const e = sel.startsWith('text=') ? [...document.querySelectorAll('body *')].find(x => x.children.length === 0 && x.textContent.includes(sel.slice(5)) && x.offsetParent) : document.querySelector(sel);
  if (e) e.scrollIntoView({ block: 'start' }); if (e && sel.startsWith('text=')) scrollBy(0, -80);
}, sel);

/* roteiros: cada passo = { f: fala (vira voz e legenda), a: ação antes da foto, alvo: o que destacar, cima: legenda no alto (1) ou a tantos px do alto } */
const R = {};
R['personal-01-cadastrar-aluno'] = { titulo: 'Cadastrar aluno e enviar o convite', quem: 'personal', passos: [
  { f: 'Vamos cadastrar um aluno novo. Na tela Alunos, toque em Novo aluno.', a: async p => { await clicar(p, '[data-act=aba][data-tab=alunos]'); }, alvo: '[data-act=novoAluno]' },
  { f: 'Escreva o nome e o objetivo. A anotação privada só você vê.', a: async p => { await clicar(p, '[data-act=novoAluno]'); await p.fill('#fa-nome', 'Lucas Martins'); await p.fill('#fa-obj', 'Hipertrofia'); } },
  { f: 'Toque em Salvar. Em seguida o app abre a ficha de treino, que vamos ver no próximo vídeo. Por enquanto, feche.', a: async p => {}, alvo: '#sheet form button[type=submit]' },
  { f: 'Na ficha do aluno, toque na setinha para ver os dados. Ali está o código de seis números do primeiro acesso.', a: async p => { await clicar(p, '#sheet form button[type=submit]'); await esperar(600); await js(p, () => { fecharSheet(); U.fichaAberta = true; render(); }); await esperar(500); await rolarAte(p, '.codigo'); }, alvo: '.codigo' },
  { f: 'Toque em Enviar no WhatsApp. A mensagem já vai pronta, com o link que leva o código junto e um vídeo explicando como entrar.', a: async p => {}, alvo: '[data-act=conviteZap]' },
  { f: 'Depois de enviar, o app mostra a data do convite. Quando o aluno criar a conta, aparece o e-mail dele aqui.', a: async p => { await clicar(p, '[data-act=conviteZap]'); await rolarAte(p, '.codigo'); }, alvo: 'text=Convite enviado em' },
]};
R['personal-02-montar-treino'] = { titulo: 'Montar o treino', quem: 'personal', passos: [
  { f: 'Para montar o treino, abra o aluno e, na aba Treinos, toque em Preencher ficha, no cartão Montar treino automático.', a: async p => { await js(p, () => { const a = D.alunos.find(x => x.nome.startsWith('Juliana')); U.tab = 'alunos'; U.aluno = a.id; U.sub = 'treinos'; render(); }); await esperar(500); await rolarAte(p, '[data-act=montarTreino]'); }, alvo: '[data-act=montarTreino]' },
  { f: 'Preencha a ficha: objetivo, nível, quantos dias por semana e o tempo de cada treino.', a: async p => { await clicar(p, '[data-act=montarTreino]'); } },
  { f: 'Depois o local, as lesões ou dores e a prioridade. Em casa, marque os equipamentos que o aluno tem.', a: async p => { await rolarSheet(p, 520); } },
  { f: 'Toque em Salvar e montar o treino.', a: async p => { await rolarSheet(p, 99999); }, alvo: '#sheet form button[type=submit]' },
  { f: 'O app monta a divisão com os exercícios, as séries, as repetições e os dias da semana.', a: async p => { await clicar(p, '#sheet form button[type=submit]'); await esperar(900); } },
  { f: 'Antes de criar, dá para editar tudo: trocar, mudar as séries, tirar ou adicionar exercícios.', a: async p => { await rolarSheet(p, 160); }, alvo: '[data-act=gerTrocar]' },
  { f: 'Gostou? Toque em Criar estes treinos. Pronto: o aluno já vê o treino no celular dele.', a: async p => { await rolarSheet(p, 99999); }, alvo: '#sheet form[data-sub=criarGerado] button[type=submit]' },
]};
R['personal-03-editar-treino'] = { titulo: 'Editar e trocar exercícios', quem: 'personal', passos: [
  { f: 'Para mudar um treino, abra o aluno e toque em Editar treino.', a: async p => { await js(p, () => { const a = D.alunos.find(x => x.nome.startsWith('Mariana')); U.tab = 'alunos'; U.aluno = a.id; U.sub = 'treinos'; render(); }); await esperar(500); await rolarAte(p, '[data-act=editarTreino]'); }, alvo: '[data-act=editarTreino]' },
  { f: 'Aqui estão os exercícios do treino. O lápis muda séries, repetições, carga, descanso, método e observação.', a: async p => { await clicar(p, '[data-act=editarTreino]'); await rolarAte(p, '[data-act=editarItem]'); }, alvo: '[data-act=editarItem]' },
  { f: 'Por exemplo: quatro séries de oito a dez repetições, com noventa segundos de descanso. Depois, toque em Salvar.', a: async p => { await clicar(p, '[data-act=editarItem]'); } },
  { f: 'Para trocar um exercício na troca mensal, toque em Trocar exercício.', a: async p => { await js(p, () => fecharSheet()); await esperar(400); await rolarAte(p, '[data-act=trocarItem]'); }, alvo: '[data-act=trocarItem]' },
  { f: 'A lista já vem filtrada pelo mesmo grupo muscular. Escolha o novo: as séries e o descanso continuam, só confira a carga.', a: async p => { await clicar(p, '[data-act=trocarItem]'); } },
  { f: 'No fim da lista, Adicionar exercício coloca mais um. O aluno recebe o aviso de que o treino foi atualizado.', a: async p => { await js(p, () => fecharSheet()); await esperar(400); await rolarAte(p, '[data-act=pickExercicio]'); }, alvo: '[data-act=pickExercicio]' },
]};
R['personal-04-acompanhar'] = { titulo: 'Acompanhar os alunos', quem: 'personal', passos: [
  { f: 'No Início você vê quem treinou na semana, quem está treinando agora e os números do dia.', a: async p => { await js(p, () => scrollTo(0, 0)); } },
  { f: 'Os quadros mostram recados novos, alunos que precisam de atenção, mensalidades atrasadas e dores relatadas.', a: async p => { await rolarAte(p, '.ini-q, .quadros, [data-act=irPara]'); }, alvo: '[data-act=irPara]' },
  { f: 'Em Precisa de atenção aparecem os alunos sumidos, com treino vencendo ou sem treino.', a: async p => { await rolarAte(p, 'text=Precisa de atenção'); } },
  { f: 'Dentro do aluno, a aba Histórico mostra cada treino feito, com as séries, a carga, o esforço e o recado.', a: async p => { await js(p, () => { const a = D.alunos.find(x => x.nome.startsWith('Mariana')); U.tab = 'alunos'; U.aluno = a.id; U.sub = 'historico'; render(); scrollTo(0, 0); }); await esperar(500); await rolarAte(p, '.abas-a'); } },
  { f: 'A aba Evolução mostra a carga de cada exercício, do começo até agora.', a: async p => { await js(p, () => { U.sub = 'evolucao'; render(); }); await esperar(500); await rolarAte(p, '.abas-a'); } },
  { f: 'E em Recados você conversa com o aluno. Cada recado chega como aviso no celular.', a: async p => { await js(p, () => { U.sub = 'recados'; render(); scrollTo(0, document.body.scrollHeight); }); await esperar(500); } },
]};
R['personal-05-avaliacao'] = { titulo: 'Avaliação e anamnese', quem: 'personal', passos: [
  { f: 'Na ficha do aluno, a aba Avaliação guarda o peso, as medidas, a gordura e as fotos.', a: async p => { await js(p, () => { const a = D.alunos.find(x => x.nome.startsWith('Mariana')); U.tab = 'alunos'; U.aluno = a.id; U.sub = 'avaliacao'; render(); }); await esperar(500); await rolarAte(p, '.abas-a'); }, alvo: '[data-act=novaAvaliacao]' },
  { f: 'Toque em Nova avaliação e preencha. A gordura pode ser calculada pelas dobras, no protocolo de Pollock.', a: async p => { await clicar(p, '[data-act=novaAvaliacao]'); } },
  { f: 'Os gráficos mostram o peso e a gordura ao longo do tempo, e a diferença desde a primeira avaliação.', a: async p => { await js(p, () => fecharSheet()); await esperar(400); await rolarAte(p, 'svg.graf'); } },
  { f: 'Na aba Anamnese ficam as respostas de saúde. Se o aluno ainda não respondeu, peça pelo recado.', a: async p => { await js(p, () => { U.sub = 'anamnese'; render(); }); await esperar(500); await rolarAte(p, '.abas-a'); } },
]};
R['personal-06-financeiro'] = { titulo: 'Financeiro', quem: 'personal', passos: [
  { f: 'Na aba Financeiro você vê o mês: quanto recebeu, quanto falta receber e o que está atrasado.', a: async p => { await clicar(p, '[data-act=aba][data-tab=financeiro]'); } },
  { f: 'Quando o aluno pagar, toque em Pago e confirme o valor, a data e a forma de pagamento.', a: async p => { await rolarAte(p, '[data-act=pagar]'); }, alvo: '[data-act=pagar]' },
  { f: 'Atrasou? Cobrar no WhatsApp já abre a mensagem pronta para o aluno.', a: async p => { await rolarAte(p, '[data-act=cobrar]'); }, alvo: '[data-act=cobrar]' },
  { f: 'Toque no aluno para configurar a mensalidade: o valor, o dia do vencimento e o WhatsApp.', a: async p => { await rolarAte(p, '[data-act=cobranca]'); }, alvo: '[data-act=cobranca]' },
]};
R['app-01-instalar-e-avisos'] = { titulo: 'Instalar o app e ativar os avisos', quem: 'aluno', papel: 'app', passos: [
  { f: 'Instale o Treino do Dia na tela de início: ele abre como um aplicativo, em tela cheia, e você recebe os avisos.', tela: 'iosHome', alvo: '#icone' },
  { f: 'No iPhone, abra o link no Safari e toque no botão Compartilhar, o quadradinho com a seta, na barra de baixo.', tela: 'iosSafari', alvo: '#compartilhar' },
  { f: 'Role a lista e toque em Adicionar à Tela de Início.', tela: 'iosCompartilhar', alvo: '#addTela' },
  { f: 'Toque em Adicionar, no canto de cima. Pronto: o ícone aparece na tela de início.', tela: 'iosAdicionar', alvo: '#btnAdd' },
  { f: 'No Android, abra o link no Chrome e toque nos três pontinhos, no canto de cima.', tela: 'androidChrome', alvo: '#tresPontos' },
  { f: 'Toque em Instalar app. Em alguns celulares aparece Adicionar à tela inicial.', tela: 'androidMenu', alvo: '#instalar' },
  { f: 'Confirme em Instalar.', tela: 'androidInstalar', alvo: '#btnInstalar' },
  { f: 'Agora, sempre abra o app pelo ícone da tela de início. É por ele que os avisos funcionam.', tela: 'androidHome', alvo: '#icone' },
  { f: 'Para ligar os avisos, abra o app pelo ícone e toque em Menu, no canto de cima.', a: async p => {}, alvo: '#hdr-menu' },
  { f: 'Em Avisos no celular, toque em Ativar.', a: async p => { await clicar(p, '#hdr-menu'); await p.evaluate(() => { const b = document.querySelector('#drawer [data-act=ativarPush]'); if (b) b.scrollIntoView({ block: 'center' }); }); }, alvo: '#drawer [data-act=ativarPush]' },
  { f: 'O celular pergunta se pode enviar notificações. Toque em Permitir.', tela: 'permitir', alvo: '#btnPermitir' },
  { f: 'Pronto! Toque em Enviar teste para conferir se o aviso chega. No iPhone, os avisos só funcionam com o app aberto pelo ícone da tela de início.', a: async p => { await p.evaluate(() => { try { localStorage.setItem('treino_personal_push_v1', '1'); Object.defineProperty(Notification, 'permission', { get: () => 'granted' }); } catch (e) {} renderMenu(); const b = document.querySelector('#drawer [data-act=testarPush]'); if (b) b.scrollIntoView({ block: 'center' }); }); }, alvo: '#drawer [data-act=testarPush]' },
]};
R['aluno-01-primeiro-acesso'] = { titulo: 'Primeiro acesso', quem: null, passos: [
  { f: 'Seu Personal mandou um convite pelo WhatsApp. Toque no link: o seu código já vai junto.', a: async p => { await p.goto(BASE + '?demo=1&codigo=345678'); await esperar(1800); } },
  { f: 'Digite o seu e-mail e crie uma senha, com letras e números. Marque que aceita os termos e toque em Criar minha conta.', a: async p => { await p.fill('#c-email', 'juliana@exemplo.com'); await p.fill('#c-senha', 'treino2026'); await p.fill('#c-senha2', 'treino2026'); await p.check('#c-termos'); }, alvo: 'form[data-sub=cadastro] button[type=submit]' },
  { f: 'Vai chegar um e-mail. Abra e toque em Confirmar e-mail. Se não achar, olhe no spam.', a: async p => { await clicar(p, 'form[data-sub=cadastro] button[type=submit]'); } },
  { f: 'Pronto! Você já entra no app e vê o treino de hoje.', a: async p => { await clicar(p, '[data-act=linkDemo]'); await esperar(800); await js(p, () => { const s = abertaDe(SES.aluno_id); D.sessoes = D.sessoes.filter(x => x !== s); render(); scrollTo(0, 0); }); await esperar(300); }, cima: 1 },
  { f: 'Nas próximas vezes, é só entrar com o seu e-mail e a senha. Esqueceu a senha? Toque em Esqueci a senha.', a: async p => { await js(p, () => { SES = null; D = null; U.tela = 'entrar'; render(); }); await esperar(400); } },
  { f: 'Dica: adicione o app à Tela de Início do celular. No iPhone, pelo botão Compartilhar do Safari. No Android, pelos três pontinhos do Chrome.', a: async p => {} },
]};
R['aluno-02-fazer-treino'] = { titulo: 'Fazer o treino', quem: 'aluno', passos: [
  { f: 'Na aba Treino aparece o treino de hoje. Role a tela para ver o recado do seu Personal e os exercícios.', a: async p => {}, cima: 1 },
  { f: 'Toque em Começar treino.', a: async p => {}, alvo: '[data-act=iniciar]' },
  { f: 'Aparece um exercício por vez. Em Como fazer, você lê a dica de execução.', a: async p => { await clicar(p, '[data-act=iniciar]'); await esperar(900); }, alvo: '[data-act=focoDica]' },
  { f: 'Confira o peso e as repetições. Para mudar, use o mais e o menos, ou toque no número e digite.', a: async p => {}, alvo: '#foco .numeros' },
  { f: 'O desenho mostra as anilhas de cada lado da barra. O peso da barra não entra na conta.', a: async p => {}, alvo: '#foco .peso' },
  { f: 'Terminou a série? Toque em Concluir série.', a: async p => {}, alvo: '#foco .pe .cheio' },
  { f: 'O descanso começa sozinho e a tela vai enchendo de verde. Dá para somar quinze segundos ou pular.', a: async p => { await clicar(p, '#foco .pe .cheio'); await js(p, () => { desc.fim -= 34000; tickDescanso(); }); await esperar(300); } },
  { f: 'Aparelho ocupado? Toque no relógio, lá em cima, e escolha outro exercício da lista.', a: async p => { await clicar(p, '[data-act=descPular]'); }, alvo: '#foco .tempo' },
  { f: 'Quando acabar a última série, conte como foi o esforço, se sentiu alguma dor, e mande um recado, se quiser.', a: async p => { await js(p, async () => { const s = abertaDe(SES.aluno_id); itensDe(s.treino_id).forEach(it => { const c = cargaPadrao(it, 1, [], ultimaVez(SES.aluno_id, it.exercicio_id, s.id)); for (let n = 1; n <= it.series; n++) if (!seriesDe(s.id).some(x => x.item_id === it.id && x.serie === n)) Fila.add({ tipo: 'serie', sessao: s.id, item: it.id, n, carga: c, reps: parseInt(String(it.reps).split('-').pop(), 10) || null, feito: true }); }); s.inicio = new Date(Date.now() - 47 * 6e4).toISOString(); render(); sheetFinalizar(s.id); }); await esperar(500); await clicar(p, '[data-act=esforco][data-v="4"]'); }, cima: 10 },
  { f: 'Aparece o resultado do dia. Toque em Compartilhar meu treino para postar.', a: async p => { await clicar(p, '[data-act=confirmarFim]'); await esperar(2200); }, alvo: '[data-act=compartilhar]' },
  { f: 'Sem internet na academia? Pode treinar normal: as séries ficam no celular e vão sozinhas quando a internet voltar.', a: async p => { await clicar(p, '[data-act=fecharConcluido]'); await esperar(600); } },
]};
R['aluno-03-evolucao'] = { titulo: 'Histórico, evolução e recados', quem: 'aluno', passos: [
  { f: 'Na aba Histórico você vê quantas vezes treinou nas últimas semanas e cada treino feito.', a: async p => { await clicar(p, '[data-act=aba][data-tab=historico]'); } },
  { f: 'Na Evolução, escolha um exercício e veja a carga do começo até agora.', a: async p => { await clicar(p, '[data-act=aba][data-tab=evolucao]'); } },
  { f: 'Em Conquistas ficam as suas medalhas e as semanas seguidas batendo a meta.', a: async p => { await js(p, () => { const b = [...document.querySelectorAll('button')].find(x => x.textContent.trim() === 'Conquistas'); if (b) b.click(); }); await esperar(600); } },
  { f: 'Em Recados você conversa com o seu Personal. Dúvida, dor ou mudança de horário: é só mandar.', a: async p => { await clicar(p, '[data-act=aba][data-tab=mensagens]'); await js(p, () => scrollTo(0, document.body.scrollHeight)); } },
  { f: 'No Menu, ligue os avisos no celular para receber o lembrete nos dias de treino.', a: async p => { await clicar(p, '#hdr-menu'); }, alvo: '[data-act=ativarPush]' },
]};

/* ---------- gravação ---------- */
async function marcar(p, alvo, fala, cima) {
  await p.evaluate(({ alvo, fala, cima }) => {
    document.querySelectorAll('.__tut').forEach(e => e.remove());
    let el = null;
    if (alvo) for (const s of alvo.split(/,\s*(?![^()]*\))/)) {
      try { el = s.startsWith('text=') ? [...document.querySelectorAll('body *')].reverse().find(x => x.children.length === 0 && x.textContent.includes(s.slice(5)) && x.offsetParent) : document.querySelector(s); } catch (e) {}
      if (el && el.offsetParent) break; el = null;
    }
    if (el) {
      el.scrollIntoView({ block: 'center' });
      const r = el.getBoundingClientRect(), d = document.createElement('div');
      d.className = '__tut';
      Object.assign(d.style, { position: 'fixed', left: (r.left - 6) + 'px', top: (r.top - 6) + 'px', width: (r.width + 12) + 'px', height: (r.height + 12) + 'px',
        border: '3px solid #F59E0B', borderRadius: '16px', boxShadow: '0 0 0 6px rgba(245,158,11,.25)', zIndex: 99, pointerEvents: 'none' });
      document.body.appendChild(d);
      if (r.top > innerHeight * 0.62) window.__legendaEmCima = true; else window.__legendaEmCima = false;
    } else window.__legendaEmCima = !!cima;
    const c = document.createElement('div'); c.className = '__tut'; c.textContent = fala;
    Object.assign(c.style, { position: 'fixed', left: '12px', right: '12px', [window.__legendaEmCima ? 'top' : 'bottom']: window.__legendaEmCima ? (cima > 1 ? cima : 78) + 'px' : '96px', background: 'rgba(17,19,24,.95)', color: '#fff', border: '1px solid rgba(255,255,255,.28)',
      font: '600 15px/1.35 -apple-system,system-ui,sans-serif', padding: '11px 14px', borderRadius: '14px', zIndex: 100, textAlign: 'center', pointerEvents: 'none' });
    document.body.appendChild(c);
  }, { alvo, fala, cima });
  await esperar(250);
}
async function capa(b, id, titulo, quem) {
  const p = await b.newPage({ viewport: { width: 360, height: 640 }, deviceScaleFactor: 2 });
  await p.goto(BASE + '?demo=1'); await esperar(600);
  const logo = await p.evaluate(() => logoSvg('cp'));
  await p.setContent('<html><body style="margin:0;width:360px;height:640px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:18px;background:linear-gradient(160deg,#0B0D11,#123b2c);color:#fff;font-family:-apple-system,system-ui,sans-serif;text-align:center;padding:30px;box-sizing:border-box">' +
    '<div style="width:110px;height:110px">' + logo.replace('<svg', '<svg width="110" height="110"') + '</div>' +
    '<div style="font:700 13px system-ui;letter-spacing:.12em;text-transform:uppercase;color:#34D399">Treino do Dia · ' + (quem === 'aluno' ? 'para o aluno' : quem === 'app' ? 'para todos' : 'para o Personal') + '</div>' +
    '<div style="font:800 32px/1.12 system-ui">' + titulo + '</div><div style="font:500 14px system-ui;color:#B8BCC6">Tutorial em vídeo</div></body></html>');
  await esperar(300);
  const arq = path.join(SAIDA, id, '00.png'); await p.screenshot({ path: arq }); await p.close();
}
(async () => {
  const so = process.argv[2];
  const b = await chromium.launch({ args: ['--lang=pt-BR'], env: Object.assign({}, process.env, { LANGUAGE: 'pt_BR', LANG: 'pt_BR.UTF-8' }) });   /* datas em dd/mm/aaaa */
  for (const [id, r] of Object.entries(R)) {
    if (so && so !== id) continue;
    const dir = path.join(SAIDA, id); fs.rmSync(dir, { recursive: true, force: true }); fs.mkdirSync(dir, { recursive: true });
    await capa(b, id, r.titulo, r.papel || (id.startsWith('aluno') ? 'aluno' : 'personal'));
    const ctx = await b.newContext({ viewport: { width: 360, height: 640 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true, locale: 'pt-BR' });
    await ctx.grantPermissions(['notifications'], { origin: new URL(BASE).origin });
    const p = await ctx.newPage(); const erros = []; p.on('pageerror', e => erros.push(e.message));
    const pd = await ctx.newPage();   /* telas desenhadas do navegador (iPhone/Android) */
    await entrar(p, r.quem);
    const roteiro = [{ img: '00.png', fala: r.titulo + '.' }];
    let i = 1;
    for (const s of r.passos) {
      const pg = s.tela ? pd : p;
      if (s.tela) { await pd.setContent(TELAS[s.tela]); await esperar(400); }
      else { try { await s.a(p); } catch (e) { erros.push('passo ' + i + ': ' + e.message.split('\n')[0]); } }
      await esperar(500);
      await marcar(pg, s.alvo, s.f, s.cima);
      const img = String(i).padStart(2, '0') + '.png';
      await pg.screenshot({ path: path.join(dir, img) });
      await pg.evaluate(() => document.querySelectorAll('.__tut').forEach(e => e.remove()));
      roteiro.push({ img, fala: s.f }); i++;
    }
    fs.writeFileSync(path.join(dir, 'roteiro.json'), JSON.stringify(roteiro, null, 1));
    console.log(id, roteiro.length - 1, 'telas', erros.length ? 'ERROS: ' + erros.join(' | ') : 'ok');
    await ctx.close();
  }
  await b.close();
})();
