-- =====================================================================
-- Treino do Dia — schema do Supabase
-- APLICADO em 2026-12-12 no projeto `treino-do-dia` (yzhuxcjvjoofonzehgog,
-- São Paulo / sa-east-1) pelas migrations tabelas_e_rls, rpcs_e_contas e
-- storage_midias. Mudança nova: migration nova + atualizar este arquivo.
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
