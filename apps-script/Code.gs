/**
 * 대전도시공사 ESG 대시보드 - 구글 시트 저장용 Apps Script 웹앱
 *
 * 설치 방법 (README.md 참고)
 *  1. 데이터 구글 시트에서 [확장 프로그램] → [Apps Script]를 연다.
 *  2. 이 파일 내용을 Code.gs에 붙여넣고 저장한다.
 *  3. [프로젝트 설정] → [스크립트 속성]에 ADMIN_PASSWORD(관리자 저장 비밀번호)를 추가한다.
 *  4. [배포] → [새 배포] → 유형: 웹 앱 / 실행 사용자: 나 / 액세스 권한: 모든 사용자 → 배포
 *  5. 발급된 웹 앱 URL(https://script.google.com/macros/s/.../exec)을 index.html의 SHEET_API_URL에 넣는다.
 *
 * 조회(GET)는 누구나, 저장(POST)은 ADMIN_PASSWORD가 맞을 때만 가능하다.
 * ADMIN_PASSWORD를 설정하지 않으면 URL을 아는 누구나 저장할 수 있으므로 반드시 설정할 것.
 */

const SHEET_INDICATORS = '지표';
const SHEET_ISSUES = '이슈';
const SHEET_INFO = '정보';

// [데이터 키, 시트 머리글]
const INDICATOR_COLUMNS = [
  ['id', 'ID'], ['seq', '연번'], ['area', '분야'], ['code', '지표번호'], ['name', '지표명'],
  ['detail', '세부내용'], ['unit', '단위'], ['direction', '방향성'], ['agg', '집계'], ['period', '주기'],
  ['target', '연간목표'], ['q1', '1분기'], ['q2', '2분기'], ['q3', '3분기'], ['q4', '4분기'],
  ['status', '상태'], ['dept', '소관부서']
];
const ISSUE_COLUMNS = [
  ['id', 'ID'], ['date', '발생일'], ['area', '영역'], ['content', '이슈·리스크 내용'],
  ['action', '조치 내용'], ['dept', '담당 부서']
];
const NUMBER_KEYS = ['id', 'seq', 'target', 'q1', 'q2', 'q3', 'q4'];

// ---------------------------------------------------------------------------
// 웹앱 진입점
// ---------------------------------------------------------------------------
function doGet() {
  try {
    return json_(Object.assign({ ok: true }, readAll_()));
  } catch (err) {
    return json_({ ok: false, error: 'read_failed', message: String(err) });
  }
}

function doPost(e) {
  let body;
  try {
    body = JSON.parse((e && e.postData && e.postData.contents) || '{}');
  } catch (err) {
    return json_({ ok: false, error: 'bad_request', message: 'JSON 형식이 아닙니다.' });
  }

  const password = PropertiesService.getScriptProperties().getProperty('ADMIN_PASSWORD');
  if (password && body.password !== password) {
    return json_({ ok: false, error: 'unauthorized', message: '관리자 비밀번호가 올바르지 않습니다.' });
  }
  if (body.action === 'verify') {
    return json_({ ok: true, passwordRequired: !!password });
  }
  if (body.action !== 'save') {
    return json_({ ok: false, error: 'bad_request', message: '알 수 없는 요청입니다.' });
  }
  if (!Array.isArray(body.indicators) || !Array.isArray(body.issues)) {
    return json_({ ok: false, error: 'bad_request', message: '지표/이슈 데이터가 없습니다.' });
  }

  const lock = LockService.getScriptLock();
  if (!lock.tryLock(20000)) {
    return json_({ ok: false, error: 'busy', message: '다른 저장 작업이 진행 중입니다. 잠시 후 다시 시도하세요.' });
  }
  try {
    const info = readInfo_();
    // 다른 사람이 먼저 저장했는지 확인 (force=true면 덮어쓰기)
    if (!body.force && body.baseVersion !== undefined && body.baseVersion !== null
        && Number(body.baseVersion) !== info.version) {
      return json_({ ok: false, error: 'conflict', version: info.version, updatedAt: info.updatedAt,
        message: '다른 사용자가 먼저 저장했습니다.' });
    }
    writeTable_(SHEET_INDICATORS, INDICATOR_COLUMNS, body.indicators);
    writeTable_(SHEET_ISSUES, ISSUE_COLUMNS, body.issues);
    const version = info.version + 1;
    const updatedAt = Utilities.formatDate(new Date(), Session.getScriptTimeZone() || 'Asia/Seoul', 'yyyy-MM-dd HH:mm:ss');
    writeInfo_(version, updatedAt);
    SpreadsheetApp.flush();
    return json_({ ok: true, version: version, updatedAt: updatedAt });
  } catch (err) {
    return json_({ ok: false, error: 'write_failed', message: String(err) });
  } finally {
    lock.releaseLock();
  }
}

// ---------------------------------------------------------------------------
// 읽기
// ---------------------------------------------------------------------------
function readAll_() {
  const info = readInfo_();
  return {
    indicators: readTable_(SHEET_INDICATORS, INDICATOR_COLUMNS, 'name'),
    issues: readTable_(SHEET_ISSUES, ISSUE_COLUMNS, 'content'),
    version: info.version,
    updatedAt: info.updatedAt
  };
}

function readTable_(sheetName, columns, requiredKey) {
  const sheet = getSheet_(sheetName);
  const lastRow = sheet.getLastRow();
  const lastCol = sheet.getLastColumn();
  if (lastRow < 2 || lastCol < 1) return [];
  const values = sheet.getRange(1, 1, lastRow, lastCol).getValues();
  const headerIndex = mapHeader_(values[0], columns);
  const tz = Session.getScriptTimeZone() || 'Asia/Seoul';
  const rows = [];
  for (let r = 1; r < values.length; r++) {
    const row = values[r];
    const obj = {};
    columns.forEach(function (col) {
      const idx = headerIndex[col[0]];
      let v = idx === undefined ? '' : row[idx];
      if (v instanceof Date) v = Utilities.formatDate(v, tz, 'yyyy-MM-dd');
      if (NUMBER_KEYS.indexOf(col[0]) >= 0) {
        obj[col[0]] = (v === '' || v === null || isNaN(Number(v))) ? null : Number(v);
      } else {
        obj[col[0]] = v === null ? '' : String(v).trim();
      }
    });
    if (!obj[requiredKey] && obj.id === null) continue; // 빈 행 건너뜀
    rows.push(obj);
  }
  return rows;
}

// 머리글 이름으로 열 위치를 찾는다 (시트에서 열 순서를 바꿔도 동작)
function mapHeader_(headerRow, columns) {
  const index = {};
  columns.forEach(function (col, i) {
    const pos = headerRow.map(String).map(function (s) { return s.trim(); }).indexOf(col[1]);
    index[col[0]] = pos >= 0 ? pos : (headerRow.length === 0 ? i : undefined);
  });
  return index;
}

// ---------------------------------------------------------------------------
// 쓰기
// ---------------------------------------------------------------------------
function writeTable_(sheetName, columns, items) {
  const sheet = getSheet_(sheetName);
  const header = columns.map(function (c) { return c[1]; });
  const out = items.map(function (item) {
    return columns.map(function (col) {
      const v = item[col[0]];
      if (NUMBER_KEYS.indexOf(col[0]) >= 0) {
        return (v === null || v === undefined || v === '' || isNaN(Number(v))) ? '' : Number(v);
      }
      return v === null || v === undefined ? '' : String(v);
    });
  });

  // 기존 데이터 영역 비우기 (서식/드롭다운은 유지)
  const lastRow = sheet.getLastRow();
  if (lastRow > 1) {
    sheet.getRange(2, 1, lastRow - 1, Math.max(sheet.getLastColumn(), header.length)).clearContent();
  }
  sheet.getRange(1, 1, 1, header.length).setValues([header]);
  if (out.length === 0) return;

  if (sheet.getMaxRows() < out.length + 1) {
    sheet.insertRowsAfter(sheet.getMaxRows(), out.length + 1 - sheet.getMaxRows());
  }
  // 문자열 열은 '일반 텍스트' 서식으로 지정해 날짜/숫자로 바뀌지 않게 함
  columns.forEach(function (col, i) {
    if (NUMBER_KEYS.indexOf(col[0]) < 0) {
      sheet.getRange(2, i + 1, out.length, 1).setNumberFormat('@');
    }
  });
  sheet.getRange(2, 1, out.length, header.length).setValues(out);
}

function readInfo_() {
  const sheet = getSheet_(SHEET_INFO);
  const values = sheet.getRange(1, 1, Math.max(sheet.getLastRow(), 3), 2).getValues();
  let version = 0, updatedAt = '';
  values.forEach(function (row) {
    if (String(row[0]).trim() === '데이터 버전') version = parseInt(row[1], 10) || 0;
    if (String(row[0]).trim() === '마지막 저장') updatedAt = String(row[1]);
  });
  return { version: version, updatedAt: updatedAt };
}

function writeInfo_(version, updatedAt) {
  const sheet = getSheet_(SHEET_INFO);
  sheet.getRange(1, 1, 3, 2).setNumberFormat('@').setValues([
    ['항목', '값'],
    ['데이터 버전', String(version)],
    ['마지막 저장', updatedAt]
  ]);
}

// ---------------------------------------------------------------------------
// 공통
// ---------------------------------------------------------------------------
function getSheet_(name) {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  return ss.getSheetByName(name) || ss.insertSheet(name);
}

function json_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}
