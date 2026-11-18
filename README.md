# 대전도시공사 ESG 경영 통합 대시보드

정적 웹페이지(GitHub Pages)로 운영하는 ESG 실적 대시보드입니다.

```
index.html          대시보드 화면 (전직원 현황판 / 관리자 입력)
data/esg-data.xml   ESG 지표 및 이슈·리스크 데이터 (화면은 이 파일을 읽어서 표시)
```

## 1. GitHub Pages로 공개하기

1. 저장소 **Settings → Pages** 로 이동
2. **Source: Deploy from a branch**, 브랜치 `main` / 폴더 `/ (root)` 선택 후 저장
3. 1~2분 뒤 `https://<계정>.github.io/ESG-DASH-BOARD/` 주소로 접속

> `index.html`을 PC에서 더블클릭(file://)으로 열면 브라우저 보안 정책 때문에 XML을 자동으로 읽지 못합니다.
> 이 경우 화면 상단의 **XML 파일 선택** 버튼으로 `data/esg-data.xml`을 직접 선택하세요.

## 2. 관리자 입력 사용법

- **지표 추가**: `+ 지표 추가` 버튼 → 분야·지표번호·지표명·세부내용·단위·소관부서·방향성·목표 등 입력
- **지표 편집/삭제**: 각 행 오른쪽 `관리` 열의 연필(상세 편집) / 휴지통(삭제) 버튼
- **실적 입력**: 표에서 바로 목표·1~4분기 수치를 수정하면 현재상태가 자동 계산됩니다
- **변경사항 반영**: 수정 내용을 `data/esg-data.xml`에 저장합니다 (아래 두 가지 방식)
- **변경 취소**: 저장하지 않은 수정 내용을 버리고 XML을 다시 불러옵니다

### 저장 방식 A — GitHub에 바로 저장 (권장)

1. GitHub → Settings → Developer settings → **Fine-grained personal access tokens** → Generate new token
   - Repository access: **Only select repositories → ESG-DASH-BOARD**
   - Permissions → Repository permissions → **Contents: Read and write**
2. 대시보드 관리자 입력 화면의 **저장 설정**에 토큰을 입력 (브랜치는 비워두면 기본 브랜치)
3. 이후 **변경사항 반영**을 누르면 저장소의 `data/esg-data.xml`이 자동으로 커밋됩니다.
   GitHub Pages에 반영되기까지 1~2분 걸립니다.

토큰은 입력한 브라우저(localStorage)에만 저장되고 api.github.com 외에는 전송되지 않습니다.
공용 PC에서는 사용 후 **토큰 삭제**를 눌러 주세요.

### 저장 방식 B — XML 파일 다운로드 후 업로드

토큰이 없으면 **변경사항 반영** 시 수정된 `esg-data.xml`이 다운로드됩니다.
GitHub 저장소의 `data` 폴더에서 **Add file → Upload files**로 같은 이름의 파일을 덮어쓰면 반영됩니다.

## 3. XML 형식

```xml
<esgDashboard version="2.0">
  <indicators>
    <indicator id="1">
      <seq>1</seq>            <!-- 연번 (자동 재정렬) -->
      <area>E</area>          <!-- E / S / G -->
      <code>E-2</code>
      <name>온실가스 배출량</name>
      <detail>직접·간접 배출량(Scope 1,2)</detail>
      <unit>tCO2eq</unit>
      <direction>하향 지향</direction>   <!-- 상향 지향 / 하향 지향 / 차감 / 기록전용 -->
      <agg>합계</agg>                     <!-- 합계 / 평균 -->
      <period>분기</period>
      <target/>                           <!-- 빈 값 = 미설정 -->
      <q1/><q2/><q3/><q4>542</q4>
      <status>🔵 기록됨</status>
      <dept>계약관리팀</dept>
    </indicator>
  </indicators>
  <issues>
    <issue id="1">
      <date>2026-09-15</date><area>S</area><content>…</content><action>…</action><dept>안전관리실</dept>
    </issue>
  </issues>
</esgDashboard>
```
