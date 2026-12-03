-- =============================================================================
-- 대전도시공사 ESG 대시보드 - Supabase 데이터베이스 구성
-- (이미 Supabase 프로젝트에 적용되어 있음. 새 프로젝트를 만들 때만 SQL Editor에서 실행)
--
-- 새 프로젝트에 적용한 뒤 관리자 비밀번호를 한 번 등록해야 저장이 됩니다:
--   insert into private.esg_admin (id, password_hash)
--   values (1, extensions.crypt('원하는비밀번호', extensions.gen_salt('bf')));
-- =============================================================================

-- ESG 대시보드 테이블
create table public.esg_indicators (
  id         integer primary key,
  seq        integer not null default 0,
  area       text not null check (area in ('E','S','G')),
  code       text not null default '',
  name       text not null,
  detail     text not null default '',
  unit       text not null default '',
  direction  text not null default '상향 지향',
  agg        text not null default '합계',
  period     text not null default '분기',
  target     double precision,
  q1         double precision,
  q2         double precision,
  q3         double precision,
  q4         double precision,
  status     text not null default '⚪ 미입력',
  dept       text not null default ''
);
comment on table public.esg_indicators is 'ESG 지표별 목표와 분기 실적';

create table public.esg_issues (
  id         integer primary key,
  issue_date date,
  area       text not null default 'E' check (area in ('E','S','G')),
  content    text not null default '',
  action     text not null default '',
  dept       text not null default ''
);
comment on table public.esg_issues is 'ESG 이슈·리스크 관리 현황';

create table public.esg_meta (
  id         integer primary key default 1 check (id = 1),
  version    integer not null default 0,
  updated_at timestamptz not null default now()
);
comment on table public.esg_meta is '데이터 버전(동시 저장 충돌 확인용)과 마지막 저장 시각';
insert into public.esg_meta (id, version) values (1, 0);

-- 읽기: 누구나 / 쓰기: esg_save 함수로만
alter table public.esg_indicators enable row level security;
alter table public.esg_issues     enable row level security;
alter table public.esg_meta       enable row level security;
create policy "누구나 조회" on public.esg_indicators for select to anon, authenticated using (true);
create policy "누구나 조회" on public.esg_issues     for select to anon, authenticated using (true);
create policy "누구나 조회" on public.esg_meta       for select to anon, authenticated using (true);
revoke insert, update, delete, truncate on public.esg_indicators, public.esg_issues, public.esg_meta from anon, authenticated;

-- API로 노출되지 않는 비공개 스키마: 관리자 비밀번호 해시, 저장 이력
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table private.esg_admin (
  id            integer primary key default 1 check (id = 1),
  password_hash text not null,
  updated_at    timestamptz not null default now()
);

create table private.esg_history (
  id          bigint generated always as identity primary key,
  version     integer not null,
  indicators  jsonb not null,
  issues      jsonb not null,
  saved_at    timestamptz not null default now()
);
comment on table private.esg_history is '저장 직전의 데이터 사본 (복구용)';

-- 전체 데이터 조회
create or replace function public.esg_get_all()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'ok', true,
    'indicators', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', i.id, 'seq', i.seq, 'area', i.area, 'code', i.code, 'name', i.name, 'detail', i.detail,
        'unit', i.unit, 'direction', i.direction, 'agg', i.agg, 'period', i.period, 'target', i.target,
        'q1', i.q1, 'q2', i.q2, 'q3', i.q3, 'q4', i.q4, 'status', i.status, 'dept', i.dept
      ) order by i.seq, i.id)
      from public.esg_indicators i), '[]'::jsonb),
    'issues', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'date', coalesce(to_char(s.issue_date, 'YYYY-MM-DD'), ''), 'area', s.area,
        'content', s.content, 'action', s.action, 'dept', s.dept
      ) order by s.id)
      from public.esg_issues s), '[]'::jsonb),
    'version', (select m.version from public.esg_meta m where m.id = 1),
    'updatedAt', (select to_char(m.updated_at at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI:SS') from public.esg_meta m where m.id = 1)
  );
$$;

-- 비밀번호 확인 (내부용)
create or replace function private.esg_check_password(p_password text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from private.esg_admin a
    where a.id = 1 and a.password_hash = extensions.crypt(coalesce(p_password, ''), a.password_hash)
  );
$$;
revoke all on function private.esg_check_password(text) from public, anon, authenticated;

-- 전체 저장 (관리자 비밀번호 필요)
create or replace function public.esg_save(
  p_password     text,
  p_base_version integer,
  p_force        boolean,
  p_indicators   jsonb,
  p_issues       jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_meta public.esg_meta%rowtype;
  v_now  timestamptz := now();
begin
  if not private.esg_check_password(p_password) then
    perform pg_sleep(1);  -- 무차별 대입 지연
    return jsonb_build_object('ok', false, 'error', 'unauthorized', 'message', '관리자 비밀번호가 올바르지 않습니다.');
  end if;

  if jsonb_typeof(p_indicators) is distinct from 'array' or jsonb_typeof(p_issues) is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'bad_request', 'message', '지표/이슈 데이터 형식이 올바르지 않습니다.');
  end if;

  select * into v_meta from public.esg_meta where id = 1 for update;

  if not coalesce(p_force, false) and p_base_version is not null and p_base_version <> v_meta.version then
    return jsonb_build_object('ok', false, 'error', 'conflict', 'version', v_meta.version,
      'updatedAt', to_char(v_meta.updated_at at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI:SS'),
      'message', '다른 사용자가 먼저 저장했습니다.');
  end if;

  begin
    -- 저장 직전 데이터 보관 (저장이 실패하면 함께 취소됨)
    insert into private.esg_history (version, indicators, issues)
    values (
      v_meta.version,
      coalesce((select jsonb_agg(to_jsonb(i) order by i.seq) from public.esg_indicators i), '[]'::jsonb),
      coalesce((select jsonb_agg(to_jsonb(s) order by s.id) from public.esg_issues s), '[]'::jsonb)
    );

    delete from public.esg_indicators where true;
    insert into public.esg_indicators (id, seq, area, code, name, detail, unit, direction, agg, period,
                                       target, q1, q2, q3, q4, status, dept)
    select x.id, coalesce(x.seq, 0), x.area, coalesce(x.code, ''), x.name, coalesce(x.detail, ''),
           coalesce(x.unit, ''), coalesce(x.direction, '상향 지향'), coalesce(x.agg, '합계'),
           coalesce(x.period, '분기'), x.target, x.q1, x.q2, x.q3, x.q4,
           coalesce(nullif(x.status, ''), '⚪ 미입력'), coalesce(x.dept, '')
    from jsonb_to_recordset(p_indicators) as x(
      id integer, seq integer, area text, code text, name text, detail text, unit text, direction text,
      agg text, period text, target double precision, q1 double precision, q2 double precision,
      q3 double precision, q4 double precision, status text, dept text);

    delete from public.esg_issues where true;
    insert into public.esg_issues (id, issue_date, area, content, action, dept)
    select x.id, nullif(x.date, '')::date, coalesce(nullif(x.area, ''), 'E'), coalesce(x.content, ''),
           coalesce(x.action, ''), coalesce(x.dept, '')
    from jsonb_to_recordset(p_issues) as x(id integer, date text, area text, content text, action text, dept text);

    update public.esg_meta set version = v_meta.version + 1, updated_at = v_now where id = 1;
  exception when others then
    return jsonb_build_object('ok', false, 'error', 'write_failed', 'message', '저장 실패: ' || sqlerrm);
  end;

  return jsonb_build_object('ok', true, 'version', v_meta.version + 1,
    'updatedAt', to_char(v_now at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI:SS'));
end;
$$;

-- 관리자 비밀번호 변경 (현재 비밀번호 필요)
create or replace function public.esg_change_password(p_old text, p_new text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.esg_check_password(p_old) then
    perform pg_sleep(1);
    return jsonb_build_object('ok', false, 'error', 'unauthorized', 'message', '현재 비밀번호가 올바르지 않습니다.');
  end if;
  if length(coalesce(p_new, '')) < 6 then
    return jsonb_build_object('ok', false, 'error', 'bad_request', 'message', '새 비밀번호는 6자 이상이어야 합니다.');
  end if;
  update private.esg_admin
     set password_hash = extensions.crypt(p_new, extensions.gen_salt('bf')), updated_at = now()
   where id = 1;
  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.esg_get_all() from public;
revoke all on function public.esg_save(text, integer, boolean, jsonb, jsonb) from public;
revoke all on function public.esg_change_password(text, text) from public;
grant execute on function public.esg_get_all() to anon, authenticated;
grant execute on function public.esg_save(text, integer, boolean, jsonb, jsonb) to anon, authenticated;
grant execute on function public.esg_change_password(text, text) to anon, authenticated;
