-- 온기 데이터 구조 v1. Supabase SQL Editor에 통째로 붙여넣어 한 번 실행합니다.
-- 새 프로젝트는 SQL로 만든 테이블에 API 권한을 자동으로 주지 않아, 맨 아래 GRANT가 꼭 필요합니다.

create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  nickname text not null check (char_length(nickname) between 1 and 20),
  is_admin boolean not null default false,
  banned boolean not null default false,
  created_at timestamptz not null default now()
);

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, nickname)
  values (new.id, left(coalesce(nullif(new.raw_user_meta_data->>'nickname',''), nullif(new.raw_user_meta_data->>'name',''), nullif(new.raw_user_meta_data->>'full_name',''), split_part(new.email,'@',1), '온기친구'), 20));
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false)
$$;

create table if not exists public.deeds (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles on delete cascade default auth.uid(),
  caption text not null check (char_length(caption) between 1 and 500),
  media_path text not null,
  media_type text not null check (media_type in ('image','video')),
  from_deed bigint references public.deeds on delete set null,
  ai_confirmed boolean not null check (ai_confirmed),   -- "직접 찍고 쓴 것, AI로 만들지 않았다" 동의
  hidden boolean not null default false,
  hidden_reason text,
  created_at timestamptz not null default now()
);
create index if not exists deeds_created_idx on public.deeds (created_at desc);
create index if not exists deeds_user_idx on public.deeds (user_id);

create table if not exists public.hearts (
  deed_id bigint not null references public.deeds on delete cascade,
  user_id uuid not null references public.profiles on delete cascade default auth.uid(),
  created_at timestamptz not null default now(),
  primary key (deed_id, user_id)
);

create table if not exists public.reports (
  id bigint generated always as identity primary key,
  deed_id bigint not null references public.deeds on delete cascade,
  reporter uuid not null references public.profiles on delete cascade default auth.uid(),
  reason text not null check (char_length(reason) between 1 and 300),
  created_at timestamptz not null default now(),
  unique (deed_id, reporter)
);

-- 하루 5번까지만 올릴 수 있음 (관리자 제외)
create or replace function public.limit_deeds() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and (select count(*) from public.deeds where user_id = new.user_id and created_at > now() - interval '1 day') >= 5 then
    raise exception '하루에 5번까지만 올릴 수 있어요. 내일 또 만나요!';
  end if;
  return new;
end $$;
drop trigger if exists deeds_limit on public.deeds;
create trigger deeds_limit before insert on public.deeds for each row execute function public.limit_deeds();

-- 서로 다른 3명이 신고하면 자동으로 숨김 (관리자가 확인해 복구 또는 삭제)
create or replace function public.auto_hide() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.reports where deed_id = new.deed_id) >= 3 then
    update public.deeds set hidden = true, hidden_reason = '신고 3건 이상' where id = new.deed_id;
  end if;
  return new;
end $$;
drop trigger if exists reports_autohide on public.reports;
create trigger reports_autohide after insert on public.reports for each row execute function public.auto_hide();

-- 피드용 보기: 작성자 별명, 하트 수, 이어진 선행 수
create or replace view public.deed_feed with (security_invoker = true) as
select d.id, d.user_id, d.caption, d.media_path, d.media_type, d.from_deed, d.hidden, d.created_at,
  p.nickname,
  (select count(*) from public.hearts h where h.deed_id = d.id) as hearts,
  (select count(*) from public.deeds c where c.from_deed = d.id and not c.hidden) as chain_count
from public.deeds d join public.profiles p on p.id = d.user_id;

alter table public.profiles enable row level security;
alter table public.deeds enable row level security;
alter table public.hearts enable row level security;
alter table public.reports enable row level security;

drop policy if exists "profiles read" on public.profiles;
drop policy if exists "profiles update own" on public.profiles;
drop policy if exists "profiles admin update" on public.profiles;
create policy "profiles read" on public.profiles for select using (true);
create policy "profiles update own" on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);
create policy "profiles admin update" on public.profiles for update using (public.is_admin());

drop policy if exists "deeds read" on public.deeds;
drop policy if exists "deeds insert" on public.deeds;
drop policy if exists "deeds delete" on public.deeds;
drop policy if exists "deeds admin update" on public.deeds;
create policy "deeds read" on public.deeds for select using (not hidden or auth.uid() = user_id or public.is_admin());
create policy "deeds insert" on public.deeds for insert with check (
  auth.uid() = user_id and not hidden and ai_confirmed
  and not exists (select 1 from public.profiles where id = auth.uid() and banned)
  and media_path like auth.uid()::text || '/%');
create policy "deeds delete" on public.deeds for delete using (auth.uid() = user_id or public.is_admin());
create policy "deeds admin update" on public.deeds for update using (public.is_admin());

drop policy if exists "hearts read" on public.hearts;
drop policy if exists "hearts insert" on public.hearts;
drop policy if exists "hearts delete" on public.hearts;
create policy "hearts read" on public.hearts for select using (true);
create policy "hearts insert" on public.hearts for insert with check (auth.uid() = user_id);
create policy "hearts delete" on public.hearts for delete using (auth.uid() = user_id);

drop policy if exists "reports insert" on public.reports;
drop policy if exists "reports admin read" on public.reports;
drop policy if exists "reports admin delete" on public.reports;
create policy "reports insert" on public.reports for insert with check (auth.uid() = reporter);
create policy "reports admin read" on public.reports for select using (public.is_admin());
create policy "reports admin delete" on public.reports for delete using (public.is_admin());

-- 사진/영상 저장소: 누구나 보기, 로그인한 사람은 자기 폴더에만 올리기. 파일당 50MB.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('deeds', 'deeds', true, 52428800, array['image/jpeg','image/png','image/webp','video/mp4','video/webm','video/quicktime'])
on conflict (id) do update set file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "deeds files insert" on storage.objects;
drop policy if exists "deeds files delete" on storage.objects;
create policy "deeds files insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'deeds' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "deeds files delete" on storage.objects for delete to authenticated
  using (bucket_id = 'deeds' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- API 권한
grant usage on schema public to anon, authenticated;
grant select on public.profiles, public.deeds, public.hearts, public.deed_feed to anon, authenticated;
grant update (nickname) on public.profiles to authenticated;
grant update (banned) on public.profiles to authenticated;   -- RLS가 관리자만 허용
grant insert, delete on public.hearts to authenticated;
grant insert, delete on public.deeds to authenticated;
grant update (hidden, hidden_reason) on public.deeds to authenticated;  -- RLS가 관리자만 허용
grant insert, select, delete on public.reports to authenticated;
