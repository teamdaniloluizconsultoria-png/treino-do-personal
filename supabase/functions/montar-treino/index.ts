// Treino do Dia — monta os treinos de um aluno com IA (Claude), a partir da ficha de treino.
// Chamada pelo app do Personal (verify_jwt = true). Só o administrador (personal.is_admin) pode usar.
// A chave da Anthropic fica no segredo ANTHROPIC_API_KEY do Supabase (nunca no app nem no repositório).
// Não envia o nome do aluno: só a ficha (objetivo, nível, dias, local, equipamentos, lesões e o texto do Personal)
// e a lista de exercícios da biblioteca. A IA escolhe só exercícios da lista; o app mostra a prévia para o Personal editar.
import Anthropic from "npm:@anthropic-ai/sdk@1.14.0";
import { createClient } from "npm:@supabase/supabase-js@2.49.1";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const resp = (obj: unknown, status = 200) => new Response(JSON.stringify(obj), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const METODOS = ["Normal", "Bi-set", "Tri-set", "Drop-set", "Rest-pause", "Pirâmide", "Isometria"];
const TXT: Record<string, Record<string, string>> = {
  objetivo: { hipertrofia: "Hipertrofia", emagrecimento: "Emagrecimento", forca: "Força", saude: "Saúde e condicionamento" },
  nivel: { iniciante: "Iniciante", intermediario: "Intermediário", avancado: "Avançado" },
  local: { academia: "Academia completa", casa_eq: "Casa com alguns equipamentos", casa: "Casa sem equipamento (só peso do corpo, colchonete e cadeira)" },
  equip: { h: "halteres", b: "barra com anilhas", f: "barra fixa", e: "elástico", k: "kettlebell", n: "banco", s: "bola suíça", B: "bike ergométrica", E: "esteira", C: "corda de pular" },
  lesoes: { ombro: "ombro", joelho: "joelho", lombar: "lombar/coluna", punho: "punho/cotovelo", quadril: "quadril", tornozelo: "tornozelo", pescoco: "pescoço" },
  foco: { equilibrado: "equilibrado", gluteos: "glúteos e pernas", peito: "peito", costas: "costas", ombros: "ombros", bracos: "braços", abdomen: "abdômen" },
  tempo: { "30": "30 minutos", "45": "45 minutos", "60": "1 hora", "75": "1h15", "90": "1h30" },
};
const um = (k: string, v: unknown) => { const s = String(v ?? ""); if (!(s in TXT[k])) throw new Error("ficha inválida: " + k); return s; };

/* ---------- economia: manda para a IA só os exercícios possíveis para esta ficha ---------- */
const sem = (t: string) => t.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
// equipamentos que o exercício pede (mesmos códigos da ficha; m = máquina/cabo/aparelho de academia)
function pede(nome: string, dica: string): Set<string> {
  const n = sem(nome), d = sem(dica), r = new Set<string>();
  if (/na maquina|no cabo|medicine ball/.test(d) || /maquina|cabo|polia|smith|leg press|cadeira (extensora|flexora|adutora|abdutora)|mesa flexora|crossover|puxada|pulldown|voador|hack|eliptico|escada \(|remo \(|face pull|corda naval|treno|pneu|marreta|tora|barril|pedra|riquixa|canga|corrente|cavalinho|landmine|medicine ball|bosu|trx|suspens|prowler|argola|paralela/.test(n)) r.add("m");
  if (/com halteres|com halter/.test(d) || /halter/.test(n)) r.add("h");
  if (/barra fixa|muscle up|barra assistida/.test(n)) r.add("f");
  if (/com barra/.test(d) || (/barra/.test(n) && !/barra fixa|barra t\b|barra v\b|barra assistida/.test(n))) r.add("b");
  if (/com elastico/.test(d) || /elastic/.test(n)) r.add("e");
  if (/com kettlebell/.test(d) || /kettlebell/.test(n)) r.add("k");
  if (/bola suica/.test(d + " " + n)) r.add("s");
  if (/esteira/.test(n)) r.add("E");
  if (/bicicleta ergometrica|bike/.test(n)) r.add("B");
  if (/pular corda/.test(n)) r.add("C");
  return r;
}
function filtrarBiblioteca(exs: { id: string; nome: string; grupo: string; dica: string; midia_url?: string }[], f: Record<string, unknown>) {
  const local = String(f.local), nivel = String(f.nivel), tem = new Set<string>(local === "academia" ? ["m", "h", "b", "f", "e", "k", "n", "s", "E", "B", "C"] : local === "casa_eq" && Array.isArray(f.equip) ? (f.equip as string[]) : []);
  return exs.filter((e) => {
    const n = sem(e.nome), d = sem(e.dica || "");
    if (/^(alongamento|levantamento olimpico|strongman|powerlifting)\./.test(d) || /rolo de liberacao/.test(d)) return false;
    if (/^(alongamento|liberacao miofascial)/.test(n)) return false;
    if (nivel !== "avancado" && /nivel: avancado/.test(d)) return false;
    if (e.midia_url === "") return false;   // sem foto nem vídeo: o aluno não teria como ver o movimento
    if (/^pliometria/.test(d) && !["emagrecimento", "saude"].includes(String(f.objetivo))) return false;
    if (f.impacto && (/^pliometria/.test(d) || /salto|saltit|polichinelo|burpee|pular corda|skipping|corrida parada|patinador/.test(n))) return false;
    for (const c of pede(e.nome, e.dica || "")) if (!tem.has(c)) return false;
    return true;
  });
}

function descreverFicha(f: Record<string, unknown>): string {
  const dias = Number(f.dias);
  if (!(dias >= 1 && dias <= 6)) throw new Error("ficha inválida: dias");
  const local = um("local", f.local);
  const equip = (Array.isArray(f.equip) ? f.equip : []).filter((x) => typeof x === "string" && x in TXT.equip).map((x) => TXT.equip[x as string]);
  const lesoes = (Array.isArray(f.lesoes) ? f.lesoes : []).filter((x) => typeof x === "string" && x in TXT.lesoes).map((x) => TXT.lesoes[x as string]);
  const obs = String(f.obs ?? "").slice(0, 300).trim();
  return [
    `Objetivo: ${TXT.objetivo[um("objetivo", f.objetivo)]}`,
    `Nível de treinamento: ${TXT.nivel[um("nivel", f.nivel)]}`,
    `Dias por semana: ${dias}`,
    `Tempo de cada treino: ${TXT.tempo[um("tempo", f.tempo)]}`,
    `Local: ${TXT.local[local]}`,
    local === "casa_eq" ? `Equipamentos disponíveis em casa: ${equip.length ? equip.join(", ") : "nenhum além de colchonete e cadeira"} (nada além disso)` : "",
    `Lesões ou dores: ${lesoes.length ? lesoes.join(", ") : "nenhuma informada"}`,
    `Evitar saltos e impacto: ${f.impacto ? "sim" : "não"}`,
    `Cardio no fim do treino: ${f.cardio ? "sim" : "não"}`,
    `Prioridade: ${TXT.foco[um("foco", f.foco)]}`,
    `Informações importantes escritas pelo Personal: ${obs || "(nenhuma)"}`,
  ].filter(Boolean).join("\n");
}

const SISTEMA = `Você monta treinos de musculação para os alunos de um Personal Trainer brasileiro que atende presencialmente. O Personal revisa e ajusta tudo antes de liberar para o aluno.

Regras:
- Use SOMENTE exercícios da lista "Biblioteca", pelo número. Nunca invente exercício.
- Respeite o local e os equipamentos: em casa use só o que estiver disponível (colchonete e cadeira sempre existem). Máquinas e cabos só na academia.
- As "Informações importantes" do Personal têm prioridade: equipamento que existe ou não, limite de carga (ex.: barra leve → mais repetições, unilaterais, pausas, métodos), lesões, preferências, restrições médicas.
- Lesões: evite exercícios que forçam a região; nos que ainda envolvem a região, escreva uma observação curta de cuidado.
- Seleção: multiarticulares antes de isoladores; cubra os padrões de movimento da divisão (empurrar horizontal/vertical, puxar horizontal/vertical, dominante de joelho, dominante de quadril, unilateral, core); não repita no mesmo treino dois exercícios quase iguais; varie entre treinos do mesmo grupo; nada avançado demais para iniciante (prefira máquinas e variações estáveis); evite exercícios de levantamento olímpico, strongman e alongamentos como exercício principal, a não ser que a ficha peça.
- Divisão de acordo com dias e nível (ex.: iniciante 2–3 dias corpo todo; intermediário 3–4 dias; avançado 4–6 dias com divisões por grupamento). Um treino por dia de treino na semana.
- Volume: quantidade de exercícios que caiba no tempo de cada treino, contando o descanso. Volume semanal por grupo coerente com o nível.
- Séries, repetições e descanso coerentes com o objetivo e o nível. Repetições em texto curto (ex.: "8-10", "12-15", "30s", "10 cada perna", "20 min"). Use métodos (Bi-set, Drop-set, etc.) só quando fizerem sentido; exercícios seguidos com Bi-set formam um par (o aluno não descansa entre eles).
- Dias da semana: números de 0 (domingo) a 6 (sábado), espalhados com descanso entre treinos parecidos.
- Escreva em português do Brasil simples. Nome de cada treino: "Treino A", "Treino B"... Foco curto (ex.: "Peito, ombros e tríceps"). Orientação do treino curta (aquecimento, cuidados).
- "comentario": 1 a 3 frases para o Personal explicando as escolhas principais.`;

const SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["treinos", "comentario"],
  properties: {
    comentario: { type: "string" },
    treinos: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["nome", "foco", "dias", "orientacao", "exercicios"],
        properties: {
          nome: { type: "string" },
          foco: { type: "string" },
          dias: { type: "array", items: { type: "integer" } },
          orientacao: { type: "string" },
          exercicios: {
            type: "array",
            items: {
              type: "object",
              additionalProperties: false,
              required: ["numero", "series", "repeticoes", "descanso_segundos", "metodo", "observacao"],
              properties: {
                numero: { type: "integer" },
                series: { type: "integer" },
                repeticoes: { type: "string" },
                descanso_segundos: { type: "integer" },
                metodo: { type: "string", enum: METODOS },
                observacao: { type: "string" },
              },
            },
          },
        },
      },
    },
  },
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return resp({ erro: "método não aceito" }, 405);

  // quem chama precisa ser o Personal
  const auth = req.headers.get("Authorization") || "";
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    auth: { persistSession: false }, global: { headers: { Authorization: auth } },
  });
  // vários Personais (2026-12-17): a IA é só do administrador (Danilo); os outros montam pelas regras no app
  const { data: adm } = await sb.rpc("eh_admin");
  if (adm !== true) return resp({ erro: "A montagem com IA é só do administrador. Monte pelas regras." }, 403);

  const chave = Deno.env.get("ANTHROPIC_API_KEY");
  if (!chave) return resp({ erro: "sem_chave" }, 503);

  let ficha: string, fichaBruta: Record<string, unknown>;
  try {
    const body = await req.json();
    fichaBruta = body?.ficha || {};
    ficha = descreverFicha(fichaBruta);
  } catch (e) {
    return resp({ erro: (e as Error).message || "pedido inválido" }, 400);
  }

  // biblioteca (o RLS libera para o Personal), só o que serve para esta ficha; número curto no lugar do id
  const todos: { id: string; nome: string; grupo: string; dica: string; midia_url: string }[] = [];
  for (let de = 0; ; de += 1000) {
    const { data, error } = await sb.from("exercicios").select("id,nome,grupo,dica,midia_url").order("nome").range(de, de + 999);
    if (error) return resp({ erro: "Não consegui ler a biblioteca." }, 500);
    todos.push(...(data || []));
    if (!data || data.length < 1000) break;
  }
  if (!todos.length) return resp({ erro: "A biblioteca está vazia." }, 400);
  let exs = filtrarBiblioteca(todos, fichaBruta);
  if (exs.length < 25) exs = todos;   // filtro apertado demais: manda tudo
  // agrupado por grupo muscular (economiza texto): "## Peito" e depois "número|nome"
  const porGrupo: Record<string, string[]> = {};
  exs.forEach((e, i) => { (porGrupo[e.grupo] ||= []).push(`${i + 1}|${e.nome}`); });
  const biblioteca = Object.keys(porGrupo).sort().map((g) => "## " + g + "\n" + porGrupo[g].join("\n")).join("\n");

  const client = new Anthropic({ apiKey: chave });
  let texto = "";
  try {
    const msg = await client.beta.messages.stream({
      model: "claude-opus-5-5",
      max_tokens: 32000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: { effort: "low", format: { type: "json_schema", schema: SCHEMA } },
      // a biblioteca muda pouco: fica no início, com cache, para as próximas montagens saírem mais baratas
      system: [
        { type: "text", text: SISTEMA },
        { type: "text", text: "Biblioteca (só os exercícios possíveis para este aluno; número|nome, por grupo):\n" + biblioteca, cache_control: { type: "ephemeral" } },
      ],
      messages: [{ role: "user", content: "Monte os treinos para esta ficha:\n" + ficha }],
    }).finalMessage();
    if (msg.stop_reason === "refusal") return resp({ erro: "A IA não montou este treino. Tente de novo ou use as regras." }, 502);
    if (msg.stop_reason === "max_tokens") return resp({ erro: "A resposta da IA ficou grande demais. Tente de novo." }, 502);
    for (const b of msg.content) if (b.type === "text") texto += b.text;
    // só números de uso (sem dados do aluno), para acompanhar o custo nos registros da função
    console.log(JSON.stringify({ uso: msg.usage, modelo: msg.model, exercicios_enviados: exs.length }));
  } catch (e) {
    if (e instanceof Anthropic.AuthenticationError) return resp({ erro: "chave_invalida" }, 503);
    if (e instanceof Anthropic.RateLimitError) return resp({ erro: "Muitos pedidos agora. Espere um minuto e tente de novo." }, 429);
    if (e instanceof Anthropic.APIError) return resp({ erro: "A IA está indisponível agora (" + e.status + "). Tente de novo ou use as regras." }, 502);
    return resp({ erro: "Não consegui falar com a IA. Tente de novo." }, 502);
  }

  // confere tudo o que veio e troca o número pelo id do exercício
  let out: any;
  try { out = JSON.parse(texto); } catch { return resp({ erro: "A IA respondeu num formato inesperado. Tente de novo." }, 502); }
  const int = (v: unknown, min: number, max: number, pad: number) => { const n = Math.round(Number(v)); return Number.isFinite(n) ? Math.min(max, Math.max(min, n)) : pad; };
  const corta = (v: unknown, n: number) => String(v ?? "").trim().slice(0, n);
  const treinos = (Array.isArray(out?.treinos) ? out.treinos : []).slice(0, 12).map((t: any, ti: number) => ({
    nome: corta(t?.nome, 40) || "Treino " + String.fromCharCode(65 + ti),
    foco: corta(t?.foco, 80),
    obs: corta(t?.orientacao, 300),
    dias: [...new Set((Array.isArray(t?.dias) ? t.dias : []).map(Number).filter((d: number) => Number.isInteger(d) && d >= 0 && d <= 6))].sort(),
    itens: (Array.isArray(t?.exercicios) ? t.exercicios : []).map((x: any) => {
      const e = exs[Math.round(Number(x?.numero)) - 1];
      if (!e) return null;
      return {
        exercicio_id: e.id,
        series: int(x?.series, 1, 20, 3),
        reps: corta(x?.repeticoes, 20) || "10-12",
        descanso: int(x?.descanso_segundos, 0, 900, 60),
        metodo: METODOS.includes(x?.metodo) ? x.metodo : "Normal",
        obs: corta(x?.observacao, 300),
      };
    }).filter(Boolean).slice(0, 30),
  })).filter((t: any) => t.itens.length);
  if (!treinos.length) return resp({ erro: "A IA não devolveu exercícios da biblioteca. Tente de novo." }, 502);
  return resp({ treinos, comentario: corta(out?.comentario, 600) });
});
