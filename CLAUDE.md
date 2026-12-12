# CLAUDE.md — Treino do Dia

## 1. Visão geral
- **Nome do app: "Treino do Dia"** (escolhido pelo Danilo em 2026-12-11; antes "Treino do Personal"). O repositório continua `treino-do-personal` e as chaves do `localStorage` continuam `treino_personal_*` (trocar apagaria os dados salvos nos aparelhos).
- **O que é:** app de treino (PWA) de **uso interno**, só para os alunos do próprio Danilo (Personal Trainer presencial). **Não é produto à venda:** sem Kiwify, sem teste grátis, sem página de vendas, sem vários Personais. Existe **um** Personal (o Danilo, administrador) e os alunos dele.
- **Irmão do "Diário do Personal"** (repositório `teamdaniloluizconsultoria-png/diario-do-personal`): mesmo visual, mesmas regras de código e de celular. Aquele repositório e os bancos dele (`rncrapyjszmyokpiuaks` e o antigo `jiudjwiicarrzrcpdknt`) são **só leitura** como referência: **nunca alterar**.
- **Substitui o uso do MFIT** pelo Danilo. Não copiar GIFs, textos ou dados do MFIT (são de lá). Não exportar dados do MFIT.
- **Conversa com o Danilo:** sempre em português simples. Ele está autorizado automaticamente para coisas de rotina.

## 2. Estrutura de arquivos
- `/index.html` — o app inteiro (login, visão do Personal, visão do aluno). **Arquivo único**, HTML5 + CSS3 + JS Vanilla, **zero build** (sem React/npm/bundler).
- `/sw.js` — Service Worker: só avisos push (não guarda páginas em cache).
- `/manifest.webmanifest`, `/favicon.svg`, `/icon-192.png`, `/icon-512.png`, `/icon-maskable-512.png`, `/apple-touch-icon.png` — PWA. Ícones gerados por `node ferramentas/icones.js` (Playwright) a partir do `favicon.svg`.
- `/supabase-schema.sql` — schema do banco (aplicado no projeto `treino-do-dia` em 2026-12-12).
- `/midias/exercicios/<id>/0.jpg` e `1.jpg` — fotos (início e fim do movimento) dos 24 exercícios de exemplo, copiadas do Free Exercise DB e reduzidas para 480 px (ver seção 5.1).
- **Caminhos sempre relativos** (`sw.js`, `icon-192.png`, `./`): o GitHub Pages serve o app em `/treino-do-personal/`.

## 2.1 Publicação (GitHub Pages) — repositório PÚBLICO desde 2026-12-12
- **Endereço:** https://teamdaniloluizconsultoria-png.github.io/treino-do-personal/ (GitHub Pages, ramo **`gh-pages`**, pasta raiz). Demonstração em `?demo=1`.
- **Por quê:** o Netlify grátis coloca o selo "Powered by Netlify" e só tira pagando. O Danilo escolheu o GitHub Pages (2026-12-12), aceitando deixar o repositório **público** (como o do Diário). Antes disso o histórico foi conferido: nenhum segredo, nenhum e-mail pessoal, commits só com o e-mail noreply.
- **Repositório público:** tudo que é commitado fica visível. **Nunca** commitar segredos nem dados pessoais reais (e-mail do Danilo, nomes/e-mails/telefones de alunos). A chave publishable e a URL do Supabase são públicas por natureza.
- **Publicar:** depois de commitar na `main`, rodar `bash ferramentas/publicar.sh`. Ele recria o ramo `gh-pages` só com `index.html`, `sw.js`, `manifest.webmanifest`, `favicon.svg`, ícones PNG, `midias/`, `.nojekyll` e `robots.txt` (bloqueia buscadores) e faz push forçado nesse ramo. `CLAUDE.md`, `supabase-schema.sql`, `supabase/` e `ferramentas/` **não** vão para o site (embora fiquem visíveis no repositório).
- **Configuração feita pelo Danilo no GitHub em 2026-12-12** (o proxy do Claude não altera configurações): repositório público e Settings → Pages → Deploy from a branch → `gh-pages` / root. Primeira publicação conferida pela API de deployments (`github-pages`, estado `success`). O ambiente do Claude não abre `*.github.io` (bloqueado na rede); para conferir uma publicação, usar `gh api repos/.../deployments?environment=github-pages` e os statuses.
- **Supabase → Authentication → URL Configuration** deve apontar para o endereço do GitHub Pages (Site URL e Redirect `.../treino-do-personal/**`).
- **Netlify (antigo):** projeto `treino-do-dia-app` (id `fd4bcc24-4f69-4ff5-b3ac-08a7687af11e`) usado de 2026-12-11 a 2026-12-12; apagado pelo Danilo em 2026-12-12. Não publicar mais lá.

## 3. Regras técnicas (iguais ao Diário)
- **Nunca** `alert()`/`confirm()`: usar `showMsg(txt, onOk, okTxt)`. Toda ação que apaga ou arquiva pede confirmação.
- **Todo texto de usuário passa por `esc()`**. **Nunca** `onclick` com texto: os cliques são delegados por `data-act` (+ `data-id`, `data-v`…) e tratados no objeto `ACT`; formulários por `data-sub` (`SUB`), digitação por `data-inp` (`INP`), mudanças por `data-chg` (`CHG`).
- **Celular a 360 px:** sem rolagem horizontal (`overflow-x: clip`, `minmax(0,1fr)` nas grids, `.lst` com `grid-template-columns:minmax(0,1fr)`), `font-size:16px` em input/select/textarea, alvos de toque de ~32 px ou mais, texto nunca escondido atrás do menu de baixo.
- Header com `top:0; padding-top: calc(env(safe-area-inset-top,0px) + 8px)`.
- Tela de abertura `#splash` (some no `abrirApp()`; no máximo 10 s).
- **Internet oscilando (incidente de 2026-12-12):** com o 4G ruim, 8 toques em "Salvar" ficaram na fila e chegaram juntos ao banco → 8 alunos iguais (apagados, ficou o primeiro). Proteções desde então: (1) formulário em andamento fica travado com o botão "Aguarde…" (`submit` com `data-ocupado`); (2) ação repetida no mesmo alvo enquanto ainda roda é ignorada (`EM_ANDAMENTO` no clique); (3) cadastros novos (alunos, exercícios, treinos, itens) levam um id criado no celular quando o formulário abre (`data-novo`) e são gravados com `inserirUmaVez()`: se o pedido chegar repetido, o banco recusa a cópia (23505) e o app usa o que já foi gravado; (4) erro de rede mostra "A internet oscilou…" e a tela recarrega sozinha em 4 s. Toda inserção nova deve usar `inserirUmaVez` com id gerado ao abrir o formulário.
- Plurais com `plural()`/`diasTxt()`; números com `numBR()`/`kg()` (vírgula decimal, sem depender do idioma do aparelho).
- **CSP** no `<meta>` do `index.html`: scripts só do site + jsDelivr/unpkg; conexões só `cdn.jsdelivr.net` (banco de exercícios) e `yzhuxcjvjoofonzehgog.supabase.co` (https e wss).
- Repositório: **nunca** commitar segredos (service_role, `sb_secret_`, VAPID privada, senhas, tokens) nem dados pessoais reais (nomes, telefones, e-mails de alunos). Dados de exemplo são **fictícios**. Commits com autor noreply:
  `git -c user.name=teamdaniloluizconsultoria-png -c user.email=361266689+teamdaniloluizconsultoria-png@users.noreply.github.com commit ...`

## 4. Visual ("iOS Liquid Glass", igual ao Diário)
- Cores claro: fundo `#F2F2F7`, superfície `rgba(255,255,255,.78)`, texto `#111318`/`#6E6E73`, acento `#10B981` (`#059669`), botão primário `#111318`. Escuro: fundo `#0B0D11`, superfície `rgba(24,27,34,.74)`, texto `#F5F5F7`, botão primário `#10B981` com texto `#051B11`.
- Tema claro/escuro com o botão de sol (canto superior direito), salvo em `localStorage` `treino_personal_theme`.
- Logo 3D no padrão do ícone do Diário (`logoSvg(uid, quadrado)` no index.html): "T" escuro com volume (face em degradê, lateral e sombra) e check verde brilhante em 3D (classe `.pulse-clock-hand`, gira a cada 10 s em torno do vértice 73,85). `favicon.svg` e os PNGs saem do mesmo desenho com `node ferramentas/icones.js`. Menu de baixo em pílula, sem logo.

## 5. Funções da primeira versão
**Personal** (menu: Início · Alunos · Exercícios · Ajustes)
- **Início:** quantos alunos treinaram hoje / na semana; "Treinando agora"; "Precisa de atenção" (7+ dias sem treinar, treino vencendo em 7 dias ou vencido, aluno sem treino); últimos treinos feitos com esforço e recado do aluno.
- **Alunos:** cadastrar/editar (nome, objetivo, validade do treino, anotação privada), código de 6 dígitos (enviar pelo WhatsApp / copiar convite / gerar novo), arquivar (pausa o acesso) e apagar de vez (só arquivado). Dentro do aluno: Treinos | Histórico | Evolução.
- **Treinos do aluno:** A/B/C… (até 12), reordenar, duplicar, apagar, copiar todos de outro aluno. Cada exercício (até 30 por treino): séries (1–20), repetições (texto: "10-12", "30s"), carga (kg, opcional), descanso (s), método (Normal, Bi-set, Tri-set, Drop-set, Rest-pause, Pirâmide, Isometria) e observação.
- **Biblioteca de exercícios:** nome (único), grupo muscular, **GIF/vídeo** (fotos do banco de exercícios — ver 5.1 —, enviar do celular, colar link https:// — YouTube/Instagram/Drive abrem em outra página — ou uma das 10 animações desenhadas) e dica de execução. Exercício em uso não pode ser apagado.

### 5.0 Contas e login (pedido do Danilo, 2026-12-11)
- **Todos entram com e-mail e senha.** O Personal não tem "criar conta" (só existe o Danilo, cadastrado à mão).
- **Primeiro acesso do aluno:** "Criar minha conta com o código" → código de 6 números → e-mail + senha (2×) → **confirmação de e-mail** (tela "Confirme seu e-mail" com "Reenviar", limite de 1 por minuto). Login sem confirmar mostra o aviso + "Reenviar e-mail de confirmação". O código serve **só para criar a conta** (uma conta por aluno); depois de usado, a tela diz isso e manda para "Esqueci a senha".
- **Esqueci a senha:** e-mail → resposta sempre igual (não revela se o e-mail existe) → link (1 h) → "Criar senha nova" → já entra.
- **Senha:** mínimo 8 caracteres, com letras e números (`senhaProblema()`); "Mostrar senha" em todos os formulários. 5 senhas erradas em 15 min bloqueiam aquele e-mail por 15 min.
- **Ajustes → Minha conta:** mostra o e-mail e "Trocar senha" (pede a atual).
- **Ficha do aluno (Personal):** sem conta → código + convite por WhatsApp ("Criar minha conta com o código"); com conta → e-mail, "confirmada"/"falta confirmar" e **Desvincular conta** (apaga a conta; o aluno cria outra com o código; treinos e histórico ficam). A lista de alunos marca "sem conta".
- **Demonstração:** contas fictícias com senha `treino123` (personal@, mariana@, rafael@, pedro@exemplo.com); Juliana (código 345678) e Camila (567890) ainda sem conta. Os e-mails não saem: aparecem na própria tela como "Simulação do e-mail" (`DB.emailDemo`), com o botão do link.
- **Com o banco:** `entrar` → `signInWithPassword`; `verificarCodigo` → `rpc('codigo_disponivel')` (única RPC aberta a anon, limite por IP); `criarConta` → `signUp({email,password,options:{data:{codigo},emailRedirectTo:linkApp()}})` + gatilho `_ligar_conta_nova` em `auth.users`; `reenviarConfirmacao` → `auth.resend({type:'signup'})`; `pedirNovaSenha` → `resetPasswordForEmail(email,{redirectTo:linkApp()})`; ao voltar do link (`type=recovery` na URL) abrir a tela "Criar senha nova" e chamar `updateUser({password})`; `trocarSenha` → conferir a atual com `signInWithPassword` + `updateUser`; `desvincularConta` → `rpc('desvincular_aluno')`. Conta logada sem aluno (caso raro) → pedir o código e chamar `rpc('claim_code')`. Configuração do Auth (confirmar e-mail ligado, anônimo desligado, senha 8 + letras e números, Site URL/Redirect do GitHub Pages, **SMTP próprio**) está no fim do `supabase-schema.sql`; modelos de e-mail em português em `/supabase/templates/`.

**Aluno** (menu: Treino · Histórico · Evolução · Ajustes)
- **Treino de hoje:** o próximo da sequência (A → B → C → A) depois do último feito; pode trocar. Mostra orientação do Personal, validade e a lista com GIF.
- **Durante o treino:** cronômetro, barra de progresso, cada série com carga e reps (já preenchidas com o que fez da última vez) e botão ✓; ao marcar, abre o **descanso** (contagem regressiva, +15 s, pular, vibra no fim). A tela fica acesa (Wake Lock). Finalizar pede esforço (1–5) e recado opcional ao Personal; cancelar apaga as séries do dia. Treino esquecido aberto por 6 h fecha sozinho.
- **Histórico:** frequência das últimas 8 semanas + lista dos treinos (toque para ver séries). **Evolução:** por exercício, carga do começo × agora (%), gráfico da maior carga por treino e registros.
- **Ajustes:** avisos no celular, tema, instalar app, sair.

### 5.1 Fotos dos exercícios ("GIFs") — Free Exercise DB
- **Pedido do Danilo (2026-12-11):** usar um banco da internet com os GIFs dos exercícios. Escolhido o **Free Exercise DB** (`github.com/yuhonas/free-exercise-db`): 880 exercícios, licença **Unlicense (domínio público)**; o autor confirmou na issue #12 que pode usar, até comercialmente. As fotos vieram do projeto `wrkout/exercises.json`.
- Não usar **ExerciseDB / Gym visual / RepDB / WorkoutLabs**: os GIFs deles têm direitos autorais ou exigem licença paga. Nem os GIFs do MFIT.
- Cada exercício tem **2 fotos** (posição inicial e final). O app alterna as duas a cada 1,2 s (`.midia.fotos`, `@keyframes trocaFoto`), como um GIF.
- Referência no exercício: `midia_url = 'fedb:<id>'` (ex.: `fedb:Barbell_Squat`). `fedbFoto(id,n)` usa a cópia local em `/midias/exercicios/` quando o id está em `FEDB_LOCAL` e, nos demais casos, o CDN `https://cdn.jsdelivr.net/gh/yuhonas/free-exercise-db@main/exercises/<id>/<n>.jpg`.
- **Buscar no banco de exercícios** (folha do exercício, só para o Personal): baixa `dist/exercises.json` (~1 MB) do mesmo CDN só quando é aberto, busca em português (`BUSCA_PT` traduz supino→bench press, agachamento→squat…) e filtra por grupo (`MUSCULO_GRUPO`). Ao escolher, o formulário volta com as fotos; o nome em português é do Personal (se estiver vazio, entra o nome em inglês).
- Crédito "Fotos: Free Exercise DB (domínio público)" aparece na foto grande, no banco e em Ajustes.
- Risco: o CDN usa `@main`; se o repositório mudar um id, a foto some (fica o 🏋️). Ao ligar o Supabase, pode-se copiar as fotos usadas para o Storage.
- O ambiente de nuvem do Claude precisa do host `cdn.jsdelivr.net` liberado para baixar fotos ou testar o banco (liberado em 2026-12-11).

**Animações de demonstração** (`ANIM` no `index.html`): desenhos simples em SVG feitos para este app (agachamento, supino, remada, rosca, elevação lateral, abdominal, tríceps na polia, extensora, puxada, elevação pélvica). Referência no banco: `midia_url = 'anim:<nome>'`.

## 6. Banco de dados (Supabase) — LIGADO ao app (2026-12-12)
- **Projeto `treino-do-dia`** criado em 2026-12-12 com autorização do Danilo, depois que o projeto antigo do Diário foi pausado: id `yzhuxcjvjoofonzehgog`, região **São Paulo (sa-east-1)**, plano grátis, organização do Danilo.
  - `SUPABASE_URL`: `https://yzhuxcjvjoofonzehgog.supabase.co`
  - Chave publishable (pública por natureza, pode ficar no front): `sb_publishable_JjWMkth-TBenAyQTntMLkA_SzYcWis_`
  - Schema aplicado (migrations `tabelas_e_rls`, `rpcs_e_contas`, `storage_midias`), igual ao `supabase-schema.sql`.
  - Advisor de segurança: só os avisos esperados (`rls_enabled_no_policy` em `tentativas`, `anon_security_definer_function_executable` em `codigo_disponivel`, `authenticated_security_definer_function_executable` nas RPCs do app). Performance: só "índice não usado" (banco novo).
  - **Testado no banco real** (transação desfeita, nada gravado): conta nova com o código liga ao aluno; intruso com o mesmo código não liga nem consegue `claim_code`; anon só confere código (não lê tabela nem RPC); aluno vê só a própria linha, sem código e sem `obs`, não cria treino nem grava sessão direto, não desvincula, não mexe em treino finalizado; conta sem aluno não vê nada nem envia arquivo ao bucket; Personal vê a conta do aluno, não apaga exercício em uso e desvincula sem afetar a própria conta.
- **Nunca** mexer nos projetos do Diário (`rncrapyjszmyokpiuaks` no ar; `jiudjwiicarrzrcpdknt` pausado: não religar nem apagar).
- **O app usa o banco** (`CFG.MODO='supabase'`): `DB = DBSupa` (supabase-js 2.119.0 fixo com SRI, mesma versão/hash do Diário; `sb` criado com `flowType:'implicit'`). `AUTH_RETORNO` lê o endereço antes do supabase-js: `type=recovery` abre "Criar senha nova", `type=signup` mostra "E-mail confirmado!", `error` mostra "link expirou". Conta logada sem aluno abre a tela "Falta o código" (`claim_code`). `carregar()` busca tudo em paralelo, paginando de 1000 em 1000 (`todas()`). O Personal na tela Início recarrega sozinho a cada 60 s.
- **Modo demonstração** continua em `?demo=1` (ex.: https://teamdaniloluizconsultoria-png.github.io/treino-do-personal/?demo=1): `DB = DBDemo` + `Mock` (dados fictícios no `localStorage` `treino_personal_demo_v1`; contas com senha `treino123`, ver 5.0). Usado nos testes do Playwright e para mostrar o app. A prévia no Claude (artefato) usa sempre o demo.
- **Conta do Danilo** criada em 2026-12-12 direto no Auth (e-mail dele, já confirmado, senha aleatória que ninguém conhece) + linha em `personal` (nome "Danilo"). Ele define a senha pelo **"Esqueci a senha"**. O e-mail dele **não** vai para o repositório.
- **Biblioteca inicial:** os 24 exercícios de exemplo (nomes em português, fotos `fedb:`, dicas) foram inseridos em `exercicios`.
- **Teste no banco real (2026-12-12)** com contas temporárias, apagadas no fim (o banco ficou só com a conta do Danilo e a biblioteca): senha errada, código usado/errado/livre, Personal cria exercício com foto do banco de exercícios, monta treino, cadastra aluno (código gerado); aluna faz o treino (séries, descanso, finalizar com recado), histórico, evolução, sessão continua após recarregar; Personal vê o treino e o recado no Início; primeiro acesso cria a conta e o gatilho liga ao aluno certo. O ambiente de nuvem do Claude precisa do host `yzhuxcjvjoofonzehgog.supabase.co` liberado (liberado em 2026-12-12).
- **URL Configuration** (Site URL `https://teamdaniloluizconsultoria-png.github.io/treino-do-personal/` + Redirect `https://teamdaniloluizconsultoria-png.github.io/treino-do-personal/**`): trocada para o GitHub Pages pelo Danilo em 2026-12-12 (antes apontava para o Netlify). **Pendente: SMTP próprio** (Resend) antes de convidar alunos: o SMTP padrão só entrega para a equipe do projeto e poucos por hora. Modelos em `/supabase/templates/`.
- **Para ligar o Supabase (próximo passo):**
  1. ~~Criar o projeto e aplicar o schema~~ (feito em 2026-12-12).
  2. Auth: ~~usuário do Danilo + `personal`~~ (feito); falta URL Configuration e SMTP próprio com os modelos de `/supabase/templates/` (ver acima).
  3. ~~Ligar o `index.html` no banco~~ (feito em 2026-12-12, `DBSupa`). Referência do que cada função faz: carregar `@supabase/supabase-js` com versão fixa + SRI (como no Diário), preencher `CFG.SUPABASE_URL`/`SUPABASE_KEY` (publishable), `CFG.MODO='supabase'`, e trocar o corpo de cada função do `DB` pela consulta/RPC equivalente:
     contas e login: ver 5.0; `carregar` → selects em paralelo (`Promise.all`) + `rpc('alunos_do_personal')` (Personal) / `rpc('meu_personal_nome')`; `salvar*`/`apagar*`/`mover*`/`copiarTreinos` → insert/update/delete nas tabelas (o RLS libera só o Personal); `iniciarSessao`/`marcarSerie`/`finalizarSessao`/`descartarSessao` → RPCs de mesmo nome; `novoCodigo` → `rpc('novo_codigo')`; `enviarMidia` → Storage bucket `midias` (até 15 MB); `restaurarDemo` some.
  4. Avisos push: gerar par VAPID (pública em `CFG.VAPID_PUBLIC_KEY`, privada só no Vault), Edge Function `push` (como a `push-personal` do Diário), completar `_avisar_personal()` com `pg_net`, chamar `rpc('registrar_push')` no `ativarPush()` e `remover_push` ao sair. Lembrete do aluno nos dias de treino e aviso "seu treino mudou" ficam para depois.
  5. Migrar os alunos reais à mão (cadastrar no app); **não** importar do MFIT.
- **Banco planejado** (`supabase-schema.sql`): tabelas `personal` (um só), `alunos`, `codigos_acesso`, `vinculos` (uma conta por aluno), `exercicios`, `treinos`, `treino_itens`, `sessoes`, `series_feitas`, `push_inscricoes`, `tentativas`. RLS em todas; aluno lê só o que é dele (sem `obs` e sem código); escrita do aluno só pelas RPCs; toda RPC com `REVOKE ... FROM PUBLIC, anon` + `GRANT ... TO authenticated`; funções internas (`_...`) sem GRANT. `claim_code` com limite de 5 erros em 15 min; `codigo_disponivel` (anon, 10 erros em 15 min por IP: aviso esperado no advisor).
  - **Testado em 2026-12-11** num Postgres 16 local descartável (com `auth`/`storage` simulados, nada aplicado em Supabase): schema aplica sem erro; aluno vê só os próprios dados, não lê código nem `obs`, não grava treino nem sessão direto, não mexe em sessão de outro aluno nem em sessão finalizada; `anon` sem tabela e sem função; push só de serviços conhecidos; exercício em uso não apaga; ninguém vira Personal pela API. (O teste achou e corrigiu um erro no gatilho de limites.) Contas (mesmo dia): código confere e liga a conta nova pelo gatilho; segunda conta com o mesmo código não liga; código usado é recusado; só o Personal desvincula e a conta dele nunca é apagada; limite por IP funciona; `anon` executa só `codigo_disponivel`.

## 7. Revisão a cada entrega
1. **Segurança:** regra de negócio no banco e no Mock; RPC nova com REVOKE/GRANT; `esc()` + `data-*`; nada de segredo ou dado real no commit.
2. **Celular:** abrir em **360 px** no Chromium (Playwright) nas visões do Personal e do aluno: sem rolagem horizontal, nada atrás do menu de baixo, botões ~32 px, confirmação antes de apagar, mensagens em português simples.
3. **Documentação:** este arquivo e o `supabase-schema.sql` atualizados; o relatório ao Danilo diz o que foi e o que não foi testado.

## 8. Ideias para depois (não feitas)
- Modelos de treino prontos (sem aluno) para aplicar em vários alunos.
- Avaliação física (medidas, fotos, % de gordura).
- Funcionar sem internet na academia (cache do app + fila de séries).
- Lembrete push nos dias de treino e aviso "seu treino foi atualizado".
