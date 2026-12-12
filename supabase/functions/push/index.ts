// Treino do Dia — envia avisos push (Web Push) para os aparelhos inscritos.
// Chamada só pelo banco (pg_net) com o cabeçalho x-webhook-key = segredo do Vault.
// Na primeira chamada gera o par VAPID e guarda no Vault (a chave privada nunca sai do servidor).
// Publicada no projeto treino-do-dia como "push", com verify_jwt = false (a proteção é a x-webhook-key).
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2.49.1";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

function iguais(a: string, b: string): boolean {
  if (!a || !b || a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("método não aceito", { status: 405 });
  const { data: cfg, error } = await sb.rpc("_push_config");
  if (error || !cfg) return new Response("configuração indisponível", { status: 500 });
  if (!iguais(req.headers.get("x-webhook-key") || "", cfg.webhook_key || "")) return new Response("não autorizado", { status: 401 });

  let pub = cfg.vapid_publica as string | null, priv = cfg.vapid_privada as string | null;
  if (!pub || !priv) {
    const v = webpush.generateVAPIDKeys();
    const g = await sb.rpc("_push_guardar_vapid", { p_publica: v.publicKey, p_privada: v.privateKey });
    if (g.error) return new Response("não foi possível guardar as chaves", { status: 500 });
    const { data: c2 } = await sb.rpc("_push_config");
    pub = c2.vapid_publica; priv = c2.vapid_privada;
  }

  const body = await req.json().catch(() => ({}));
  if (body.acao === "iniciar") return Response.json({ ok: true, chaves: !!pub });

  webpush.setVapidDetails("https://teamdaniloluizconsultoria-png.github.io/treino-do-personal/", pub!, priv!);
  const users: string[] = Array.isArray(body.user_ids) ? body.user_ids.slice(0, 200) : [];
  if (!users.length) return Response.json({ enviados: 0 });
  const { data: subs } = await sb.from("push_inscricoes").select("endpoint,p256dh,auth").in("user_id", users);
  const url = typeof body.url === "string" && /^\.\/(\?aba=[a-z]{2,12})?$/.test(body.url) ? body.url : "./";
  const payload = JSON.stringify({
    title: String(body.title || "Treino do Dia").slice(0, 80),
    body: String(body.body || "").slice(0, 240),
    url,
    tag: body.tag ? String(body.tag).slice(0, 60) : undefined,
  });
  let enviados = 0;
  await Promise.all((subs || []).map(async (s) => {
    try {
      await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, { TTL: 86400 });
      enviados++;
    } catch (e) {
      const st = (e as { statusCode?: number }).statusCode;
      if (st === 404 || st === 410) await sb.from("push_inscricoes").delete().eq("endpoint", s.endpoint);
    }
  }));
  return Response.json({ enviados });
});
