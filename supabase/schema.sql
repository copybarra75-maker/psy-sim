-- Симулятор жизни психолога: облачные сохранения.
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

-- ---------- Профили: согласия на обработку данных и на рассылку ----------
-- Почту и все даты заполняет сервер (триггер ниже), клиент присылает только
-- версию принятой политики и галочку рассылки, поэтому даты подделать нельзя.

create table if not exists public.profiles (
  user_id              uuid        primary key references auth.users (id) on delete cascade,
  email                text,
  privacy_version      text        not null,          -- какая редакция политики принята
  privacy_accepted_at  timestamptz,
  marketing_consent    boolean     not null default false,
  marketing_consent_at timestamptz,                   -- когда дал согласие на рассылку
  marketing_revoked_at timestamptz,                   -- когда отписался
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);

create or replace function public.profiles_stamp() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.email := (select u.email from auth.users u where u.id = new.user_id);
  new.updated_at := now();
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.privacy_accepted_at := now();
    new.marketing_consent_at := case when new.marketing_consent then now() end;
    new.marketing_revoked_at := null;
  else
    new.user_id := old.user_id;
    new.created_at := old.created_at;
    new.privacy_accepted_at := case when new.privacy_version is distinct from old.privacy_version then now() else old.privacy_accepted_at end;
    if new.marketing_consent and not old.marketing_consent then
      new.marketing_consent_at := now(); new.marketing_revoked_at := null;
    elsif not new.marketing_consent and old.marketing_consent then
      new.marketing_consent_at := old.marketing_consent_at; new.marketing_revoked_at := now();
    else
      new.marketing_consent_at := old.marketing_consent_at; new.marketing_revoked_at := old.marketing_revoked_at;
    end if;
  end if;
  return new;
end $$;

drop trigger if exists profiles_stamp on public.profiles;
create trigger profiles_stamp before insert or update on public.profiles
  for each row execute function public.profiles_stamp();

alter table public.profiles enable row level security;

drop policy if exists "profiles: read own"   on public.profiles;
drop policy if exists "profiles: insert own" on public.profiles;
drop policy if exists "profiles: update own" on public.profiles;

create policy "profiles: read own"   on public.profiles for select to authenticated using ((select auth.uid()) = user_id);
create policy "profiles: insert own" on public.profiles for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "profiles: update own" on public.profiles for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

revoke all on public.profiles from anon;
grant select, insert, update on public.profiles to authenticated;
revoke execute on function public.profiles_stamp() from public, anon, authenticated;

-- Список для рассылки (выполнять в SQL Editor):
--   select email, marketing_consent_at from public.profiles where marketing_consent order by marketing_consent_at;

-- На будущее (подписка): права доступа держать в отдельной таблице, например
-- public.entitlements(user_id, plan, valid_until), которую пишет только сервер
-- (вебхук платёжки с secret-ключом), а игрокам разрешено только читать свою строку.

-- ---------- Анонимная статистика партий ----------
-- Без имени, почты и user_id: только ход партии. Игра может лишь добавлять строки,
-- читать их может только владелец проекта (в Table Editor или SQL Editor).
create table if not exists public.game_stats (
  id         uuid        primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  kind       text        not null check (kind in ('start', 'month', 'end')),
  game       text        not null check (length(game) <= 40),  -- случайный номер партии
  month      smallint    check (month between 0 and 100),
  ending     text        check (length(ending) <= 20),
  dir        text        check (length(dir) <= 12),
  fmt        text        check (length(fmt) <= 12),
  age        text        check (length(age) <= 12),
  sex        text        check (length(sex) <= 4),
  price      smallint    check (price between 0 and 9),
  money      bigint,
  stories    smallint    check (stories between 0 and 50),
  ver        text        check (length(ver) <= 20)
);

alter table public.game_stats enable row level security;
drop policy if exists "game_stats: insert" on public.game_stats;
create policy "game_stats: insert" on public.game_stats for insert to anon, authenticated with check (true);
revoke all on public.game_stats from anon, authenticated;
grant insert on public.game_stats to anon, authenticated;
