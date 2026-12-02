-- ============================================================
-- SQL Editor (Supabase) — Bolão da 38ª rodada do Brasileirão
-- Rodar UMA vez, antes de publicar o bolao.html.
-- Cria só objetos novos (prefixo bolao_). Não altera nenhuma
-- tabela, função ou política que já existe.
-- ============================================================

-- Jogos da rodada. O placar oficial (gols_m / gols_v) fica vazio
-- até você lançar o resultado.
create table if not exists public.bolao_jogo (
  id        smallint primary key,
  rodada    smallint not null,
  mandante  text     not null,
  visitante text     not null,
  inicio    timestamptz not null,           -- palpites fecham nesse horário
  gols_m    smallint check (gols_m >= 0),   -- placar oficial do mandante
  gols_v    smallint check (gols_v >= 0)    -- placar oficial do visitante
);

-- Palpites: um por pessoa por jogo. A pessoa pode trocar até o início.
create table if not exists public.bolao_palpite (
  usuario_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  jogo_id       smallint not null references public.bolao_jogo(id),
  gm            smallint not null check (gm between 0 and 20),
  gv            smallint not null check (gv between 0 and 20),
  atualizado_em timestamptz not null default now(),
  primary key (usuario_id, jogo_id)
);

-- O jogo ainda aceita palpite? (antes do início, e conta não bloqueada)
create or replace function public.bolao_aberto(p_jogo smallint)
returns boolean
language sql stable security definer
set search_path to 'public'
as $$
  select coalesce((select j.inicio > now() from bolao_jogo j where j.id = p_jogo), false)
     and not coalesce((select p.bloqueado from perfil p where p.id = auth.uid()), false)
$$;

alter table public.bolao_jogo    enable row level security;
alter table public.bolao_palpite enable row level security;

drop policy if exists bj_le  on public.bolao_jogo;
drop policy if exists bp_le  on public.bolao_palpite;
drop policy if exists bp_ins on public.bolao_palpite;
drop policy if exists bp_alt on public.bolao_palpite;

-- Todo logado vê os jogos.
create policy bj_le on public.bolao_jogo for select to authenticated using (true);
-- Cada um vê só os próprios palpites.
create policy bp_le on public.bolao_palpite for select to authenticated
  using (usuario_id = auth.uid());
-- Grava e troca só o próprio palpite, e só antes do início do jogo.
create policy bp_ins on public.bolao_palpite for insert to authenticated
  with check (usuario_id = auth.uid() and public.bolao_aberto(jogo_id));
create policy bp_alt on public.bolao_palpite for update to authenticated
  using      (usuario_id = auth.uid() and public.bolao_aberto(jogo_id))
  with check (usuario_id = auth.uid() and public.bolao_aberto(jogo_id));

revoke all on public.bolao_jogo, public.bolao_palpite from anon;
grant select on public.bolao_jogo to authenticated;
grant select, insert, update on public.bolao_palpite to authenticated;

-- Ranking: placar cravado = 10 pontos; acertou vencedor ou empate = 5.
-- Só conta jogo com placar oficial lançado. Desempate: mais cravados.
create or replace function public.bolao_ranking(p_rodada smallint default 38)
returns table(pos bigint, apelido text, pontos bigint, cravados bigint, acertos bigint, palpites bigint, eu boolean)
language sql stable security definer
set search_path to 'public'
as $$
  with x as (
    select p.usuario_id,
      coalesce(sum(case
        when j.gols_m is null or j.gols_v is null then 0
        when p.gm = j.gols_m and p.gv = j.gols_v then 10
        when sign(p.gm - p.gv) = sign(j.gols_m - j.gols_v) then 5
        else 0 end), 0)::bigint as pontos,
      count(*) filter (where j.gols_m is not null and p.gm = j.gols_m and p.gv = j.gols_v) as cravados,
      count(*) filter (where j.gols_m is not null
                         and sign(p.gm - p.gv) = sign(j.gols_m - j.gols_v)
                         and not (p.gm = j.gols_m and p.gv = j.gols_v)) as acertos,
      count(*) as palpites
    from bolao_palpite p
    join bolao_jogo j on j.id = p.jogo_id
    where j.rodada = p_rodada
    group by p.usuario_id
  )
  select rank() over (order by x.pontos desc, x.cravados desc) as pos,
         pf.apelido, x.pontos, x.cravados, x.acertos, x.palpites,
         x.usuario_id = auth.uid() as eu
  from x
  join perfil pf on pf.id = x.usuario_id
  where not pf.bloqueado
  order by pos, pf.apelido
$$;

revoke all on function public.bolao_ranking(smallint) from public, anon;
grant execute on function public.bolao_ranking(smallint) to authenticated;
revoke all on function public.bolao_aberto(smallint) from public, anon;
grant execute on function public.bolao_aberto(smallint) to authenticated;

-- Os 10 jogos de hoje, 21h30 de Brasília.
insert into public.bolao_jogo (id, rodada, mandante, visitante, inicio) values
  ( 1, 38, 'Grêmio',       'Mirassol',     '2026-12-02 21:30:00-03'),
  ( 2, 38, 'Cruzeiro',     'Internacional','2026-12-02 21:30:00-03'),
  ( 3, 38, 'Santos',       'Botafogo',     '2026-12-02 21:30:00-03'),
  ( 4, 38, 'Remo',         'Corinthians',  '2026-12-02 21:30:00-03'),
  ( 5, 38, 'Bahia',        'Atlético-MG',  '2026-12-02 21:30:00-03'),
  ( 6, 38, 'Bragantino',   'Fluminense',   '2026-12-02 21:30:00-03'),
  ( 7, 38, 'Vasco',        'Vitória',      '2026-12-02 21:30:00-03'),
  ( 8, 38, 'Flamengo',     'Chapecoense',  '2026-12-02 21:30:00-03'),
  ( 9, 38, 'Athletico-PR', 'São Paulo',    '2026-12-02 21:30:00-03'),
  (10, 38, 'Palmeiras',    'Coritiba',     '2026-12-02 21:30:00-03')
on conflict (id) do nothing;


-- ============================================================
-- SQL Editor — DEPOIS DOS JOGOS: lançar os placares oficiais.
-- Troque os ? pelos gols e rode só as linhas dos jogos que acabaram.
-- O ranking da página recalcula sozinho.
-- ============================================================
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 1;   -- Grêmio x Mirassol
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 2;   -- Cruzeiro x Internacional
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 3;   -- Santos x Botafogo
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 4;   -- Remo x Corinthians
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 5;   -- Bahia x Atlético-MG
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 6;   -- Bragantino x Fluminense
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 7;   -- Vasco x Vitória
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 8;   -- Flamengo x Chapecoense
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 9;   -- Athletico-PR x São Paulo
-- update public.bolao_jogo set gols_m = ?, gols_v = ? where id = 10;  -- Palmeiras x Coritiba
