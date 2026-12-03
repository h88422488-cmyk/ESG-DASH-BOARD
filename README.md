# 대전도시공사 ESG 경영 통합 대시보드

정적 웹페이지(GitHub Pages)로 운영하고, 데이터는 **Supabase 데이터베이스**에 저장하는 ESG 실적 대시보드입니다.

```
index.html            대시보드 화면 (전직원 현황판 / 관리자 입력)
supabase/schema.sql   Supabase 테이블·함수 구성 (이미 적용됨, 새 프로젝트를 만들 때만 사용)
data/esg-data.xml     백업 데이터 (데이터베이스에 연결하지 못할 때만 표시)
```

## 동작 방식

```
전직원 브라우저 ──조회──────────────────────▶ Supabase  esg_get_all()  ─▶ esg_indicators / esg_issues / esg_meta
관리자 브라우저 ──저장 (비밀번호 없음)──────▶ Supabase  esg_save()     ─▶ 〃  (+ 저장 이력 private.esg_history)
```

- 직원들은 사이트 주소만 열면 데이터베이스의 최신 데이터를 봅니다 (로그인·토큰·별도 설정 없음).
- **변경사항 반영**을 누르면 비밀번호 없이 바로 저장됩니다. 다른 설정은 필요 없습니다.
- 두 사람이 동시에 수정하면, 늦게 저장한 사람에게 "다른 사용자가 먼저 저장함" 안내가 나옵니다 (덮어쓰기 또는 최신 데이터 불러오기 선택).
- 저장할 때마다 저장 직전 데이터가 `private.esg_history`에 보관되어, 실수로 지웠을 때 복구할 수 있습니다.

## 1. Supabase 구성 (완료됨)

| 항목 | 값 |
|---|---|
| 프로젝트 URL | `https://qoucjqmdlltizpqrywpj.supabase.co` |
| 공개 키 (publishable) | `index.html`의 `SUPABASE_KEY` — 조회 전용이라 공개되어도 안전합니다 |

| 테이블 | 내용 |
|---|---|
| `esg_indicators` | ID, 연번, 분야(E/S/G), 지표번호, 지표명, 세부내용, 단위, 방향성, 집계, 주기, 연간목표, 1~4분기, 상태, 소관부서 |
| `esg_issues` | ID, 발생일, 영역, 이슈·리스크 내용, 조치 내용, 담당 부서 |
| `esg_meta` | 데이터 버전, 마지막 저장 시각 (자동 기록) |
| `private.esg_history` | 저장 직전 데이터 사본 (복구용, API로 노출되지 않음) |

보안 / 주의
- **사이트 주소를 아는 누구나 저장할 수 있습니다** (비밀번호 없음). 사이트 주소를 외부에 공유하지 마세요.
- 테이블을 직접 수정할 수는 없고, 저장은 `esg_save` 함수로만 됩니다. 지표가 0개인 데이터는 저장을 거절해 전체 삭제를 막습니다.
- 누가 데이터를 망가뜨려도 저장 이력(`private.esg_history`)에서 복구할 수 있습니다 (아래 4번).

## 2. GitHub Pages로 공개하기

1. 저장소 **Settings → Pages**
2. **Source: Deploy from a branch**, 브랜치와 폴더 `/ (root)` 선택 후 저장
3. 1~2분 뒤 `https://<계정>.github.io/ESG-DASH-BOARD/` 로 접속

## 3. 관리자 입력 사용법

- **지표 추가**: `+ 지표 추가` → 분야·지표번호·지표명·세부내용·단위·소관부서·방향성·목표 등 입력
- **지표 편집/삭제**: 각 행 오른쪽 `관리` 열의 연필(상세 편집) / 휴지통(삭제)
- **실적 입력**: 표에서 목표·1~4분기 수치를 바로 수정하면 현재상태가 자동 계산됩니다
- **변경사항 반영**: 데이터베이스에 저장 (비밀번호 없이 바로 저장)
- **변경 취소**: 저장하지 않은 수정 내용을 버리고 데이터베이스의 최신 데이터를 다시 불러옵니다
- **XML 백업 / XML 불러오기**: 현재 데이터를 파일로 내려받거나, 백업 파일을 화면으로 불러옵니다

Supabase 대시보드의 **Table Editor**에서 데이터를 직접 볼 수도 있습니다 (수정은 사이트의 관리자 입력 사용을 권장).

## 4. 저장 이력에서 복구하기

Supabase 대시보드 → **SQL Editor**에서 실행합니다.

1. 이력 확인 (저장할 때마다 저장 **직전** 데이터가 한 줄씩 쌓입니다)

   ```sql
   select id, version, saved_at, jsonb_array_length(indicators) as 지표수 from private.esg_history order by id desc;
   ```

2. 되돌릴 시점의 `id`를 골라 아래 `123`을 바꿔 실행 (현재 데이터도 이력에 남으므로 다시 되돌릴 수 있습니다)

   ```sql
   select public.esg_save(null, true,
     (select indicators from private.esg_history where id = 123),
     (select coalesce(jsonb_agg(x - 'issue_date' || jsonb_build_object('date', coalesce(x->>'issue_date', ''))), '[]'::jsonb)
        from private.esg_history h, jsonb_array_elements(h.issues) x where h.id = 123));
   ```

## 5. 문제 해결

| 증상 | 확인할 것 |
|---|---|
| "데이터베이스에서 데이터를 불러오지 못했습니다" | Supabase 프로젝트가 일시 정지(무료 요금제는 7일 미사용 시 정지)되지 않았는지 대시보드에서 확인 → **Restore** |
| 저장 시 "다른 사용자가 먼저 저장함" | 다른 관리자가 먼저 저장한 것. 최신 데이터를 불러오거나 내 내용으로 덮어쓰기 선택 |
