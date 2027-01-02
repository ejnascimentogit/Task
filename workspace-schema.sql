-- Painel multi-workspace (estilo Notion) — schema completo
-- Baseado em supabase-schema.sql (referência), adaptado para múltiplos workspaces
-- isolados no mesmo banco, cada um com seu perfil_tipo (pessoal | equipe | projeto).
-- Cole este arquivo inteiro no SQL Editor do Supabase e clique em "Run".

-- ══════════════════════════════════════════════════════════════
-- 1. WORKSPACES E MEMBROS
-- ══════════════════════════════════════════════════════════════

create table public.workspaces (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  perfil_tipo text not null check (perfil_tipo in ('pessoal','equipe','projeto')),
  owner_id uuid not null references auth.users(id),
  invite_code text not null unique default substr(md5(random()::text || clock_timestamp()::text), 1, 8),
  entidade_label text,
  cor_destaque text not null default '#00FF7A',
  cor_fundo text not null default '#F4F5F3',
  codigo_automatico boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.workspace_membros (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  user_id uuid references auth.users(id),
  email text not null,
  nome text default '',
  role text not null default 'membro' check (role in ('admin','membro')),
  status text not null default 'pendente' check (status in ('pendente','ativo')),
  apenas_visualizacao boolean not null default false,
  created_at timestamptz not null default now()
);

create unique index idx_workspace_membros_email on public.workspace_membros (workspace_id, lower(email));
create index idx_workspace_membros_user on public.workspace_membros (user_id);
create index idx_workspace_membros_workspace on public.workspace_membros (workspace_id);

-- ══════════════════════════════════════════════════════════════
-- 2. TABELAS DE DOMÍNIO (adaptadas de supabase-schema.sql, todas com workspace_id)
-- ══════════════════════════════════════════════════════════════

create table public.entidades (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  codigo text,
  nome text not null,
  responsavel text default '',
  etapa text not null default 'kickoff',
  fase text not null default 'implantacao' check (fase in ('implantacao','base')),
  saude text not null default 'verde' check (saude in ('verde','amarelo','vermelho')),
  saude_motivo text default '',
  observacao text default '',
  inicio date not null default current_date,
  ultimo_contato date,
  proximo_contato date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (workspace_id, codigo)
);

create table public.contatos_entidade (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  entidade_id uuid not null references public.entidades(id) on delete cascade,
  nome text not null,
  telefone text default '',
  cargo text default '',
  created_at timestamptz not null default now()
);

create table public.pendencias (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  entidade_id uuid not null references public.entidades(id) on delete cascade,
  texto text not null,
  responsavel text not null check (responsavel in ('entidade','equipe')),
  feito boolean not null default false,
  observacao text default '',
  created_at timestamptz not null default now()
);

create table public.historico (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  entidade_id uuid not null references public.entidades(id) on delete cascade,
  data date not null default current_date,
  texto text not null,
  created_at timestamptz not null default now()
);

create table public.etapas (
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  id text not null,
  nome text not null,
  cor text not null default '#3B82F6',
  ordem int not null,
  created_at timestamptz not null default now(),
  primary key (workspace_id, id)
);

create table public.tipos_agendamento (
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  id text not null,
  nome text not null,
  icone text not null default '📌',
  ordem int not null,
  created_at timestamptz not null default now(),
  primary key (workspace_id, id)
);

create table public.agendamentos (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  entidade_id uuid references public.entidades(id) on delete set null,
  entidade_nome text default '',
  titulo text not null,
  tipo text not null default 'reuniao',
  data date not null,
  hora time,
  observacao text default '',
  feito boolean not null default false,
  responsavel text default '',
  participantes text[] default '{}',
  reagendado_de date,
  created_at timestamptz not null default now()
);

-- Raias do Kanban editáveis por workspace. "concluida" é reservada/fixa no app (não vive
-- nesta tabela) por causa da regra de resolução obrigatória + histórico automático.
create table public.kanban_colunas (
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  id text not null,
  nome text not null,
  ordem int not null,
  ativo boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (workspace_id, id)
);

create table public.atividades (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  responsavel text not null,
  criado_por text default '',
  titulo text not null default '',
  descricao text default '',
  entidade_nome text default '',
  label text check (label in ('red','orange','yellow','blue') or label is null),
  coluna text not null default 'afazer',
  urgente boolean not null default false,
  cancelado boolean not null default false,
  resolucao text default '',
  participantes text[] default '{}',
  concluido_em date,
  ordem int not null default 0,
  created_at timestamptz not null default now()
);

-- Liga um agendamento à atividade criada a partir dele (botão "Criar Atividade" no modal de
-- Agendamento), evitando duplicar o mesmo assunto/observação em atividades manualmente.
alter table public.agendamentos add column atividade_id uuid references public.atividades(id) on delete set null;

create table public.atividade_imagens (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  atividade_id uuid not null references public.atividades(id) on delete cascade,
  path text not null,
  url text not null,
  created_at timestamptz not null default now()
);

create table public.treinamentos_etapas (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  entidade_id uuid not null references public.entidades(id) on delete cascade,
  titulo text not null,
  analista text default '',
  usuario_chave text default '',
  link_reuniao text default '',
  data date,
  hora time,
  data_termino date,
  concluido boolean not null default false,
  lembrete_ativo boolean not null default false,
  ordem int not null default 0,
  created_at timestamptz not null default now()
);

create table public.treinamentos_padrao (
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  id text not null,
  nome text not null,
  ordem int not null,
  created_at timestamptz not null default now(),
  primary key (workspace_id, id)
);

create table public.treinamento_etapa_atividades (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  etapa_id uuid not null references public.treinamentos_etapas(id) on delete cascade,
  texto text not null,
  feito boolean not null default false,
  ordem int not null default 0,
  created_at timestamptz not null default now()
);

create table public.feriados_datas (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  nome text not null,
  mes int not null check (mes between 1 and 12),
  dia int not null check (dia between 1 and 31),
  tipo text not null default 'comercial' check (tipo in ('estadual','municipal','comercial')),
  created_at timestamptz not null default now()
);

-- índices
create index idx_entidades_workspace on public.entidades(workspace_id);
create index idx_contatos_entidade_entidade on public.contatos_entidade(entidade_id);
create index idx_contatos_entidade_workspace on public.contatos_entidade(workspace_id);
create index idx_pendencias_entidade on public.pendencias(entidade_id);
create index idx_pendencias_workspace on public.pendencias(workspace_id);
create index idx_historico_entidade on public.historico(entidade_id);
create index idx_historico_workspace on public.historico(workspace_id);
create index idx_etapas_workspace on public.etapas(workspace_id);
create index idx_tipos_agendamento_workspace on public.tipos_agendamento(workspace_id);
create index idx_agendamentos_entidade on public.agendamentos(entidade_id);
create index idx_agendamentos_workspace on public.agendamentos(workspace_id);
create index idx_agendamentos_data on public.agendamentos(data);
create index idx_atividades_workspace on public.atividades(workspace_id);
create index idx_atividades_responsavel on public.atividades(responsavel);
create index idx_atividades_concluido_em on public.atividades(concluido_em);
create index idx_atividade_imagens_atividade on public.atividade_imagens(atividade_id);
create index idx_atividade_imagens_workspace on public.atividade_imagens(workspace_id);
create index idx_treinamentos_etapas_entidade on public.treinamentos_etapas(entidade_id);
create index idx_treinamentos_etapas_workspace on public.treinamentos_etapas(workspace_id);
create index idx_trein_etapa_ativ_etapa on public.treinamento_etapa_atividades(etapa_id);
create index idx_trein_etapa_ativ_workspace on public.treinamento_etapa_atividades(workspace_id);
create index idx_feriados_datas_workspace on public.feriados_datas(workspace_id);

-- ══════════════════════════════════════════════════════════════
-- 3. FUNÇÕES AUXILIARES DE AUTORIZAÇÃO (usadas nas policies de RLS)
-- ══════════════════════════════════════════════════════════════

create or replace function public.is_member(ws_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists(
    select 1 from public.workspace_membros
    where workspace_id = ws_id and user_id = auth.uid() and status = 'ativo'
  );
$$;

create or replace function public.is_admin(ws_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists(
    select 1 from public.workspace_membros
    where workspace_id = ws_id and user_id = auth.uid() and status = 'ativo' and role = 'admin'
  );
$$;

-- ══════════════════════════════════════════════════════════════
-- 4. TRIGGERS DE ONBOARDING
-- ══════════════════════════════════════════════════════════════

-- Ao criar um workspace, o criador vira automaticamente membro admin dele.
-- (Sem isto, ninguém conseguiria inserir a própria linha em workspace_membros,
-- já que a policy de insert ali exige já ser admin do workspace.)
create or replace function public.handle_new_workspace()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_email text;
  v_nome text;
begin
  select email, coalesce(raw_user_meta_data->>'nome', split_part(email, '@', 1))
    into v_email, v_nome
  from auth.users where id = new.owner_id;

  insert into public.workspace_membros (workspace_id, user_id, email, nome, role, status)
  values (new.id, new.owner_id, v_email, v_nome, 'admin', 'ativo');

  return new;
end;
$$;

drop trigger if exists on_workspace_created on public.workspaces;
create trigger on_workspace_created
after insert on public.workspaces
for each row execute function public.handle_new_workspace();

-- Ao criar a conta (signup), ativa automaticamente qualquer convite pendente
-- que já exista com o mesmo e-mail em algum workspace.
create or replace function public.activate_pending_invites()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.workspace_membros
     set user_id = new.id, status = 'ativo'
   where lower(email) = lower(new.email) and status = 'pendente';
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_invites on auth.users;
create trigger on_auth_user_created_invites
after insert on auth.users
for each row execute function public.activate_pending_invites();

-- Ativa convites pendentes do usuário logado. O trigger acima só cobre quem se cadastra
-- DEPOIS de já ter sido convidado; isto cobre o caso de convidar alguém que já tinha conta
-- antes do convite existir — o app chama esta função uma vez a cada login.
create or replace function public.accept_pending_invites()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.workspace_membros
     set user_id = auth.uid(), status = 'ativo'
   where lower(email) = lower((select email from auth.users where id = auth.uid()))
     and status = 'pendente';
end;
$$;

-- Entrar num workspace por código de convite (link compartilhável).
-- É uma função (não uma policy de insert direta) porque a policy não teria como
-- validar "o usuário realmente conhece o código" sem abrir insert livre em workspace_membros.
create or replace function public.join_workspace_by_code(p_code text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_workspace_id uuid;
  v_email text;
  v_nome text;
begin
  select id into v_workspace_id from public.workspaces where invite_code = p_code;
  if v_workspace_id is null then
    raise exception 'Código de convite inválido';
  end if;

  select email, coalesce(raw_user_meta_data->>'nome', split_part(email, '@', 1))
    into v_email, v_nome
  from auth.users where id = auth.uid();

  insert into public.workspace_membros (workspace_id, user_id, email, nome, role, status)
  values (v_workspace_id, auth.uid(), v_email, v_nome, 'membro', 'ativo')
  on conflict (workspace_id, lower(email))
  do update set user_id = excluded.user_id, status = 'ativo';

  return v_workspace_id;
end;
$$;

-- ══════════════════════════════════════════════════════════════
-- 5. RLS — real, isolada por workspace (não é a RLS permissiva do sistema de referência,
--    necessária aqui porque múltiplos workspaces/donos de dados compartilham o mesmo banco)
-- ══════════════════════════════════════════════════════════════

alter table public.workspaces enable row level security;
alter table public.workspace_membros enable row level security;
alter table public.entidades enable row level security;
alter table public.contatos_entidade enable row level security;
alter table public.pendencias enable row level security;
alter table public.historico enable row level security;
alter table public.etapas enable row level security;
alter table public.kanban_colunas enable row level security;
alter table public.tipos_agendamento enable row level security;
alter table public.agendamentos enable row level security;
alter table public.atividades enable row level security;
alter table public.atividade_imagens enable row level security;
alter table public.treinamentos_etapas enable row level security;
alter table public.treinamentos_padrao enable row level security;
alter table public.treinamento_etapa_atividades enable row level security;
alter table public.feriados_datas enable row level security;

-- "owner_id = auth.uid()" cobre o instante do INSERT: o RETURNING de um insert reavalia a
-- policy de SELECT, e a linha de workspace_membros que o trigger cria só fica visível a essa
-- reavaliação de forma pouco confiável — checar a coluna owner_id direto evita essa corrida.
create policy "select own workspaces" on public.workspaces for select using (is_member(id) or owner_id = auth.uid());
create policy "insert own workspace" on public.workspaces for insert with check (owner_id = auth.uid());
create policy "update admin workspace" on public.workspaces for update using (is_admin(id)) with check (is_admin(id));
create policy "delete admin workspace" on public.workspaces for delete using (is_admin(id));

create policy "select membros" on public.workspace_membros for select using (is_member(workspace_id));
create policy "insert membros admin" on public.workspace_membros for insert with check (is_admin(workspace_id));
create policy "update membros admin" on public.workspace_membros for update using (is_admin(workspace_id)) with check (is_admin(workspace_id));
create policy "delete membros admin" on public.workspace_membros for delete using (is_admin(workspace_id));
create policy "sair do workspace" on public.workspace_membros for delete using (user_id = auth.uid());

create policy "workspace access entidades" on public.entidades for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access contatos_entidade" on public.contatos_entidade for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access pendencias" on public.pendencias for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access historico" on public.historico for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access etapas" on public.etapas for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access kanban_colunas" on public.kanban_colunas for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access tipos_agendamento" on public.tipos_agendamento for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access agendamentos" on public.agendamentos for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access atividades" on public.atividades for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access atividade_imagens" on public.atividade_imagens for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access treinamentos_etapas" on public.treinamentos_etapas for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access treinamentos_padrao" on public.treinamentos_padrao for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access treinamento_etapa_atividades" on public.treinamento_etapa_atividades for all using (is_member(workspace_id)) with check (is_member(workspace_id));
create policy "workspace access feriados_datas" on public.feriados_datas for all using (is_member(workspace_id)) with check (is_member(workspace_id));

-- ══════════════════════════════════════════════════════════════
-- 6. STORAGE — bucket público (mesmo padrão do sistema de referência), mas upload/exclusão
--    exigem que o primeiro segmento do path seja um workspace_id do qual o usuário é membro.
--    O app deve gravar em `${workspaceId}/${atividadeId}/${arquivo}`.
--    Leitura via URL pública continua sem checagem (mesma dívida técnica do original —
--    aceitável porque o path carrega um workspace_id/atividade_id em uuid, não listável).
-- ══════════════════════════════════════════════════════════════

insert into storage.buckets (id, name, public) values ('atividade-imagens', 'atividade-imagens', true)
on conflict (id) do nothing;

create policy "public select atividade-imagens" on storage.objects for select using (bucket_id = 'atividade-imagens');

create policy "ws insert atividade-imagens" on storage.objects for insert with check (
  bucket_id = 'atividade-imagens' and public.is_member((storage.foldername(name))[1]::uuid)
);

create policy "ws delete atividade-imagens" on storage.objects for delete using (
  bucket_id = 'atividade-imagens' and public.is_member((storage.foldername(name))[1]::uuid)
);

-- ══════════════════════════════════════════════════════════════
-- FASES 2 E 3 (novidades do Painel de Implantação): colunas aditivas, busca full-text e estrutura (desligada) da busca com IA
-- Tudo idempotente e só inclui: nada existente é removido ou alterado.
-- ══════════════════════════════════════════════════════════════

-- Pendências: posição manual (arrastar pra reordenar) e flag da Lâmina
alter table public.pendencias add column if not exists ordem integer;
alter table public.pendencias add column if not exists mostrar_lamina boolean not null default true;

-- Contato do dia por canal (ligacao | mensagem | email | reuniao)
alter table public.entidades add column if not exists ultimo_contato_canal text;

-- ── Busca full-text dentro de UM workspace ────────────────────────────────────────────────────
-- Sem security definer de propósito: roda com o papel de quem chamou, então a RLS (is_member) filtra sozinha.
-- Busca nas notas da entidade, nas atividades (título, descrição e resolução; abertas e concluídas, não canceladas)
-- e nas pendências (texto e observação). Funciona também no perfil Pessoal (que não tem entidades): as atividades
-- entram pelo próprio texto, sem depender de entidade.
drop function if exists public.buscar_workspace(uuid, text);
create function public.buscar_workspace(p_workspace_id uuid, p_termo text)
returns table(
  id uuid, nome text, origem text, titulo text, responsavel text,
  data date, coluna text, trecho text, rank real
)
language sql
stable
set search_path = public
as $$
  with termo as (
    select websearch_to_tsquery('portuguese', p_termo) as q
  ),
  ficha as (
    select
      e.id as r_id, e.nome as r_nome, 'ficha'::text as r_origem, null::text as r_titulo, null::text as r_resp,
      null::date as r_data, null::text as r_coluna,
      ts_headline('portuguese', coalesce(e.observacao, ''), termo.q,
        'StartSel=<mark>,StopSel=</mark>,MaxWords=35,MinWords=15,MaxFragments=3,FragmentDelimiter= […] ') as r_trecho,
      ts_rank(to_tsvector('portuguese', coalesce(e.observacao, '')), termo.q) as r_rank,
      1 as r_pos
    from public.entidades e, termo
    where e.workspace_id = p_workspace_id
      and to_tsvector('portuguese', coalesce(e.observacao, '')) @@ termo.q
  ),
  ativ as (
    select
      (select e.id from public.entidades e
        where e.workspace_id = a.workspace_id and lower(e.nome) = lower(a.entidade_nome) limit 1) as r_id,
      coalesce(a.entidade_nome, '') as r_nome, 'atividade'::text as r_origem, a.titulo as r_titulo, a.responsavel as r_resp,
      a.concluido_em as r_data, a.coluna as r_coluna,
      ts_headline('portuguese', btrim(coalesce(a.descricao, '') || E'\n' || coalesce(a.resolucao, '')), termo.q,
        'StartSel=<mark>,StopSel=</mark>,MaxWords=40,MinWords=10,MaxFragments=2,FragmentDelimiter= […] ') as r_trecho,
      ts_rank(to_tsvector('portuguese', coalesce(a.titulo, '') || ' ' || coalesce(a.descricao, '') || ' ' || coalesce(a.resolucao, '')), termo.q) as r_rank,
      row_number() over (
        partition by lower(coalesce(a.entidade_nome, ''))
        order by ts_rank(to_tsvector('portuguese', coalesce(a.titulo, '') || ' ' || coalesce(a.descricao, '') || ' ' || coalesce(a.resolucao, '')), termo.q) desc
      ) as r_pos
    from public.atividades a, termo
    where a.workspace_id = p_workspace_id
      and not a.cancelado
      and to_tsvector('portuguese', coalesce(a.titulo, '') || ' ' || coalesce(a.descricao, '') || ' ' || coalesce(a.resolucao, '')) @@ termo.q
  ),
  pend as (
    select
      p.entidade_id as r_id, e.nome as r_nome, 'pendencia'::text as r_origem, p.texto as r_titulo, p.responsavel as r_resp,
      null::date as r_data, case when p.feito then 'feita' else 'aberta' end as r_coluna,
      ts_headline('portuguese', coalesce(p.observacao, ''), termo.q,
        'StartSel=<mark>,StopSel=</mark>,MaxWords=35,MinWords=10,MaxFragments=1,FragmentDelimiter= […] ') as r_trecho,
      ts_rank(to_tsvector('portuguese', coalesce(p.texto, '') || ' ' || coalesce(p.observacao, '')), termo.q) as r_rank,
      row_number() over (
        partition by p.entidade_id
        order by ts_rank(to_tsvector('portuguese', coalesce(p.texto, '') || ' ' || coalesce(p.observacao, '')), termo.q) desc
      ) as r_pos
    from public.pendencias p
    join public.entidades e on e.id = p.entidade_id, termo
    where p.workspace_id = p_workspace_id
      and to_tsvector('portuguese', coalesce(p.texto, '') || ' ' || coalesce(p.observacao, '')) @@ termo.q
  )
  select u.r_id, u.r_nome, u.r_origem, u.r_titulo, u.r_resp, u.r_data, u.r_coluna, u.r_trecho, u.r_rank
  from (
    select * from ficha
    union all select * from ativ
    union all select * from pend
  ) u
  where u.r_pos <= 3
  order by u.r_rank desc;
$$;
grant execute on function public.buscar_workspace(uuid, text) to authenticated;

-- ── ESTRUTURA DA BUSCA COM IA (DESLIGADA: nada disso gasta nada até alguém ligar e publicar a Edge Function) ──
-- A chave da Anthropic é do dono do app e vale pra TODOS os workspaces, então a liga NÃO fica numa coluna que um
-- admin de workspace consiga editar: fica numa tabela só de leitura pros membros, sem policy de escrita
-- (só o dono do app liga/desliga, pelo SQL Editor, com a service role).
create table if not exists public.busca_ia_config (
  workspace_id uuid primary key references public.workspaces(id) on delete cascade,
  ativo boolean not null default false,
  limite_mensal_usd numeric(10,2) not null default 1.00,
  updated_at timestamptz not null default now()
);
alter table public.busca_ia_config enable row level security;
drop policy if exists "membros leem busca_ia_config" on public.busca_ia_config;
create policy "membros leem busca_ia_config" on public.busca_ia_config for select using (is_member(workspace_id));

-- Uma linha por pergunta respondida pela IA (gravada só pela Edge Function, com a service role: membro só lê,
-- assim ninguém zera o contador do limite mensal).
create table if not exists public.busca_ia_uso (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  user_id uuid references auth.users(id),
  pessoa text,
  termo text not null,
  tokens_input int not null default 0,
  tokens_output int not null default 0,
  custo_estimado numeric(10,6) not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists idx_busca_ia_uso_workspace on public.busca_ia_uso(workspace_id, created_at);
alter table public.busca_ia_uso enable row level security;
drop policy if exists "membros leem busca_ia_uso" on public.busca_ia_uso;
create policy "membros leem busca_ia_uso" on public.busca_ia_uso for select using (is_member(workspace_id));

-- ══════════════════════════════════════════════════════════════
-- CRONOGRAMA DO CLIENTE (só perfil Gestão de Projeto): estrutura por projeto + portal do cliente (/cronograma)
-- Cada projeto (entidade) tem etapas > itens > checklist. O cliente entra no portal com um login próprio (conta sintética
-- usuario@cliente.taskfull.invalid criada pela Edge Function cronograma-criar-login) e só enxerga o próprio projeto.
-- ══════════════════════════════════════════════════════════════
create table if not exists public.cronograma_acessos (
  entidade_id uuid primary key references public.entidades(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  user_id uuid unique references auth.users(id) on delete set null,
  usuario text not null unique,
  senha_trocada boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists public.cronograma_etapas (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  entidade_id uuid not null references public.entidades(id) on delete cascade,
  nome text not null,
  ordem int not null default 0,
  bloqueada boolean not null default false,
  nota_bloqueio text default '',
  created_at timestamptz not null default now()
);
create table if not exists public.cronograma_itens (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  etapa_id uuid not null references public.cronograma_etapas(id) on delete cascade,
  nome text not null,
  ordem int not null default 0,
  responsavel text not null default 'equipe' check (responsavel in ('cliente','equipe')),
  baseline text default '',
  data_validacao date,
  status text not null default 'pendente' check (status in ('pendente','concluido')),
  escopo text default '',
  created_at timestamptz not null default now()
);
create table if not exists public.cronograma_subitens (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  item_id uuid not null references public.cronograma_itens(id) on delete cascade,
  grupo text default '',
  nome text not null,
  ordem int not null default 0,
  feito boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists public.cronograma_log (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  entidade_id uuid not null references public.entidades(id) on delete cascade,
  item_id uuid references public.cronograma_itens(id) on delete set null,
  item_nome text,
  status_antes text, status_depois text,
  baseline_antes text, baseline_depois text,
  data_validacao_antes date, data_validacao_depois date,
  created_at timestamptz not null default now()
);
create index if not exists idx_cron_etapas_entidade on public.cronograma_etapas(entidade_id);
create index if not exists idx_cron_itens_etapa on public.cronograma_itens(etapa_id);
create index if not exists idx_cron_subitens_item on public.cronograma_subitens(item_id);
create index if not exists idx_cron_log_entidade on public.cronograma_log(entidade_id, created_at);
create index if not exists idx_cron_acessos_workspace on public.cronograma_acessos(workspace_id);

alter table public.cronograma_acessos enable row level security;
alter table public.cronograma_etapas enable row level security;
alter table public.cronograma_itens enable row level security;
alter table public.cronograma_subitens enable row level security;
alter table public.cronograma_log enable row level security;

create or replace function public.cronograma_entidade_do_usuario()
returns uuid language sql stable security definer set search_path = public
as $$ select entidade_id from public.cronograma_acessos where user_id = auth.uid(); $$;

-- Membros do workspace gerenciam tudo; o CLIENTE só lê o próprio projeto (e só altera item pela função abaixo).
-- Logins (cronograma_acessos) só são escritos pela Edge Function, com a service role. O log só é escrito pela função de atualização.
drop policy if exists "membros leem cronograma_acessos" on public.cronograma_acessos;
create policy "membros leem cronograma_acessos" on public.cronograma_acessos for select using (is_member(workspace_id));
drop policy if exists "membros gerenciam cronograma_etapas" on public.cronograma_etapas;
create policy "membros gerenciam cronograma_etapas" on public.cronograma_etapas for all using (is_member(workspace_id)) with check (is_member(workspace_id));
drop policy if exists "cliente le as proprias etapas" on public.cronograma_etapas;
create policy "cliente le as proprias etapas" on public.cronograma_etapas for select using (entidade_id = public.cronograma_entidade_do_usuario());
drop policy if exists "membros gerenciam cronograma_itens" on public.cronograma_itens;
create policy "membros gerenciam cronograma_itens" on public.cronograma_itens for all using (is_member(workspace_id)) with check (is_member(workspace_id));
drop policy if exists "cliente le os proprios itens" on public.cronograma_itens;
create policy "cliente le os proprios itens" on public.cronograma_itens for select using (
  etapa_id in (select id from public.cronograma_etapas where entidade_id = public.cronograma_entidade_do_usuario()));
drop policy if exists "membros gerenciam cronograma_subitens" on public.cronograma_subitens;
create policy "membros gerenciam cronograma_subitens" on public.cronograma_subitens for all using (is_member(workspace_id)) with check (is_member(workspace_id));
drop policy if exists "cliente le os proprios subitens" on public.cronograma_subitens;
create policy "cliente le os proprios subitens" on public.cronograma_subitens for select using (
  item_id in (select i.id from public.cronograma_itens i join public.cronograma_etapas e on e.id = i.etapa_id
              where e.entidade_id = public.cronograma_entidade_do_usuario()));
drop policy if exists "membros leem cronograma_log" on public.cronograma_log;
create policy "membros leem cronograma_log" on public.cronograma_log for select using (is_member(workspace_id));

create or replace function public.cronograma_meu_projeto()
returns table(entidade_id uuid, nome text, workspace_nome text, senha_trocada boolean)
language sql stable security definer set search_path = public
as $$
  select a.entidade_id, e.nome, w.nome, a.senha_trocada
  from public.cronograma_acessos a
  join public.entidades e on e.id = a.entidade_id
  join public.workspaces w on w.id = a.workspace_id
  where a.user_id = auth.uid();
$$;
grant execute on function public.cronograma_meu_projeto() to authenticated;

create or replace function public.cronograma_marcar_senha_trocada()
returns void language sql security definer set search_path = public
as $$ update public.cronograma_acessos set senha_trocada = true where user_id = auth.uid(); $$;
grant execute on function public.cronograma_marcar_senha_trocada() to authenticated;

-- ÚNICO caminho do cliente alterar um item: valida que o item é do projeto dele E que está marcado como do cliente; grava o log sempre.
create or replace function public.atualizar_item_cronograma_cliente(p_item_id uuid, p_status text, p_baseline text, p_data_validacao date)
returns void language plpgsql security definer set search_path = public
as $$
declare
  v_entidade uuid := public.cronograma_entidade_do_usuario();
  v_item record;
begin
  if v_entidade is null then raise exception 'Sem permissão.'; end if;
  if p_status not in ('pendente','concluido') then raise exception 'Status inválido.'; end if;
  if length(coalesce(p_baseline, '')) > 60 then raise exception 'Baseline muito longo.'; end if;

  select i.id, i.nome, i.status, i.responsavel, i.baseline, i.data_validacao, i.workspace_id, e.entidade_id
    into v_item
  from public.cronograma_itens i join public.cronograma_etapas e on e.id = i.etapa_id
  where i.id = p_item_id;

  -- checar "is null" à parte ANTES do "<>": comparar com null dá null (não true) e um "if null" não dispara.
  if v_item.id is null or v_item.entidade_id is distinct from v_entidade then raise exception 'Sem permissão para alterar este item.'; end if;
  if v_item.responsavel <> 'cliente' then raise exception 'Este item é de responsabilidade da equipe: só ela pode alterá-lo.'; end if;

  insert into public.cronograma_log (workspace_id, entidade_id, item_id, item_nome, status_antes, status_depois, baseline_antes, baseline_depois, data_validacao_antes, data_validacao_depois)
  values (v_item.workspace_id, v_entidade, v_item.id, v_item.nome, v_item.status, p_status, v_item.baseline, p_baseline, v_item.data_validacao, p_data_validacao);

  update public.cronograma_itens set status = p_status, baseline = p_baseline, data_validacao = p_data_validacao where id = p_item_id;
end; $$;
grant execute on function public.atualizar_item_cronograma_cliente(uuid, text, text, date) to authenticated;

-- Copia a estrutura de um projeto para outro projeto SEM cronograma (status e datas voltam em branco). Checagem de membro à mão (security definer ignora a RLS).
create or replace function public.duplicar_cronograma(p_origem uuid, p_destino uuid)
returns void language plpgsql security definer set search_path = public
as $$
declare
  v_ws_o uuid; v_ws_d uuid; r_etapa record; v_nova uuid; r_item record; v_novo_item uuid; r_sub record;
begin
  select workspace_id into v_ws_o from public.entidades where id = p_origem;
  select workspace_id into v_ws_d from public.entidades where id = p_destino;
  if v_ws_o is null or v_ws_d is null or v_ws_o <> v_ws_d then raise exception 'Projetos inválidos.'; end if;
  if not public.is_member(v_ws_d) then raise exception 'Sem permissão.'; end if;
  if exists (select 1 from public.cronograma_etapas where entidade_id = p_destino) then raise exception 'O projeto de destino já tem cronograma.'; end if;
  for r_etapa in select * from public.cronograma_etapas where entidade_id = p_origem order by ordem loop
    insert into public.cronograma_etapas (workspace_id, entidade_id, nome, ordem, bloqueada, nota_bloqueio)
    values (v_ws_d, p_destino, r_etapa.nome, r_etapa.ordem, r_etapa.bloqueada, r_etapa.nota_bloqueio) returning id into v_nova;
    for r_item in select * from public.cronograma_itens where etapa_id = r_etapa.id order by ordem loop
      insert into public.cronograma_itens (workspace_id, etapa_id, nome, ordem, responsavel, baseline, data_validacao, status, escopo)
      values (v_ws_d, v_nova, r_item.nome, r_item.ordem, r_item.responsavel, r_item.baseline, null, 'pendente', r_item.escopo) returning id into v_novo_item;
      for r_sub in select * from public.cronograma_subitens where item_id = r_item.id order by ordem loop
        insert into public.cronograma_subitens (workspace_id, item_id, grupo, nome, ordem, feito)
        values (v_ws_d, v_novo_item, r_sub.grupo, r_sub.nome, r_sub.ordem, false);
      end loop;
    end loop;
  end loop;
end; $$;
grant execute on function public.duplicar_cronograma(uuid, uuid) to authenticated;

-- Endurecimento: contas de cliente (e-mail sintético @cliente.taskfull.invalid) não criam nem entram em workspaces.
create or replace function public.join_workspace_by_code(p_code text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_workspace_id uuid;
  v_email text;
  v_nome text;
begin
  select id into v_workspace_id from public.workspaces where invite_code = p_code;
  if v_workspace_id is null then
    raise exception 'Código de convite inválido';
  end if;

  select email, coalesce(raw_user_meta_data->>'nome', split_part(email, '@', 1))
    into v_email, v_nome
  from auth.users where id = auth.uid();

  if v_email like '%@cliente.taskfull.invalid' then
    raise exception 'Contas de cliente do cronograma não entram em workspaces.';
  end if;

  insert into public.workspace_membros (workspace_id, user_id, email, nome, role, status)
  values (v_workspace_id, auth.uid(), v_email, v_nome, 'membro', 'ativo')
  on conflict (workspace_id, lower(email))
  do update set user_id = excluded.user_id, status = 'ativo';

  return v_workspace_id;
end;
$$;

drop policy if exists "insert own workspace" on public.workspaces;
create policy "insert own workspace" on public.workspaces for insert
  with check (owner_id = auth.uid() and coalesce(auth.jwt() ->> 'email', '') not like '%@cliente.taskfull.invalid');

-- ── Colunas novas em entidades (analista responsável e previsão de entrega, perfil Gestão de Projeto) ──
alter table public.entidades add column if not exists analista_responsavel text default '';
alter table public.entidades add column if not exists previsao_entrega date;

-- ══════════════════════════════════════════════════════════════
-- ASSESSOR PESSOAL (perfil Pessoal) — canal Telegram. Aplicado em produção em 2026-10-07.
-- Aditivo e idempotente. Ver CLAUDE.md, seção "Assessor pessoal".
-- ══════════════════════════════════════════════════════════════
create table if not exists public.assessor_vinculos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  canal text not null default 'telegram',
  chat_id bigint,
  telegram_usuario text,
  codigo text,
  codigo_expira_em timestamptz,
  lembrete_minutos integer not null default 60,
  ativo boolean not null default true,
  vinculado_em timestamptz,
  created_at timestamptz not null default now(),
  unique (user_id, canal)
);
alter table public.assessor_vinculos add column if not exists limite_mensal_usd numeric not null default 3.00;
create unique index if not exists assessor_vinculos_chat_uidx on public.assessor_vinculos (canal, chat_id) where chat_id is not null;
create unique index if not exists assessor_vinculos_codigo_uidx on public.assessor_vinculos (codigo) where codigo is not null;
alter table public.assessor_vinculos enable row level security;
drop policy if exists assessor_vinculos_select on public.assessor_vinculos;
create policy assessor_vinculos_select on public.assessor_vinculos for select using (user_id = auth.uid());
-- Sem policy de update: o navegador só altera o vínculo pelas funções abaixo.
drop policy if exists assessor_vinculos_update on public.assessor_vinculos;

create table if not exists public.assessor_mensagens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  canal text not null default 'telegram',
  papel text not null check (papel in ('user','assistant')),
  conteudo text not null,
  created_at timestamptz not null default now()
);
create index if not exists assessor_mensagens_user_idx on public.assessor_mensagens (user_id, created_at desc);
alter table public.assessor_mensagens enable row level security;
drop policy if exists assessor_mensagens_select on public.assessor_mensagens;
create policy assessor_mensagens_select on public.assessor_mensagens for select using (user_id = auth.uid());
drop policy if exists assessor_mensagens_delete on public.assessor_mensagens;
create policy assessor_mensagens_delete on public.assessor_mensagens for delete using (user_id = auth.uid());

create table if not exists public.assessor_uso (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  canal text not null default 'telegram',
  modelo text not null,
  tokens_input integer not null default 0,
  tokens_output integer not null default 0,
  tokens_cache_leitura integer not null default 0,
  tokens_cache_escrita integer not null default 0,
  custo_estimado_usd numeric not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists assessor_uso_user_idx on public.assessor_uso (user_id, created_at desc);
alter table public.assessor_uso enable row level security;
drop policy if exists assessor_uso_select on public.assessor_uso;
create policy assessor_uso_select on public.assessor_uso for select using (user_id = auth.uid());

create table if not exists public.assessor_lembretes_enviados (
  agendamento_id uuid not null references public.agendamentos(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  enviado_em timestamptz not null default now(),
  primary key (agendamento_id, user_id)
);
alter table public.assessor_lembretes_enviados enable row level security;

create or replace function public.assessor_gerar_codigo(p_workspace_id uuid)
returns text language plpgsql security definer set search_path = public as $fn$
declare
  v_uid uuid := auth.uid();
  v_codigo text;
begin
  if v_uid is null then raise exception 'Não autenticado'; end if;
  if not exists (
    select 1 from workspaces w join workspace_membros m on m.workspace_id = w.id
    where w.id = p_workspace_id and w.perfil_tipo = 'pessoal' and m.user_id = v_uid and m.status = 'ativo'
  ) then
    raise exception 'O assessor só está disponível no seu perfil Pessoal';
  end if;
  v_codigo := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6));
  insert into assessor_vinculos (user_id, workspace_id, canal, codigo, codigo_expira_em)
  values (v_uid, p_workspace_id, 'telegram', v_codigo, now() + interval '15 minutes')
  on conflict (user_id, canal) do update
    set workspace_id = excluded.workspace_id, codigo = excluded.codigo,
        codigo_expira_em = excluded.codigo_expira_em, ativo = true;
  return v_codigo;
end;
$fn$;
revoke all on function public.assessor_gerar_codigo(uuid) from public, anon;
grant execute on function public.assessor_gerar_codigo(uuid) to authenticated;

create or replace function public.assessor_desconectar()
returns void language plpgsql security definer set search_path = public as $fn$
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  delete from assessor_mensagens where user_id = auth.uid() and canal = 'telegram';
  delete from assessor_vinculos where user_id = auth.uid() and canal = 'telegram';
end;
$fn$;
revoke all on function public.assessor_desconectar() from public, anon;
grant execute on function public.assessor_desconectar() to authenticated;

create or replace function public.assessor_definir_lembrete(p_minutos integer)
returns void language plpgsql security definer set search_path = public as $fn$
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  if p_minutos not in (15, 30, 60, 120) then raise exception 'Escolha 15, 30, 60 ou 120 minutos'; end if;
  update assessor_vinculos set lembrete_minutos = p_minutos where user_id = auth.uid() and canal = 'telegram';
end;
$fn$;
revoke all on function public.assessor_definir_lembrete(integer) from public, anon;
grant execute on function public.assessor_definir_lembrete(integer) to authenticated;

create or replace function public.assessor_lembretes_pendentes()
returns table (agendamento_id uuid, user_id uuid, chat_id bigint, titulo text, data date, hora time, minutos_faltando integer)
language sql security definer set search_path = public as $fn$
  select a.id, v.user_id, v.chat_id, a.titulo, a.data, a.hora,
         ceil(extract(epoch from (((a.data + a.hora) at time zone 'America/Sao_Paulo') - now())) / 60)::int
  from assessor_vinculos v
  join agendamentos a on a.workspace_id = v.workspace_id
  where v.canal = 'telegram' and v.ativo and v.chat_id is not null
    and a.feito = false and a.hora is not null
    and ((a.data + a.hora) at time zone 'America/Sao_Paulo') > now()
    and ((a.data + a.hora) at time zone 'America/Sao_Paulo') <= now() + make_interval(mins => v.lembrete_minutos)
    and not exists (select 1 from assessor_lembretes_enviados e where e.agendamento_id = a.id and e.user_id = v.user_id);
$fn$;
revoke all on function public.assessor_lembretes_pendentes() from public, anon, authenticated;
grant execute on function public.assessor_lembretes_pendentes() to service_role;

-- Agendador (rodar uma vez; a chave no Authorization é a anon pública, a mesma do index.html):
create extension if not exists pg_net;
create extension if not exists pg_cron;
-- select cron.schedule('assessor-lembretes', '* * * * *', $c$ select net.http_post(
--   url := 'https://dubbmmjtbunzmdmfbbja.supabase.co/functions/v1/assessor-lembretes',
--   headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer <anon key>'),
--   body := '{}'::jsonb); $c$);
-- select cron.schedule('assessor-limpar-mensagens', '15 3 * * *',
--   $c$ delete from public.assessor_mensagens where created_at < now() - interval '30 days'; $c$);

-- ══════════════════════════════════════════════════════════════
-- Atualização automática (2026-10-09): Realtime em Agenda e Atividades
-- ══════════════════════════════════════════════════════════════
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'agendamentos') then
    alter publication supabase_realtime add table public.agendamentos;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'atividades') then
    alter publication supabase_realtime add table public.atividades;
  end if;
end $$;

-- ══════════════════════════════════════════════════════════════
-- Assessor: áudio, busca na web e vocabulário pessoal (2026-10-09)
-- ══════════════════════════════════════════════════════════════
alter table public.assessor_uso add column if not exists audio_segundos integer not null default 0;
alter table public.assessor_uso add column if not exists buscas_web integer not null default 0;

-- Nomes próprios que a transcrição de áudio erra (filmes, séries, pessoas, marcas). Aprendido quando a pessoa confirma.
create table if not exists public.assessor_vocabulario (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  termo text not null,
  contexto text not null default '',
  created_at timestamptz not null default now(),
  unique (user_id, termo)
);
alter table public.assessor_vocabulario enable row level security;
drop policy if exists assessor_vocabulario_select on public.assessor_vocabulario;
create policy assessor_vocabulario_select on public.assessor_vocabulario for select using (user_id = auth.uid());
drop policy if exists assessor_vocabulario_delete on public.assessor_vocabulario;
create policy assessor_vocabulario_delete on public.assessor_vocabulario for delete using (user_id = auth.uid());

-- ══════════════════════════════════════════════════════════════
-- Assessor: e-mail (Gmail) — conexão OAuth, remetentes liberados e triagem (2026-10-09)
-- O refresh token do Google fica no Supabase Vault; as tabelas só guardam a referência.
-- ══════════════════════════════════════════════════════════════
create table if not exists public.assessor_email_estados (
  state text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  expira_em timestamptz not null default now() + interval '10 minutes'
);
alter table public.assessor_email_estados enable row level security;

create table if not exists public.assessor_email_contas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  provedor text not null default 'gmail',
  email text not null,
  segredo_id uuid,
  ativo boolean not null default true,
  conectado_em timestamptz not null default now(),
  ultima_varredura timestamptz,
  ultimo_erro text,
  unique (user_id, provedor)
);
alter table public.assessor_email_contas enable row level security;

create table if not exists public.assessor_email_remetentes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  padrao text not null,
  apelido text,
  vip boolean not null default false,
  created_at timestamptz not null default now(),
  unique (user_id, padrao)
);
alter table public.assessor_email_remetentes enable row level security;
create policy "remetentes: dono le" on public.assessor_email_remetentes for select using (user_id = auth.uid());
create policy "remetentes: dono cria" on public.assessor_email_remetentes for insert with check (user_id = auth.uid());
create policy "remetentes: dono altera" on public.assessor_email_remetentes for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "remetentes: dono exclui" on public.assessor_email_remetentes for delete using (user_id = auth.uid());

create table if not exists public.assessor_emails (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  conta_id uuid not null references public.assessor_email_contas(id) on delete cascade,
  mensagem_id text not null,
  remetente text,
  remetente_nome text,
  assunto text,
  recebido_em timestamptz,
  resumo text,
  categoria text,
  urgente boolean not null default false,
  vip boolean not null default false,
  sugestao jsonb,
  status text not null default 'novo',   -- novo | tarefa | compromisso | resolvido | ignorado
  alertado boolean not null default false,
  created_at timestamptz not null default now(),
  unique (conta_id, mensagem_id)
);
create index if not exists assessor_emails_user_recebido on public.assessor_emails (user_id, recebido_em desc);
alter table public.assessor_emails enable row level security;
create policy "emails: dono le" on public.assessor_emails for select using (user_id = auth.uid());
create policy "emails: dono altera" on public.assessor_emails for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "emails: dono exclui" on public.assessor_emails for delete using (user_id = auth.uid());
alter publication supabase_realtime add table public.assessor_emails;

alter table public.assessor_uso add column if not exists origem text default 'conversa';

-- RPCs do usuário
create or replace function public.assessor_email_iniciar(p_workspace_id uuid)
returns text language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_state text;
begin
  if v_uid is null then raise exception 'Não autenticado'; end if;
  if not exists (
    select 1 from workspaces w join workspace_membros m on m.workspace_id = w.id
    where w.id = p_workspace_id and w.perfil_tipo = 'pessoal' and m.user_id = v_uid and m.status = 'ativo'
  ) then raise exception 'O assessor só está disponível no seu perfil Pessoal'; end if;
  delete from assessor_email_estados where expira_em < now() or user_id = v_uid;
  v_state := encode(extensions.gen_random_bytes(24), 'hex');
  insert into assessor_email_estados (state, user_id, workspace_id) values (v_state, v_uid, p_workspace_id);
  return v_state;
end $$;

create or replace function public.assessor_email_status()
returns table (email text, provedor text, ativo boolean, conectado_em timestamptz, ultima_varredura timestamptz, ultimo_erro text)
language sql security definer set search_path = public as $$
  select email, provedor, ativo, conectado_em, ultima_varredura, ultimo_erro
  from assessor_email_contas where user_id = auth.uid();
$$;

create or replace function public.assessor_email_desconectar()
returns void language plpgsql security definer set search_path = public, vault as $$
declare r record;
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  for r in select id, segredo_id from assessor_email_contas where user_id = auth.uid() loop
    if r.segredo_id is not null then delete from vault.secrets where id = r.segredo_id; end if;
    delete from assessor_email_contas where id = r.id;
  end loop;
end $$;

-- RPCs só do servidor (service_role)
create or replace function public.assessor_email_salvar_conta(p_state text, p_email text, p_refresh text)
returns uuid language plpgsql security definer set search_path = public, vault as $$
declare v_est record; v_conta record; v_segredo uuid; v_id uuid;
begin
  delete from assessor_email_estados where state = p_state and expira_em >= now()
    returning * into v_est;
  if v_est is null then raise exception 'Link de conexão expirado. Gere de novo no Taskfull.'; end if;
  select * into v_conta from assessor_email_contas where user_id = v_est.user_id and provedor = 'gmail';
  if v_conta.segredo_id is not null and p_refresh is not null then
    perform vault.update_secret(v_conta.segredo_id, p_refresh);
    v_segredo := v_conta.segredo_id;
  elsif p_refresh is not null then
    v_segredo := vault.create_secret(p_refresh, 'assessor_gmail_' || v_est.user_id::text);
  else
    v_segredo := v_conta.segredo_id;
  end if;
  if v_segredo is null then raise exception 'O Google não devolveu a autorização permanente. Tente conectar de novo.'; end if;
  insert into assessor_email_contas (user_id, workspace_id, provedor, email, segredo_id, ativo, conectado_em, ultimo_erro)
  values (v_est.user_id, v_est.workspace_id, 'gmail', p_email, v_segredo, true, now(), null)
  on conflict (user_id, provedor) do update set workspace_id = excluded.workspace_id, email = excluded.email,
    segredo_id = excluded.segredo_id, ativo = true, conectado_em = now(), ultimo_erro = null
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.assessor_email_contas_para_triagem()
returns table (id uuid, user_id uuid, workspace_id uuid, email text, refresh_token text, ultima_varredura timestamptz)
language sql security definer set search_path = public, vault as $$
  select c.id, c.user_id, c.workspace_id, c.email, s.decrypted_secret, c.ultima_varredura
  from assessor_email_contas c join vault.decrypted_secrets s on s.id = c.segredo_id
  where c.ativo;
$$;

revoke all on function public.assessor_email_salvar_conta(text, text, text) from public, anon, authenticated;
revoke all on function public.assessor_email_contas_para_triagem() from public, anon, authenticated;
grant execute on function public.assessor_email_salvar_conta(text, text, text) to service_role;
grant execute on function public.assessor_email_contas_para_triagem() to service_role;
revoke all on function public.assessor_email_iniciar(uuid) from public, anon;
revoke all on function public.assessor_email_status() from public, anon;
revoke all on function public.assessor_email_desconectar() from public, anon;
grant execute on function public.assessor_email_iniciar(uuid) to authenticated;
grant execute on function public.assessor_email_status() to authenticated;
grant execute on function public.assessor_email_desconectar() to authenticated;

-- Cron da triagem (rodar uma vez no SQL Editor, trocando <anon key>):
-- select cron.schedule('assessor-email-triagem', '*/15 * * * *', $c$ select net.http_post(
--   url := 'https://dubbmmjtbunzmdmfbbja.supabase.co/functions/v1/assessor-email-triagem',
--   headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer <anon key>'),
--   body := '{}'::jsonb, timeout_milliseconds := 120000); $c$);

-- ══════════════════════════════════════════════════════════════
-- Assessor: e-mail com vários provedores (Gmail + Outlook/Hotmail/Microsoft 365), 2026-10-09
-- ══════════════════════════════════════════════════════════════
alter table public.assessor_email_estados add column if not exists provedor text not null default 'gmail';
alter table public.assessor_emails add column if not exists link text;   -- link para abrir o e-mail no provedor

drop function if exists public.assessor_email_iniciar(uuid);
create or replace function public.assessor_email_iniciar(p_workspace_id uuid, p_provedor text default 'gmail')
returns text language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_state text;
begin
  if v_uid is null then raise exception 'Não autenticado'; end if;
  if p_provedor not in ('gmail', 'outlook') then raise exception 'Provedor inválido'; end if;
  if not exists (
    select 1 from workspaces w join workspace_membros m on m.workspace_id = w.id
    where w.id = p_workspace_id and w.perfil_tipo = 'pessoal' and m.user_id = v_uid and m.status = 'ativo'
  ) then raise exception 'O assessor só está disponível no seu perfil Pessoal'; end if;
  delete from assessor_email_estados where expira_em < now() or user_id = v_uid;
  v_state := encode(extensions.gen_random_bytes(24), 'hex');
  insert into assessor_email_estados (state, user_id, workspace_id, provedor) values (v_state, v_uid, p_workspace_id, p_provedor);
  return v_state;
end $$;
revoke all on function public.assessor_email_iniciar(uuid, text) from public, anon;
grant execute on function public.assessor_email_iniciar(uuid, text) to authenticated;

drop function if exists public.assessor_email_desconectar();
create or replace function public.assessor_email_desconectar(p_provedor text default null)
returns void language plpgsql security definer set search_path = public, vault as $$
declare r record;
begin
  if auth.uid() is null then raise exception 'Não autenticado'; end if;
  for r in select id, segredo_id from assessor_email_contas
           where user_id = auth.uid() and (p_provedor is null or provedor = p_provedor) loop
    if r.segredo_id is not null then delete from vault.secrets where id = r.segredo_id; end if;
    delete from assessor_email_contas where id = r.id;
  end loop;
end $$;
revoke all on function public.assessor_email_desconectar(text) from public, anon;
grant execute on function public.assessor_email_desconectar(text) to authenticated;

create or replace function public.assessor_email_salvar_conta(p_state text, p_email text, p_refresh text)
returns uuid language plpgsql security definer set search_path = public, vault as $$
declare v_est record; v_conta record; v_segredo uuid; v_id uuid;
begin
  delete from assessor_email_estados where state = p_state and expira_em >= now()
    returning * into v_est;
  if v_est is null then raise exception 'Link de conexão expirado. Gere de novo no Taskfull.'; end if;
  select * into v_conta from assessor_email_contas where user_id = v_est.user_id and provedor = v_est.provedor;
  if v_conta.segredo_id is not null and p_refresh is not null then
    perform vault.update_secret(v_conta.segredo_id, p_refresh);
    v_segredo := v_conta.segredo_id;
  elsif p_refresh is not null then
    v_segredo := vault.create_secret(p_refresh, 'assessor_' || v_est.provedor || '_' || v_est.user_id::text);
  else
    v_segredo := v_conta.segredo_id;
  end if;
  if v_segredo is null then raise exception 'O provedor não devolveu a autorização permanente. Tente conectar de novo.'; end if;
  insert into assessor_email_contas (user_id, workspace_id, provedor, email, segredo_id, ativo, conectado_em, ultimo_erro)
  values (v_est.user_id, v_est.workspace_id, v_est.provedor, p_email, v_segredo, true, now(), null)
  on conflict (user_id, provedor) do update set workspace_id = excluded.workspace_id, email = excluded.email,
    segredo_id = excluded.segredo_id, ativo = true, conectado_em = now(), ultimo_erro = null
  returning id into v_id;
  return v_id;
end $$;

-- A Microsoft devolve um refresh token novo a cada renovação: o servidor grava o novo no Vault.
create or replace function public.assessor_email_atualizar_refresh(p_conta_id uuid, p_refresh text)
returns void language plpgsql security definer set search_path = public, vault as $$
declare v_seg uuid;
begin
  select segredo_id into v_seg from assessor_email_contas where id = p_conta_id;
  if v_seg is not null and p_refresh is not null then perform vault.update_secret(v_seg, p_refresh); end if;
end $$;
revoke all on function public.assessor_email_atualizar_refresh(uuid, text) from public, anon, authenticated;
grant execute on function public.assessor_email_atualizar_refresh(uuid, text) to service_role;

drop function if exists public.assessor_email_contas_para_triagem();
create or replace function public.assessor_email_contas_para_triagem()
returns table (id uuid, user_id uuid, workspace_id uuid, provedor text, email text, refresh_token text, ultima_varredura timestamptz)
language sql security definer set search_path = public, vault as $$
  select c.id, c.user_id, c.workspace_id, c.provedor, c.email, s.decrypted_secret, c.ultima_varredura
  from assessor_email_contas c join vault.decrypted_secrets s on s.id = c.segredo_id
  where c.ativo;
$$;
revoke all on function public.assessor_email_contas_para_triagem() from public, anon, authenticated;
grant execute on function public.assessor_email_contas_para_triagem() to service_role;

-- assessor_email_status passa a devolver o id da conta (a tela mostra em qual caixa cada e-mail chegou), 2026-10-09
drop function if exists public.assessor_email_status();
create or replace function public.assessor_email_status()
returns table (id uuid, email text, provedor text, ativo boolean, conectado_em timestamptz, ultima_varredura timestamptz, ultimo_erro text)
language sql security definer set search_path = public as $$
  select id, email, provedor, ativo, conectado_em, ultima_varredura, ultimo_erro
  from assessor_email_contas where user_id = auth.uid() order by provedor;
$$;
revoke all on function public.assessor_email_status() from public, anon;
grant execute on function public.assessor_email_status() to authenticated;

-- Contas por IMAP (Yahoo e outros), 2026-10-09: a "senha de app" fica no Vault, igual aos refresh tokens.
create or replace function public.assessor_email_salvar_conta_imap(p_user uuid, p_workspace uuid, p_provedor text, p_email text, p_senha text)
returns uuid language plpgsql security definer set search_path = public, vault as $$
declare v_conta record; v_seg uuid; v_id uuid;
begin
  select * into v_conta from assessor_email_contas where user_id = p_user and provedor = p_provedor;
  if v_conta.segredo_id is not null then
    perform vault.update_secret(v_conta.segredo_id, p_senha);
    v_seg := v_conta.segredo_id;
  else
    v_seg := vault.create_secret(p_senha, 'assessor_' || p_provedor || '_' || p_user::text || '_' || extract(epoch from now())::bigint);
  end if;
  insert into assessor_email_contas (user_id, workspace_id, provedor, email, segredo_id, ativo, conectado_em, ultimo_erro)
  values (p_user, p_workspace, p_provedor, p_email, v_seg, true, now(), null)
  on conflict (user_id, provedor) do update set workspace_id = excluded.workspace_id, email = excluded.email,
    segredo_id = excluded.segredo_id, ativo = true, conectado_em = now(), ultimo_erro = null, ultima_varredura = null
  returning id into v_id;
  return v_id;
end $$;
revoke all on function public.assessor_email_salvar_conta_imap(uuid, uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.assessor_email_salvar_conta_imap(uuid, uuid, text, text, text) to service_role;

-- A pessoa digita o próprio e-mail; o login do Google/Microsoft já abre com ele (login_hint), 2026-10-09
alter table public.assessor_email_estados add column if not exists email_esperado text;
drop function if exists public.assessor_email_iniciar(uuid, text);
create or replace function public.assessor_email_iniciar(p_workspace_id uuid, p_provedor text default 'gmail', p_email text default null)
returns text language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_state text;
begin
  if v_uid is null then raise exception 'Não autenticado'; end if;
  if p_provedor not in ('gmail', 'outlook') then raise exception 'Provedor inválido'; end if;
  if not exists (
    select 1 from workspaces w join workspace_membros m on m.workspace_id = w.id
    where w.id = p_workspace_id and w.perfil_tipo = 'pessoal' and m.user_id = v_uid and m.status = 'ativo'
  ) then raise exception 'O assessor só está disponível no seu perfil Pessoal'; end if;
  delete from assessor_email_estados where expira_em < now() or user_id = v_uid;
  v_state := encode(extensions.gen_random_bytes(24), 'hex');
  insert into assessor_email_estados (state, user_id, workspace_id, provedor, email_esperado)
  values (v_state, v_uid, p_workspace_id, p_provedor, nullif(lower(trim(p_email)), ''));
  return v_state;
end $$;
revoke all on function public.assessor_email_iniciar(uuid, text, text) from public, anon;
grant execute on function public.assessor_email_iniciar(uuid, text, text) to authenticated;


-- ══════════════════════════════════════════════════════════════
-- Usuário MASTER: aba "Usuários" (monitoramento de contas), 2026-10-13
-- Só a conta ejnascimento@hotmail.com enxerga. A checagem é no servidor (e-mail do login),
-- não na tela. Se a conta master mudar, trocar o e-mail aqui e o MASTER_EMAIL do index.html.
-- ══════════════════════════════════════════════════════════════
create or replace function public.eh_master()
returns boolean language sql stable security definer set search_path = public, auth as $$
  select exists (select 1 from auth.users u where u.id = auth.uid() and lower(u.email) = 'ejnascimento@hotmail.com' and u.email_confirmed_at is not null);
$$;
revoke all on function public.eh_master() from public, anon;
grant execute on function public.eh_master() to authenticated;

create or replace function public.master_usuarios()
returns table (user_id uuid, email text, nome text, cliente_cronograma boolean, criado_em timestamptz, ultimo_login timestamptz, ultimo_acesso timestamptz, ultima_movimentacao timestamptz, workspaces integer, perfis text[], atividades integer, agendamentos integer, assessor_mensagens_mes integer, assessor_custo_mes_usd numeric, telegram boolean, emails_conectados integer)
language plpgsql stable security definer set search_path = public, auth as $$
begin
  if not public.eh_master() then raise exception 'Acesso restrito ao usuário master'; end if;
  return query
  select u.id, u.email::text, coalesce(u.raw_user_meta_data->>'nome','')::text, (u.email like '%@cliente.taskfull.invalid'),
    u.created_at, u.last_sign_in_at,
    greatest(u.last_sign_in_at, (select max(coalesce(s.refreshed_at, s.updated_at, s.created_at)) from auth.sessions s where s.user_id = u.id)),
    greatest((select max(a.created_at) from atividades a where a.workspace_id = any(w.ids)), (select max(g.created_at) from agendamentos g where g.workspace_id = any(w.ids))),
    coalesce(cardinality(w.ids),0), coalesce(w.perfis,'{}'),
    (select count(*)::int from atividades a where a.workspace_id = any(w.ids)),
    (select count(*)::int from agendamentos g where g.workspace_id = any(w.ids)),
    (select count(*)::int from assessor_uso s where s.user_id = u.id and s.created_at >= date_trunc('month', now())),
    coalesce((select sum(s.custo_estimado_usd) from assessor_uso s where s.user_id = u.id and s.created_at >= date_trunc('month', now())),0),
    exists (select 1 from assessor_vinculos v where v.user_id = u.id and v.canal = 'telegram' and v.chat_id is not null),
    (select count(*)::int from assessor_email_contas c where c.user_id = u.id and c.ativo)
  from auth.users u
  left join lateral (select array_agg(m.workspace_id) ids, array_agg(distinct x.perfil_tipo) perfis from workspace_membros m join workspaces x on x.id = m.workspace_id where m.user_id = u.id and m.status = 'ativo') w on true
  order by u.created_at;
end $$;
revoke all on function public.master_usuarios() from public, anon;
grant execute on function public.master_usuarios() to authenticated;

-- ══════════════════════════════════════════════════════════════
-- Recursos pagos liberados pelo master (Buscar, assessor no Telegram, leitura de e-mail), 2026-10-14
-- Tudo travado por padrão; só o master (ejnascimento@hotmail.com) libera, pela aba Usuários.
-- A trava é no banco: triggers recusam conectar Telegram/e-mail sem liberação, e a Edge Function buscar-ia confere tem_recurso.
-- Revogar desconecta (apaga vínculo/conversas do Telegram; contas de e-mail e segredos do Vault).
-- ══════════════════════════════════════════════════════════════
create table if not exists public.recursos_liberados (
  user_id uuid not null references auth.users(id) on delete cascade,
  recurso text not null check (recurso in ('buscar','assessor_telegram','assessor_email')),
  liberado_por uuid references auth.users(id) on delete set null,
  liberado_em timestamptz not null default now(),
  primary key (user_id, recurso)
);
alter table public.recursos_liberados enable row level security;
revoke all on public.recursos_liberados from anon, authenticated;   -- sem policy: só pelas funções abaixo

create or replace function public.tem_recurso(p_user uuid, p_recurso text)
returns boolean language sql stable security definer set search_path = public, auth as $$
  select exists (select 1 from auth.users u where u.id = p_user and lower(u.email) = 'ejnascimento@hotmail.com' and u.email_confirmed_at is not null)
      or exists (select 1 from public.recursos_liberados r where r.user_id = p_user and r.recurso = p_recurso);
$$;
revoke all on function public.tem_recurso(uuid, text) from public, anon, authenticated;
grant execute on function public.tem_recurso(uuid, text) to service_role;

create or replace function public.meus_recursos()
returns text[] language sql stable security definer set search_path = public, auth as $$
  select coalesce(array_agg(r), '{}') from unnest(array['buscar','assessor_telegram','assessor_email']) r where public.tem_recurso(auth.uid(), r);
$$;
revoke all on function public.meus_recursos() from public, anon;
grant execute on function public.meus_recursos() to authenticated;

create or replace function public.exigir_recurso_liberado()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.tem_recurso(new.user_id, tg_argv[0]) then
    raise exception 'Este recurso é pago e ainda não foi liberado para a sua conta. Peça a liberação ao administrador do Taskfull.';
  end if;
  return new;
end $$;
revoke all on function public.exigir_recurso_liberado() from public, anon, authenticated;
create or replace trigger exigir_liberacao_telegram before insert on public.assessor_vinculos
  for each row execute function public.exigir_recurso_liberado('assessor_telegram');
create or replace trigger exigir_liberacao_email_estado before insert on public.assessor_email_estados
  for each row execute function public.exigir_recurso_liberado('assessor_email');
create or replace trigger exigir_liberacao_email_conta before insert on public.assessor_email_contas
  for each row execute function public.exigir_recurso_liberado('assessor_email');

create or replace function public.limpar_email_usuario(p_user uuid) returns void language sql security definer set search_path = public, vault as $$
  with d as (delete from public.assessor_email_contas where user_id = p_user returning segredo_id)
  delete from vault.secrets where id in (select segredo_id from d where segredo_id is not null) $$;
create or replace function public.limpar_telegram_usuario(p_user uuid) returns void language sql security definer set search_path = public as $$
  with m as (delete from public.assessor_mensagens where user_id = p_user and canal = 'telegram' returning 1)
  delete from public.assessor_vinculos where user_id = p_user and canal = 'telegram' $$;
create or replace function public.remover_liberacao(p_user uuid, p_recurso text) returns void language sql security definer set search_path = public as $$
  with d as (delete from public.recursos_liberados where user_id = p_user and recurso = p_recurso returning 1) select count(*) from d $$;
revoke all on function public.limpar_email_usuario(uuid) from public, anon, authenticated;
revoke all on function public.limpar_telegram_usuario(uuid) from public, anon, authenticated;
revoke all on function public.remover_liberacao(uuid, text) from public, anon, authenticated;

create or replace function public.master_definir_liberacao(p_user uuid, p_recurso text, p_ativo boolean)
returns void language plpgsql security definer set search_path = public, auth as $$
begin
  if not public.eh_master() then raise exception 'Acesso restrito ao usuário master'; end if;
  if p_recurso not in ('buscar','assessor_telegram','assessor_email') then raise exception 'Recurso inválido'; end if;
  if p_ativo then
    insert into public.recursos_liberados (user_id, recurso, liberado_por) values (p_user, p_recurso, auth.uid()) on conflict do nothing;
    return;
  end if;
  perform public.remover_liberacao(p_user, p_recurso);
  if p_recurso = 'assessor_telegram' then perform public.limpar_telegram_usuario(p_user);
  elsif p_recurso = 'assessor_email' then perform public.limpar_email_usuario(p_user);
  end if;
end $$;
revoke all on function public.master_definir_liberacao(uuid, text, boolean) from public, anon;
grant execute on function public.master_definir_liberacao(uuid, text, boolean) to authenticated;

create or replace function public.master_recursos() returns table (user_id uuid, recursos text[]) language plpgsql stable security definer set search_path = public as $$
begin
  if not public.eh_master() then raise exception 'Acesso restrito ao usuário master'; end if;
  return query select r.user_id, array_agg(r.recurso order by r.recurso) from public.recursos_liberados r group by r.user_id;
end $$;
revoke all on function public.master_recursos() from public, anon;
grant execute on function public.master_recursos() to authenticated;

-- ══════════════════════════════════════════════════════════════
-- WhatsApp (WuzAPI): conectar o número da pessoa e enviar/programar mensagens para qualquer número, 2026-10-14
-- Serviço pago liberado pelo master (recurso 'whatsapp'). O navegador só LÊ (RLS); toda escrita passa pelas Edge Functions
-- whatsapp-api (tela) e whatsapp-agendadas (cron a cada minuto), com a chave de serviço. O token de cada pessoa no WuzAPI fica no Vault.
-- ══════════════════════════════════════════════════════════════
do $t$ begin
  execute 'alter table public.recursos_liberados drop constraint if exists recursos_liberados_recurso_check';
  execute 'alter table public.recursos_liberados add constraint recursos_liberados_recurso_check check (recurso in (''buscar'',''assessor_telegram'',''assessor_email'',''whatsapp''))';
end $t$;

create table if not exists public.whatsapp_contas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  workspace_id uuid references public.workspaces(id) on delete set null,
  token_segredo_id uuid,                       -- token do usuário no WuzAPI (Vault)
  status text not null default 'desconectada' check (status in ('desconectada','aguardando_qr','conectada','erro')),
  jid text, telefone text,
  consentimento_em timestamptz,                -- aceite do aviso de uso não oficial
  limite_diario integer not null default 50,   -- proteção contra bloqueio; só o master altera (SQL Editor)
  ultimo_erro text,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
alter table public.whatsapp_contas enable row level security;
drop policy if exists whatsapp_contas_select on public.whatsapp_contas;
create policy whatsapp_contas_select on public.whatsapp_contas for select using (user_id = auth.uid());
revoke all on public.whatsapp_contas from anon;
revoke insert, update, delete on public.whatsapp_contas from authenticated;

create table if not exists public.whatsapp_mensagens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  conta_id uuid references public.whatsapp_contas(id) on delete cascade,
  telefone text not null,
  nome text not null default '',
  texto text not null check (char_length(texto) between 1 and 1500),
  enviar_em timestamptz not null default now(),
  status text not null default 'agendada' check (status in ('agendada','enviando','enviada','erro','cancelada')),
  tentativas integer not null default 0,
  reservada_em timestamptz,
  enviado_em timestamptz,
  erro text,
  origem text not null default 'manual',       -- manual | agenda | atividade (de onde veio o texto sugerido)
  origem_id uuid,
  criado_em timestamptz not null default now()
);
create index if not exists whatsapp_mensagens_fila_idx on public.whatsapp_mensagens (status, enviar_em);
create index if not exists whatsapp_mensagens_user_idx on public.whatsapp_mensagens (user_id, criado_em desc);
alter table public.whatsapp_mensagens enable row level security;
drop policy if exists whatsapp_mensagens_select on public.whatsapp_mensagens;
create policy whatsapp_mensagens_select on public.whatsapp_mensagens for select using (user_id = auth.uid());
revoke all on public.whatsapp_mensagens from anon;
revoke insert, update, delete on public.whatsapp_mensagens from authenticated;

create or replace function public.whatsapp_salvar_token(p_user uuid, p_workspace uuid, p_token text) returns uuid language sql security definer set search_path = public, vault as $$
  with s as (select vault.create_secret(p_token, 'whatsapp_' || p_user::text || '_' || extract(epoch from clock_timestamp())::bigint::text) as id)
  insert into public.whatsapp_contas (user_id, workspace_id, token_segredo_id) select p_user, p_workspace, s.id from s
  on conflict (user_id) do update set token_segredo_id = excluded.token_segredo_id, workspace_id = excluded.workspace_id, atualizado_em = now() returning id $$;
create or replace function public.whatsapp_token(p_user uuid) returns text language sql stable security definer set search_path = public, vault as $$
  select ds.decrypted_secret from public.whatsapp_contas c join vault.decrypted_secrets ds on ds.id = c.token_segredo_id where c.user_id = p_user $$;
create or replace function public.whatsapp_enviadas_hoje(p_user uuid) returns integer language sql stable security definer set search_path = public as $$
  select count(*)::int from public.whatsapp_mensagens where user_id = p_user and status in ('enviada','enviando')
    and coalesce(enviado_em, reservada_em) >= (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') $$;
-- Pega até p_limite mensagens vencidas e as marca "enviando" (skip locked: duas rodadas nunca pegam a mesma; reserva travada há 10 min volta para a fila; máx. 3 tentativas)
create or replace function public.whatsapp_reservar(p_limite integer) returns setof public.whatsapp_mensagens language sql security definer set search_path = public as $$
  update public.whatsapp_mensagens m set status = 'enviando', tentativas = m.tentativas + 1, reservada_em = now()
  where m.id in (select x.id from public.whatsapp_mensagens x where x.tentativas < 3 and x.enviar_em <= now()
    and (x.status = 'agendada' or (x.status = 'enviando' and x.reservada_em < now() - interval '10 minutes'))
    order by x.enviar_em limit p_limite for update skip locked) returning m.* $$;
create or replace function public.whatsapp_cancelar_usuario(p_user uuid) returns void language sql security definer set search_path = public as $$
  update public.whatsapp_mensagens set status = 'cancelada', erro = 'Serviço removido pelo administrador' where user_id = p_user and status in ('agendada','enviando') $$;
revoke all on function public.whatsapp_salvar_token(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.whatsapp_token(uuid) from public, anon, authenticated;
revoke all on function public.whatsapp_enviadas_hoje(uuid) from public, anon, authenticated;
revoke all on function public.whatsapp_reservar(integer) from public, anon, authenticated;
revoke all on function public.whatsapp_cancelar_usuario(uuid) from public, anon, authenticated;
grant execute on function public.whatsapp_salvar_token(uuid, uuid, text) to service_role;
grant execute on function public.whatsapp_token(uuid) to service_role;
grant execute on function public.whatsapp_enviadas_hoje(uuid) to service_role;
grant execute on function public.whatsapp_reservar(integer) to service_role;
grant execute on function public.whatsapp_cancelar_usuario(uuid) to service_role;

-- 'whatsapp' entra na lista de serviços pagos (versões finais, substituem as anteriores)
create or replace function public.meus_recursos() returns text[] language sql stable security definer set search_path = public, auth as $$
  select coalesce(array_agg(r), '{}') from unnest(array['buscar','assessor_telegram','assessor_email','whatsapp']) r where public.tem_recurso(auth.uid(), r) $$;
create or replace function public.master_definir_liberacao(p_user uuid, p_recurso text, p_ativo boolean) returns void language plpgsql security definer set search_path = public, auth as $$
begin
  if not public.eh_master() then raise exception 'Acesso restrito ao usuário master'; end if;
  if p_recurso not in ('buscar','assessor_telegram','assessor_email','whatsapp') then raise exception 'Recurso inválido'; end if;
  if p_ativo then
    insert into public.recursos_liberados (user_id, recurso, liberado_por) values (p_user, p_recurso, auth.uid()) on conflict do nothing;
    return;
  end if;
  perform public.remover_liberacao(p_user, p_recurso);
  if p_recurso = 'assessor_telegram' then perform public.limpar_telegram_usuario(p_user);
  elsif p_recurso = 'assessor_email' then perform public.limpar_email_usuario(p_user);
  elsif p_recurso = 'whatsapp' then perform public.whatsapp_cancelar_usuario(p_user);
  end if;
end $$;

-- Cron do envio programado (já criado; a chave é a anon/publishable, pública):
-- select cron.schedule('whatsapp-agendadas', '* * * * *', $c$ select net.http_post(
--   url := 'https://dubbmmjtbunzmdmfbbja.supabase.co/functions/v1/whatsapp-agendadas',
--   headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer <anon key>'),
--   body := '{}'::jsonb, timeout_milliseconds := 120000); $c$);

-- Vigia de saúde do WhatsApp e relatório (2026-10-14). Aplicado no Supabase; as Edge Functions do vigia ainda NÃO foram publicadas (ver CLAUDE.md).
create table if not exists public.whatsapp_saude_estado (
  chave text primary key, user_id uuid references auth.users(id) on delete cascade, ok boolean not null default true,
  falhas_seguidas integer not null default 0, detalhe text, desde timestamptz not null default now(),
  verificado_em timestamptz, alertado_em timestamptz, criado_em timestamptz not null default now());
create table if not exists public.whatsapp_saude_eventos (
  id bigint generated always as identity primary key, em timestamptz not null default now(), chave text not null,
  user_id uuid references auth.users(id) on delete cascade, ok boolean not null, detalhe text);
create index if not exists whatsapp_saude_eventos_em_idx on public.whatsapp_saude_eventos (em desc);
alter table public.whatsapp_saude_estado enable row level security;
alter table public.whatsapp_saude_eventos enable row level security;
revoke all on public.whatsapp_saude_estado from anon, authenticated;
revoke all on public.whatsapp_saude_eventos from anon, authenticated;
-- Funções (corpo completo em supabase-edge-functions/whatsapp-agendadas/vigia.ts e nas migrações aplicadas):
--   whatsapp_saude_registrar(chave, user, ok, detalhe, falhas_para_alertar=2, lembrete_horas=6) -> 'alertar' | 'lembrar' | 'recuperou' | null  (service_role)
--   master_whatsapp_saude() e master_whatsapp_relatorio(dias) (só master), whatsapp_chat_master() e whatsapp_chat_usuario(uuid) (service_role)

-- Perfil Pessoal pode usar a aba de Clientes (opção ligada em Configurações, só admin). Aplicada em 2026-10-15.
alter table public.workspaces add column if not exists usa_clientes boolean not null default false;

-- Perfil Pessoal: campos do cadastro de cliente que a pessoa quer ver (lista de chaves; null = padrão). Aplicada em 2026-10-15.
alter table public.workspaces add column if not exists campos_cliente jsonb;

-- Re-contato automático (aplicado em 2026-10-15): quando chega o dia do próximo contato de um cliente, cria um card
-- "Re-contato: <cliente>" na raia configurada (padrão 're_contato', criada pela tela). Um card aberto por cliente.
alter table public.workspaces add column if not exists recontato_auto boolean not null default false;
alter table public.workspaces add column if not exists recontato_coluna text not null default 're_contato';

create or replace function public._gerar_recontatos(p_ws uuid default null)
returns int language plpgsql security definer set search_path = public as $$
declare hoje date := (now() at time zone 'America/Sao_Paulo')::date; n int := 0; r record; resp text;
begin
  for r in
    select w.id as ws, w.recontato_coluna as col, e.nome, e.responsavel, e.proximo_contato, e.ultimo_contato
    from public.workspaces w
    join public.entidades e on e.workspace_id = w.id
    where w.recontato_auto and (p_ws is null or w.id = p_ws)
      and e.proximo_contato is not null and e.proximo_contato <= hoje
      and exists (select 1 from public.kanban_colunas k where k.workspace_id = w.id and k.id = w.recontato_coluna)
      and not exists (select 1 from public.atividades a where a.workspace_id = w.id and a.entidade_nome = e.nome
                      and a.coluna <> 'concluida' and not a.cancelado and a.titulo like 'Re-contato:%')
  loop
    resp := coalesce(nullif(r.responsavel, ''),
      (select m.nome from public.workspace_membros m where m.workspace_id = r.ws and m.role = 'admin' and coalesce(m.nome, '') <> '' order by m.created_at limit 1),
      'Taskfull');
    insert into public.atividades (workspace_id, responsavel, criado_por, titulo, descricao, entidade_nome, coluna, ordem)
    values (r.ws, resp, 'Taskfull (automático)', 'Re-contato: ' || r.nome,
      'Contato marcado para ' || to_char(r.proximo_contato, 'DD/MM/YYYY') ||
      case when r.ultimo_contato is not null then '. Último contato: ' || to_char(r.ultimo_contato, 'DD/MM/YYYY') else '' end || '.',
      r.nome, r.col,
      coalesce((select max(a.ordem) + 1 from public.atividades a where a.workspace_id = r.ws and a.coluna = r.col), 0));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public._gerar_recontatos(uuid) from public, anon, authenticated;

create or replace function public.gerar_recontatos()
returns int language sql security definer set search_path = public as $$ select public._gerar_recontatos(null) $$;
revoke all on function public.gerar_recontatos() from public, anon, authenticated;

create or replace function public.gerar_recontatos_ws(p_ws uuid)
returns int language plpgsql security definer set search_path = public as $$
begin
  if not public.is_member(p_ws) then raise exception 'sem acesso'; end if;
  return public._gerar_recontatos(p_ws);
end $$;
revoke all on function public.gerar_recontatos_ws(uuid) from public, anon;
grant execute on function public.gerar_recontatos_ws(uuid) to authenticated;

-- Todo dia às 06:00 de Brasília (09:00 UTC):
-- select cron.schedule('gerar-recontatos', '0 9 * * *', 'select public.gerar_recontatos()');

-- Re-contato automático, contagem em dias a partir do último contato (aplicado em 2026-10-15). Substitui a versão acima.
-- Último contato = o maior entre entidades.ultimo_contato, atividade concluída do cliente e compromisso realizado (feito) do cliente.
-- Vence em: Próximo contato (se maior que o último contato) ou último contato + recontato_dias. recontato_dias = 0 usa só o Próximo contato.
alter table public.workspaces add column if not exists recontato_dias int not null default 0;

create or replace function public._gerar_recontatos(p_ws uuid default null)
returns int language plpgsql security definer set search_path = public as $$
declare hoje date := (now() at time zone 'America/Sao_Paulo')::date; n int := 0; r record; resp text; zero date := date '0001-01-01';
begin
  for r in
    with base as (
      select w.id as ws, w.recontato_coluna as col, w.recontato_dias as dias, e.nome, e.responsavel, e.proximo_contato as prox,
        nullif(greatest(
          coalesce(e.ultimo_contato, zero),
          coalesce((select max(a.concluido_em) from public.atividades a where a.workspace_id = w.id and lower(a.entidade_nome) = lower(e.nome) and a.coluna = 'concluida' and not a.cancelado), zero),
          coalesce((select max(g.data) from public.agendamentos g where g.workspace_id = w.id and g.feito and g.data <= hoje and (g.entidade_id = e.id or lower(g.entidade_nome) = lower(e.nome))), zero)
        ), zero) as ult
      from public.workspaces w
      join public.entidades e on e.workspace_id = w.id
      where w.recontato_auto and (p_ws is null or w.id = p_ws)
    ), due as (
      select base.*, case
          when dias > 0 and prox is not null and (ult is null or prox > ult) then prox
          when dias > 0 and ult is not null then ult + dias
          when dias <= 0 then prox
        end as vence
      from base
    )
    select ws, col, nome, responsavel, vence, ult from due
    where vence is not null and vence <= hoje
      and exists (select 1 from public.kanban_colunas k where k.workspace_id = due.ws and k.id = due.col)
      and not exists (select 1 from public.atividades a where a.workspace_id = due.ws and lower(a.entidade_nome) = lower(due.nome)
                      and a.coluna <> 'concluida' and not a.cancelado and a.titulo like 'Re-contato:%')
  loop
    resp := coalesce(nullif(r.responsavel, ''),
      (select m.nome from public.workspace_membros m where m.workspace_id = r.ws and m.role = 'admin' and coalesce(m.nome, '') <> '' order by m.created_at limit 1),
      'Taskfull');
    insert into public.atividades (workspace_id, responsavel, criado_por, titulo, descricao, entidade_nome, coluna, ordem)
    values (r.ws, resp, 'Taskfull (automático)', 'Re-contato: ' || r.nome,
      'Contato previsto para ' || to_char(r.vence, 'DD/MM/YYYY') ||
      case when r.ult is not null then '. Último contato: ' || to_char(r.ult, 'DD/MM/YYYY') else '' end || '.',
      r.nome, r.col,
      coalesce((select max(a.ordem) + 1 from public.atividades a where a.workspace_id = r.ws and a.coluna = r.col), 0));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public._gerar_recontatos(uuid) from public, anon, authenticated;

-- WhatsApp: hora em que a mensagem devia sair (base do prazo de espera da fila: programada 24 h, "Agora" 1 h)
alter table public.whatsapp_mensagens add column if not exists programada_para timestamptz;

-- Feriados do estado e do município (local do espaço; a lista embutida fica no index.html)
alter table public.workspaces add column if not exists feriados_uf text, add column if not exists feriados_municipio text;

-- ══════════════════════════════════════════════════════════════
-- Recibos (perfil Pessoal): dados do emissor, logo e assinatura (2026-10-21, aplicada no Supabase)
-- ══════════════════════════════════════════════════════════════
create table if not exists public.emissor_dados (
  workspace_id uuid primary key references public.workspaces(id) on delete cascade,
  tipo text not null default 'pf' check (tipo in ('pf','pj')),
  nome text not null default '', nome_fantasia text not null default '', documento text not null default '',
  telefone text not null default '', email text not null default '',
  cep text not null default '', logradouro text not null default '', numero text not null default '', complemento text not null default '',
  bairro text not null default '', cidade text not null default '', uf text not null default '',
  logo_path text, assinatura_path text, updated_at timestamptz not null default now()
);
alter table public.emissor_dados enable row level security;
create policy "emissor select membros" on public.emissor_dados for select using (public.is_member(workspace_id));
create policy "emissor insert admin" on public.emissor_dados for insert with check (public.is_admin(workspace_id));
create policy "emissor update admin" on public.emissor_dados for update using (public.is_admin(workspace_id)) with check (public.is_admin(workspace_id));
-- bucket PRIVADO (logo e assinatura); a tela usa URL assinada de 1 h. Pasta = id do workspace.
insert into storage.buckets (id, name, public) values ('emissor-imagens', 'emissor-imagens', false) on conflict (id) do nothing;
create policy "emissor-imagens select" on storage.objects for select using (bucket_id = 'emissor-imagens' and public.is_member((storage.foldername(name))[1]::uuid));
create policy "emissor-imagens insert" on storage.objects for insert with check (bucket_id = 'emissor-imagens' and public.is_admin((storage.foldername(name))[1]::uuid));
create policy "emissor-imagens update" on storage.objects for update using (bucket_id = 'emissor-imagens' and public.is_admin((storage.foldername(name))[1]::uuid));
create policy "emissor-imagens delete" on storage.objects for delete using (bucket_id = 'emissor-imagens' and public.is_admin((storage.foldername(name))[1]::uuid));

-- ── Recibos (perfil Pessoal, 2026-10-21) ─────────────────────────────────────
alter table public.workspaces add column if not exists usa_recibos boolean not null default false;
alter table public.emissor_dados add column if not exists cor_recibo text;
create table if not exists public.recibos (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  numero integer not null default 0,
  codigo text not null default '',
  data_emissao date not null default current_date,
  cliente_nome text not null,
  cliente_documento text not null default '',
  entidade_id uuid references public.entidades(id) on delete set null,
  descricao text not null default '',
  valor numeric not null check (valor > 0),
  forma_pagamento text not null check (forma_pagamento in ('pix','dinheiro','debito','credito_vista','credito_parcelado','transferencia')),
  parcelas integer not null default 1 check (parcelas >= 1 and parcelas <= 24),
  primeira_parcela date,
  observacao text not null default '',
  emissor jsonb not null default '{}'::jsonb,
  hash text not null default '',
  status text not null default 'emitido' check (status in ('emitido','cancelado')),
  cancelado_em timestamptz,
  assinatura_cliente_path text,
  assinado_em timestamptz,
  criado_por uuid,
  created_at timestamptz not null default now()
);
create unique index if not exists recibos_ws_numero on public.recibos (workspace_id, numero);
create unique index if not exists recibos_codigo on public.recibos (codigo);
create index if not exists recibos_ws_data on public.recibos (workspace_id, data_emissao desc);
alter table public.recibos enable row level security;
create or replace function public.recibos_antes_inserir() returns trigger language plpgsql as $f$
begin
  perform pg_advisory_xact_lock(hashtext('recibo' || new.workspace_id::text));
  select coalesce(max(numero), 0) + 1 into new.numero from public.recibos where workspace_id = new.workspace_id;
  if new.codigo is null or new.codigo = '' then
    new.codigo := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  end if;
  if new.criado_por is null then new.criado_por := auth.uid(); end if;
  return new;
end $f$;
-- Recibo emitido não muda (só: hash uma vez, assinatura do cliente, cancelamento).
create or replace function public.recibos_antes_atualizar() returns trigger language plpgsql as $f$
begin
  if new.workspace_id is distinct from old.workspace_id or new.numero is distinct from old.numero or new.codigo is distinct from old.codigo
     or new.data_emissao is distinct from old.data_emissao or new.cliente_nome is distinct from old.cliente_nome
     or new.cliente_documento is distinct from old.cliente_documento or new.descricao is distinct from old.descricao
     or new.valor is distinct from old.valor or new.forma_pagamento is distinct from old.forma_pagamento
     or new.parcelas is distinct from old.parcelas or new.primeira_parcela is distinct from old.primeira_parcela
     or new.emissor is distinct from old.emissor
     or (new.hash is distinct from old.hash and old.hash <> '') then
    raise exception 'Um recibo emitido não pode ser alterado. Cancele e emita outro.';
  end if;
  if old.status = 'cancelado' and new.status <> 'cancelado' then
    raise exception 'Recibo cancelado não pode ser reativado.';
  end if;
  return new;
end $f$;
do $$ begin
  if not exists (select 1 from pg_trigger where tgname = 'trg_recibos_inserir') then
    create trigger trg_recibos_inserir before insert on public.recibos for each row execute function public.recibos_antes_inserir(); end if;
  if not exists (select 1 from pg_trigger where tgname = 'trg_recibos_atualizar') then
    create trigger trg_recibos_atualizar before update on public.recibos for each row execute function public.recibos_antes_atualizar(); end if;
  if not exists (select 1 from pg_policies where tablename = 'recibos' and policyname = 'recibos select membros') then
    create policy "recibos select membros" on public.recibos for select using (public.is_member(workspace_id)); end if;
  if not exists (select 1 from pg_policies where tablename = 'recibos' and policyname = 'recibos insert admin') then
    create policy "recibos insert admin" on public.recibos for insert with check (public.is_admin(workspace_id)); end if;
  if not exists (select 1 from pg_policies where tablename = 'recibos' and policyname = 'recibos update admin') then
    create policy "recibos update admin" on public.recibos for update using (public.is_admin(workspace_id)) with check (public.is_admin(workspace_id)); end if;
end $$;
alter table public.emissor_dados add column if not exists redes_sociais text not null default '';
-- Documento do cliente (CPF/CNPJ), 2026-10-21
alter table public.entidades add column if not exists documento_tipo text not null default 'pf';
alter table public.entidades add column if not exists documento text not null default '';
-- WhatsApp: anexos (imagem/PDF) nas mensagens, 2026-10-21. Bucket privado; a pasta é o id de quem envia; o arquivo é apagado quando a mensagem sai.
alter table public.whatsapp_mensagens add column if not exists anexo_path text;
alter table public.whatsapp_mensagens add column if not exists anexo_nome text;
alter table public.whatsapp_mensagens add column if not exists anexo_tipo text;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('whatsapp-anexos', 'whatsapp-anexos', false, 8388608, array['image/png','image/jpeg','application/pdf']) on conflict (id) do nothing;
create policy "whatsapp-anexos insert" on storage.objects for insert to authenticated with check (bucket_id = 'whatsapp-anexos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "whatsapp-anexos select" on storage.objects for select to authenticated using (bucket_id = 'whatsapp-anexos' and (storage.foldername(name))[1] = auth.uid()::text);
-- Vigia externo (2026-10-22): ver monitor/saude_publica.sql
-- Teste de saúde para o vigia externo (monitor/worker.js). Só devolve "o banco responde" e há quantos minutos o vigia interno
-- (cron whatsapp-vigia) gravou o último sinal. Nenhum dado de pessoa. Pode ser chamada com a chave anon.
create or replace function public.saude_publica() returns jsonb language sql security definer set search_path = public stable as $$
  select jsonb_build_object(
    'banco', true,
    'vigia_idade_min', (select extract(epoch from (now() - max(verificado_em))) / 60 from public.whatsapp_saude_estado where chave = 'servidor')
  );
$$;
grant execute on function public.saude_publica() to anon, authenticated;

-- Agente do PC / botão "Ligar servidor" (2026-10-25). SQL aplicado no Supabase; texto completo das funções: ver histórico do git deste arquivo.
-- Tabela servidor_agente (1 linha: chave_hash, pedido_em, ultimo_sinal, pc_ligado_em, versao, ultimo_resultado, ultimo_resultado_em), RLS ligada sem política.
-- Funções security definer: master_agente_gerar_chave(), master_pedir_ligar(), master_agente_estado() (só eh_master()), agente_sinal(chave, boot, versao) e agente_resultado(chave, texto) (conferem o hash da chave).

-- ── Recibos, etapa 3 (2026-10-31): link de assinatura do cliente e conferência pública ─────────────
alter table public.recibos add column if not exists assinatura_cliente_img text;
alter table public.recibos add column if not exists assinado_ip text;
alter table public.recibos add column if not exists assinado_agente text;
alter table public.recibos add column if not exists assinado_via text;

create table if not exists public.recibo_links (
  id uuid primary key default gen_random_uuid(),
  recibo_id uuid not null references public.recibos(id) on delete cascade,
  token text not null unique,
  criado_em timestamptz not null default now(),
  expira_em timestamptz not null default now() + interval '7 days',
  usado_em timestamptz,
  criado_por uuid
);
create index if not exists recibo_links_recibo on public.recibo_links (recibo_id);
alter table public.recibo_links enable row level security;   -- sem policy: só as funções abaixo mexem

-- Recibo emitido não muda; a assinatura do cliente, depois de registrada, também não.
create or replace function public.recibos_antes_atualizar() returns trigger language plpgsql as $f$
begin
  if new.workspace_id is distinct from old.workspace_id or new.numero is distinct from old.numero or new.codigo is distinct from old.codigo
     or new.data_emissao is distinct from old.data_emissao or new.cliente_nome is distinct from old.cliente_nome
     or new.cliente_documento is distinct from old.cliente_documento or new.descricao is distinct from old.descricao
     or new.valor is distinct from old.valor or new.forma_pagamento is distinct from old.forma_pagamento
     or new.parcelas is distinct from old.parcelas or new.primeira_parcela is distinct from old.primeira_parcela
     or new.emissor is distinct from old.emissor
     or (new.hash is distinct from old.hash and old.hash <> '') then
    raise exception 'Um recibo emitido não pode ser alterado. Cancele e emita outro.';
  end if;
  if old.status = 'cancelado' and new.status <> 'cancelado' then
    raise exception 'Recibo cancelado não pode ser reativado.';
  end if;
  if old.assinado_em is not null and (new.assinado_em is distinct from old.assinado_em
     or new.assinatura_cliente_path is distinct from old.assinatura_cliente_path
     or new.assinatura_cliente_img is distinct from old.assinatura_cliente_img
     or new.assinado_ip is distinct from old.assinado_ip or new.assinado_agente is distinct from old.assinado_agente
     or new.assinado_via is distinct from old.assinado_via) then
    raise exception 'A assinatura já foi registrada e não pode ser trocada.';
  end if;
  return new;
end $f$;

-- Quem emite gera o link (válido por 7 dias, uso único). Repetir o pedido devolve o mesmo link enquanto valer.
create or replace function public.recibo_gerar_link(p_recibo uuid) returns text
language plpgsql security definer set search_path = public as $f$
declare r public.recibos; t text;
begin
  select * into r from public.recibos where id = p_recibo;
  if not found or not public.is_admin(r.workspace_id) then raise exception 'Sem permissão para este recibo.'; end if;
  if r.status <> 'emitido' then raise exception 'Este recibo está cancelado.'; end if;
  if r.assinado_em is not null then raise exception 'Este recibo já foi assinado.'; end if;
  select token into t from public.recibo_links where recibo_id = p_recibo and usado_em is null and expira_em > now() order by criado_em desc limit 1;
  if t is null then
    t := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
    insert into public.recibo_links (recibo_id, token, criado_por) values (p_recibo, t, auth.uid());
  end if;
  return t;
end $f$;

-- Página pública de assinatura: mostra o que vai ser assinado.
create or replace function public.recibo_link_dados(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $f$
declare l public.recibo_links; r public.recibos;
begin
  select * into l from public.recibo_links where token = p_token;
  if not found then return jsonb_build_object('erro', 'invalido'); end if;
  select * into r from public.recibos where id = l.recibo_id;
  if r.assinado_em is not null or l.usado_em is not null then return jsonb_build_object('erro', 'usado'); end if;
  if r.status <> 'emitido' then return jsonb_build_object('erro', 'cancelado'); end if;
  if l.expira_em < now() then return jsonb_build_object('erro', 'expirado'); end if;
  return jsonb_build_object('erro', null, 'numero', r.numero, 'data_emissao', r.data_emissao,
    'emissor_nome', coalesce(nullif(r.emissor->>'nome_fantasia', ''), r.emissor->>'nome'),
    'cliente_nome', r.cliente_nome, 'valor', r.valor, 'forma_pagamento', r.forma_pagamento, 'parcelas', r.parcelas, 'descricao', r.descricao);
end $f$;

-- Página pública: registra a assinatura desenhada, com data/hora, IP e aparelho.
create or replace function public.recibo_link_assinar(p_token text, p_img text) returns jsonb
language plpgsql security definer set search_path = public as $f$
declare l public.recibo_links; r public.recibos; hdr json; ip text;
begin
  if p_img is null or p_img !~ '^data:image/png;base64,[A-Za-z0-9+/=]+$' or length(p_img) < 300 or length(p_img) > 600000 then
    return jsonb_build_object('ok', false, 'erro', 'Assinatura inválida. Desenhe de novo.');
  end if;
  select * into l from public.recibo_links where token = p_token for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'Link inválido.'); end if;
  select * into r from public.recibos where id = l.recibo_id for update;
  if r.assinado_em is not null or l.usado_em is not null then return jsonb_build_object('ok', false, 'erro', 'Este recibo já foi assinado.'); end if;
  if r.status <> 'emitido' then return jsonb_build_object('ok', false, 'erro', 'Este recibo foi cancelado.'); end if;
  if l.expira_em < now() then return jsonb_build_object('ok', false, 'erro', 'O link expirou. Peça um novo.'); end if;
  begin hdr := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json; exception when others then hdr := '{}'::json; end;
  ip := trim(split_part(coalesce(hdr->>'cf-connecting-ip', hdr->>'x-forwarded-for', ''), ',', 1));
  update public.recibos set assinatura_cliente_img = p_img, assinatura_cliente_path = 'inline:' || r.id::text, assinado_em = now(),
    assinado_ip = nullif(ip, ''), assinado_agente = left(hdr->>'user-agent', 300), assinado_via = 'link' where id = r.id;
  update public.recibo_links set usado_em = now() where id = l.id;
  return jsonb_build_object('ok', true);
end $f$;

-- Conferência pública pelo código do recibo (QR): recalcula a impressão digital e compara com a gravada.
create or replace function public.recibo_verificar(p_codigo text) returns jsonb
language plpgsql security definer set search_path = public set timezone = 'UTC' as $f$
declare r public.recibos; calc text; doc text; nome text;
begin
  select * into r from public.recibos where codigo = upper(trim(p_codigo));
  if not found then return jsonb_build_object('encontrado', false); end if;
  calc := encode(sha256(convert_to(concat_ws('|', r.id::text, r.numero::text, r.codigo, r.data_emissao::text, r.cliente_nome, r.cliente_documento,
    trim_scale(r.valor)::text, r.forma_pagamento, r.parcelas::text, coalesce(r.primeira_parcela::text, ''), coalesce(r.emissor->>'documento', ''),
    trim(both '"' from to_json(r.created_at)::text)), 'UTF8')), 'hex');
  doc := regexp_replace(coalesce(r.emissor->>'documento', ''), '\D', '', 'g');
  if length(doc) = 11 then doc := '***.' || substr(doc, 4, 3) || '.' || substr(doc, 7, 3) || '-**'; end if;
  nome := split_part(r.cliente_nome, ' ', 1);
  if position(' ' in trim(r.cliente_nome)) > 0 then nome := nome || ' ' || upper(left(regexp_replace(trim(r.cliente_nome), '^.*\s', ''), 1)) || '.'; end if;
  return jsonb_build_object('encontrado', true, 'numero', r.numero, 'data_emissao', r.data_emissao,
    'emissor_nome', coalesce(nullif(r.emissor->>'nome_fantasia', ''), r.emissor->>'nome'), 'emissor_documento', doc,
    'cliente_nome', nome, 'valor', r.valor, 'forma_pagamento', r.forma_pagamento, 'parcelas', r.parcelas,
    'status', r.status, 'cancelado_em', r.cancelado_em, 'assinado', r.assinado_em is not null, 'assinado_em', r.assinado_em,
    'assinado_via', r.assinado_via, 'hash', r.hash, 'integro', (r.hash <> '' and r.hash = calc));
end $f$;

revoke all on function public.recibo_gerar_link(uuid) from public;
revoke all on function public.recibo_link_dados(text) from public;
revoke all on function public.recibo_link_assinar(text, text) from public;
revoke all on function public.recibo_verificar(text) from public;
grant execute on function public.recibo_gerar_link(uuid) to authenticated;
grant execute on function public.recibo_link_dados(text), public.recibo_link_assinar(text, text), public.recibo_verificar(text) to anon, authenticated;

-- Full Control (2026-11-02): schema `casa`, funções `casa_*` e recurso `full_control`: ver full-control/sql/001-tabelas.sql, 002-funcoes.sql e 003-recurso.sql (a carga inicial da casa não fica no repositório).

-- Meu uso do Claude (2026-12-30 e 2027-01-01): bloco em Indicadores do perfil Pessoal. Leitura só do dono; escrita só pelo servidor.
create table if not exists public.claude_uso (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  conversa_ref text not null,
  conversa text not null,
  tipo text not null check (tipo in ('intelipulse','pessoal')),
  data date not null default ((now() at time zone 'America/Sao_Paulo')::date),
  tokens_entrada bigint not null default 0 check (tokens_entrada >= 0),
  tokens_cache_gravado bigint not null default 0 check (tokens_cache_gravado >= 0),
  tokens_cache_lido bigint not null default 0 check (tokens_cache_lido >= 0),
  tokens_saida bigint not null default 0 check (tokens_saida >= 0),
  tokens_total bigint generated always as (tokens_entrada + tokens_cache_gravado + tokens_cache_lido + tokens_saida) stored,
  medido_em timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (user_id, conversa_ref)
);
create index if not exists claude_uso_user_data_idx on public.claude_uso (user_id, data desc);
create index if not exists claude_uso_workspace_idx on public.claude_uso (workspace_id);
alter table public.claude_uso enable row level security;
drop policy if exists claude_uso_select on public.claude_uso;
create policy claude_uso_select on public.claude_uso for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.claude_uso from anon, authenticated;
grant select on public.claude_uso to authenticated;

create table if not exists public.claude_saldo (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  repositorio text,
  plano text,
  mensalidade_brl numeric(10,2) check (mensalidade_brl >= 0),
  renova_dia smallint check (renova_dia between 1 and 31),
  sessao_pct numeric(5,1) check (sessao_pct >= 0),
  sessao_reinicia timestamptz,
  semana_pct numeric(5,1) check (semana_pct >= 0),
  semana_reinicia timestamptz,
  uso_em timestamptz,
  creditos_total_usd numeric(10,2),
  creditos_gasto_usd numeric(10,2),
  creditos_em timestamptz,
  api_total_usd numeric(10,2),
  api_saldo_usd numeric(10,2),
  api_em timestamptz,
  created_at timestamptz not null default now(),
  unique (user_id, workspace_id)
);
create index if not exists claude_saldo_workspace_idx on public.claude_saldo (workspace_id);
alter table public.claude_saldo enable row level security;
drop policy if exists claude_saldo_select on public.claude_saldo;
create policy claude_saldo_select on public.claude_saldo for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.claude_saldo from anon, authenticated;
grant select on public.claude_saldo to authenticated;

-- Histórico semanal do uso do Claude (2027-01-01)
alter table public.claude_saldo add column if not exists tokens_por_pct numeric(14,0) check (tokens_por_pct > 0);
create table if not exists public.claude_semanas (
  user_id uuid not null references auth.users(id) on delete cascade,
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  semana_fim timestamptz not null,
  semana_pct numeric(5,1) not null check (semana_pct >= 0),
  lido_em timestamptz not null default now(),
  primary key (user_id, workspace_id, semana_fim)
);
create index if not exists claude_semanas_workspace_idx on public.claude_semanas (workspace_id);
alter table public.claude_semanas enable row level security;
drop policy if exists claude_semanas_select on public.claude_semanas;
create policy claude_semanas_select on public.claude_semanas for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.claude_semanas from anon, authenticated;
grant select on public.claude_semanas to authenticated;
create or replace function public.claude_guardar_semana() returns trigger language plpgsql set search_path = '' as $$
begin
  if new.semana_pct is not null and new.semana_reinicia is not null then
    insert into public.claude_semanas (user_id, workspace_id, semana_fim, semana_pct, lido_em)
    values (new.user_id, new.workspace_id, date_trunc('hour', new.semana_reinicia + interval '30 minutes'), new.semana_pct, coalesce(new.uso_em, now()))
    on conflict (user_id, workspace_id, semana_fim) do update
      set semana_pct = greatest(public.claude_semanas.semana_pct, excluded.semana_pct), lido_em = excluded.lido_em;
  end if;
  return new;
end $$;
revoke execute on function public.claude_guardar_semana() from public, anon, authenticated;
create or replace trigger claude_saldo_semana after insert or update on public.claude_saldo for each row execute function public.claude_guardar_semana();

alter table public.claude_saldo add column if not exists promo_de timestamptz, add column if not exists promo_ate timestamptz, add column if not exists promo_fator numeric(4,2) check (promo_fator >= 1);
