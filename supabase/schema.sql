-- Симулятор психолога: облачные сохранения.
-- Выполните целиком в Supabase: SQL Editor → New query → Run. Повторный запуск безопасен.

create table if not exists public.saves (
  user_id      uuid        not null references auth.users (id) on delete cascade,
  slot         smallint    not null default 0 check (slot between 0 and 9), -- 0 = автосохранение; 1–9 на будущее
  data         jsonb       not null check (pg_column_size(data) < 262144),  -- состояние игры, до 256 КБ
  game_version integer     not null default 1,                              -- версия формата сохранения
  updated_at   timestamptz not null default now(),
  primary key (user_id, slot)
);

alter table public.saves enable row level security;

-- Каждый игрок видит и меняет только свои сохранения.
drop policy if exists "saves: read own"   on public.saves;
drop policy if exists "saves: insert own" on public.saves;
drop policy if exists "saves: update own" on public.saves;
drop policy if exists "saves: delete own" on public.saves;

create policy "saves: read own"   on public.saves for select to authenticated using ((select auth.uid()) = user_id);
create policy "saves: insert own" on public.saves for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "saves: update own" on public.saves for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "saves: delete own" on public.saves for delete to authenticated using ((select auth.uid()) = user_id);

revoke all on public.saves from anon;
grant select, insert, update, delete on public.saves to authenticated;

-- На будущее (подписка): права доступа держать в отдельной таблице, например
-- public.entitlements(user_id, plan, valid_until), которую пишет только сервер
-- (вебхук платёжки с secret-ключом), а игрокам разрешено только читать свою строку.
