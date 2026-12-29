-- =====================================================================
-- Treino do Dia — schema do Supabase
-- APLICADO em 2026-12-12 no projeto `treino-do-dia` (yzhuxcjvjoofonzehgog,
-- São Paulo / sa-east-1) pelas migrations tabelas_e_rls, rpcs_e_contas,
-- storage_midias, melhorias_v2 (agenda, modelos, avaliação física, recados,
-- treino sem internet e avisos push) e melhorias_v3 (anamnese, dobras,
-- dor, foto/vídeo nos recados e financeiro), no fim deste arquivo.
-- Mudança nova: migration nova + atualizar este arquivo.
-- Nunca aplicar nos projetos do Diário do Personal (rncrapyjszmyokpiuaks,
-- jiudjwiicarrzrcpdknt).
--
-- Modelo: UM Personal (administrador) e os alunos dele.
--   * Todos entram com E-MAIL E SENHA (Supabase Auth, com confirmação de e-mail
--     e "esqueci a senha"). O Personal fica na tabela `personal` (cadastrado à mão).
--   * Primeiro acesso do aluno: o app confere o código de 6 dígitos com
--     codigo_disponivel() (única RPC aberta a anon, com limite por IP) e chama
--     auth.signUp com options.data.codigo; o gatilho _ligar_conta_nova liga a conta
--     ao aluno em `vinculos` (uma conta por aluno). O login só funciona depois de
--     confirmar o e-mail. claim_code() fica de reserva para ligar uma conta já criada.
--   * O Personal pode desvincular a conta (desvincular_aluno): ela é apagada e o
--     aluno cria outra com o código; treinos e histórico continuam.
--   * RLS em todas as tabelas; o aluno só lê o que é dele e só grava pelas
--     RPCs de execução do treino (que conferem dono e status).
--   * Toda RPC: REVOKE de PUBLIC/anon + GRANT a authenticated; funções
--     internas sem GRANT.
-- Mantenha este arquivo igual às regras do Mock em index.html (objeto DB).
-- =====================================================================

-- Funções novas não ficam executáveis por PUBLIC por padrão
ALTER DEFAULT PRIVILEGES FOR ROLE postgres REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE ALL ON TABLES FROM anon;

-- ---------------------------------------------------------------------
-- TABELAS
-- ---------------------------------------------------------------------
CREATE TABLE public.personal (
  user_id     uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  nome        text NOT NULL DEFAULT '' CHECK (char_length(nome) <= 60),
  criado_em   timestamptz NOT NULL DEFAULT now()
);
-- Só pode existir UM Personal (o administrador). Cadastrado à mão no painel:
--   INSERT INTO public.personal(user_id) VALUES ('<uuid do usuário do Danilo>');
CREATE UNIQUE INDEX personal_unico ON public.personal ((true));

CREATE TABLE public.alunos (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nome        text NOT NULL CHECK (char_length(nome) BETWEEN 2 AND 80),
  objetivo    text NOT NULL DEFAULT '' CHECK (char_length(objetivo) <= 80),
  obs         text NOT NULL DEFAULT '' CHECK (char_length(obs) <= 300),   -- anotação privada do Personal
  treino_ate  date,
  ativo       boolean NOT NULL DEFAULT true,
  criado_em   timestamptz NOT NULL DEFAULT now()
);

-- Código de 6 dígitos (só o Personal lê). Gerado pelo gatilho ao criar aluno.
CREATE TABLE public.codigos_acesso (
  aluno_id    uuid PRIMARY KEY REFERENCES public.alunos(id) ON DELETE CASCADE,
  codigo      char(6) NOT NULL UNIQUE CHECK (codigo ~ '^[0-9]{6}$')
);

-- Conta (usuário do Auth) de cada aluno: uma por aluno
CREATE TABLE public.vinculos (
  user_id     uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  aluno_id    uuid NOT NULL UNIQUE REFERENCES public.alunos(id) ON DELETE CASCADE,
  criado_em   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.exercicios (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nome        text NOT NULL CHECK (char_length(nome) BETWEEN 1 AND 80),
  grupo       text NOT NULL CHECK (grupo IN ('Peito','Costas','Pernas','Glúteos','Ombros','Bíceps','Tríceps','Abdômen','Cardio','Outros')),
  -- GIF/vídeo: link https:// (inclusive o Storage, bucket "midias"), animação embutida 'anim:<nome>'
  -- ou fotos do Free Exercise DB (domínio público) 'fedb:<id>'
  midia_url   text NOT NULL DEFAULT '' CHECK (midia_url = '' OR midia_url ~ '^anim:[a-z]+$' OR midia_url ~ '^fedb:[A-Za-z0-9_-]{1,120}$' OR (midia_url ~ '^https://' AND char_length(midia_url) <= 2048)),
  dica        text NOT NULL DEFAULT '' CHECK (char_length(dica) <= 500),
  criado_em   timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX exercicios_nome_unico ON public.exercicios (lower(nome));

CREATE TABLE public.treinos (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  aluno_id    uuid NOT NULL REFERENCES public.alunos(id) ON DELETE CASCADE,
  nome        text NOT NULL CHECK (char_length(nome) BETWEEN 1 AND 40),
  foco        text NOT NULL DEFAULT '' CHECK (char_length(foco) <= 80),
  obs         text NOT NULL DEFAULT '' CHECK (char_length(obs) <= 300),
  ordem       smallint NOT NULL DEFAULT 1,
  atualizado_em timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX treinos_aluno ON public.treinos(aluno_id, ordem);

CREATE TABLE public.treino_itens (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  treino_id    uuid NOT NULL REFERENCES public.treinos(id) ON DELETE CASCADE,
  exercicio_id uuid NOT NULL REFERENCES public.exercicios(id) ON DELETE RESTRICT,  -- não apaga exercício em uso
  ordem        smallint NOT NULL DEFAULT 1,
  series       smallint NOT NULL CHECK (series BETWEEN 1 AND 20),
  reps         text NOT NULL CHECK (char_length(reps) BETWEEN 1 AND 20),          -- '10-12', '12', '30s'
  carga        numeric(5,2) CHECK (carga BETWEEN 0 AND 999),                       -- null = peso do corpo / livre
  descanso     smallint NOT NULL DEFAULT 60 CHECK (descanso BETWEEN 0 AND 900),    -- segundos
  metodo       text NOT NULL DEFAULT 'Normal' CHECK (metodo IN ('Normal','Bi-set','Tri-set','Drop-set','Rest-pause','Pirâmide','Isometria')),
  obs          text NOT NULL DEFAULT '' CHECK (char_length(obs) <= 300)
);
CREATE INDEX itens_treino ON public.treino_itens(treino_id, ordem);
CREATE INDEX itens_exercicio ON public.treino_itens(exercicio_id);

-- Treino feito (ou em andamento) pelo aluno
CREATE TABLE public.sessoes (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  aluno_id    uuid NOT NULL REFERENCES public.alunos(id) ON DELETE CASCADE,
  treino_id   uuid REFERENCES public.treinos(id) ON DELETE SET NULL,
  treino_nome text NOT NULL CHECK (char_length(treino_nome) <= 130),   -- cópia: o histórico sobrevive se o treino for apagado
  inicio      timestamptz NOT NULL DEFAULT now(),
  fim         timestamptz,
  status      text NOT NULL DEFAULT 'andamento' CHECK (status IN ('andamento','feito')),
  esforco     smallint CHECK (esforco BETWEEN 1 AND 5),
  comentario  text NOT NULL DEFAULT '' CHECK (char_length(comentario) <= 300)
);
CREATE INDEX sessoes_aluno ON public.sessoes(aluno_id, inicio DESC);
CREATE INDEX sessoes_treino ON public.sessoes(treino_id);
CREATE UNIQUE INDEX sessoes_uma_aberta ON public.sessoes(aluno_id) WHERE status = 'andamento';

CREATE TABLE public.series_feitas (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sessao_id      uuid NOT NULL REFERENCES public.sessoes(id) ON DELETE CASCADE,
  item_id        uuid REFERENCES public.treino_itens(id) ON DELETE SET NULL,
  exercicio_id   uuid REFERENCES public.exercicios(id) ON DELETE SET NULL,
  exercicio_nome text NOT NULL,                                   -- cópia para o histórico
  serie          smallint NOT NULL CHECK (serie BETWEEN 1 AND 20),
  carga          numeric(5,2) CHECK (carga BETWEEN 0 AND 999),
  reps           smallint CHECK (reps BETWEEN 0 AND 999),
  feito_em       timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX series_unica ON public.series_feitas(sessao_id, item_id, serie);
CREATE INDEX series_exercicio ON public.series_feitas(exercicio_id);
CREATE INDEX series_item ON public.series_feitas(item_id);

-- Avisos push (aparelhos inscritos)
CREATE TABLE public.push_inscricoes (
  endpoint    text PRIMARY KEY,
  user_id     uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  p256dh      text NOT NULL,
  auth        text NOT NULL,
  criado_em   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX push_user ON public.push_inscricoes(user_id);

-- Limite de tentativas (código do aluno, teste de push). Só servidor.
CREATE TABLE public.tentativas (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  chave       text NOT NULL,
  em          timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX tentativas_chave ON public.tentativas(chave, em);

-- ---------------------------------------------------------------------
-- FUNÇÕES AUXILIARES (usadas no RLS)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.eh_personal() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.personal WHERE user_id = (SELECT auth.uid()));
$$;
CREATE OR REPLACE FUNCTION public.meu_aluno_id() RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT v.aluno_id FROM public.vinculos v JOIN public.alunos a ON a.id = v.aluno_id
   WHERE v.user_id = (SELECT auth.uid()) AND a.ativo;
$$;
REVOKE EXECUTE ON FUNCTION public.eh_personal(), public.meu_aluno_id() FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.eh_personal(), public.meu_aluno_id() TO authenticated;

-- Código único de 6 dígitos ao criar aluno
CREATE OR REPLACE FUNCTION public._gerar_codigo() RETURNS char(6)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE c char(6);
BEGIN
  LOOP
    c := lpad((100000 + floor(random() * 900000))::int::text, 6, '0');
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.codigos_acesso WHERE codigo = c);
  END LOOP;
  RETURN c;
END $$;
CREATE OR REPLACE FUNCTION public._trg_codigo_aluno() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO public.codigos_acesso(aluno_id, codigo) VALUES (NEW.id, public._gerar_codigo());
  RETURN NEW;
END $$;
CREATE TRIGGER trg_codigo_aluno AFTER INSERT ON public.alunos FOR EACH ROW EXECUTE FUNCTION public._trg_codigo_aluno();
REVOKE EXECUTE ON FUNCTION public._gerar_codigo(), public._trg_codigo_aluno() FROM PUBLIC, anon, authenticated;

-- Limites por aluno/treino (iguais aos do app). Uma função por tabela: o PL/pgSQL
-- não para no primeiro AND, então NEW.treino_id quebraria no gatilho de `treinos`.
CREATE OR REPLACE FUNCTION public._trg_limite_treinos() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF (SELECT count(*) FROM public.treinos WHERE aluno_id = NEW.aluno_id) >= 12 THEN
    RAISE EXCEPTION 'Cada aluno pode ter até 12 treinos.';
  END IF;
  RETURN NEW;
END $$;
CREATE OR REPLACE FUNCTION public._trg_limite_itens() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF (SELECT count(*) FROM public.treino_itens WHERE treino_id = NEW.treino_id) >= 30 THEN
    RAISE EXCEPTION 'Cada treino pode ter até 30 exercícios.';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_limite_treinos BEFORE INSERT ON public.treinos FOR EACH ROW EXECUTE FUNCTION public._trg_limite_treinos();
CREATE TRIGGER trg_limite_itens   BEFORE INSERT ON public.treino_itens FOR EACH ROW EXECUTE FUNCTION public._trg_limite_itens();
REVOKE EXECUTE ON FUNCTION public._trg_limite_treinos(), public._trg_limite_itens() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------
-- PRIVILÉGIOS DE TABELA + RLS
-- ---------------------------------------------------------------------
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
REVOKE TRUNCATE, TRIGGER, REFERENCES ON ALL TABLES IN SCHEMA public FROM authenticated;
REVOKE ALL ON public.tentativas, public.codigos_acesso, public.vinculos, public.push_inscricoes FROM authenticated;
GRANT SELECT ON public.codigos_acesso, public.vinculos, public.push_inscricoes TO authenticated;
-- personal: o próprio Personal lê e muda só o nome
REVOKE INSERT, DELETE, UPDATE ON public.personal FROM authenticated;
GRANT UPDATE (nome) ON public.personal TO authenticated;
-- sessões e séries: o app só LÊ; grava pelas RPCs abaixo
REVOKE INSERT, UPDATE, DELETE ON public.sessoes, public.series_feitas FROM authenticated;

ALTER TABLE public.personal        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.alunos          ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.codigos_acesso  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vinculos        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.exercicios      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.treinos         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.treino_itens    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sessoes         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.series_feitas   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.push_inscricoes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tentativas      ENABLE ROW LEVEL SECURITY;   -- sem política: só servidor

-- personal: só ele mesmo; o aluno lê o nome pela RPC meu_personal_nome()
CREATE POLICY personal_sel ON public.personal FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));
CREATE POLICY personal_upd ON public.personal FOR UPDATE TO authenticated USING (user_id = (SELECT auth.uid())) WITH CHECK (user_id = (SELECT auth.uid()));

-- alunos: Personal tudo; aluno lê a própria linha (o front não pede `obs`;
-- para esconder de vez, o aluno usa a view abaixo — ver nota de colunas)
CREATE POLICY alunos_sel ON public.alunos FOR SELECT TO authenticated USING ((SELECT public.eh_personal()) OR id = (SELECT public.meu_aluno_id()));
CREATE POLICY alunos_ins ON public.alunos FOR INSERT TO authenticated WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY alunos_upd ON public.alunos FOR UPDATE TO authenticated USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY alunos_del ON public.alunos FOR DELETE TO authenticated USING ((SELECT public.eh_personal()));
-- A anotação `obs` é privada do Personal: o aluno não pode ler essa coluna.
REVOKE SELECT ON public.alunos FROM authenticated;
GRANT SELECT (id, nome, objetivo, treino_ate, ativo, criado_em) ON public.alunos TO authenticated;
-- O Personal lê `obs` pela RPC alunos_do_personal() (abaixo).

CREATE POLICY codigos_sel ON public.codigos_acesso FOR SELECT TO authenticated USING ((SELECT public.eh_personal()));
CREATE POLICY vinculos_sel ON public.vinculos FOR SELECT TO authenticated USING ((SELECT public.eh_personal()) OR user_id = (SELECT auth.uid()));

-- biblioteca: Personal escreve; qualquer usuário ligado (Personal ou aluno ativo) lê
CREATE POLICY ex_sel ON public.exercicios FOR SELECT TO authenticated USING ((SELECT public.eh_personal()) OR (SELECT public.meu_aluno_id()) IS NOT NULL);
CREATE POLICY ex_ins ON public.exercicios FOR INSERT TO authenticated WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY ex_upd ON public.exercicios FOR UPDATE TO authenticated USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY ex_del ON public.exercicios FOR DELETE TO authenticated USING ((SELECT public.eh_personal()));

CREATE POLICY tr_sel ON public.treinos FOR SELECT TO authenticated USING ((SELECT public.eh_personal()) OR aluno_id = (SELECT public.meu_aluno_id()));
CREATE POLICY tr_ins ON public.treinos FOR INSERT TO authenticated WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY tr_upd ON public.treinos FOR UPDATE TO authenticated USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY tr_del ON public.treinos FOR DELETE TO authenticated USING ((SELECT public.eh_personal()));

CREATE POLICY it_sel ON public.treino_itens FOR SELECT TO authenticated USING (
  (SELECT public.eh_personal()) OR treino_id IN (SELECT t.id FROM public.treinos t WHERE t.aluno_id = (SELECT public.meu_aluno_id())));
CREATE POLICY it_ins ON public.treino_itens FOR INSERT TO authenticated WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY it_upd ON public.treino_itens FOR UPDATE TO authenticated USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY it_del ON public.treino_itens FOR DELETE TO authenticated USING ((SELECT public.eh_personal()));

CREATE POLICY ses_sel ON public.sessoes FOR SELECT TO authenticated USING ((SELECT public.eh_personal()) OR aluno_id = (SELECT public.meu_aluno_id()));
CREATE POLICY ser_sel ON public.series_feitas FOR SELECT TO authenticated USING (
  (SELECT public.eh_personal()) OR sessao_id IN (SELECT s.id FROM public.sessoes s WHERE s.aluno_id = (SELECT public.meu_aluno_id())));

CREATE POLICY push_sel ON public.push_inscricoes FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));

-- ---------------------------------------------------------------------
-- RPCs
-- ---------------------------------------------------------------------
-- Primeiro acesso (ANTES de ter conta, por isso aberta a anon): confere o código.
-- Devolve {ok, nome} (só o primeiro nome) ou {erro}. Limite: 10 erros em 15 min por IP.
-- O IP vem do cabeçalho que o Supabase repassa (cf-connecting-ip / x-forwarded-for).
-- Aviso esperado no advisor: anon_security_definer_function_executable.
CREATE OR REPLACE FUNCTION public.codigo_disponivel(p_codigo text) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_h json; v_ip text; v_aluno public.alunos; v_cod text := regexp_replace(coalesce(p_codigo,''), '\D', '', 'g');
BEGIN
  BEGIN v_h := current_setting('request.headers', true)::json; EXCEPTION WHEN others THEN v_h := NULL; END;
  v_ip := coalesce(v_h->>'cf-connecting-ip', split_part(coalesce(v_h->>'x-forwarded-for',''), ',', 1), 'sem-ip');
  DELETE FROM public.tentativas WHERE em < now() - interval '1 day';
  IF (SELECT count(*) FROM public.tentativas WHERE chave = 'codip:' || v_ip AND em > now() - interval '15 minutes') >= 10 THEN
    RETURN jsonb_build_object('erro','Muitas tentativas erradas. Espere 15 minutos e tente de novo.');
  END IF;
  IF length(v_cod) <> 6 THEN RETURN jsonb_build_object('erro','Digite os 6 números do código.'); END IF;
  SELECT a.* INTO v_aluno FROM public.codigos_acesso c JOIN public.alunos a ON a.id = c.aluno_id WHERE c.codigo = v_cod;
  IF NOT FOUND THEN
    INSERT INTO public.tentativas(chave) VALUES ('codip:' || v_ip);
    RETURN jsonb_build_object('erro','Código não encontrado. Confira com o seu Personal.');
  END IF;
  IF NOT v_aluno.ativo THEN RETURN jsonb_build_object('erro','Seu acesso está pausado. Fale com o seu Personal.'); END IF;
  IF EXISTS (SELECT 1 FROM public.vinculos WHERE aluno_id = v_aluno.id) THEN
    RETURN jsonb_build_object('erro','Este código já foi usado para criar uma conta. Entre com e-mail e senha ou toque em "Esqueci a senha".');
  END IF;
  RETURN jsonb_build_object('ok', true, 'nome', split_part(v_aluno.nome, ' ', 1));
END $$;

-- Gatilho do Auth: conta nova criada com options.data.codigo → liga ao aluno (se o código vale e o aluno ainda não tem conta)
CREATE OR REPLACE FUNCTION public._ligar_conta_nova() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_aluno uuid;
BEGIN
  SELECT c.aluno_id INTO v_aluno FROM public.codigos_acesso c JOIN public.alunos a ON a.id = c.aluno_id
   WHERE c.codigo = regexp_replace(coalesce(NEW.raw_user_meta_data->>'codigo',''), '\D', '', 'g') AND a.ativo
     AND NOT EXISTS (SELECT 1 FROM public.vinculos v WHERE v.aluno_id = a.id);
  IF v_aluno IS NOT NULL THEN
    INSERT INTO public.vinculos(user_id, aluno_id) VALUES (NEW.id, v_aluno) ON CONFLICT DO NOTHING;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_ligar_conta_nova AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public._ligar_conta_nova();
REVOKE EXECUTE ON FUNCTION public._ligar_conta_nova() FROM PUBLIC, anon, authenticated;

-- Reserva: liga a conta já logada (sem aluno) ao aluno do código.
-- Devolve {aluno_id} ou {erro}; não usa RAISE em código errado (o RAISE desfaria o registro da tentativa).
CREATE OR REPLACE FUNCTION public.claim_code(p_codigo text) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_uid uuid := auth.uid(); v_aluno uuid; v_ativo boolean;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('erro','Sessão expirada. Abra o app de novo.'); END IF;
  DELETE FROM public.tentativas WHERE em < now() - interval '1 day';
  IF (SELECT count(*) FROM public.tentativas WHERE chave = 'codigo:' || v_uid AND em > now() - interval '15 minutes') >= 5 THEN
    RETURN jsonb_build_object('erro','Muitas tentativas erradas. Espere 15 minutos e tente de novo.');
  END IF;
  SELECT c.aluno_id, a.ativo INTO v_aluno, v_ativo
    FROM public.codigos_acesso c JOIN public.alunos a ON a.id = c.aluno_id
   WHERE c.codigo = regexp_replace(coalesce(p_codigo,''), '\D', '', 'g');
  IF v_aluno IS NULL THEN
    INSERT INTO public.tentativas(chave) VALUES ('codigo:' || v_uid);
    RETURN jsonb_build_object('erro','Código não encontrado. Confira com o seu Personal.');
  END IF;
  IF NOT v_ativo THEN RETURN jsonb_build_object('erro','Seu acesso está pausado. Fale com o seu Personal.'); END IF;
  IF public.eh_personal() THEN RETURN jsonb_build_object('erro','A conta do Personal não pode virar aluno.'); END IF;
  IF EXISTS (SELECT 1 FROM public.vinculos WHERE aluno_id = v_aluno AND user_id <> v_uid) THEN
    RETURN jsonb_build_object('erro','Este código já foi usado para criar uma conta. Fale com o seu Personal.');
  END IF;
  INSERT INTO public.vinculos(user_id, aluno_id) VALUES (v_uid, v_aluno)
    ON CONFLICT (user_id) DO UPDATE SET aluno_id = EXCLUDED.aluno_id, criado_em = now();
  RETURN jsonb_build_object('aluno_id', v_aluno);
END $$;

-- Personal: lista de alunos com a anotação privada, o código e a conta (e-mail e se já confirmou)
CREATE OR REPLACE FUNCTION public.alunos_do_personal() RETURNS TABLE(id uuid, nome text, objetivo text, obs text, treino_ate date, ativo boolean, criado_em timestamptz, codigo char(6), conta_email text, conta_ok boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.eh_personal() THEN RAISE EXCEPTION 'Só o Personal pode fazer isso.'; END IF;
  RETURN QUERY SELECT a.id, a.nome, a.objetivo, a.obs, a.treino_ate, a.ativo, a.criado_em, c.codigo,
      u.email::text, (u.email_confirmed_at IS NOT NULL)
    FROM public.alunos a
    LEFT JOIN public.codigos_acesso c ON c.aluno_id = a.id
    LEFT JOIN public.vinculos v ON v.aluno_id = a.id
    LEFT JOIN auth.users u ON u.id = v.user_id
   ORDER BY a.nome;
END $$;

-- Personal: desvincula a conta do aluno (apaga a conta do Auth; o aluno cria outra com o código).
CREATE OR REPLACE FUNCTION public.desvincular_aluno(p_aluno uuid) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.eh_personal() THEN RAISE EXCEPTION 'Só o Personal pode fazer isso.'; END IF;
  DELETE FROM auth.users u USING public.vinculos v
   WHERE v.aluno_id = p_aluno AND u.id = v.user_id
     AND NOT EXISTS (SELECT 1 FROM public.personal p WHERE p.user_id = u.id);
END $$;

-- Personal: novo código (o antigo deixa de valer para novos aparelhos)
CREATE OR REPLACE FUNCTION public.novo_codigo(p_aluno uuid) RETURNS char(6)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE c char(6);
BEGIN
  IF NOT public.eh_personal() THEN RAISE EXCEPTION 'Só o Personal pode fazer isso.'; END IF;
  c := public._gerar_codigo();
  UPDATE public.codigos_acesso SET codigo = c WHERE aluno_id = p_aluno;
  IF NOT FOUND THEN RAISE EXCEPTION 'Aluno não encontrado.'; END IF;
  RETURN c;
END $$;

-- Aluno: nome do Personal (saudação)
CREATE OR REPLACE FUNCTION public.meu_personal_nome() RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT nome FROM public.personal WHERE (SELECT public.meu_aluno_id()) IS NOT NULL OR public.eh_personal() LIMIT 1;
$$;

-- Aluno: começa um treino (devolve a sessão aberta se já houver uma).
-- Treino esquecido aberto há mais de 6 h é fechado (se teve série) ou apagado.
CREATE OR REPLACE FUNCTION public.iniciar_sessao(p_treino uuid) RETURNS public.sessoes
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_aluno uuid := public.meu_aluno_id(); v_t public.treinos; v_s public.sessoes;
BEGIN
  IF v_aluno IS NULL THEN RAISE EXCEPTION 'Entre com a sua conta.'; END IF;
  SELECT * INTO v_t FROM public.treinos WHERE id = p_treino AND aluno_id = v_aluno;
  IF NOT FOUND THEN RAISE EXCEPTION 'Treino não encontrado.'; END IF;
  UPDATE public.sessoes s SET status = 'feito', fim = (SELECT max(feito_em) FROM public.series_feitas f WHERE f.sessao_id = s.id)
   WHERE s.aluno_id = v_aluno AND s.status = 'andamento' AND s.inicio < now() - interval '6 hours'
     AND EXISTS (SELECT 1 FROM public.series_feitas f WHERE f.sessao_id = s.id);
  DELETE FROM public.sessoes WHERE aluno_id = v_aluno AND status = 'andamento' AND inicio < now() - interval '6 hours';
  SELECT * INTO v_s FROM public.sessoes WHERE aluno_id = v_aluno AND status = 'andamento';
  IF FOUND THEN RETURN v_s; END IF;
  INSERT INTO public.sessoes(aluno_id, treino_id, treino_nome)
    VALUES (v_aluno, v_t.id, left(v_t.nome || CASE WHEN v_t.foco <> '' THEN ' · ' || v_t.foco ELSE '' END, 130))
    RETURNING * INTO v_s;
  RETURN v_s;
END $$;

-- Aluno: marca/desmarca uma série (só na própria sessão em andamento, só item do treino dela)
CREATE OR REPLACE FUNCTION public.marcar_serie(p_sessao uuid, p_item uuid, p_serie int, p_carga numeric, p_reps int, p_feito boolean) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_s public.sessoes; v_it public.treino_itens; v_nome text;
BEGIN
  SELECT * INTO v_s FROM public.sessoes WHERE id = p_sessao AND aluno_id = public.meu_aluno_id();
  IF NOT FOUND THEN RAISE EXCEPTION 'Treino não encontrado.'; END IF;
  IF v_s.status <> 'andamento' THEN RAISE EXCEPTION 'Este treino já foi finalizado.'; END IF;
  SELECT * INTO v_it FROM public.treino_itens WHERE id = p_item AND treino_id = v_s.treino_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Exercício não está neste treino.'; END IF;
  IF p_serie NOT BETWEEN 1 AND 20 THEN RAISE EXCEPTION 'Série inválida.'; END IF;
  DELETE FROM public.series_feitas WHERE sessao_id = p_sessao AND item_id = p_item AND serie = p_serie;
  IF p_feito THEN
    IF p_carga IS NOT NULL AND p_carga NOT BETWEEN 0 AND 999 THEN RAISE EXCEPTION 'Carga: de 0 a 999 kg.'; END IF;
    IF p_reps  IS NOT NULL AND p_reps  NOT BETWEEN 0 AND 999 THEN RAISE EXCEPTION 'Repetições: de 0 a 999.'; END IF;
    SELECT nome INTO v_nome FROM public.exercicios WHERE id = v_it.exercicio_id;
    INSERT INTO public.series_feitas(sessao_id, item_id, exercicio_id, exercicio_nome, serie, carga, reps)
      VALUES (p_sessao, p_item, v_it.exercicio_id, coalesce(v_nome,''), p_serie, p_carga, p_reps);
  END IF;
END $$;

-- Aluno: finaliza o treino e avisa o Personal (push)
CREATE OR REPLACE FUNCTION public.finalizar_sessao(p_sessao uuid, p_esforco int, p_comentario text) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_s public.sessoes; v_nome text;
BEGIN
  SELECT * INTO v_s FROM public.sessoes WHERE id = p_sessao AND aluno_id = public.meu_aluno_id();
  IF NOT FOUND THEN RAISE EXCEPTION 'Treino não encontrado.'; END IF;
  IF v_s.status <> 'andamento' THEN RAISE EXCEPTION 'Este treino já foi finalizado.'; END IF;
  IF p_esforco IS NOT NULL AND p_esforco NOT BETWEEN 1 AND 5 THEN RAISE EXCEPTION 'Escolha como foi o treino.'; END IF;
  IF char_length(coalesce(p_comentario,'')) > 300 THEN RAISE EXCEPTION 'O comentário pode ter no máximo 300 caracteres.'; END IF;
  UPDATE public.sessoes SET status = 'feito', fim = now(), esforco = p_esforco, comentario = coalesce(trim(p_comentario),'') WHERE id = p_sessao;
  SELECT nome INTO v_nome FROM public.alunos WHERE id = v_s.aluno_id;
  PERFORM public._avisar_personal('Treino concluído 💪', left(v_nome || ' terminou o ' || v_s.treino_nome ||
    CASE WHEN coalesce(p_comentario,'') <> '' THEN ': "' || trim(p_comentario) || '"' ELSE '' END, 200));
END $$;

-- Aluno: cancela o treino em andamento (apaga as séries marcadas)
CREATE OR REPLACE FUNCTION public.descartar_sessao(p_sessao uuid) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  DELETE FROM public.sessoes WHERE id = p_sessao AND aluno_id = public.meu_aluno_id() AND status = 'andamento';
  IF NOT FOUND THEN RAISE EXCEPTION 'Treino não encontrado ou já finalizado.'; END IF;
END $$;

-- Push: inscrever / remover o aparelho (só serviços de push dos navegadores; até 10 aparelhos por conta)
CREATE OR REPLACE FUNCTION public.registrar_push(p_endpoint text, p_p256dh text, p_auth text) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sessão expirada.'; END IF;
  IF p_endpoint !~ '^https://([a-z0-9-]+\.)*(push\.apple\.com|fcm\.googleapis\.com|android\.googleapis\.com|updates\.push\.services\.mozilla\.com|notify\.windows\.com)/' THEN
    RAISE EXCEPTION 'Serviço de avisos não reconhecido.';
  END IF;
  INSERT INTO public.push_inscricoes(endpoint, user_id, p256dh, auth) VALUES (p_endpoint, auth.uid(), p_p256dh, p_auth)
    ON CONFLICT (endpoint) DO UPDATE SET user_id = auth.uid(), p256dh = EXCLUDED.p256dh, auth = EXCLUDED.auth, criado_em = now();
  DELETE FROM public.push_inscricoes WHERE user_id = auth.uid() AND endpoint IN (
    SELECT endpoint FROM public.push_inscricoes WHERE user_id = auth.uid() ORDER BY criado_em DESC OFFSET 10);
END $$;
CREATE OR REPLACE FUNCTION public.remover_push(p_endpoint text) RETURNS void
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = public AS $$
  DELETE FROM public.push_inscricoes WHERE endpoint = p_endpoint AND user_id = auth.uid();
$$;

-- Interna: dispara push para o Personal pela Edge Function `push` (pg_net). PENDENTE: criar a função e os segredos.
CREATE OR REPLACE FUNCTION public._avisar_personal(p_titulo text, p_corpo text) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  -- Quando a Edge Function existir:
  -- PERFORM net.http_post(url := '<SUPABASE_URL>/functions/v1/push',
  --   headers := jsonb_build_object('Content-Type','application/json','x-webhook-key',(SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name='webhook_key')),
  --   body := jsonb_build_object('user_id',(SELECT user_id FROM public.personal LIMIT 1),'title',p_titulo,'body',p_corpo,'url','./?aba=inicio'));
  RETURN;
END $$;

-- Privilégios das RPCs: nada para PUBLIC/anon; o app (authenticated) executa; internas sem GRANT
REVOKE EXECUTE ON FUNCTION
  public.codigo_disponivel(text), public.desvincular_aluno(uuid),
  public.claim_code(text), public.alunos_do_personal(), public.novo_codigo(uuid), public.meu_personal_nome(),
  public.iniciar_sessao(uuid), public.marcar_serie(uuid, uuid, int, numeric, int, boolean),
  public.finalizar_sessao(uuid, int, text), public.descartar_sessao(uuid),
  public.registrar_push(text, text, text), public.remover_push(text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
  public.codigo_disponivel(text), public.desvincular_aluno(uuid),
  public.claim_code(text), public.alunos_do_personal(), public.novo_codigo(uuid), public.meu_personal_nome(),
  public.iniciar_sessao(uuid), public.marcar_serie(uuid, uuid, int, numeric, int, boolean),
  public.finalizar_sessao(uuid, int, text), public.descartar_sessao(uuid),
  public.registrar_push(text, text, text), public.remover_push(text)
  TO authenticated;
REVOKE EXECUTE ON FUNCTION public._avisar_personal(text, text) FROM PUBLIC, anon, authenticated;
-- Única exceção aberta a quem ainda não tem conta: conferir o código no primeiro acesso
GRANT EXECUTE ON FUNCTION public.codigo_disponivel(text) TO anon;

-- ---------------------------------------------------------------------
-- CONFIGURAÇÃO DO AUTH (no painel do Supabase, não é SQL)
--   * Email: ligado, "Confirm email" ligado; Anonymous sign-ins DESLIGADO.
--   * Senha: mínimo 8, "letters and digits" (igual ao app).
--   * Site URL e Redirect URLs: https://teamdaniloluizconsultoria-png.github.io/treino-do-personal/ (e /**).
--   * SMTP próprio (o SMTP padrão do Supabase só manda para a equipe do projeto e
--     poucos por hora): ex. Resend, como no Diário. Modelos em português em
--     supabase/templates/ (confirmar-email.html e recuperar-senha.html).
--   * Limites de e-mail/cadastro do Auth nos padrões; CAPTCHA (Turnstile) se houver abuso.
-- ---------------------------------------------------------------------

-- ---------------------------------------------------------------------
-- STORAGE (GIFs e vídeos dos exercícios)
-- Bucket público "midias" (leitura pelo link), até 15 MB, só GIF/imagem/vídeo.
-- Escrita só do Personal.
-- ---------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('midias', 'midias', true, 15728640, ARRAY['image/gif','image/png','image/jpeg','image/webp','video/mp4','video/webm','video/quicktime'])
ON CONFLICT (id) DO NOTHING;
CREATE POLICY midias_ins ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'midias' AND (SELECT public.eh_personal()));
CREATE POLICY midias_upd ON storage.objects FOR UPDATE TO authenticated USING (bucket_id = 'midias' AND (SELECT public.eh_personal())) WITH CHECK (bucket_id = 'midias' AND (SELECT public.eh_personal()));
CREATE POLICY midias_del ON storage.objects FOR DELETE TO authenticated USING (bucket_id = 'midias' AND (SELECT public.eh_personal()));

-- =====================================================================
-- MELHORIAS v2 (2026-12-12): agenda, modelos, avaliação física, mensagens,
-- treino sem internet (ids do celular) e avisos no celular (push).
-- =====================================================================
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_cron;

-- ---------- agenda: dias da semana de cada treino (0 = domingo … 6 = sábado)
ALTER TABLE public.treinos ADD COLUMN dias smallint[] NOT NULL DEFAULT '{}'
  CHECK (dias <@ ARRAY[0,1,2,3,4,5,6]::smallint[]);

-- ---------- modelos de treino (só o Personal)
CREATE TABLE public.modelos (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nome       text NOT NULL CHECK (char_length(nome) BETWEEN 1 AND 60),
  obs        text NOT NULL DEFAULT '' CHECK (char_length(obs) <= 300),
  criado_em  timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.treinos ALTER COLUMN aluno_id DROP NOT NULL;
ALTER TABLE public.treinos ADD COLUMN modelo_id uuid REFERENCES public.modelos(id) ON DELETE CASCADE;
ALTER TABLE public.treinos ADD CONSTRAINT treinos_um_dono CHECK ((aluno_id IS NULL) <> (modelo_id IS NULL));
CREATE INDEX treinos_modelo ON public.treinos(modelo_id);
CREATE OR REPLACE FUNCTION public._trg_limite_treinos() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NEW.aluno_id IS NOT NULL AND (SELECT count(*) FROM public.treinos WHERE aluno_id = NEW.aluno_id) >= 12 THEN
    RAISE EXCEPTION 'Cada aluno pode ter até 12 treinos.';
  END IF;
  IF NEW.modelo_id IS NOT NULL AND (SELECT count(*) FROM public.treinos WHERE modelo_id = NEW.modelo_id) >= 12 THEN
    RAISE EXCEPTION 'Cada modelo pode ter até 12 treinos.';
  END IF;
  RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION public._trg_limite_treinos() FROM PUBLIC, anon, authenticated;
ALTER TABLE public.modelos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.modelos FROM anon;
REVOKE TRUNCATE, TRIGGER, REFERENCES ON public.modelos FROM authenticated;
CREATE POLICY mod_sel ON public.modelos FOR SELECT TO authenticated USING ((SELECT public.eh_personal()));
CREATE POLICY mod_ins ON public.modelos FOR INSERT TO authenticated WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY mod_upd ON public.modelos FOR UPDATE TO authenticated USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY mod_del ON public.modelos FOR DELETE TO authenticated USING ((SELECT public.eh_personal()));

-- ---------- avaliação física
CREATE TABLE public.avaliacoes (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  aluno_id    uuid NOT NULL REFERENCES public.alunos(id) ON DELETE CASCADE,
  data        date NOT NULL DEFAULT current_date,
  peso        numeric(5,2) CHECK (peso BETWEEN 20 AND 400),
  altura      smallint CHECK (altura BETWEEN 100 AND 250),
  gordura     numeric(4,1) CHECK (gordura BETWEEN 2 AND 70),
  peito       numeric(5,1) CHECK (peito BETWEEN 10 AND 250),
  cintura     numeric(5,1) CHECK (cintura BETWEEN 10 AND 250),
  quadril     numeric(5,1) CHECK (quadril BETWEEN 10 AND 250),
  braco       numeric(5,1) CHECK (braco BETWEEN 10 AND 250),
  coxa        numeric(5,1) CHECK (coxa BETWEEN 10 AND 250),
  panturrilha numeric(5,1) CHECK (panturrilha BETWEEN 10 AND 250),
  obs         text NOT NULL DEFAULT '' CHECK (char_length(obs) <= 500),
  fotos       text[] NOT NULL DEFAULT '{}' CHECK (cardinality(fotos) <= 4),
  criado_em   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX avaliacoes_aluno ON public.avaliacoes(aluno_id, data DESC);
ALTER TABLE public.avaliacoes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.avaliacoes FROM anon;
REVOKE TRUNCATE, TRIGGER, REFERENCES ON public.avaliacoes FROM authenticated;
CREATE POLICY av_sel ON public.avaliacoes FOR SELECT TO authenticated USING ((SELECT public.eh_personal()) OR aluno_id = (SELECT public.meu_aluno_id()));
CREATE POLICY av_ins ON public.avaliacoes FOR INSERT TO authenticated WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY av_upd ON public.avaliacoes FOR UPDATE TO authenticated USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY av_del ON public.avaliacoes FOR DELETE TO authenticated USING ((SELECT public.eh_personal()));
-- fotos da avaliação: bucket PRIVADO; caminho <aluno_id>/<arquivo>; o aluno só lê a própria pasta
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('avaliacoes', 'avaliacoes', false, 10485760, ARRAY['image/jpeg','image/png','image/webp','image/heic','image/heif'])
ON CONFLICT (id) DO NOTHING;
CREATE POLICY avf_sel ON storage.objects FOR SELECT TO authenticated USING (bucket_id = 'avaliacoes' AND ((SELECT public.eh_personal()) OR (storage.foldername(name))[1] = (SELECT public.meu_aluno_id())::text));
CREATE POLICY avf_ins ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'avaliacoes' AND (SELECT public.eh_personal()));
CREATE POLICY avf_upd ON storage.objects FOR UPDATE TO authenticated USING (bucket_id = 'avaliacoes' AND (SELECT public.eh_personal())) WITH CHECK (bucket_id = 'avaliacoes' AND (SELECT public.eh_personal()));
CREATE POLICY avf_del ON storage.objects FOR DELETE TO authenticated USING (bucket_id = 'avaliacoes' AND (SELECT public.eh_personal()));

-- ---------- mensagens (recados entre o Personal e cada aluno)
CREATE TABLE public.mensagens (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  aluno_id   uuid NOT NULL REFERENCES public.alunos(id) ON DELETE CASCADE,
  de         text NOT NULL CHECK (de IN ('personal','aluno')),
  texto      text NOT NULL CHECK (char_length(texto) BETWEEN 1 AND 500),
  criado_em  timestamptz NOT NULL DEFAULT now(),
  lida_em    timestamptz
);
CREATE INDEX mensagens_aluno ON public.mensagens(aluno_id, criado_em DESC);
ALTER TABLE public.mensagens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.mensagens FROM anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER, REFERENCES ON public.mensagens FROM authenticated;
GRANT SELECT ON public.mensagens TO authenticated;
CREATE POLICY msg_sel ON public.mensagens FOR SELECT TO authenticated USING ((SELECT public.eh_personal()) OR aluno_id = (SELECT public.meu_aluno_id()));

-- ---------- avisos pendentes de "treino atualizado" (agrupa várias mudanças em um aviso)
CREATE TABLE public.avisos_treino (
  aluno_id     uuid PRIMARY KEY REFERENCES public.alunos(id) ON DELETE CASCADE,
  alterado_em  timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.avisos_treino ENABLE ROW LEVEL SECURITY;   -- sem política: só servidor
REVOKE ALL ON public.avisos_treino FROM anon, authenticated;

-- ---------- PUSH: segredos no Vault, disparo pela Edge Function "push"
-- chave que a Edge Function exige (gerada aqui, ninguém vê)
SELECT vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'), 'webhook_key', 'Chave interna banco → Edge Function push');

CREATE OR REPLACE FUNCTION public._push_config() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object(
    'webhook_key', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'webhook_key'),
    'vapid_publica', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'vapid_publica'),
    'vapid_privada', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'vapid_privada'));
$$;
-- chamada só pela Edge Function (service_role) na primeira vez: guarda o par VAPID gerado lá
CREATE OR REPLACE FUNCTION public._push_guardar_vapid(p_publica text, p_privada text) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM vault.secrets WHERE name = 'vapid_privada') THEN RETURN; END IF;
  PERFORM vault.create_secret(p_publica, 'vapid_publica', 'Chave pública VAPID (avisos push)');
  PERFORM vault.create_secret(p_privada, 'vapid_privada', 'Chave privada VAPID (avisos push)');
END $$;
REVOKE EXECUTE ON FUNCTION public._push_config(), public._push_guardar_vapid(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._push_config(), public._push_guardar_vapid(text, text) TO service_role;

-- o app pega a chave pública para inscrever o celular
CREATE OR REPLACE FUNCTION public.vapid_publica() RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'vapid_publica';
$$;

-- dispara o aviso (assíncrono, pg_net) para uma lista de usuários
CREATE OR REPLACE FUNCTION public._disparar_push(p_usuarios uuid[], p_titulo text, p_corpo text, p_url text DEFAULT './', p_tag text DEFAULT NULL) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_chave text;
BEGIN
  IF p_usuarios IS NULL OR cardinality(p_usuarios) = 0 THEN RETURN; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.push_inscricoes WHERE user_id = ANY(p_usuarios)) THEN RETURN; END IF;
  SELECT decrypted_secret INTO v_chave FROM vault.decrypted_secrets WHERE name = 'webhook_key';
  PERFORM net.http_post(
    url := 'https://yzhuxcjvjoofonzehgog.supabase.co/functions/v1/push',
    headers := jsonb_build_object('Content-Type','application/json','x-webhook-key',v_chave),
    body := jsonb_build_object('user_ids', to_jsonb(p_usuarios), 'title', left(p_titulo,80), 'body', left(p_corpo,240), 'url', p_url, 'tag', p_tag),
    timeout_milliseconds := 8000);
END $$;
REVOKE EXECUTE ON FUNCTION public._disparar_push(uuid[], text, text, text, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._contas_do_aluno(p_aluno uuid) RETURNS uuid[]
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT coalesce(array_agg(v.user_id), '{}') FROM public.vinculos v JOIN public.alunos a ON a.id = v.aluno_id WHERE v.aluno_id = p_aluno AND a.ativo;
$$;
REVOKE EXECUTE ON FUNCTION public._contas_do_aluno(uuid) FROM PUBLIC, anon, authenticated;

-- aviso ao Personal (treino concluído)
CREATE OR REPLACE FUNCTION public._avisar_personal(p_titulo text, p_corpo text) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  PERFORM public._disparar_push(ARRAY(SELECT user_id FROM public.personal), p_titulo, p_corpo, './', 'treino');
END $$;
REVOKE EXECUTE ON FUNCTION public._avisar_personal(text, text) FROM PUBLIC, anon, authenticated;

-- teste: manda um aviso para os aparelhos do próprio usuário (5 a cada 15 min)
CREATE OR REPLACE FUNCTION public.testar_push() RETURNS text
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Sessão expirada.'; END IF;
  IF (SELECT count(*) FROM public.tentativas WHERE chave = 'pushteste:' || v_uid AND em > now() - interval '15 minutes') >= 5 THEN
    RAISE EXCEPTION 'Muitos testes seguidos. Espere alguns minutos.';
  END IF;
  INSERT INTO public.tentativas(chave) VALUES ('pushteste:' || v_uid);
  IF NOT EXISTS (SELECT 1 FROM public.push_inscricoes WHERE user_id = v_uid) THEN RETURN 'sem_aparelho'; END IF;
  PERFORM public._disparar_push(ARRAY[v_uid], 'Treino do Dia', 'Teste: os avisos estão funcionando ✓', './', 'teste');
  RETURN 'ok';
END $$;

-- ---------- mensagens: enviar e marcar como lidas
CREATE OR REPLACE FUNCTION public.enviar_mensagem(p_aluno uuid, p_texto text, p_id uuid DEFAULT NULL) RETURNS public.mensagens
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_uid uuid := auth.uid(); v_de text; v_aluno uuid; v_m public.mensagens; v_nome text; v_txt text := trim(coalesce(p_texto,''));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Sessão expirada.'; END IF;
  IF public.eh_personal() THEN
    v_de := 'personal'; v_aluno := p_aluno;
    IF NOT EXISTS (SELECT 1 FROM public.alunos WHERE id = v_aluno) THEN RAISE EXCEPTION 'Aluno não encontrado.'; END IF;
  ELSE
    v_de := 'aluno'; v_aluno := public.meu_aluno_id();
    IF v_aluno IS NULL OR (p_aluno IS NOT NULL AND p_aluno <> v_aluno) THEN RAISE EXCEPTION 'Você não tem permissão para fazer isso.'; END IF;
  END IF;
  IF char_length(v_txt) = 0 THEN RAISE EXCEPTION 'Escreva a mensagem.'; END IF;
  IF char_length(v_txt) > 500 THEN RAISE EXCEPTION 'A mensagem pode ter no máximo 500 caracteres.'; END IF;
  IF p_id IS NOT NULL THEN
    SELECT * INTO v_m FROM public.mensagens WHERE id = p_id AND aluno_id = v_aluno;
    IF FOUND THEN RETURN v_m; END IF;
  END IF;
  IF (SELECT count(*) FROM public.tentativas WHERE chave = 'msg:' || v_uid AND em > now() - interval '15 minutes') >= 40 THEN
    RAISE EXCEPTION 'Muitas mensagens seguidas. Espere alguns minutos.';
  END IF;
  INSERT INTO public.tentativas(chave) VALUES ('msg:' || v_uid);
  INSERT INTO public.mensagens(id, aluno_id, de, texto) VALUES (coalesce(p_id, gen_random_uuid()), v_aluno, v_de, v_txt) RETURNING * INTO v_m;
  SELECT nome INTO v_nome FROM public.alunos WHERE id = v_aluno;
  IF v_de = 'personal' THEN
    PERFORM public._disparar_push(public._contas_do_aluno(v_aluno), 'Mensagem do seu Personal 💬', left(v_txt, 200), './?aba=mensagens', 'msg');
  ELSE
    PERFORM public._disparar_push(ARRAY(SELECT user_id FROM public.personal), split_part(v_nome,' ',1) || ' 💬', left(v_txt, 200), './', 'msg-' || v_aluno);
  END IF;
  RETURN v_m;
END $$;
CREATE OR REPLACE FUNCTION public.marcar_lidas(p_aluno uuid) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF public.eh_personal() THEN
    UPDATE public.mensagens SET lida_em = now() WHERE aluno_id = p_aluno AND de = 'aluno' AND lida_em IS NULL;
  ELSIF public.meu_aluno_id() IS NOT NULL THEN
    UPDATE public.mensagens SET lida_em = now() WHERE aluno_id = public.meu_aluno_id() AND de = 'personal' AND lida_em IS NULL;
  END IF;
END $$;

-- ---------- treino sem internet: o celular cria o id da sessão e manda a hora real
DROP FUNCTION public.iniciar_sessao(uuid);
CREATE OR REPLACE FUNCTION public.iniciar_sessao(p_treino uuid, p_id uuid DEFAULT NULL, p_inicio timestamptz DEFAULT NULL) RETURNS public.sessoes
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_aluno uuid := public.meu_aluno_id(); v_t public.treinos; v_s public.sessoes;
  v_ini timestamptz := greatest(least(coalesce(p_inicio, now()), now()), now() - interval '12 hours');
BEGIN
  IF v_aluno IS NULL THEN RAISE EXCEPTION 'Entre com a sua conta.'; END IF;
  IF p_id IS NOT NULL THEN
    SELECT * INTO v_s FROM public.sessoes WHERE id = p_id AND aluno_id = v_aluno;
    IF FOUND THEN RETURN v_s; END IF;
  END IF;
  SELECT * INTO v_t FROM public.treinos WHERE id = p_treino AND aluno_id = v_aluno;
  IF NOT FOUND THEN RAISE EXCEPTION 'Treino não encontrado.'; END IF;
  UPDATE public.sessoes s SET status = 'feito', fim = (SELECT max(feito_em) FROM public.series_feitas f WHERE f.sessao_id = s.id)
   WHERE s.aluno_id = v_aluno AND s.status = 'andamento' AND s.inicio < now() - interval '6 hours'
     AND EXISTS (SELECT 1 FROM public.series_feitas f WHERE f.sessao_id = s.id);
  DELETE FROM public.sessoes WHERE aluno_id = v_aluno AND status = 'andamento' AND inicio < now() - interval '6 hours';
  SELECT * INTO v_s FROM public.sessoes WHERE aluno_id = v_aluno AND status = 'andamento';
  IF FOUND THEN RETURN v_s; END IF;
  INSERT INTO public.sessoes(id, aluno_id, treino_id, treino_nome, inicio)
    VALUES (coalesce(p_id, gen_random_uuid()), v_aluno, v_t.id, left(v_t.nome || CASE WHEN v_t.foco <> '' THEN ' · ' || v_t.foco ELSE '' END, 130), v_ini)
    RETURNING * INTO v_s;
  RETURN v_s;
END $$;
DROP FUNCTION public.finalizar_sessao(uuid, int, text);
CREATE OR REPLACE FUNCTION public.finalizar_sessao(p_sessao uuid, p_esforco int, p_comentario text, p_fim timestamptz DEFAULT NULL) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_s public.sessoes; v_nome text;
BEGIN
  SELECT * INTO v_s FROM public.sessoes WHERE id = p_sessao AND aluno_id = public.meu_aluno_id();
  IF NOT FOUND THEN RAISE EXCEPTION 'Treino não encontrado.'; END IF;
  IF v_s.status <> 'andamento' THEN RETURN; END IF;   -- já finalizado (pedido repetido): nada a fazer
  IF p_esforco IS NOT NULL AND p_esforco NOT BETWEEN 1 AND 5 THEN RAISE EXCEPTION 'Escolha como foi o treino.'; END IF;
  IF char_length(coalesce(p_comentario,'')) > 300 THEN RAISE EXCEPTION 'O comentário pode ter no máximo 300 caracteres.'; END IF;
  UPDATE public.sessoes SET status = 'feito', fim = greatest(v_s.inicio, least(coalesce(p_fim, now()), now())), esforco = p_esforco, comentario = coalesce(trim(p_comentario),'') WHERE id = p_sessao;
  SELECT nome INTO v_nome FROM public.alunos WHERE id = v_s.aluno_id;
  PERFORM public._avisar_personal('Treino concluído 💪', left(split_part(v_nome,' ',1) || ' terminou o ' || v_s.treino_nome ||
    CASE WHEN coalesce(p_comentario,'') <> '' THEN ': "' || trim(p_comentario) || '"' ELSE '' END, 200));
END $$;

REVOKE EXECUTE ON FUNCTION public.vapid_publica(), public.testar_push(), public.enviar_mensagem(uuid, text, uuid), public.marcar_lidas(uuid),
  public.iniciar_sessao(uuid, uuid, timestamptz), public.finalizar_sessao(uuid, int, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.vapid_publica(), public.testar_push(), public.enviar_mensagem(uuid, text, uuid), public.marcar_lidas(uuid),
  public.iniciar_sessao(uuid, uuid, timestamptz), public.finalizar_sessao(uuid, int, text, timestamptz) TO authenticated;

-- ---------- "seu treino foi atualizado": marca a mudança; o cron manda um aviso só, 3 min depois da última
CREATE OR REPLACE FUNCTION public._trg_treino_mudou() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_aluno uuid;
BEGIN
  IF TG_TABLE_NAME = 'treinos' THEN
    v_aluno := CASE WHEN TG_OP = 'DELETE' THEN OLD.aluno_id ELSE NEW.aluno_id END;
  ELSE
    SELECT t.aluno_id INTO v_aluno FROM public.treinos t WHERE t.id = CASE WHEN TG_OP = 'DELETE' THEN OLD.treino_id ELSE NEW.treino_id END;
  END IF;
  IF v_aluno IS NOT NULL AND public.eh_personal() THEN
    INSERT INTO public.avisos_treino(aluno_id, alterado_em) VALUES (v_aluno, now())
      ON CONFLICT (aluno_id) DO UPDATE SET alterado_em = now();
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER trg_treino_mudou AFTER INSERT OR UPDATE OR DELETE ON public.treinos FOR EACH ROW EXECUTE FUNCTION public._trg_treino_mudou();
CREATE TRIGGER trg_item_mudou AFTER INSERT OR UPDATE OR DELETE ON public.treino_itens FOR EACH ROW EXECUTE FUNCTION public._trg_treino_mudou();
REVOKE EXECUTE ON FUNCTION public._trg_treino_mudou() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._enviar_avisos_treino() RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE r record;
BEGIN
  FOR r IN DELETE FROM public.avisos_treino WHERE alterado_em < now() - interval '3 minutes' RETURNING aluno_id LOOP
    PERFORM public._disparar_push(public._contas_do_aluno(r.aluno_id), 'Seu treino foi atualizado ✏️', 'Seu Personal mexeu no seu treino. Toque para ver.', './', 'treino-atualizado');
  END LOOP;
END $$;
-- lembrete do dia: alunos com treino marcado para hoje (horário de Brasília) que ainda não treinaram hoje
CREATE OR REPLACE FUNCTION public._lembretes_do_dia() RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE r record; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; v_dow smallint := extract(dow FROM (now() AT TIME ZONE 'America/Sao_Paulo'))::smallint;
BEGIN
  FOR r IN
    SELECT DISTINCT ON (t.aluno_id) t.aluno_id, t.nome
      FROM public.treinos t JOIN public.alunos a ON a.id = t.aluno_id
     WHERE a.ativo AND v_dow = ANY(t.dias)
       AND NOT EXISTS (SELECT 1 FROM public.sessoes s WHERE s.aluno_id = t.aluno_id AND (s.inicio AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje)
     ORDER BY t.aluno_id, t.ordem
  LOOP
    PERFORM public._disparar_push(public._contas_do_aluno(r.aluno_id), 'Hoje é dia de ' || r.nome || ' 💪', 'Seu treino está pronto no app. Bom treino!', './', 'lembrete');
  END LOOP;
END $$;
REVOKE EXECUTE ON FUNCTION public._enviar_avisos_treino(), public._lembretes_do_dia() FROM PUBLIC, anon, authenticated;
SELECT cron.schedule('avisos-treino-atualizado', '*/5 * * * *', 'SELECT public._enviar_avisos_treino()');
SELECT cron.schedule('lembretes-do-dia', '0 10 * * *', 'SELECT public._lembretes_do_dia()');   -- 07:00 em Brasília
-- Depois desta migration: a Edge Function "push" (supabase/functions/push/index.ts,
-- verify_jwt = false) foi publicada e chamada uma vez com {"acao":"iniciar"} para gerar o
-- par VAPID (guardado no Vault como vapid_publica / vapid_privada).

-- =====================================================================
-- MELHORIAS v3 (2026-12-12): anamnese, dobras cutâneas, relato de dor,
-- foto/vídeo nos recados e financeiro (mensalidades).
-- =====================================================================

-- ---------- anamnese (uma por aluno). Escrita só pela RPC salvar_anamnese
CREATE TABLE public.anamneses (
  aluno_id       uuid PRIMARY KEY REFERENCES public.alunos(id) ON DELETE CASCADE,
  nascimento     date,
  sexo           text CHECK (sexo IN ('F','M')),
  parq           boolean[] NOT NULL DEFAULT '{}' CHECK (cardinality(parq) <= 7),
  respostas      jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(respostas) = 'object' AND pg_column_size(respostas) <= 8000),
  atualizado_em  timestamptz NOT NULL DEFAULT now(),
  atualizado_por text NOT NULL DEFAULT 'aluno' CHECK (atualizado_por IN ('aluno','personal'))
);
ALTER TABLE public.anamneses ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.anamneses FROM anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER, REFERENCES ON public.anamneses FROM authenticated;
GRANT SELECT ON public.anamneses TO authenticated;
CREATE POLICY ana_sel ON public.anamneses FOR SELECT TO authenticated USING ((SELECT public.eh_personal()) OR aluno_id = (SELECT public.meu_aluno_id()));

CREATE OR REPLACE FUNCTION public.salvar_anamnese(p_aluno uuid, p_dados jsonb) RETURNS public.anamneses
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_aluno uuid; v_por text; v_nasc date; v_sexo text; v_parq boolean[]; v_resp jsonb := '{}'; k text; v text; r public.anamneses;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sessão expirada.'; END IF;
  IF public.eh_personal() THEN v_aluno := p_aluno; v_por := 'personal';
    IF NOT EXISTS (SELECT 1 FROM public.alunos WHERE id = v_aluno) THEN RAISE EXCEPTION 'Aluno não encontrado.'; END IF;
  ELSE v_aluno := public.meu_aluno_id(); v_por := 'aluno';
    IF v_aluno IS NULL OR (p_aluno IS NOT NULL AND p_aluno <> v_aluno) THEN RAISE EXCEPTION 'Você não tem permissão para fazer isso.'; END IF;
  END IF;
  IF jsonb_typeof(p_dados) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Respostas inválidas.'; END IF;
  BEGIN v_nasc := nullif(p_dados->>'nascimento','')::date; EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION 'Data de nascimento inválida.'; END;
  IF v_nasc IS NOT NULL AND (v_nasc < '1920-01-01' OR v_nasc > current_date - interval '8 years') THEN RAISE EXCEPTION 'Data de nascimento inválida.'; END IF;
  v_sexo := nullif(p_dados->>'sexo','');
  IF v_sexo IS NOT NULL AND v_sexo NOT IN ('F','M') THEN RAISE EXCEPTION 'Sexo inválido.'; END IF;
  IF jsonb_typeof(p_dados->'parq') = 'array' THEN
    IF jsonb_array_length(p_dados->'parq') > 7 THEN RAISE EXCEPTION 'Respostas inválidas.'; END IF;
    SELECT array_agg(x::boolean ORDER BY o) INTO v_parq FROM jsonb_array_elements_text(p_dados->'parq') WITH ORDINALITY AS t(x,o);
  END IF;
  FOREACH k IN ARRAY ARRAY['objetivo','lesoes','doencas','remedios','cirurgias','atividade','fuma','sono','obs'] LOOP
    v := left(trim(coalesce(p_dados->>k,'')), 300);
    IF v <> '' THEN v_resp := v_resp || jsonb_build_object(k, v); END IF;
  END LOOP;
  IF (p_dados->>'aceite') = 'true' THEN v_resp := v_resp || jsonb_build_object('aceite', true); END IF;
  INSERT INTO public.anamneses(aluno_id, nascimento, sexo, parq, respostas, atualizado_em, atualizado_por)
    VALUES (v_aluno, v_nasc, v_sexo, coalesce(v_parq,'{}'), v_resp, now(), v_por)
    ON CONFLICT (aluno_id) DO UPDATE SET nascimento = EXCLUDED.nascimento, sexo = EXCLUDED.sexo, parq = EXCLUDED.parq,
      respostas = EXCLUDED.respostas, atualizado_em = now(), atualizado_por = EXCLUDED.atualizado_por
    RETURNING * INTO r;
  IF v_por = 'aluno' AND true = ANY(coalesce(v_parq,'{}')) THEN
    PERFORM public._disparar_push(ARRAY(SELECT user_id FROM public.personal), 'Anamnese: atenção ⚠️',
      (SELECT split_part(nome,' ',1) FROM public.alunos WHERE id = v_aluno) || ' respondeu SIM em alguma pergunta de saúde. Veja antes do treino.', './', 'anamnese-' || v_aluno);
  END IF;
  RETURN r;
END $$;

-- ---------- dobras cutâneas na avaliação (o app calcula o % de gordura; o banco confere os valores)
CREATE OR REPLACE FUNCTION public._dobras_ok(d jsonb) RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
  SELECT jsonb_typeof(d) = 'object' AND NOT EXISTS (
    SELECT 1 FROM jsonb_each(d) e
     WHERE e.key NOT IN ('peitoral','axilar','triceps','subescapular','abdominal','suprailiaca','coxa')
        OR jsonb_typeof(e.value) <> 'number' OR (e.value)::numeric < 1 OR (e.value)::numeric > 80);
$$;
REVOKE EXECUTE ON FUNCTION public._dobras_ok(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._dobras_ok(jsonb) TO authenticated;
ALTER TABLE public.avaliacoes
  ADD COLUMN protocolo text NOT NULL DEFAULT '' CHECK (protocolo IN ('','pollock3','pollock7')),
  ADD COLUMN dobras jsonb NOT NULL DEFAULT '{}' CHECK (public._dobras_ok(dobras)),
  ADD COLUMN sexo text CHECK (sexo IN ('F','M')),
  ADD COLUMN idade smallint CHECK (idade BETWEEN 8 AND 100);

-- ---------- relato de dor ao finalizar o treino
ALTER TABLE public.sessoes
  ADD COLUMN dor smallint CHECK (dor BETWEEN 0 AND 10),
  ADD COLUMN dor_locais text[] NOT NULL DEFAULT '{}' CHECK (cardinality(dor_locais) <= 10 AND dor_locais <@ ARRAY['Pescoço','Ombro','Cotovelo','Punho','Coluna','Lombar','Quadril','Joelho','Tornozelo','Outro']);
DROP FUNCTION public.finalizar_sessao(uuid, int, text, timestamptz);
CREATE OR REPLACE FUNCTION public.finalizar_sessao(p_sessao uuid, p_esforco int, p_comentario text, p_fim timestamptz DEFAULT NULL, p_dor int DEFAULT NULL, p_dor_locais text[] DEFAULT NULL) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_s public.sessoes; v_nome text; v_dor text := '';
BEGIN
  SELECT * INTO v_s FROM public.sessoes WHERE id = p_sessao AND aluno_id = public.meu_aluno_id();
  IF NOT FOUND THEN RAISE EXCEPTION 'Treino não encontrado.'; END IF;
  IF v_s.status <> 'andamento' THEN RETURN; END IF;   -- já finalizado (pedido repetido): nada a fazer
  IF p_esforco IS NOT NULL AND p_esforco NOT BETWEEN 1 AND 5 THEN RAISE EXCEPTION 'Escolha como foi o treino.'; END IF;
  IF char_length(coalesce(p_comentario,'')) > 300 THEN RAISE EXCEPTION 'O comentário pode ter no máximo 300 caracteres.'; END IF;
  IF p_dor IS NOT NULL AND p_dor NOT BETWEEN 0 AND 10 THEN RAISE EXCEPTION 'Dor: de 0 a 10.'; END IF;
  UPDATE public.sessoes SET status = 'feito', fim = greatest(v_s.inicio, least(coalesce(p_fim, now()), now())), esforco = p_esforco,
    comentario = coalesce(trim(p_comentario),''), dor = CASE WHEN p_dor > 0 THEN p_dor ELSE NULL END,
    dor_locais = CASE WHEN p_dor > 0 THEN coalesce(p_dor_locais,'{}') ELSE '{}' END
   WHERE id = p_sessao;
  IF p_dor > 0 THEN v_dor := ' ⚠️ Dor ' || p_dor || '/10' || CASE WHEN cardinality(p_dor_locais) > 0 THEN ' (' || array_to_string(p_dor_locais, ', ') || ')' ELSE '' END; END IF;
  SELECT nome INTO v_nome FROM public.alunos WHERE id = v_s.aluno_id;
  PERFORM public._avisar_personal(CASE WHEN p_dor > 0 THEN 'Treino concluído ⚠️' ELSE 'Treino concluído 💪' END, left(split_part(v_nome,' ',1) || ' terminou o ' || v_s.treino_nome || v_dor ||
    CASE WHEN coalesce(p_comentario,'') <> '' THEN ': "' || trim(p_comentario) || '"' ELSE '' END, 220));
END $$;

-- ---------- foto/vídeo nos recados: bucket PRIVADO "recados" (<aluno_id>/<arquivo>)
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('recados', 'recados', false, 52428800, ARRAY['image/jpeg','image/png','image/webp','image/heic','image/heif','video/mp4','video/quicktime','video/webm'])
ON CONFLICT (id) DO NOTHING;
CREATE POLICY rec_sel ON storage.objects FOR SELECT TO authenticated USING (bucket_id = 'recados' AND ((SELECT public.eh_personal()) OR (storage.foldername(name))[1] = (SELECT public.meu_aluno_id())::text));
CREATE POLICY rec_ins ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'recados' AND ((SELECT public.eh_personal()) OR (storage.foldername(name))[1] = (SELECT public.meu_aluno_id())::text));
CREATE POLICY rec_del ON storage.objects FOR DELETE TO authenticated USING (bucket_id = 'recados' AND (SELECT public.eh_personal()));
ALTER TABLE public.mensagens DROP CONSTRAINT mensagens_texto_check;
ALTER TABLE public.mensagens
  ADD COLUMN anexo text CHECK (anexo ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|png|webp|heic|mp4|mov|webm)$'),
  ADD COLUMN anexo_tipo text CHECK (anexo_tipo IN ('foto','video')),
  ADD CONSTRAINT mensagens_texto_check CHECK (char_length(texto) <= 500 AND (char_length(texto) >= 1 OR anexo IS NOT NULL));
DROP FUNCTION public.enviar_mensagem(uuid, text, uuid);
CREATE OR REPLACE FUNCTION public.enviar_mensagem(p_aluno uuid, p_texto text, p_id uuid DEFAULT NULL, p_anexo text DEFAULT NULL) RETURNS public.mensagens
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_uid uuid := auth.uid(); v_de text; v_aluno uuid; v_m public.mensagens; v_nome text; v_txt text := trim(coalesce(p_texto,'')); v_tipo text; v_resumo text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Sessão expirada.'; END IF;
  IF public.eh_personal() THEN
    v_de := 'personal'; v_aluno := p_aluno;
    IF NOT EXISTS (SELECT 1 FROM public.alunos WHERE id = v_aluno) THEN RAISE EXCEPTION 'Aluno não encontrado.'; END IF;
  ELSE
    v_de := 'aluno'; v_aluno := public.meu_aluno_id();
    IF v_aluno IS NULL OR (p_aluno IS NOT NULL AND p_aluno <> v_aluno) THEN RAISE EXCEPTION 'Você não tem permissão para fazer isso.'; END IF;
  END IF;
  IF p_anexo IS NOT NULL THEN
    IF split_part(p_anexo, '/', 1) <> v_aluno::text OR NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'recados' AND name = p_anexo) THEN
      RAISE EXCEPTION 'Arquivo não encontrado. Envie de novo.';
    END IF;
    v_tipo := CASE WHEN p_anexo ~ '\.(mp4|mov|webm)$' THEN 'video' ELSE 'foto' END;
  END IF;
  IF char_length(v_txt) = 0 AND p_anexo IS NULL THEN RAISE EXCEPTION 'Escreva o recado.'; END IF;
  IF char_length(v_txt) > 500 THEN RAISE EXCEPTION 'A mensagem pode ter no máximo 500 caracteres.'; END IF;
  IF p_id IS NOT NULL THEN
    SELECT * INTO v_m FROM public.mensagens WHERE id = p_id AND aluno_id = v_aluno;
    IF FOUND THEN RETURN v_m; END IF;
  END IF;
  IF (SELECT count(*) FROM public.tentativas WHERE chave = 'msg:' || v_uid AND em > now() - interval '15 minutes') >= 40 THEN
    RAISE EXCEPTION 'Muitas mensagens seguidas. Espere alguns minutos.';
  END IF;
  INSERT INTO public.tentativas(chave) VALUES ('msg:' || v_uid);
  INSERT INTO public.mensagens(id, aluno_id, de, texto, anexo, anexo_tipo) VALUES (coalesce(p_id, gen_random_uuid()), v_aluno, v_de, v_txt, p_anexo, v_tipo) RETURNING * INTO v_m;
  v_resumo := CASE WHEN v_txt <> '' THEN left(v_txt, 200) WHEN v_tipo = 'video' THEN '🎥 Mandou um vídeo' ELSE '📷 Mandou uma foto' END;
  SELECT nome INTO v_nome FROM public.alunos WHERE id = v_aluno;
  IF v_de = 'personal' THEN
    PERFORM public._disparar_push(public._contas_do_aluno(v_aluno), 'Mensagem do seu Personal 💬', v_resumo, './?aba=mensagens', 'msg');
  ELSE
    PERFORM public._disparar_push(ARRAY(SELECT user_id FROM public.personal), split_part(v_nome,' ',1) || ' 💬', v_resumo, './', 'msg-' || v_aluno);
  END IF;
  RETURN v_m;
END $$;

-- ---------- financeiro (só o Personal)
CREATE TABLE public.cobrancas (
  aluno_id       uuid PRIMARY KEY REFERENCES public.alunos(id) ON DELETE CASCADE,
  valor          numeric(8,2) NOT NULL CHECK (valor BETWEEN 0 AND 99999),
  dia_vencimento smallint NOT NULL CHECK (dia_vencimento BETWEEN 1 AND 31),
  telefone       text NOT NULL DEFAULT '' CHECK (telefone ~ '^[0-9]{0,15}$'),
  desde          date NOT NULL DEFAULT date_trunc('month', current_date)::date CHECK (extract(day FROM desde) = 1),
  ativo          boolean NOT NULL DEFAULT true,
  obs            text NOT NULL DEFAULT '' CHECK (char_length(obs) <= 200)
);
CREATE TABLE public.pagamentos (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  aluno_id    uuid NOT NULL REFERENCES public.alunos(id) ON DELETE CASCADE,
  referencia  date NOT NULL CHECK (extract(day FROM referencia) = 1),
  valor       numeric(8,2) NOT NULL CHECK (valor BETWEEN 0 AND 99999),
  pago_em     date NOT NULL DEFAULT current_date,
  forma       text NOT NULL DEFAULT 'Pix' CHECK (forma IN ('Pix','Dinheiro','Cartão','Transferência','Outro')),
  obs         text NOT NULL DEFAULT '' CHECK (char_length(obs) <= 200),
  criado_em   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (aluno_id, referencia)
);
CREATE INDEX pagamentos_ref ON public.pagamentos(referencia);
ALTER TABLE public.cobrancas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pagamentos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cobrancas, public.pagamentos FROM anon;
REVOKE TRUNCATE, TRIGGER, REFERENCES ON public.cobrancas, public.pagamentos FROM authenticated;
CREATE POLICY cob_all ON public.cobrancas FOR ALL TO authenticated USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY pag_all ON public.pagamentos FOR ALL TO authenticated USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));

REVOKE EXECUTE ON FUNCTION public.salvar_anamnese(uuid, jsonb), public.enviar_mensagem(uuid, text, uuid, text),
  public.finalizar_sessao(uuid, int, text, timestamptz, int, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.salvar_anamnese(uuid, jsonb), public.enviar_mensagem(uuid, text, uuid, text),
  public.finalizar_sessao(uuid, int, text, timestamptz, int, text[]) TO authenticated;
-- =====================================================================
-- Ficha de treino (montagem automática) — pedido do Danilo, 2026-12-14
-- Uma por aluno; só o Personal lê e grava. O app usa a ficha para montar
-- os treinos com regras (sem IA paga); o Personal ajusta depois.
-- =====================================================================
CREATE TABLE public.fichas_treino (
  aluno_id      uuid PRIMARY KEY REFERENCES public.alunos(id) ON DELETE CASCADE,
  dados         jsonb NOT NULL CHECK (jsonb_typeof(dados) = 'object' AND pg_column_size(dados) <= 4000),
  atualizado_em timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.fichas_treino ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.fichas_treino FROM anon;
REVOKE TRUNCATE, TRIGGER, REFERENCES ON public.fichas_treino FROM authenticated;
CREATE POLICY ficha_all ON public.fichas_treino FOR ALL TO authenticated
  USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));

-- =====================================================================
-- Alarme do fim do descanso (pedido do Danilo, 2026-12-14)
-- Usada só pela Edge Function "alarme-descanso" (service_role): um alarme por conta.
-- Sem política: anon e authenticated não leem nem gravam (aviso rls_enabled_no_policy esperado).
-- =====================================================================
CREATE TABLE public.alarmes_descanso (
  user_id   uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  fim       timestamptz NOT NULL,
  token     uuid NOT NULL,
  titulo    text NOT NULL DEFAULT '' CHECK (char_length(titulo) <= 80),
  texto     text NOT NULL DEFAULT '' CHECK (char_length(texto) <= 200),
  criado_em timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.alarmes_descanso ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.alarmes_descanso FROM anon, authenticated;
-- =====================================================================
-- Pré-cadastro pelo link da bio (pedido do Danilo, 2026-12-15)
-- Qualquer pessoa (anon) envia pelo formulário público ?cadastro, só pela RPC enviar_pre_cadastro
-- (limite por IP, campos conferidos, armadilha para robôs). Só o Personal lê, muda o status e apaga.
-- Ao chegar um novo, o Personal recebe um aviso push. "Aprovar" no app cria o aluno com a ficha de treino.
-- =====================================================================
CREATE TABLE public.pre_cadastros (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  criado_em  timestamptz NOT NULL DEFAULT now(),
  nome       text NOT NULL CHECK (char_length(nome) BETWEEN 2 AND 80),
  whatsapp   text NOT NULL CHECK (whatsapp ~ '^[0-9]{10,13}$'),
  email      text NOT NULL DEFAULT '' CHECK (char_length(email) <= 120),
  idade      smallint CHECK (idade IS NULL OR idade BETWEEN 10 AND 100),
  dados      jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(dados) = 'object' AND pg_column_size(dados) <= 9000),  -- 9000 desde 2026-12-16 (relatório da consultoria)
  status     text NOT NULL DEFAULT 'novo' CHECK (status IN ('novo','contatado','aprovado','arquivado')),
  aluno_id   uuid REFERENCES public.alunos(id) ON DELETE SET NULL
);
CREATE INDEX pre_cadastros_status ON public.pre_cadastros(status, criado_em DESC);
ALTER TABLE public.pre_cadastros ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pre_cadastros FROM anon;
REVOKE INSERT, TRUNCATE, TRIGGER, REFERENCES ON public.pre_cadastros FROM authenticated;
CREATE POLICY pre_sel ON public.pre_cadastros FOR SELECT TO authenticated USING ((SELECT public.eh_personal()));
CREATE POLICY pre_upd ON public.pre_cadastros FOR UPDATE TO authenticated USING ((SELECT public.eh_personal())) WITH CHECK ((SELECT public.eh_personal()));
CREATE POLICY pre_del ON public.pre_cadastros FOR DELETE TO authenticated USING ((SELECT public.eh_personal()));

CREATE OR REPLACE FUNCTION public.enviar_pre_cadastro(p jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_h json; v_ip text; v_nome text; v_zap text; v_email text; v_idade int; v_dados jsonb; v_lesoes jsonb;
  v_obj text; v_niv text; v_loc text; v_dias text; v_mod text; v_hor text;
  v_sexo text; v_plano text; v_peso numeric; v_alt numeric; v_ch int; v_cm int; v_txt text;
BEGIN
  IF p IS NULL OR jsonb_typeof(p) <> 'object' THEN RETURN jsonb_build_object('erro','Preencha o formulário.'); END IF;
  IF coalesce(p->>'site','') <> '' THEN RETURN jsonb_build_object('ok', true); END IF;   -- armadilha para robôs
  BEGIN v_h := current_setting('request.headers', true)::json; EXCEPTION WHEN others THEN v_h := NULL; END;
  v_ip := coalesce(v_h->>'cf-connecting-ip', split_part(coalesce(v_h->>'x-forwarded-for',''), ',', 1), 'sem-ip');
  DELETE FROM public.tentativas WHERE em < now() - interval '1 day';
  IF (SELECT count(*) FROM public.tentativas WHERE chave = 'preip:' || v_ip AND em > now() - interval '1 hour') >= 3 THEN
    RETURN jsonb_build_object('erro','Você já enviou alguns cadastros agora. Espere um pouco ou chame no WhatsApp.');
  END IF;
  IF (SELECT count(*) FROM public.pre_cadastros WHERE status = 'novo') >= 300 THEN
    RETURN jsonb_build_object('erro','Não foi possível enviar agora. Tente mais tarde.');
  END IF;
  v_nome := btrim(regexp_replace(coalesce(p->>'nome',''), '\s+', ' ', 'g'));
  v_zap := regexp_replace(coalesce(p->>'whatsapp',''), '\D', '', 'g');
  IF v_zap ~ '^55[0-9]{10,11}$' THEN v_zap := substr(v_zap, 3); END IF;
  v_email := lower(btrim(coalesce(p->>'email','')));
  IF char_length(v_nome) < 2 OR char_length(v_nome) > 80 THEN RETURN jsonb_build_object('erro','Escreva seu nome.'); END IF;
  IF v_zap !~ '^[0-9]{10,11}$' THEN RETURN jsonb_build_object('erro','WhatsApp com DDD, só números (ex.: 11 98765-4321).'); END IF;
  IF v_email <> '' AND (char_length(v_email) > 120 OR v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') THEN RETURN jsonb_build_object('erro','Confira o e-mail.'); END IF;
  IF coalesce(p->>'idade','') ~ '^[0-9]{1,3}$' THEN v_idade := (p->>'idade')::int; IF v_idade < 10 OR v_idade > 100 THEN v_idade := NULL; END IF; END IF;
  v_obj := p->>'objetivo'; v_niv := p->>'nivel'; v_loc := p->>'local'; v_dias := p->>'dias'; v_mod := coalesce(p->>'modalidade',''); v_hor := coalesce(p->>'horario','');
  IF v_obj NOT IN ('hipertrofia','emagrecimento','forca','saude') THEN RETURN jsonb_build_object('erro','Escolha o seu objetivo.'); END IF;
  IF v_niv NOT IN ('iniciante','intermediario','avancado') THEN RETURN jsonb_build_object('erro','Conte se você já treina.'); END IF;
  IF v_loc NOT IN ('academia','casa_eq','casa') THEN RETURN jsonb_build_object('erro','Escolha onde quer treinar.'); END IF;
  IF v_dias NOT IN ('1','2','3','4','5','6') THEN RETURN jsonb_build_object('erro','Escolha quantos dias por semana.'); END IF;
  IF v_mod NOT IN ('','presencial','online','tanto_faz') OR v_hor NOT IN ('','manha','tarde','noite') THEN RETURN jsonb_build_object('erro','Confira as escolhas.'); END IF;
  IF coalesce(p->>'aceite','') <> 'true' THEN RETURN jsonb_build_object('erro','Marque a autorização de contato para enviar.'); END IF;
  -- campos do site da consultoria (todos opcionais)
  v_sexo := coalesce(p->>'sexo',''); v_plano := coalesce(p->>'plano','');
  IF v_sexo NOT IN ('','f','m') OR v_plano NOT IN ('','mensal','trimestral','treino_mensal','treino_trimestral') THEN RETURN jsonb_build_object('erro','Confira as escolhas.'); END IF;
  v_txt := replace(coalesce(p->>'peso',''), ',', '.');
  IF v_txt ~ '^[0-9]{2,3}(\.[0-9])?$' THEN v_peso := v_txt::numeric; IF v_peso < 30 OR v_peso > 300 THEN v_peso := NULL; END IF; END IF;
  v_txt := replace(coalesce(p->>'altura',''), ',', '.');
  IF v_txt ~ '^[0-9](\.[0-9]{1,2})?$' THEN v_alt := round(v_txt::numeric * 100); ELSIF v_txt ~ '^[0-9]{3}$' THEN v_alt := v_txt::numeric; END IF;
  IF v_alt < 120 OR v_alt > 230 THEN v_alt := NULL; END IF;
  IF coalesce(p->>'corpo_hoje','') ~ '^[1-6]$' THEN v_ch := (p->>'corpo_hoje')::int; END IF;
  IF coalesce(p->>'corpo_meta','') ~ '^[1-6]$' THEN v_cm := (p->>'corpo_meta')::int; END IF;
  SELECT coalesce(jsonb_agg(x), '[]') INTO v_lesoes FROM jsonb_array_elements_text(CASE WHEN jsonb_typeof(p->'lesoes') = 'array' THEN p->'lesoes' ELSE '[]' END) x
   WHERE x IN ('ombro','joelho','lombar','punho','quadril','tornozelo','pescoco');
  v_dados := jsonb_build_object('objetivo', v_obj, 'nivel', v_niv, 'local', v_loc, 'dias', v_dias, 'modalidade', v_mod, 'horario', v_hor, 'lesoes', v_lesoes,
    'saude', left(btrim(coalesce(p->>'saude','')), 300), 'mensagem', left(btrim(coalesce(p->>'mensagem','')), 500))
    || jsonb_strip_nulls(jsonb_build_object('sexo', nullif(v_sexo,''), 'plano', nullif(v_plano,''), 'peso', v_peso, 'altura', v_alt,
         'corpo_hoje', v_ch, 'corpo_meta', v_cm, 'dificuldade', nullif(left(btrim(coalesce(p->>'dificuldade','')), 300), ''),
         'origem', CASE WHEN p->>'origem' = 'consultoria' THEN 'consultoria' END,
         'diagnostico', nullif(left(btrim(coalesce(p->>'diagnostico','')), 3000), '')));
  INSERT INTO public.tentativas(chave) VALUES ('preip:' || v_ip);
  INSERT INTO public.pre_cadastros(nome, whatsapp, email, idade, dados) VALUES (v_nome, v_zap, v_email, v_idade, v_dados);
  PERFORM public._disparar_push(ARRAY(SELECT user_id FROM public.personal), 'Novo pré-cadastro 🙋',
    left(split_part(v_nome,' ',1) || ' quer treinar: ' || CASE v_obj WHEN 'hipertrofia' THEN 'hipertrofia' WHEN 'emagrecimento' THEN 'emagrecimento' WHEN 'forca' THEN 'força' ELSE 'saúde e condicionamento' END ||
      CASE v_mod WHEN 'presencial' THEN ' · presencial' WHEN 'online' THEN ' · consultoria online' ELSE '' END ||
      CASE v_plano WHEN 'mensal' THEN ' · treino + nutri mensal' WHEN 'trimestral' THEN ' · treino + nutri trimestral' WHEN 'treino_mensal' THEN ' · só treino mensal' WHEN 'treino_trimestral' THEN ' · só treino trimestral' ELSE '' END, 200), './?aba=interessados', 'precadastro');
  RETURN jsonb_build_object('ok', true);
END $$;
REVOKE EXECUTE ON FUNCTION public.enviar_pre_cadastro(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.enviar_pre_cadastro(jsonb) TO anon, authenticated;


-- =====================================================================
-- VÁRIOS PERSONAIS (pedido do Danilo, 2026-12-17) — etapa 1: separar os dados
-- Cada Personal só vê e muda o que é dele. O Danilo vira administrador (is_admin).
-- Tudo o que já existia fica marcado como dele. Biblioteca de exercícios: os que já
-- existiam viram a BIBLIOTECA COMUM (personal_id NULL, todos leem, só o admin muda);
-- exercícios novos são do Personal que criou.
-- =====================================================================
ALTER TABLE public.personal ADD COLUMN IF NOT EXISTS is_admin boolean NOT NULL DEFAULT false;
ALTER TABLE public.personal ADD COLUMN IF NOT EXISTS ativo boolean NOT NULL DEFAULT true;
UPDATE public.personal SET is_admin = true;   -- hoje só existe o Danilo
CREATE UNIQUE INDEX IF NOT EXISTS personal_um_admin ON public.personal (is_admin) WHERE is_admin;

-- quem é o Personal logado (NULL se não for Personal ou estiver bloqueado)
CREATE OR REPLACE FUNCTION public.meu_personal_id() RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT user_id FROM public.personal WHERE user_id = (SELECT auth.uid()) AND ativo;
$$;
CREATE OR REPLACE FUNCTION public.eh_personal() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.personal WHERE user_id = (SELECT auth.uid()) AND ativo);
$$;
CREATE OR REPLACE FUNCTION public.eh_admin() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.personal WHERE user_id = (SELECT auth.uid()) AND ativo AND is_admin);
$$;
CREATE OR REPLACE FUNCTION public._id_admin() RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT user_id FROM public.personal WHERE is_admin LIMIT 1;
$$;
-- Personal dono de um aluno
CREATE OR REPLACE FUNCTION public._personal_do_aluno(p_aluno uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT personal_id FROM public.alunos WHERE id = p_aluno;
$$;
-- o aluno é do Personal logado?
CREATE OR REPLACE FUNCTION public._aluno_meu(p_aluno uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.alunos WHERE id = p_aluno AND personal_id = (SELECT public.meu_personal_id()));
$$;
-- a pasta do Storage (<aluno_id>/...) é de um aluno do Personal logado?
CREATE OR REPLACE FUNCTION public._pasta_aluno_minha(p_nome text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.alunos a WHERE a.id::text = split_part(p_nome,'/',1) AND a.personal_id = (SELECT public.meu_personal_id()));
$$;

-- ---------- coluna personal_id ----------
DO $$ DECLARE v_adm uuid := (SELECT user_id FROM public.personal WHERE is_admin LIMIT 1); t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['alunos','modelos','exercicios','pre_cadastros','treinos','treino_itens','sessoes','series_feitas','mensagens',
                           'avaliacoes','anamneses','cobrancas','pagamentos','fichas_treino','codigos_acesso','vinculos'] LOOP
    EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS personal_id uuid REFERENCES public.personal(user_id) ON DELETE CASCADE', t);
  END LOOP;
  UPDATE public.alunos SET personal_id = v_adm WHERE personal_id IS NULL;
  UPDATE public.modelos SET personal_id = v_adm WHERE personal_id IS NULL;
  UPDATE public.pre_cadastros SET personal_id = v_adm WHERE personal_id IS NULL;
  -- exercícios que já existiam: biblioteca comum (fica NULL)
END $$;
ALTER TABLE public.alunos ALTER COLUMN personal_id SET DEFAULT auth.uid();
ALTER TABLE public.modelos ALTER COLUMN personal_id SET DEFAULT auth.uid();
ALTER TABLE public.exercicios ALTER COLUMN personal_id SET DEFAULT auth.uid();

-- personal_id SEMPRE vem do dono (aluno, modelo, treino ou sessão), no INSERT e no UPDATE
CREATE OR REPLACE FUNCTION public._trg_personal_id() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF TG_TABLE_NAME IN ('alunos','modelos') THEN
    IF TG_OP = 'UPDATE' THEN NEW.personal_id := OLD.personal_id;
    ELSIF NEW.personal_id IS NULL THEN NEW.personal_id := public.meu_personal_id(); END IF;
  ELSIF TG_TABLE_NAME = 'exercicios' THEN
    IF TG_OP = 'UPDATE' THEN NEW.personal_id := OLD.personal_id; END IF;
  ELSIF TG_TABLE_NAME = 'treinos' THEN
    NEW.personal_id := CASE WHEN NEW.aluno_id IS NOT NULL THEN public._personal_do_aluno(NEW.aluno_id)
                            ELSE (SELECT personal_id FROM public.modelos WHERE id = NEW.modelo_id) END;
  ELSIF TG_TABLE_NAME = 'treino_itens' THEN
    NEW.personal_id := (SELECT personal_id FROM public.treinos WHERE id = NEW.treino_id);
  ELSIF TG_TABLE_NAME = 'series_feitas' THEN
    NEW.personal_id := (SELECT personal_id FROM public.sessoes WHERE id = NEW.sessao_id);
  ELSE
    NEW.personal_id := public._personal_do_aluno(NEW.aluno_id);
  END IF;
  IF NEW.personal_id IS NULL AND TG_TABLE_NAME NOT IN ('exercicios','pre_cadastros') THEN
    RAISE EXCEPTION 'Registro sem Personal.';
  END IF;
  RETURN NEW;
END $$;

-- preenche os dados que já existem (na ordem certa) e liga o gatilho
UPDATE public.treinos t SET personal_id = coalesce((SELECT personal_id FROM public.alunos a WHERE a.id = t.aluno_id),(SELECT personal_id FROM public.modelos m WHERE m.id = t.modelo_id));
UPDATE public.treino_itens i SET personal_id = (SELECT personal_id FROM public.treinos t WHERE t.id = i.treino_id);
UPDATE public.sessoes s SET personal_id = (SELECT personal_id FROM public.alunos a WHERE a.id = s.aluno_id);
UPDATE public.series_feitas f SET personal_id = (SELECT personal_id FROM public.sessoes s WHERE s.id = f.sessao_id);
DO $$ DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['mensagens','avaliacoes','anamneses','cobrancas','pagamentos','fichas_treino','codigos_acesso','vinculos'] LOOP
    EXECUTE format('UPDATE public.%I x SET personal_id = (SELECT personal_id FROM public.alunos a WHERE a.id = x.aluno_id)', t);
  END LOOP;
  FOREACH t IN ARRAY ARRAY['alunos','modelos','exercicios','treinos','treino_itens','sessoes','series_feitas','mensagens',
                           'avaliacoes','anamneses','cobrancas','pagamentos','fichas_treino','codigos_acesso','vinculos'] LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_personal_id ON public.%I', t);
    EXECUTE format('CREATE TRIGGER trg_personal_id BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public._trg_personal_id()', t);
    EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON public.%I (personal_id)', t || '_personal', t);
  END LOOP;
  FOREACH t IN ARRAY ARRAY['alunos','modelos','treinos','treino_itens','sessoes','series_feitas','mensagens',
                           'avaliacoes','anamneses','cobrancas','pagamentos','fichas_treino','codigos_acesso','vinculos','pre_cadastros'] LOOP
    EXECUTE format('ALTER TABLE public.%I ALTER COLUMN personal_id SET NOT NULL', t);
  END LOOP;
END $$;
CREATE INDEX IF NOT EXISTS pre_cadastros_personal ON public.pre_cadastros (personal_id);

-- nome do exercício único POR Personal (e na biblioteca comum)
DROP INDEX IF EXISTS public.exercicios_nome_unico;
CREATE UNIQUE INDEX exercicios_nome_unico ON public.exercicios (coalesce(personal_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(nome));

-- ---------- políticas (RLS) ----------
DO $$ DECLARE r record;
BEGIN
  FOR r IN SELECT p.polname, c.relname FROM pg_policy p JOIN pg_class c ON c.oid = p.polrelid JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public' AND c.relname IN ('alunos','anamneses','avaliacoes','cobrancas','codigos_acesso','exercicios','fichas_treino',
              'mensagens','modelos','pagamentos','personal','pre_cadastros','series_feitas','sessoes','treino_itens','treinos','vinculos') LOOP
    EXECUTE format('DROP POLICY %I ON public.%I', r.polname, r.relname);
  END LOOP;
END $$;
-- personal: cada um vê e muda só a própria linha (nome); admin e ativo só pelo banco
CREATE POLICY personal_sel ON public.personal FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));
CREATE POLICY personal_upd ON public.personal FOR UPDATE TO authenticated USING (user_id = (SELECT auth.uid())) WITH CHECK (user_id = (SELECT auth.uid()));
REVOKE UPDATE ON public.personal FROM authenticated;
GRANT UPDATE (nome) ON public.personal TO authenticated;

-- tabelas do Personal (+ leitura do aluno quando for dele)
CREATE POLICY alunos_sel ON public.alunos FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()) OR id = (SELECT public.meu_aluno_id()));
CREATE POLICY alunos_ins ON public.alunos FOR INSERT TO authenticated WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY alunos_upd ON public.alunos FOR UPDATE TO authenticated USING (personal_id = (SELECT public.meu_personal_id())) WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY alunos_del ON public.alunos FOR DELETE TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));

CREATE POLICY mod_sel ON public.modelos FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY mod_ins ON public.modelos FOR INSERT TO authenticated WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY mod_upd ON public.modelos FOR UPDATE TO authenticated USING (personal_id = (SELECT public.meu_personal_id())) WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY mod_del ON public.modelos FOR DELETE TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));

-- exercícios: biblioteca comum (NULL) para todos; os próprios só do dono; comum só o admin muda
CREATE POLICY ex_sel ON public.exercicios FOR SELECT TO authenticated USING (
  personal_id IS NULL OR personal_id = (SELECT public.meu_personal_id())
  OR personal_id = (SELECT public._personal_do_aluno(public.meu_aluno_id())));
CREATE POLICY ex_ins ON public.exercicios FOR INSERT TO authenticated WITH CHECK (
  personal_id = (SELECT public.meu_personal_id()) OR (personal_id IS NULL AND (SELECT public.eh_admin())));
CREATE POLICY ex_upd ON public.exercicios FOR UPDATE TO authenticated
  USING (personal_id = (SELECT public.meu_personal_id()) OR (personal_id IS NULL AND (SELECT public.eh_admin())))
  WITH CHECK (personal_id = (SELECT public.meu_personal_id()) OR (personal_id IS NULL AND (SELECT public.eh_admin())));
CREATE POLICY ex_del ON public.exercicios FOR DELETE TO authenticated USING (
  personal_id = (SELECT public.meu_personal_id()) OR (personal_id IS NULL AND (SELECT public.eh_admin())));

CREATE POLICY tr_sel ON public.treinos FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()) OR aluno_id = (SELECT public.meu_aluno_id()));
CREATE POLICY tr_ins ON public.treinos FOR INSERT TO authenticated WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY tr_upd ON public.treinos FOR UPDATE TO authenticated USING (personal_id = (SELECT public.meu_personal_id())) WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY tr_del ON public.treinos FOR DELETE TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));

CREATE POLICY it_sel ON public.treino_itens FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id())
  OR treino_id IN (SELECT t.id FROM public.treinos t WHERE t.aluno_id = (SELECT public.meu_aluno_id())));
CREATE POLICY it_ins ON public.treino_itens FOR INSERT TO authenticated WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY it_upd ON public.treino_itens FOR UPDATE TO authenticated USING (personal_id = (SELECT public.meu_personal_id())) WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY it_del ON public.treino_itens FOR DELETE TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));

CREATE POLICY av_sel ON public.avaliacoes FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()) OR aluno_id = (SELECT public.meu_aluno_id()));
CREATE POLICY av_ins ON public.avaliacoes FOR INSERT TO authenticated WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY av_upd ON public.avaliacoes FOR UPDATE TO authenticated USING (personal_id = (SELECT public.meu_personal_id())) WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY av_del ON public.avaliacoes FOR DELETE TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));

CREATE POLICY ana_sel ON public.anamneses FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()) OR aluno_id = (SELECT public.meu_aluno_id()));
CREATE POLICY ses_sel ON public.sessoes FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()) OR aluno_id = (SELECT public.meu_aluno_id()));
CREATE POLICY ser_sel ON public.series_feitas FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id())
  OR sessao_id IN (SELECT s.id FROM public.sessoes s WHERE s.aluno_id = (SELECT public.meu_aluno_id())));
CREATE POLICY msg_sel ON public.mensagens FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()) OR aluno_id = (SELECT public.meu_aluno_id()));
CREATE POLICY codigos_sel ON public.codigos_acesso FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY vinculos_sel ON public.vinculos FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()) OR user_id = (SELECT auth.uid()));

CREATE POLICY cob_sel ON public.cobrancas FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY cob_ins ON public.cobrancas FOR INSERT TO authenticated WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY cob_upd ON public.cobrancas FOR UPDATE TO authenticated USING (personal_id = (SELECT public.meu_personal_id())) WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY cob_del ON public.cobrancas FOR DELETE TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY pag_sel ON public.pagamentos FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY pag_ins ON public.pagamentos FOR INSERT TO authenticated WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY pag_upd ON public.pagamentos FOR UPDATE TO authenticated USING (personal_id = (SELECT public.meu_personal_id())) WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY pag_del ON public.pagamentos FOR DELETE TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY ficha_sel ON public.fichas_treino FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY ficha_ins ON public.fichas_treino FOR INSERT TO authenticated WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY ficha_upd ON public.fichas_treino FOR UPDATE TO authenticated USING (personal_id = (SELECT public.meu_personal_id())) WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY ficha_del ON public.fichas_treino FOR DELETE TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY pre_sel ON public.pre_cadastros FOR SELECT TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY pre_upd ON public.pre_cadastros FOR UPDATE TO authenticated USING (personal_id = (SELECT public.meu_personal_id())) WITH CHECK (personal_id = (SELECT public.meu_personal_id()));
CREATE POLICY pre_del ON public.pre_cadastros FOR DELETE TO authenticated USING (personal_id = (SELECT public.meu_personal_id()));
-- pre_cadastros: aluno_id aprovado precisa ser um aluno meu
CREATE OR REPLACE FUNCTION public._trg_pre_aluno() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  NEW.personal_id := OLD.personal_id;
  IF NEW.aluno_id IS NOT NULL AND public._personal_do_aluno(NEW.aluno_id) IS DISTINCT FROM NEW.personal_id THEN RAISE EXCEPTION 'Aluno não encontrado.'; END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_pre_aluno ON public.pre_cadastros;
CREATE TRIGGER trg_pre_aluno BEFORE UPDATE ON public.pre_cadastros FOR EACH ROW EXECUTE FUNCTION public._trg_pre_aluno();

-- ---------- Storage ----------
DROP POLICY IF EXISTS avf_sel ON storage.objects; DROP POLICY IF EXISTS avf_ins ON storage.objects;
DROP POLICY IF EXISTS avf_upd ON storage.objects; DROP POLICY IF EXISTS avf_del ON storage.objects;
DROP POLICY IF EXISTS rec_sel ON storage.objects; DROP POLICY IF EXISTS rec_ins ON storage.objects; DROP POLICY IF EXISTS rec_del ON storage.objects;
DROP POLICY IF EXISTS midias_ins ON storage.objects; DROP POLICY IF EXISTS midias_upd ON storage.objects; DROP POLICY IF EXISTS midias_del ON storage.objects;
CREATE POLICY avf_sel ON storage.objects FOR SELECT TO authenticated USING (bucket_id = 'avaliacoes' AND ((SELECT public._pasta_aluno_minha(name)) OR (storage.foldername(name))[1] = ((SELECT public.meu_aluno_id()))::text));
CREATE POLICY avf_ins ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'avaliacoes' AND (SELECT public._pasta_aluno_minha(name)));
CREATE POLICY avf_upd ON storage.objects FOR UPDATE TO authenticated USING (bucket_id = 'avaliacoes' AND (SELECT public._pasta_aluno_minha(name))) WITH CHECK (bucket_id = 'avaliacoes' AND (SELECT public._pasta_aluno_minha(name)));
CREATE POLICY avf_del ON storage.objects FOR DELETE TO authenticated USING (bucket_id = 'avaliacoes' AND (SELECT public._pasta_aluno_minha(name)));
CREATE POLICY rec_sel ON storage.objects FOR SELECT TO authenticated USING (bucket_id = 'recados' AND ((SELECT public._pasta_aluno_minha(name)) OR (storage.foldername(name))[1] = ((SELECT public.meu_aluno_id()))::text));
CREATE POLICY rec_ins ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'recados' AND ((SELECT public._pasta_aluno_minha(name)) OR (storage.foldername(name))[1] = ((SELECT public.meu_aluno_id()))::text));
CREATE POLICY rec_del ON storage.objects FOR DELETE TO authenticated USING (bucket_id = 'recados' AND (SELECT public._pasta_aluno_minha(name)));
-- mídias dos exercícios: cada Personal na própria pasta (<user_id>/...); a pasta antiga "exercicios/" só o admin
CREATE POLICY midias_ins ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'midias' AND (SELECT public.eh_personal()) AND (storage.foldername(name))[1] = ((SELECT auth.uid()))::text);
CREATE POLICY midias_upd ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'midias' AND (((SELECT public.eh_personal()) AND (storage.foldername(name))[1] = ((SELECT auth.uid()))::text) OR ((SELECT public.eh_admin()) AND (storage.foldername(name))[1] = 'exercicios')))
  WITH CHECK (bucket_id = 'midias' AND (((SELECT public.eh_personal()) AND (storage.foldername(name))[1] = ((SELECT auth.uid()))::text) OR ((SELECT public.eh_admin()) AND (storage.foldername(name))[1] = 'exercicios')));
CREATE POLICY midias_del ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'midias' AND (((SELECT public.eh_personal()) AND (storage.foldername(name))[1] = ((SELECT auth.uid()))::text) OR ((SELECT public.eh_admin()) AND (storage.foldername(name))[1] = 'exercicios')));

-- ---------- funções: cada Personal só mexe nos próprios alunos; avisos vão para o Personal certo ----------
CREATE OR REPLACE FUNCTION public._avisar_personal(p_personal uuid, p_titulo text, p_corpo text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF p_personal IS NULL THEN RETURN; END IF;
  PERFORM public._disparar_push(ARRAY[p_personal], p_titulo, p_corpo, './', 'treino');
END $$;
DROP FUNCTION IF EXISTS public._avisar_personal(text, text);
REVOKE EXECUTE ON FUNCTION public._avisar_personal(uuid, text, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.finalizar_sessao(p_sessao uuid, p_esforco integer, p_comentario text, p_fim timestamp with time zone DEFAULT NULL::timestamp with time zone, p_dor integer DEFAULT NULL::integer, p_dor_locais text[] DEFAULT NULL::text[])
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE v_s public.sessoes; v_nome text; v_dor text := '';
BEGIN
  SELECT * INTO v_s FROM public.sessoes WHERE id = p_sessao AND aluno_id = public.meu_aluno_id();
  IF NOT FOUND THEN RAISE EXCEPTION 'Treino não encontrado.'; END IF;
  IF v_s.status <> 'andamento' THEN RETURN; END IF;
  IF p_esforco IS NOT NULL AND p_esforco NOT BETWEEN 1 AND 5 THEN RAISE EXCEPTION 'Escolha como foi o treino.'; END IF;
  IF char_length(coalesce(p_comentario,'')) > 300 THEN RAISE EXCEPTION 'O comentário pode ter no máximo 300 caracteres.'; END IF;
  IF p_dor IS NOT NULL AND p_dor NOT BETWEEN 0 AND 10 THEN RAISE EXCEPTION 'Dor: de 0 a 10.'; END IF;
  UPDATE public.sessoes SET status = 'feito', fim = greatest(v_s.inicio, least(coalesce(p_fim, now()), now())), esforco = p_esforco,
    comentario = coalesce(trim(p_comentario),''), dor = CASE WHEN p_dor > 0 THEN p_dor ELSE NULL END,
    dor_locais = CASE WHEN p_dor > 0 THEN coalesce(p_dor_locais,'{}') ELSE '{}' END
   WHERE id = p_sessao;
  IF p_dor > 0 THEN v_dor := ' ⚠️ Dor ' || p_dor || '/10' || CASE WHEN cardinality(p_dor_locais) > 0 THEN ' (' || array_to_string(p_dor_locais, ', ') || ')' ELSE '' END; END IF;
  SELECT nome INTO v_nome FROM public.alunos WHERE id = v_s.aluno_id;
  PERFORM public._avisar_personal(v_s.personal_id, CASE WHEN p_dor > 0 THEN 'Treino concluído ⚠️' ELSE 'Treino concluído 💪' END, left(split_part(v_nome,' ',1) || ' terminou o ' || v_s.treino_nome || v_dor ||
    CASE WHEN coalesce(p_comentario,'') <> '' THEN ': "' || trim(p_comentario) || '"' ELSE '' END, 220));
END $function$;

CREATE OR REPLACE FUNCTION public.alunos_do_personal()
 RETURNS TABLE(id uuid, nome text, objetivo text, obs text, treino_ate date, ativo boolean, criado_em timestamp with time zone, codigo character, conta_email text, conta_ok boolean)
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE v_p uuid := public.meu_personal_id();
BEGIN
  IF v_p IS NULL THEN RAISE EXCEPTION 'Só o Personal pode fazer isso.'; END IF;
  RETURN QUERY SELECT a.id, a.nome, a.objetivo, a.obs, a.treino_ate, a.ativo, a.criado_em, c.codigo,
      u.email::text, (u.email_confirmed_at IS NOT NULL)
    FROM public.alunos a
    LEFT JOIN public.codigos_acesso c ON c.aluno_id = a.id
    LEFT JOIN public.vinculos v ON v.aluno_id = a.id
    LEFT JOIN auth.users u ON u.id = v.user_id
   WHERE a.personal_id = v_p
   ORDER BY a.nome;
END $function$;

CREATE OR REPLACE FUNCTION public.desvincular_aluno(p_aluno uuid)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
BEGIN
  IF NOT public._aluno_meu(p_aluno) THEN RAISE EXCEPTION 'Só o Personal do aluno pode fazer isso.'; END IF;
  DELETE FROM auth.users u USING public.vinculos v
   WHERE v.aluno_id = p_aluno AND u.id = v.user_id
     AND NOT EXISTS (SELECT 1 FROM public.personal p WHERE p.user_id = u.id);
END $function$;

CREATE OR REPLACE FUNCTION public.novo_codigo(p_aluno uuid)
 RETURNS character LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE c char(6);
BEGIN
  IF NOT public._aluno_meu(p_aluno) THEN RAISE EXCEPTION 'Só o Personal do aluno pode fazer isso.'; END IF;
  c := public._gerar_codigo();
  UPDATE public.codigos_acesso SET codigo = c WHERE aluno_id = p_aluno;
  IF NOT FOUND THEN RAISE EXCEPTION 'Aluno não encontrado.'; END IF;
  RETURN c;
END $function$;

CREATE OR REPLACE FUNCTION public.marcar_lidas(p_aluno uuid)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
BEGIN
  IF public.eh_personal() THEN
    UPDATE public.mensagens SET lida_em = now() WHERE aluno_id = p_aluno AND de = 'aluno' AND lida_em IS NULL AND personal_id = public.meu_personal_id();
  ELSIF public.meu_aluno_id() IS NOT NULL THEN
    UPDATE public.mensagens SET lida_em = now() WHERE aluno_id = public.meu_aluno_id() AND de = 'personal' AND lida_em IS NULL;
  END IF;
END $function$;

CREATE OR REPLACE FUNCTION public.meu_personal_nome()
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $function$
  SELECT nome FROM public.personal WHERE user_id = coalesce(public.meu_personal_id(), public._personal_do_aluno(public.meu_aluno_id()));
$function$;

CREATE OR REPLACE FUNCTION public.enviar_mensagem(p_aluno uuid, p_texto text, p_id uuid DEFAULT NULL::uuid, p_anexo text DEFAULT NULL::text)
 RETURNS mensagens LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE v_uid uuid := auth.uid(); v_de text; v_aluno uuid; v_m public.mensagens; v_nome text; v_txt text := trim(coalesce(p_texto,'')); v_tipo text; v_resumo text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Sessão expirada.'; END IF;
  IF public.eh_personal() THEN
    v_de := 'personal'; v_aluno := p_aluno;
    IF NOT public._aluno_meu(v_aluno) THEN RAISE EXCEPTION 'Aluno não encontrado.'; END IF;
  ELSE
    v_de := 'aluno'; v_aluno := public.meu_aluno_id();
    IF v_aluno IS NULL OR (p_aluno IS NOT NULL AND p_aluno <> v_aluno) THEN RAISE EXCEPTION 'Você não tem permissão para fazer isso.'; END IF;
  END IF;
  IF p_anexo IS NOT NULL THEN
    IF split_part(p_anexo, '/', 1) <> v_aluno::text OR NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'recados' AND name = p_anexo) THEN
      RAISE EXCEPTION 'Arquivo não encontrado. Envie de novo.';
    END IF;
    v_tipo := CASE WHEN p_anexo ~ '\.(mp4|mov|webm)$' THEN 'video' ELSE 'foto' END;
  END IF;
  IF char_length(v_txt) = 0 AND p_anexo IS NULL THEN RAISE EXCEPTION 'Escreva o recado.'; END IF;
  IF char_length(v_txt) > 500 THEN RAISE EXCEPTION 'A mensagem pode ter no máximo 500 caracteres.'; END IF;
  IF p_id IS NOT NULL THEN
    SELECT * INTO v_m FROM public.mensagens WHERE id = p_id AND aluno_id = v_aluno;
    IF FOUND THEN RETURN v_m; END IF;
  END IF;
  IF (SELECT count(*) FROM public.tentativas WHERE chave = 'msg:' || v_uid AND em > now() - interval '15 minutes') >= 40 THEN
    RAISE EXCEPTION 'Muitas mensagens seguidas. Espere alguns minutos.';
  END IF;
  INSERT INTO public.tentativas(chave) VALUES ('msg:' || v_uid);
  INSERT INTO public.mensagens(id, aluno_id, de, texto, anexo, anexo_tipo) VALUES (coalesce(p_id, gen_random_uuid()), v_aluno, v_de, v_txt, p_anexo, v_tipo) RETURNING * INTO v_m;
  v_resumo := CASE WHEN v_txt <> '' THEN left(v_txt, 200) WHEN v_tipo = 'video' THEN '🎥 Mandou um vídeo' ELSE '📷 Mandou uma foto' END;
  SELECT nome INTO v_nome FROM public.alunos WHERE id = v_aluno;
  IF v_de = 'personal' THEN
    PERFORM public._disparar_push(public._contas_do_aluno(v_aluno), 'Mensagem do seu Personal 💬', v_resumo, './?aba=mensagens', 'msg');
  ELSE
    PERFORM public._disparar_push(ARRAY[v_m.personal_id], split_part(v_nome,' ',1) || ' 💬', v_resumo, './', 'msg-' || v_aluno);
  END IF;
  RETURN v_m;
END $function$;

CREATE OR REPLACE FUNCTION public.salvar_anamnese(p_aluno uuid, p_dados jsonb)
 RETURNS anamneses LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
DECLARE v_aluno uuid; v_por text; v_nasc date; v_sexo text; v_parq boolean[]; v_resp jsonb := '{}'; k text; v text; r public.anamneses;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Sessão expirada.'; END IF;
  IF public.eh_personal() THEN v_aluno := p_aluno; v_por := 'personal';
    IF NOT public._aluno_meu(v_aluno) THEN RAISE EXCEPTION 'Aluno não encontrado.'; END IF;
  ELSE v_aluno := public.meu_aluno_id(); v_por := 'aluno';
    IF v_aluno IS NULL OR (p_aluno IS NOT NULL AND p_aluno <> v_aluno) THEN RAISE EXCEPTION 'Você não tem permissão para fazer isso.'; END IF;
  END IF;
  IF jsonb_typeof(p_dados) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Respostas inválidas.'; END IF;
  BEGIN v_nasc := nullif(p_dados->>'nascimento','')::date; EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION 'Data de nascimento inválida.'; END;
  IF v_nasc IS NOT NULL AND (v_nasc < '1920-01-01' OR v_nasc > current_date - interval '8 years') THEN RAISE EXCEPTION 'Data de nascimento inválida.'; END IF;
  v_sexo := nullif(p_dados->>'sexo','');
  IF v_sexo IS NOT NULL AND v_sexo NOT IN ('F','M') THEN RAISE EXCEPTION 'Sexo inválido.'; END IF;
  IF jsonb_typeof(p_dados->'parq') = 'array' THEN
    IF jsonb_array_length(p_dados->'parq') > 7 THEN RAISE EXCEPTION 'Respostas inválidas.'; END IF;
    SELECT array_agg(x::boolean ORDER BY o) INTO v_parq FROM jsonb_array_elements_text(p_dados->'parq') WITH ORDINALITY AS t(x,o);
  END IF;
  FOREACH k IN ARRAY ARRAY['objetivo','lesoes','doencas','remedios','cirurgias','atividade','fuma','sono','obs'] LOOP
    v := left(trim(coalesce(p_dados->>k,'')), 300);
    IF v <> '' THEN v_resp := v_resp || jsonb_build_object(k, v); END IF;
  END LOOP;
  IF (p_dados->>'aceite') = 'true' THEN v_resp := v_resp || jsonb_build_object('aceite', true); END IF;
  INSERT INTO public.anamneses(aluno_id, nascimento, sexo, parq, respostas, atualizado_em, atualizado_por)
    VALUES (v_aluno, v_nasc, v_sexo, coalesce(v_parq,'{}'), v_resp, now(), v_por)
    ON CONFLICT (aluno_id) DO UPDATE SET nascimento = EXCLUDED.nascimento, sexo = EXCLUDED.sexo, parq = EXCLUDED.parq,
      respostas = EXCLUDED.respostas, atualizado_em = now(), atualizado_por = EXCLUDED.atualizado_por
    RETURNING * INTO r;
  IF v_por = 'aluno' AND true = ANY(coalesce(v_parq,'{}')) THEN
    PERFORM public._disparar_push(ARRAY[r.personal_id], 'Anamnese: atenção ⚠️',
      (SELECT split_part(nome,' ',1) FROM public.alunos WHERE id = v_aluno) || ' respondeu SIM em alguma pergunta de saúde. Veja antes do treino.', './', 'anamnese-' || v_aluno);
  END IF;
  RETURN r;
END $function$;

-- perfil do Personal logado (o app usa para saber se é admin)
CREATE OR REPLACE FUNCTION public.meu_perfil_personal() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object('nome', nome, 'is_admin', is_admin) FROM public.personal WHERE user_id = (SELECT public.meu_personal_id());
$$;

-- ---------- administrador (etapa 3) ----------
CREATE OR REPLACE FUNCTION public.admin_personais() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.eh_admin() THEN RAISE EXCEPTION 'Só o administrador pode ver isso.'; END IF;
  RETURN coalesce((SELECT jsonb_agg(x ORDER BY x->>'criado_em' DESC) FROM (
    SELECT jsonb_build_object(
      'user_id', p.user_id, 'nome', p.nome, 'email', u.email, 'criado_em', p.criado_em, 'ativo', p.ativo, 'is_admin', p.is_admin,
      'email_ok', u.email_confirmed_at IS NOT NULL, 'ultimo_acesso', u.last_sign_in_at,
      'alunos', (SELECT count(*) FROM public.alunos a WHERE a.personal_id = p.user_id),
      'alunos_ativos', (SELECT count(*) FROM public.alunos a WHERE a.personal_id = p.user_id AND a.ativo),
      'alunos_com_conta', (SELECT count(*) FROM public.vinculos v WHERE v.personal_id = p.user_id),
      'treinos_montados', (SELECT count(*) FROM public.treinos t WHERE t.personal_id = p.user_id),
      'treinos_feitos_30d', (SELECT count(*) FROM public.sessoes s WHERE s.personal_id = p.user_id AND s.status = 'feito' AND s.inicio > now() - interval '30 days'),
      'ultimo_treino_aluno', (SELECT max(s.inicio) FROM public.sessoes s WHERE s.personal_id = p.user_id)
    ) x FROM public.personal p JOIN auth.users u ON u.id = p.user_id) q), '[]'::jsonb);
END $$;

CREATE OR REPLACE FUNCTION public.admin_definir_ativo(p_personal uuid, p_ativo boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.eh_admin() THEN RAISE EXCEPTION 'Só o administrador pode fazer isso.'; END IF;
  IF p_personal = auth.uid() THEN RAISE EXCEPTION 'Você não pode bloquear a sua própria conta.'; END IF;
  UPDATE public.personal SET ativo = coalesce(p_ativo, true) WHERE user_id = p_personal AND NOT is_admin;
  IF NOT FOUND THEN RAISE EXCEPTION 'Personal não encontrado.'; END IF;
END $$;

-- permissões
DO $$ DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.meu_personal_id()','public.eh_personal()','public.eh_admin()','public._personal_do_aluno(uuid)','public._aluno_meu(uuid)',
    'public._pasta_aluno_minha(text)','public.meu_perfil_personal()','public.admin_personais()','public.admin_definir_ativo(uuid, boolean)'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION ' || f || ' FROM PUBLIC, anon';
    EXECUTE 'GRANT EXECUTE ON FUNCTION ' || f || ' TO authenticated';
  END LOOP;
  REVOKE EXECUTE ON FUNCTION public._id_admin() FROM PUBLIC, anon, authenticated;
  REVOKE EXECUTE ON FUNCTION public._trg_personal_id() FROM PUBLIC, anon, authenticated;
  REVOKE EXECUTE ON FUNCTION public._trg_pre_aluno() FROM PUBLIC, anon, authenticated;
END $$;

CREATE OR REPLACE FUNCTION public.enviar_pre_cadastro(p jsonb) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_h json; v_ip text; v_nome text; v_zap text; v_email text; v_idade int; v_dados jsonb; v_lesoes jsonb;
  v_obj text; v_niv text; v_loc text; v_dias text; v_mod text; v_hor text;
  v_sexo text; v_plano text; v_peso numeric; v_alt numeric; v_ch int; v_cm int; v_txt text;
BEGIN
  IF p IS NULL OR jsonb_typeof(p) <> 'object' THEN RETURN jsonb_build_object('erro','Preencha o formulário.'); END IF;
  IF coalesce(p->>'site','') <> '' THEN RETURN jsonb_build_object('ok', true); END IF;
  BEGIN v_h := current_setting('request.headers', true)::json; EXCEPTION WHEN others THEN v_h := NULL; END;
  v_ip := coalesce(v_h->>'cf-connecting-ip', split_part(coalesce(v_h->>'x-forwarded-for',''), ',', 1), 'sem-ip');
  DELETE FROM public.tentativas WHERE em < now() - interval '1 day';
  IF (SELECT count(*) FROM public.tentativas WHERE chave = 'preip:' || v_ip AND em > now() - interval '1 hour') >= 3 THEN
    RETURN jsonb_build_object('erro','Você já enviou alguns cadastros agora. Espere um pouco ou chame no WhatsApp.');
  END IF;
  IF (SELECT count(*) FROM public.pre_cadastros WHERE status = 'novo') >= 300 THEN
    RETURN jsonb_build_object('erro','Não foi possível enviar agora. Tente mais tarde.');
  END IF;
  v_nome := btrim(regexp_replace(coalesce(p->>'nome',''), '\s+', ' ', 'g'));
  v_zap := regexp_replace(coalesce(p->>'whatsapp',''), '\D', '', 'g');
  IF v_zap ~ '^55[0-9]{10,11}$' THEN v_zap := substr(v_zap, 3); END IF;
  v_email := lower(btrim(coalesce(p->>'email','')));
  IF char_length(v_nome) < 2 OR char_length(v_nome) > 80 THEN RETURN jsonb_build_object('erro','Escreva seu nome.'); END IF;
  IF v_zap !~ '^[0-9]{10,11}$' THEN RETURN jsonb_build_object('erro','WhatsApp com DDD, só números (ex.: 11 98765-4321).'); END IF;
  IF v_email <> '' AND (char_length(v_email) > 120 OR v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') THEN RETURN jsonb_build_object('erro','Confira o e-mail.'); END IF;
  IF coalesce(p->>'idade','') ~ '^[0-9]{1,3}$' THEN v_idade := (p->>'idade')::int; IF v_idade < 10 OR v_idade > 100 THEN v_idade := NULL; END IF; END IF;
  v_obj := p->>'objetivo'; v_niv := p->>'nivel'; v_loc := p->>'local'; v_dias := p->>'dias'; v_mod := coalesce(p->>'modalidade',''); v_hor := coalesce(p->>'horario','');
  IF v_obj NOT IN ('hipertrofia','emagrecimento','forca','saude') THEN RETURN jsonb_build_object('erro','Escolha o seu objetivo.'); END IF;
  IF v_niv NOT IN ('iniciante','intermediario','avancado') THEN RETURN jsonb_build_object('erro','Conte se você já treina.'); END IF;
  IF v_loc NOT IN ('academia','casa_eq','casa') THEN RETURN jsonb_build_object('erro','Escolha onde quer treinar.'); END IF;
  IF v_dias NOT IN ('1','2','3','4','5','6') THEN RETURN jsonb_build_object('erro','Escolha quantos dias por semana.'); END IF;
  IF v_mod NOT IN ('','presencial','online','tanto_faz') OR v_hor NOT IN ('','manha','tarde','noite') THEN RETURN jsonb_build_object('erro','Confira as escolhas.'); END IF;
  IF coalesce(p->>'aceite','') <> 'true' THEN RETURN jsonb_build_object('erro','Marque a autorização de contato para enviar.'); END IF;
  -- campos do site da consultoria (todos opcionais)
  v_sexo := coalesce(p->>'sexo',''); v_plano := coalesce(p->>'plano','');
  IF v_sexo NOT IN ('','f','m') OR v_plano NOT IN ('','mensal','trimestral','treino_mensal','treino_trimestral') THEN RETURN jsonb_build_object('erro','Confira as escolhas.'); END IF;
  v_txt := replace(coalesce(p->>'peso',''), ',', '.');
  IF v_txt ~ '^[0-9]{2,3}(\.[0-9])?$' THEN v_peso := v_txt::numeric; IF v_peso < 30 OR v_peso > 300 THEN v_peso := NULL; END IF; END IF;
  v_txt := replace(coalesce(p->>'altura',''), ',', '.');
  IF v_txt ~ '^[0-9](\.[0-9]{1,2})?$' THEN v_alt := round(v_txt::numeric * 100); ELSIF v_txt ~ '^[0-9]{3}$' THEN v_alt := v_txt::numeric; END IF;
  IF v_alt < 120 OR v_alt > 230 THEN v_alt := NULL; END IF;
  IF coalesce(p->>'corpo_hoje','') ~ '^[1-6]$' THEN v_ch := (p->>'corpo_hoje')::int; END IF;
  IF coalesce(p->>'corpo_meta','') ~ '^[1-6]$' THEN v_cm := (p->>'corpo_meta')::int; END IF;
  SELECT coalesce(jsonb_agg(x), '[]') INTO v_lesoes FROM jsonb_array_elements_text(CASE WHEN jsonb_typeof(p->'lesoes') = 'array' THEN p->'lesoes' ELSE '[]' END) x
   WHERE x IN ('ombro','joelho','lombar','punho','quadril','tornozelo','pescoco');
  v_dados := jsonb_build_object('objetivo', v_obj, 'nivel', v_niv, 'local', v_loc, 'dias', v_dias, 'modalidade', v_mod, 'horario', v_hor, 'lesoes', v_lesoes,
    'saude', left(btrim(coalesce(p->>'saude','')), 300), 'mensagem', left(btrim(coalesce(p->>'mensagem','')), 500))
    || jsonb_strip_nulls(jsonb_build_object('sexo', nullif(v_sexo,''), 'plano', nullif(v_plano,''), 'peso', v_peso, 'altura', v_alt,
         'corpo_hoje', v_ch, 'corpo_meta', v_cm, 'dificuldade', nullif(left(btrim(coalesce(p->>'dificuldade','')), 300), ''),
         'origem', CASE WHEN p->>'origem' = 'consultoria' THEN 'consultoria' END,
         'diagnostico', nullif(left(btrim(coalesce(p->>'diagnostico','')), 3000), '')));
  INSERT INTO public.tentativas(chave) VALUES ('preip:' || v_ip);
  -- o site da consultoria e o /cadastro/ são do administrador (Danilo)
  INSERT INTO public.pre_cadastros(nome, whatsapp, email, idade, dados, personal_id) VALUES (v_nome, v_zap, v_email, v_idade, v_dados, public._id_admin());
  PERFORM public._disparar_push(ARRAY[public._id_admin()], 'Novo pré-cadastro 🙋',
    left(split_part(v_nome,' ',1) || ' quer treinar: ' || CASE v_obj WHEN 'hipertrofia' THEN 'hipertrofia' WHEN 'emagrecimento' THEN 'emagrecimento' WHEN 'forca' THEN 'força' ELSE 'saúde e condicionamento' END ||
      CASE v_mod WHEN 'presencial' THEN ' · presencial' WHEN 'online' THEN ' · consultoria online' ELSE '' END ||
      CASE v_plano WHEN 'mensal' THEN ' · treino + nutri mensal' WHEN 'trimestral' THEN ' · treino + nutri trimestral' WHEN 'treino_mensal' THEN ' · só treino mensal' WHEN 'treino_trimestral' THEN ' · só treino trimestral' ELSE '' END, 200), './?aba=interessados', 'precadastro');
  RETURN jsonb_build_object('ok', true);
END $$;


-- índice da chave estrangeira (advisor)
CREATE INDEX IF NOT EXISTS pre_cadastros_aluno ON public.pre_cadastros(aluno_id);

-- =====================================================================
-- VÁRIOS PERSONAIS — etapa 2 (pedido do Danilo, 2026-12-17)
-- Personal novo se cadastra pelo link (?personal), confirma o e-mail e
-- fica ESPERANDO A APROVAÇÃO do administrador. Ao aprovar, o admin escolhe
-- o teste grátis (dias) ou "sem prazo". Teste vencido = sem acesso (dados ficam).
-- Pagamento: ainda não (plataforma a definir; não será a Kiwify).
-- =====================================================================
ALTER TABLE public.personal
  ADD COLUMN IF NOT EXISTS whatsapp text,
  ADD COLUMN IF NOT EXISTS aprovado_em timestamptz,
  ADD COLUMN IF NOT EXISTS teste_ate date;
UPDATE public.personal SET aprovado_em = criado_em WHERE aprovado_em IS NULL;
ALTER TABLE public.personal DROP CONSTRAINT IF EXISTS personal_whatsapp_ok;
ALTER TABLE public.personal ADD CONSTRAINT personal_whatsapp_ok CHECK (whatsapp IS NULL OR whatsapp ~ '^[0-9]{10,13}$');
-- quem se cadastra pelo link entra bloqueado até a aprovação
ALTER TABLE public.personal ALTER COLUMN ativo SET DEFAULT false;

-- data de hoje no horário de Brasília
CREATE OR REPLACE FUNCTION public._hoje_br() RETURNS date LANGUAGE sql STABLE SET search_path = public AS $$
  SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date;
$$;
REVOKE EXECUTE ON FUNCTION public._hoje_br() FROM PUBLIC, anon, authenticated;

-- acesso liberado = aprovado, ativo e dentro do prazo (sem prazo = NULL)
CREATE OR REPLACE FUNCTION public.meu_personal_id() RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT user_id FROM public.personal WHERE user_id = (SELECT auth.uid()) AND ativo AND aprovado_em IS NOT NULL
     AND (teste_ate IS NULL OR teste_ate >= public._hoje_br());
$$;
CREATE OR REPLACE FUNCTION public.eh_personal() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT (SELECT public.meu_personal_id()) IS NOT NULL;
$$;
CREATE OR REPLACE FUNCTION public.eh_admin() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.personal WHERE user_id = (SELECT auth.uid()) AND ativo AND is_admin);
$$;

-- situação do cadastro de Personal de quem está logado (o app usa para dizer "esperando aprovação", "bloqueado", "teste terminou")
CREATE OR REPLACE FUNCTION public.meu_cadastro_personal() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object(
    'status', CASE WHEN p.aprovado_em IS NULL THEN 'pendente' WHEN NOT p.ativo THEN 'bloqueado'
                   WHEN p.teste_ate IS NOT NULL AND p.teste_ate < public._hoje_br() THEN 'vencido' ELSE 'ativo' END,
    'teste_ate', p.teste_ate, 'nome', p.nome, 'is_admin', p.is_admin)
  FROM public.personal p WHERE p.user_id = (SELECT auth.uid());
$$;
REVOKE EXECUTE ON FUNCTION public.meu_cadastro_personal() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.meu_cadastro_personal() TO authenticated;

-- conta nova com tipo=personal (cadastro pelo link): cria o Personal esperando aprovação.
-- Nunca impede o cadastro (qualquer erro aqui é ignorado).
CREATE OR REPLACE FUNCTION public._personal_novo() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE m jsonb := coalesce(NEW.raw_user_meta_data, '{}'::jsonb); v_nome text; v_zap text;
BEGIN
  IF coalesce(m->>'tipo', '') <> 'personal' OR coalesce(m->>'codigo', '') <> '' THEN RETURN NEW; END IF;
  BEGIN
    v_nome := left(btrim(regexp_replace(coalesce(m->>'nome', ''), '\s+', ' ', 'g')), 80);
    v_zap := regexp_replace(coalesce(m->>'whatsapp', ''), '\D', '', 'g');
    IF char_length(v_zap) NOT BETWEEN 10 AND 13 THEN v_zap := NULL; END IF;
    IF char_length(v_nome) < 2 THEN RETURN NEW; END IF;
    IF (SELECT count(*) FROM public.personal WHERE aprovado_em IS NULL) >= 100 THEN RETURN NEW; END IF;  -- proteção contra robôs
    INSERT INTO public.personal(user_id, nome, whatsapp, ativo, is_admin, aprovado_em)
      VALUES (NEW.id, v_nome, v_zap, false, false, NULL) ON CONFLICT DO NOTHING;
  EXCEPTION WHEN others THEN NULL;
  END;
  RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION public._personal_novo() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_personal_novo ON auth.users;
CREATE TRIGGER trg_personal_novo AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION public._personal_novo();

-- e-mail confirmado de um Personal esperando aprovação: avisa o administrador
CREATE OR REPLACE FUNCTION public._personal_confirmou() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_nome text;
BEGIN
  IF OLD.email_confirmed_at IS NULL AND NEW.email_confirmed_at IS NOT NULL THEN
    SELECT nome INTO v_nome FROM public.personal WHERE user_id = NEW.id AND aprovado_em IS NULL;
    IF v_nome IS NOT NULL THEN
      BEGIN
        PERFORM public._disparar_push(ARRAY[public._id_admin()], 'Novo Personal quer usar o app',
          left(v_nome || ' se cadastrou. Toque para aprovar ou recusar.', 200), './?aba=personais', 'personal-novo');
      EXCEPTION WHEN others THEN NULL;
      END;
    END IF;
  END IF;
  RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION public._personal_confirmou() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_personal_confirmou ON auth.users;
CREATE TRIGGER trg_personal_confirmou AFTER UPDATE OF email_confirmed_at ON auth.users FOR EACH ROW EXECUTE FUNCTION public._personal_confirmou();

-- admin: aprovar / mudar prazo (p_dias NULL = sem prazo; 1 a 365 dias de teste a partir de hoje)
CREATE OR REPLACE FUNCTION public.admin_aprovar_personal(p_personal uuid, p_dias integer) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.eh_admin() THEN RAISE EXCEPTION 'Só o administrador pode fazer isso.'; END IF;
  IF p_dias IS NOT NULL AND (p_dias < 1 OR p_dias > 365) THEN RAISE EXCEPTION 'Prazo inválido.'; END IF;
  UPDATE public.personal SET ativo = true, aprovado_em = coalesce(aprovado_em, now()),
         teste_ate = CASE WHEN p_dias IS NULL THEN NULL ELSE public._hoje_br() + p_dias END
   WHERE user_id = p_personal AND NOT is_admin;
  IF NOT FOUND THEN RAISE EXCEPTION 'Personal não encontrado.'; END IF;
END $$;
REVOKE EXECUTE ON FUNCTION public.admin_aprovar_personal(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_aprovar_personal(uuid, integer) TO authenticated;

-- admin: recusar um cadastro que ainda não foi aprovado (apaga a conta; só se não tiver alunos)
CREATE OR REPLACE FUNCTION public.admin_recusar_personal(p_personal uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.eh_admin() THEN RAISE EXCEPTION 'Só o administrador pode fazer isso.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.personal WHERE user_id = p_personal AND aprovado_em IS NULL AND NOT is_admin) THEN
    RAISE EXCEPTION 'Só dá para recusar um cadastro que ainda está esperando aprovação.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.alunos WHERE personal_id = p_personal) THEN RAISE EXCEPTION 'Este Personal já tem alunos.'; END IF;
  DELETE FROM auth.users WHERE id = p_personal;
END $$;
REVOKE EXECUTE ON FUNCTION public.admin_recusar_personal(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_recusar_personal(uuid) TO authenticated;

-- painel: com WhatsApp, situação e prazo
CREATE OR REPLACE FUNCTION public.admin_personais() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT public.eh_admin() THEN RAISE EXCEPTION 'Só o administrador pode ver isso.'; END IF;
  RETURN coalesce((SELECT jsonb_agg(x ORDER BY (x->>'status') = 'pendente' DESC, x->>'criado_em' DESC) FROM (
    SELECT jsonb_build_object(
      'user_id', p.user_id, 'nome', p.nome, 'email', u.email, 'whatsapp', p.whatsapp, 'criado_em', p.criado_em, 'ativo', p.ativo, 'is_admin', p.is_admin,
      'aprovado_em', p.aprovado_em, 'teste_ate', p.teste_ate,
      'status', CASE WHEN p.aprovado_em IS NULL THEN 'pendente' WHEN NOT p.ativo THEN 'bloqueado'
                     WHEN p.teste_ate IS NOT NULL AND p.teste_ate < public._hoje_br() THEN 'vencido' ELSE 'ativo' END,
      'email_ok', u.email_confirmed_at IS NOT NULL, 'ultimo_acesso', u.last_sign_in_at,
      'alunos', (SELECT count(*) FROM public.alunos a WHERE a.personal_id = p.user_id),
      'alunos_ativos', (SELECT count(*) FROM public.alunos a WHERE a.personal_id = p.user_id AND a.ativo),
      'alunos_com_conta', (SELECT count(*) FROM public.vinculos v WHERE v.personal_id = p.user_id),
      'treinos_montados', (SELECT count(*) FROM public.treinos t WHERE t.personal_id = p.user_id),
      'treinos_feitos_30d', (SELECT count(*) FROM public.sessoes s WHERE s.personal_id = p.user_id AND s.status = 'feito' AND s.inicio > now() - interval '30 days'),
      'ultimo_treino_aluno', (SELECT max(s.inicio) FROM public.sessoes s WHERE s.personal_id = p.user_id)
    ) x FROM public.personal p JOIN auth.users u ON u.id = p.user_id) q), '[]'::jsonb);
END $$;

-- convite do aluno: quando o Personal enviou (mostra "Convite enviado em DD/MM")
ALTER TABLE public.alunos ADD COLUMN IF NOT EXISTS convite_em timestamptz;
GRANT UPDATE (convite_em) ON public.alunos TO authenticated;
DROP FUNCTION IF EXISTS public.alunos_do_personal();
CREATE FUNCTION public.alunos_do_personal()
 RETURNS TABLE(id uuid, nome text, objetivo text, obs text, treino_ate date, ativo boolean, criado_em timestamptz, codigo character, conta_email text, conta_ok boolean, convite_em timestamptz)
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_p uuid := public.meu_personal_id();
BEGIN
  IF v_p IS NULL THEN RAISE EXCEPTION 'Só o Personal pode fazer isso.'; END IF;
  RETURN QUERY SELECT a.id, a.nome, a.objetivo, a.obs, a.treino_ate, a.ativo, a.criado_em, c.codigo,
      u.email::text, (u.email_confirmed_at IS NOT NULL), a.convite_em
    FROM public.alunos a
    LEFT JOIN public.codigos_acesso c ON c.aluno_id = a.id
    LEFT JOIN public.vinculos v ON v.aluno_id = a.id
    LEFT JOIN auth.users u ON u.id = v.user_id
   WHERE a.personal_id = v_p
   ORDER BY a.nome;
END $$;
REVOKE EXECUTE ON FUNCTION public.alunos_do_personal() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.alunos_do_personal() TO authenticated;

-- =====================================================================
-- Antes de divulgar (pedido do Danilo, 2026-12-18): aceite dos termos,
-- perfil do Personal (nome e WhatsApp) e apagar a própria conta (LGPD).
-- =====================================================================
ALTER TABLE public.personal ADD COLUMN IF NOT EXISTS termos_em timestamptz, ADD COLUMN IF NOT EXISTS termos_versao text;
ALTER TABLE public.personal DROP CONSTRAINT IF EXISTS personal_nome_ok;
ALTER TABLE public.personal ADD CONSTRAINT personal_nome_ok CHECK (char_length(btrim(nome)) BETWEEN 2 AND 80);
-- Meu perfil: o Personal muda o próprio nome e WhatsApp (o RLS já limita à própria linha)
GRANT UPDATE (whatsapp) ON public.personal TO authenticated;

-- cadastro pelo link: só cria o Personal se aceitou os termos (o app sempre manda a versão)
CREATE OR REPLACE FUNCTION public._personal_novo() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE m jsonb := coalesce(NEW.raw_user_meta_data, '{}'::jsonb); v_nome text; v_zap text; v_termos text;
BEGIN
  IF coalesce(m->>'tipo', '') <> 'personal' OR coalesce(m->>'codigo', '') <> '' THEN RETURN NEW; END IF;
  BEGIN
    v_nome := left(btrim(regexp_replace(coalesce(m->>'nome', ''), '\s+', ' ', 'g')), 80);
    v_zap := regexp_replace(coalesce(m->>'whatsapp', ''), '\D', '', 'g');
    v_termos := left(coalesce(m->>'termos', ''), 20);
    IF char_length(v_zap) NOT BETWEEN 10 AND 13 THEN v_zap := NULL; END IF;
    IF char_length(v_nome) < 2 OR v_termos = '' THEN RETURN NEW; END IF;
    IF (SELECT count(*) FROM public.personal WHERE aprovado_em IS NULL) >= 100 THEN RETURN NEW; END IF;
    INSERT INTO public.personal(user_id, nome, whatsapp, ativo, is_admin, aprovado_em, termos_em, termos_versao)
      VALUES (NEW.id, v_nome, v_zap, false, false, NULL, now(), v_termos) ON CONFLICT DO NOTHING;
  EXCEPTION WHEN others THEN NULL;
  END;
  RETURN NEW;
END $$;

-- Personal apaga a própria conta e TUDO dele (alunos, treinos, histórico, avaliações, recados,
-- financeiro, exercícios próprios, modelos e as contas dos alunos dele). O administrador não pode.
-- Os arquivos (fotos/vídeos) o app apaga antes pela API de Storage.
CREATE OR REPLACE FUNCTION public.apagar_minha_conta_personal(p_confirma text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_p uuid := (SELECT auth.uid()); v_contas uuid[];
BEGIN
  IF v_p IS NULL OR NOT EXISTS (SELECT 1 FROM public.personal WHERE user_id = v_p) THEN RAISE EXCEPTION 'Só o Personal pode fazer isso.'; END IF;
  IF EXISTS (SELECT 1 FROM public.personal WHERE user_id = v_p AND is_admin) THEN RAISE EXCEPTION 'O administrador não pode apagar a própria conta por aqui.'; END IF;
  IF upper(btrim(coalesce(p_confirma, ''))) <> 'APAGAR' THEN RAISE EXCEPTION 'Digite APAGAR para confirmar.'; END IF;
  SELECT array_agg(user_id) INTO v_contas FROM public.vinculos WHERE personal_id = v_p;
  DELETE FROM public.pre_cadastros WHERE personal_id = v_p;
  DELETE FROM public.alunos WHERE personal_id = v_p;          -- leva treinos, itens, sessões, séries, avaliações, recados, financeiro, vínculos
  DELETE FROM public.modelos WHERE personal_id = v_p;
  DELETE FROM public.treinos WHERE personal_id = v_p;
  DELETE FROM public.exercicios WHERE personal_id = v_p;
  IF v_contas IS NOT NULL THEN
    DELETE FROM auth.users WHERE id = ANY (v_contas) AND NOT EXISTS (SELECT 1 FROM public.personal p WHERE p.user_id = auth.users.id);
  END IF;
  DELETE FROM auth.users WHERE id = v_p;                       -- leva a linha em personal e os avisos
END $$;
REVOKE EXECUTE ON FUNCTION public.apagar_minha_conta_personal(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.apagar_minha_conta_personal(text) TO authenticated;

-- Aluno apaga a própria conta (login). O histórico de treinos fica com o Personal (é ele quem cuida dos dados do aluno).
CREATE OR REPLACE FUNCTION public.apagar_minha_conta_aluno(p_confirma text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_u uuid := (SELECT auth.uid()); v_aluno uuid; v_p uuid; v_nome text;
BEGIN
  SELECT v.aluno_id, v.personal_id INTO v_aluno, v_p FROM public.vinculos v WHERE v.user_id = v_u;
  IF v_aluno IS NULL OR EXISTS (SELECT 1 FROM public.personal WHERE user_id = v_u) THEN RAISE EXCEPTION 'Só o aluno pode fazer isso.'; END IF;
  IF upper(btrim(coalesce(p_confirma, ''))) <> 'APAGAR' THEN RAISE EXCEPTION 'Digite APAGAR para confirmar.'; END IF;
  SELECT nome INTO v_nome FROM public.alunos WHERE id = v_aluno;
  DELETE FROM auth.users WHERE id = v_u;
  BEGIN
    PERFORM public._avisar_personal(v_p, 'Conta apagada', left(coalesce(v_nome, 'Um aluno') || ' apagou a conta do app. O histórico continua com você.', 200));
  EXCEPTION WHEN others THEN NULL;
  END;
END $$;
REVOKE EXECUTE ON FUNCTION public.apagar_minha_conta_aluno(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.apagar_minha_conta_aluno(text) TO authenticated;

-- aluno apagado junto com os treinos: não marca "treino atualizado" para quem não existe mais (dava erro de chave estrangeira)
CREATE OR REPLACE FUNCTION public._trg_treino_mudou() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_aluno uuid;
BEGIN
  IF TG_TABLE_NAME = 'treinos' THEN
    v_aluno := CASE WHEN TG_OP = 'DELETE' THEN OLD.aluno_id ELSE NEW.aluno_id END;
  ELSE
    SELECT t.aluno_id INTO v_aluno FROM public.treinos t WHERE t.id = CASE WHEN TG_OP = 'DELETE' THEN OLD.treino_id ELSE NEW.treino_id END;
  END IF;
  IF v_aluno IS NOT NULL AND public.eh_personal() AND EXISTS (SELECT 1 FROM public.alunos WHERE id = v_aluno) THEN
    INSERT INTO public.avisos_treino(aluno_id, alterado_em) VALUES (v_aluno, now())
      ON CONFLICT (aluno_id) DO UPDATE SET alterado_em = now();
  END IF;
  RETURN NULL;
END $$;

-- perfil do Personal no app traz também o WhatsApp
CREATE OR REPLACE FUNCTION public.meu_cadastro_personal() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object(
    'status', CASE WHEN p.aprovado_em IS NULL THEN 'pendente' WHEN NOT p.ativo THEN 'bloqueado'
                   WHEN p.teste_ate IS NOT NULL AND p.teste_ate < public._hoje_br() THEN 'vencido' ELSE 'ativo' END,
    'teste_ate', p.teste_ate, 'nome', p.nome, 'is_admin', p.is_admin, 'whatsapp', p.whatsapp)
  FROM public.personal p WHERE p.user_id = (SELECT auth.uid());
$$;

-- =====================================================================
-- Revisão geral (2026-12-22)
-- =====================================================================
-- 1) treino feito sem internet e enviado dias depois mantém a data certa (antes: no máximo 12 h para trás; agora 7 dias)
CREATE OR REPLACE FUNCTION public.iniciar_sessao(p_treino uuid, p_id uuid DEFAULT NULL, p_inicio timestamptz DEFAULT NULL)
 RETURNS public.sessoes LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_aluno uuid := public.meu_aluno_id(); v_t public.treinos; v_s public.sessoes;
  v_ini timestamptz := greatest(least(coalesce(p_inicio, now()), now()), now() - interval '7 days');
BEGIN
  IF v_aluno IS NULL THEN RAISE EXCEPTION 'Entre com a sua conta.'; END IF;
  IF p_id IS NOT NULL THEN
    SELECT * INTO v_s FROM public.sessoes WHERE id = p_id AND aluno_id = v_aluno;
    IF FOUND THEN RETURN v_s; END IF;
  END IF;
  SELECT * INTO v_t FROM public.treinos WHERE id = p_treino AND aluno_id = v_aluno;
  IF NOT FOUND THEN RAISE EXCEPTION 'Treino não encontrado.'; END IF;
  UPDATE public.sessoes s SET status = 'feito', fim = greatest(s.inicio, (SELECT max(feito_em) FROM public.series_feitas f WHERE f.sessao_id = s.id))
   WHERE s.aluno_id = v_aluno AND s.status = 'andamento' AND s.inicio < now() - interval '6 hours'
     AND EXISTS (SELECT 1 FROM public.series_feitas f WHERE f.sessao_id = s.id);
  DELETE FROM public.sessoes WHERE aluno_id = v_aluno AND status = 'andamento' AND inicio < now() - interval '6 hours';
  SELECT * INTO v_s FROM public.sessoes WHERE aluno_id = v_aluno AND status = 'andamento';
  IF FOUND THEN RETURN v_s; END IF;
  INSERT INTO public.sessoes(id, aluno_id, treino_id, treino_nome, inicio)
    VALUES (coalesce(p_id, gen_random_uuid()), v_aluno, v_t.id, left(v_t.nome || CASE WHEN v_t.foco <> '' THEN ' · ' || v_t.foco ELSE '' END, 130), v_ini)
    RETURNING * INTO v_s;
  RETURN v_s;
END $$;

-- 2) exercício de outro Personal não entra em treino (só os da biblioteca comum ou os próprios)
CREATE OR REPLACE FUNCTION public._trg_item_exercicio() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.exercicios e JOIN public.treinos t ON t.id = NEW.treino_id
                  WHERE e.id = NEW.exercicio_id AND (e.personal_id IS NULL OR e.personal_id = t.personal_id)) THEN
    RAISE EXCEPTION 'Exercício não encontrado.';
  END IF;
  RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION public._trg_item_exercicio() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_item_exercicio ON public.treino_itens;
CREATE TRIGGER trg_item_exercicio BEFORE INSERT OR UPDATE OF exercicio_id, treino_id ON public.treino_itens
  FOR EACH ROW EXECUTE FUNCTION public._trg_item_exercicio();

-- 3) limpeza de madrugada (4h de Brasília): fecha treino esquecido aberto há 2 dias (o app do aluno fecha antes, com 6 h)
--    e apaga registros técnicos antigos
CREATE OR REPLACE FUNCTION public._limpeza_diaria() RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  UPDATE public.sessoes s SET status = 'feito', fim = greatest(s.inicio, (SELECT max(feito_em) FROM public.series_feitas f WHERE f.sessao_id = s.id))
   WHERE s.status = 'andamento' AND s.inicio < now() - interval '2 days'
     AND EXISTS (SELECT 1 FROM public.series_feitas f WHERE f.sessao_id = s.id)
     AND NOT EXISTS (SELECT 1 FROM public.series_feitas f WHERE f.sessao_id = s.id AND f.feito_em > now() - interval '6 hours');
  DELETE FROM public.sessoes s WHERE s.status = 'andamento' AND s.inicio < now() - interval '2 days'
     AND NOT EXISTS (SELECT 1 FROM public.series_feitas f WHERE f.sessao_id = s.id);
  DELETE FROM public.tentativas WHERE em < now() - interval '1 day';
  DELETE FROM public.alarmes_descanso WHERE fim < now() - interval '1 day';
  DELETE FROM cron.job_run_details WHERE end_time < now() - interval '7 days';
END $$;
REVOKE EXECUTE ON FUNCTION public._limpeza_diaria() FROM PUBLIC, anon, authenticated;
SELECT cron.schedule('limpeza-diaria', '0 7 * * *', 'SELECT public._limpeza_diaria()');

-- 4) o Personal lista os próprios arquivos do bucket "midias" (sem isso, "Apagar minha conta" não conseguia apagá-los)
DROP POLICY IF EXISTS midias_sel ON storage.objects;
CREATE POLICY midias_sel ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'midias' AND (storage.foldername(name))[1] = ((SELECT auth.uid()))::text);

-- =====================================================================
-- Logo do Personal no app do aluno (2026-12-29)
-- =====================================================================
-- Guarda só o caminho: arquivo do próprio site ("logos/…") ou da pasta da conta no bucket "midias".
-- Nome terminado em "-claro.png" = logo escuro, que o app mostra sobre fundo branco.
ALTER TABLE public.personal ADD COLUMN IF NOT EXISTS logo text;
ALTER TABLE public.personal DROP CONSTRAINT IF EXISTS personal_logo_ok;
ALTER TABLE public.personal ADD CONSTRAINT personal_logo_ok CHECK (
  logo IS NULL
  OR logo ~ '^logos/[a-z0-9-]{1,60}\.png$'
  OR (starts_with(logo, user_id::text || '/') AND logo ~ '^[0-9a-f-]{36}/logo-[0-9A-Za-z-]{8,80}\.png$'));
GRANT UPDATE (logo) ON public.personal TO authenticated;   -- o RLS continua: cada um só muda a própria linha

-- nome e logo do Personal (para ele mesmo e para os alunos dele).
-- meu_personal_nome() continua existindo para quem ainda está com a versão antiga guardada no celular.
CREATE OR REPLACE FUNCTION public.meu_personal() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object('nome', nome, 'logo', logo) FROM public.personal
   WHERE user_id = coalesce(public.meu_personal_id(), public._personal_do_aluno(public.meu_aluno_id()));
$$;
REVOKE ALL ON FUNCTION public.meu_personal() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.meu_personal() TO authenticated;

CREATE OR REPLACE FUNCTION public.meu_cadastro_personal() RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT jsonb_build_object(
    'status', CASE WHEN p.aprovado_em IS NULL THEN 'pendente' WHEN NOT p.ativo THEN 'bloqueado'
                   WHEN p.teste_ate IS NOT NULL AND p.teste_ate < public._hoje_br() THEN 'vencido' ELSE 'ativo' END,
    'teste_ate', p.teste_ate, 'nome', p.nome, 'is_admin', p.is_admin, 'whatsapp', p.whatsapp, 'logo', p.logo)
  FROM public.personal p WHERE p.user_id = (SELECT auth.uid());
$$;
UPDATE public.personal SET logo = 'logos/danilo-luiz.png' WHERE is_admin AND logo IS NULL;

-- limite antigo do nome (60) que sobrou: o app e a regra personal_nome_ok aceitam de 2 a 80 letras.
-- Com ele, um Personal com nome de 61 a 80 letras se cadastrava e não aparecia na lista para aprovar.
ALTER TABLE public.personal DROP CONSTRAINT IF EXISTS personal_nome_check;
