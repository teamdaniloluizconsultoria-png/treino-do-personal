// Treino do Dia — alarme do fim do descanso (aviso push com som, mesmo com o celular bloqueado).
// O app do aluno chama ao começar o descanso: { seg, titulo, texto } (seg = segundos que faltam, 1 a 900)
// ou { cancelar: true } ao pular o descanso / quando ele acaba com o app na frente.
// Publicada com verify_jwt = true. Cada conta tem no máximo um alarme (tabela alarmes_descanso, só service_role);
// o aviso vai só para os aparelhos da própria conta, pela função "push" (cabeçalho x-webhook-key do Vault).
// O tempo de execução da função é limitado: descansos longos esperam em etapas (a função chama a si mesma).
import { createClient } from "npm:@supabase/supabase-js@2.49.1";

const URL_SB = Deno.env.get("SUPABASE_URL")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const adm = createClient(URL_SB, SERVICE, { auth: { persistSession: false } });
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-etapa",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const resp = (obj: unknown, status = 200) => new Response(JSON.stringify(obj), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const dorme = (ms: number) => new Promise((r) => setTimeout(r, Math.max(0, ms)));
const ETAPA_MS = 110_000;   // fica bem abaixo do limite de tempo da função
const FOLGA_MS = 2_500;     // dá tempo do app cancelar quando o descanso acaba com ele aberto

function iguais(a: string, b: string): boolean {
  if (!a || !b || a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

async function esperarEAvisar(user: string, token: string, fim: number) {
  const falta = fim + FOLGA_MS - Date.now();
  if (falta > ETAPA_MS) {
    await dorme(ETAPA_MS - 5_000);
    // continua numa nova execução (a própria função, autenticada como serviço)
    await fetch(URL_SB + "/functions/v1/alarme-descanso", {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: "Bearer " + SERVICE, "x-etapa": SERVICE },
      body: JSON.stringify({ continuar: true, user, token, fim }),
    }).catch(() => {});
    return;
  }
  await dorme(falta);
  const { data: a } = await adm.from("alarmes_descanso").select("token,titulo,texto").eq("user_id", user).maybeSingle();
  if (!a || a.token !== token) return;   // cancelado ou trocado por outro descanso
  await adm.from("alarmes_descanso").delete().eq("user_id", user).eq("token", token);
  const { data: cfg } = await adm.rpc("_push_config");
  if (!cfg?.webhook_key) return;
  await fetch(URL_SB + "/functions/v1/push", {
    method: "POST",
    headers: { "Content-Type": "application/json", "x-webhook-key": cfg.webhook_key },
    body: JSON.stringify({ user_ids: [user], title: a.titulo || "Descanso acabou!", body: a.texto || "Bora para a próxima série 💪", tag: "descanso", url: "./?aba=treino" }),
  }).catch(() => {});
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return resp({ erro: "método não aceito" }, 405);
  const body = await req.json().catch(() => ({}));

  // continuação de um descanso longo (só a própria função, com a chave de serviço)
  if (body?.continuar) {
    if (!iguais(req.headers.get("x-etapa") || "", SERVICE)) return resp({ erro: "não autorizado" }, 401);
    const fim = Number(body.fim), user = String(body.user || ""), token = String(body.token || "");
    if (!user || !token || !Number.isFinite(fim)) return resp({ erro: "pedido inválido" }, 400);
    // @ts-ignore EdgeRuntime existe no Supabase
    EdgeRuntime.waitUntil(esperarEAvisar(user, token, fim));
    return resp({ ok: true }, 202);
  }

  // quem chama: a conta logada (aluno)
  const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const { data: u } = await adm.auth.getUser(jwt);
  const user = u?.user?.id;
  if (!user) return resp({ erro: "Entre na sua conta." }, 401);

  if (body?.cancelar) {
    await adm.from("alarmes_descanso").delete().eq("user_id", user);
    return resp({ ok: true });
  }
  const seg = Math.round(Number(body?.seg));
  if (!(seg >= 1 && seg <= 900)) return resp({ erro: "Descanso de 1 a 900 segundos." }, 400);
  const fim = Date.now() + seg * 1000, token = crypto.randomUUID();
  const titulo = String(body?.titulo || "").slice(0, 80), texto = String(body?.texto || "").slice(0, 200);
  const { error } = await adm.from("alarmes_descanso").upsert({ user_id: user, fim: new Date(fim).toISOString(), token, titulo, texto }, { onConflict: "user_id" });
  if (error) return resp({ erro: "Não foi possível marcar o alarme." }, 500);
  // @ts-ignore EdgeRuntime existe no Supabase
  EdgeRuntime.waitUntil(esperarEAvisar(user, token, fim));
  return resp({ ok: true }, 202);
});
