// 베트남어 화면 번역 공통 모듈
//  - 사전: DB(DOI_I18N 문장 / DOI_I18N_DICT 단어)를 API로 받아 localStorage에 1시간 캐시
//  - trans(): 알림·확인창·그리드 문구처럼 코드에서 넘기는 문자열 번역
//  - translateTree(): 화면 DOM 글자 번역 (전역 mixin, 팝업 감시에서 같이 사용)
//  - observeOverlays(): 화면 영역 밖(body 직속)에 그려지는 팝업·알림창 감시 번역
//  - installGridI18n(): RealGrid 머리글·묶음제목·합계행·빈 화면 안내문·엑셀 진행문구 + 조회 결과 글자 값(표시만) 번역
import { GridView, TreeView } from 'realgrid';

let koToVi = {};      // 1차: 전체 문장 매칭
let koToViDict = {};  // 2차: 단어 사전 (긴 단어 우선)
let dictKeys = [];

const HANGUL = /[가-힣]/;

export function isVi() {
  return (localStorage.getItem('locale') || 'ko') === 'vi';
}

// 한 줄 번역: 문장 일치 우선, 없으면 단어 단위 치환
export function translateText(text) {
  if (!text || typeof text !== 'string') return text;
  const trimmed = text.trim();
  if (!trimmed) return text;
  if (koToVi[trimmed]) return koToVi[trimmed];
  if (!HANGUL.test(trimmed)) return text;
  let result = trimmed;
  for (const ko of dictKeys) {
    if (result.includes(ko)) {
      result = result.split(ko).join(koToViDict[ko]);
    }
  }
  return result;
}

// 코드에서 넘기는 문구 번역 (여러 줄·<br> 포함 문구는 줄 단위로 번역)
export function trans(text) {
  if (!isVi() || typeof text !== 'string') return text;
  const whole = text.trim();
  if (koToVi[whole]) return koToVi[whole];
  if (!HANGUL.test(text)) return text;
  const parts = text.split(/(\r?\n|<br\s*\/?>)/i);
  if (parts.length === 1) return translateText(text);
  return parts.map((p, i) => (i % 2 === 1 ? p : translateText(p))).join('');
}

export async function loadTranslations() {
  if (!isVi()) return;

  const cached1 = localStorage.getItem('i18n_full');
  const cached2 = localStorage.getItem('i18n_dict');
  const cachedTime = localStorage.getItem('i18n_cache_time');
  const CACHE_TTL = 1000 * 60 * 60; // 1시간

  if (cached1 && cached2 && cachedTime && (Date.now() - parseInt(cachedTime)) < CACHE_TTL) {
    try {
      koToVi = JSON.parse(cached1);
      koToViDict = JSON.parse(cached2);
      dictKeys = Object.keys(koToViDict);
      console.log(`[i18n] 캐시 로드: 1차=${Object.keys(koToVi).length}건, 2차=${dictKeys.length}건`);
      return;
    } catch (e) {
      localStorage.removeItem('i18n_full');
      localStorage.removeItem('i18n_dict');
    }
  }

  try {
    const baseURL = process.env.VUE_APP_API_URL || '';
    const [res1, res2] = await Promise.all([
      fetch(`${baseURL}/api/public/i18n?lang=vi`),
      fetch(`${baseURL}/api/public/i18n/dict?lang=vi`)
    ]);
    if (res1.ok) {
      const data = await res1.json();
      koToVi = data.translations || {};
    }
    if (res2.ok) {
      const data = await res2.json();
      koToViDict = data.dict || {};
      dictKeys = Object.keys(koToViDict); // 서버에서 긴 단어 우선 정렬
    }
    localStorage.setItem('i18n_full', JSON.stringify(koToVi));
    localStorage.setItem('i18n_dict', JSON.stringify(koToViDict));
    localStorage.setItem('i18n_cache_time', Date.now().toString());
    console.log(`[i18n] API 로드: 1차=${Object.keys(koToVi).length}건, 2차=${dictKeys.length}건`);
  } catch (e) {
    console.warn('[i18n] API 연결 실패:', e.message);
  }
}

// ── DOM 번역 ─────────────────────────────────────────────
const GRID_SEL = '.realgrid, .rg-root, [id^="realgrid"]';
const SKIP_TAGS = { SCRIPT: 1, STYLE: 1, TEXTAREA: 1 };

function isGridEl(el) {
  return !!(el.classList && (el.classList.contains('realgrid') || el.classList.contains('rg-root')))
    || !!(el.id && el.id.startsWith('realgrid'));
}

// 한글이 있거나, 영문이라도 문장 사전에 그대로 있는 문구(예: Log In, Password)만 번역
function needsTrans(text) {
  if (!text) return false;
  return HANGUL.test(text) || Object.prototype.hasOwnProperty.call(koToVi, text.trim());
}

function translateTextNode(node) {
  const text = node.nodeValue;
  if (!needsTrans(text)) return;
  const t = translateText(text.trim());
  if (t !== text.trim()) node.nodeValue = t;
}

function translateAttrs(el) {
  for (const attr of ['placeholder', 'title']) {
    const v = el.getAttribute(attr);
    if (needsTrans(v)) {
      const t = translateText(v.trim());
      if (t !== v.trim()) el.setAttribute(attr, t);
    }
  }
}

// 그리드(데이터 셀) 안쪽은 건드리지 않는다 — 그리드 문구는 installGridI18n에서 처리
export function translateTree(root) {
  if (!root || !dictKeys.length && !Object.keys(koToVi).length) return;
  const walk = (node) => {
    if (node.nodeType === 3) { translateTextNode(node); return; }
    if (node.nodeType !== 1 || SKIP_TAGS[node.tagName] || isGridEl(node)) return;
    if (node.tagName === 'OPTION') {
      const text = node.textContent.trim();
      if (needsTrans(text)) {
        const t = translateText(text);
        if (t !== text) node.textContent = t;
      }
    }
    translateAttrs(node);
    node.childNodes.forEach(walk);
  };
  walk(root);
}

// 팝업(b-modal 등)은 body 바로 아래로 옮겨 그려져 화면 mixin이 닿지 않으므로
// body 변경을 감시해 팝업·알림창·드롭다운 영역만 번역한다
const OVERLAY_SEL = '.modal, .Toastify, .dropdown-menu, .popover, .tooltip, .b-toast, .toast';

export function observeOverlays() {
  if (!isVi() || typeof MutationObserver === 'undefined') return;
  const handle = (node) => {
    const el = node.nodeType === 1 ? node : node.parentElement;
    if (!el || el.closest(GRID_SEL)) return;
    if (el.closest(OVERLAY_SEL)) {
      translateTree(node);
    } else if (node.nodeType === 1) {
      node.querySelectorAll(OVERLAY_SEL).forEach(translateTree);
    }
  };
  const observer = new MutationObserver((mutations) => {
    for (const m of mutations) {
      if (m.type === 'characterData') handle(m.target);
      else m.addedNodes.forEach(handle);
    }
  });
  observer.observe(document.body, { childList: true, subtree: true, characterData: true });
}

// ── RealGrid 번역 ────────────────────────────────────────
function trHeader(h) {
  if (typeof h === 'string') return trans(h);
  if (h && typeof h === 'object' && typeof h.text === 'string') return { ...h, text: trans(h.text) };
  return h;
}

function trFooter(f) {
  if (Array.isArray(f)) return f.map(trFooter);
  if (f && typeof f === 'object' && typeof f.text === 'string') return { ...f, text: trans(f.text) };
  return f;
}

// 조회 결과(데이터 셀) 값 번역 — 화면 표시 글자만 바꾸고 데이터(저장값)는 그대로 둔다.
// RealGrid는 글자 열(숫자 형식 없는 열 포함)의 표시 글자를 displayCallback으로 만든다.
// 한글이 있는 문자열만 번역하고 나머지 값은 받은 그대로 돌려준다(숫자 표시 영향 없음).
const cellCache = new Map();
function trCellValue(v) {
  if (typeof v !== 'string' || !HANGUL.test(v)) return v;
  let t = cellCache.get(v);
  if (t === undefined) {
    t = trans(v);
    if (cellCache.size > 20000) cellCache.clear();
    cellCache.set(v, t);
  }
  return t;
}

function wrapDisplayCallback(orig) {
  if (orig && orig.__i18n) return orig;
  const fn = typeof orig === 'function'
    ? function (grid, index, value) { return trCellValue(orig.call(this, grid, index, value)); }
    : function (grid, index, value) {
      // 기본 동작과 같게: 객체 값은 JSON 글자로
      if (value !== null && typeof value === 'object' && !(value instanceof Date)) return JSON.stringify(value);
      return trCellValue(value);
    };
  fn.__i18n = true;
  return fn;
}

function trColumn(col) {
  if (!col || typeof col !== 'object') return col;
  const c = { ...col };
  if (c.fieldName || c.displayCallback) c.displayCallback = wrapDisplayCallback(c.displayCallback);
  if (Array.isArray(c.labels)) c.labels = c.labels.map((l) => trCellValue(l)); // 목록(lookup) 표시 글자
  if (c.header !== undefined) c.header = trHeader(c.header);
  if (c.footer !== undefined) c.footer = trFooter(c.footer);
  if (c.footers !== undefined) c.footers = trFooter(c.footers);
  if (c.groupFooter !== undefined) c.groupFooter = trFooter(c.groupFooter);
  if (Array.isArray(c.columns)) c.columns = c.columns.map(trColumn); // 컬럼 그룹
  return c;
}

function trLayoutItem(item) {
  if (!item || typeof item !== 'object') return item;
  const it = { ...item };
  if (it.header !== undefined) it.header = trHeader(it.header);
  if (Array.isArray(it.items)) it.items = it.items.map(trLayoutItem);
  return it;
}

function trDisplay(d) {
  if (!d || typeof d !== 'object') return d;
  const r = { ...d };
  if (typeof r.emptyMessage === 'string') r.emptyMessage = trans(r.emptyMessage);
  return r;
}

let gridInstalled = false;
export function installGridI18n() {
  if (gridInstalled) return;
  gridInstalled = true;
  // 일반 그리드(GridView)와 트리 그리드(TreeView — 직접 만드는 4개 화면)는 상속 관계가 아니라 각각 적용
  [GridView, TreeView].forEach((View) => { if (View) wrapView(View.prototype); });
}

function wrapView(P) {
  const wrap = (name, mapArgs) => {
    const orig = P[name];
    if (typeof orig !== 'function') return;
    P[name] = function (...args) {
      return orig.apply(this, isVi() ? mapArgs(args) : args);
    };
  };
  wrap('setColumns', ([cols, ...rest]) => [Array.isArray(cols) ? cols.map(trColumn) : cols, ...rest]);
  wrap('addColumn', ([col, ...rest]) => [trColumn(col), ...rest]);
  wrap('setColumnLayout', ([layout, ...rest]) => [Array.isArray(layout) ? layout.map(trLayoutItem) : layout, ...rest]);
  wrap('setColumnProperty', ([col, prop, value, ...rest]) => {
    if (prop === 'header') value = trHeader(value);
    else if (prop === 'footer' || prop === 'footers') value = trFooter(value);
    else if (prop === 'displayCallback') value = wrapDisplayCallback(value);
    else if (prop === 'labels' && Array.isArray(value)) value = value.map((l) => trCellValue(l));
    return [col, prop, value, ...rest];
  });
  wrap('setOptions', ([opts, ...rest]) => {
    if (opts && typeof opts === 'object' && opts.display) opts = { ...opts, display: trDisplay(opts.display) };
    return [opts, ...rest];
  });
  wrap('setDisplayOptions', ([opts, ...rest]) => [trDisplay(opts), ...rest]);
  wrap('exportGrid', ([opts, ...rest]) => {
    if (opts && typeof opts === 'object' && typeof opts.progressMessage === 'string') {
      opts = { ...opts, progressMessage: trans(opts.progressMessage) };
    }
    return [opts, ...rest];
  });
}
