"""VINA 베트남어 미번역 문구 추출 (소스 기준, DB 미접속)
- 활성 라우터(index.js 가 import 하는 c* 라우터)의 화면 + 그 화면이 import 하는 팝업·컴포넌트를 대상으로 한다.
- 번역 사전은 저장소 사본: db/seed_doi_i18n.sql (1차, 전체 문장) + assets/i18n/dict_v1.json (2차, 단어)
"""
import json, os, re, sys
from collections import defaultdict

ROOT = r"C:\dev\dwisCOST"
SRC = os.path.join(ROOT, r"src\main\vue\src")
OUT = sys.argv[1]

HANGUL = re.compile(r"[\uac00-\ud7a3]")
LATIN_WORD = re.compile(r"[A-Za-z]{3,}")


def read(p):
    with open(p, encoding="utf-8", errors="replace") as f:
        return f.read()


# ---------- 번역 사전 ----------
full = {}
for m in re.finditer(r"VALUES \(N'((?:[^']|'')*)', N'((?:[^']|'')*)', N'((?:[^']|'')*)', 'Y'", read(os.path.join(ROOT, "db", "seed_doi_i18n.sql"))):
    ko, vi = m.group(2).replace("''", "'"), m.group(3).replace("''", "'")
    if vi:
        full[ko] = vi
d = json.loads(read(os.path.join(SRC, "assets", "i18n", "dict_v1.json")))
dict_ = {k: v for k, v in d.items() if v}
keys = sorted(dict_, key=len, reverse=True)


def translate(t):
    s = t.strip()
    if s in full:
        return full[s], "1차(문장)"
    r = s
    for k in keys:
        if k in r:
            r = dict_[k].join(r.split(k))
    return r, "2차(단어)" if r != s else ""


def lang_of(t):
    h = bool(HANGUL.search(t))
    l = bool(LATIN_WORD.search(re.sub(r"\$\{[^}]*\}", "", t)))
    return "한글+영문" if h and l else "한글" if h else "영문" if l else ""


# ---------- 화면 목록 (활성 라우터) ----------
index = read(os.path.join(SRC, "router", "index.js"))
active = [m.group(1) for m in re.finditer(r"^import (c\d+Router) from", index, re.M)]
screen = {}  # 절대경로 -> (화면ID, 화면명)
for r in active:
    txt = read(os.path.join(SRC, "router", r + ".js"))
    txt = re.sub(r"^\s*//.*$", "", txt, flags=re.M)
    txt = re.sub(r"/\*.*?\*/", "", txt, flags=re.S)
    for m in re.finditer(r"name:\s*['\"]([^'\"]+)['\"],\s*component:\s*\(\)\s*=>\s*import\(['\"]([^'\"]+)['\"]\)(.*?sysResourceId\s*:\s*['\"]([^'\"]+)['\"])?", txt, re.S):
        p = os.path.normpath(os.path.join(SRC, "router", m.group(2)))
        screen[p] = (m.group(4) or os.path.splitext(os.path.basename(p))[0], m.group(1))

# 메뉴 경로(파일 머리 주석 "/** * 대메뉴 > 화면 */") · 탭 이름(<!-- Tab N 이름 -->)
menu_path, tab_name = {}, {}
for p, (sid, nm) in list(screen.items()):
    t = read(p)
    m = re.match(r"\s*/\*\*\s*\*?\s*(.+?)\s*\*/", t)
    if m:
        menu_path[p] = m.group(1).strip()
        if nm == sid:
            screen[p] = (sid, m.group(1).split(">")[-1].strip())
    for tm in re.finditer(r"<!--\s*Tab\s*\d+\s*(.+?)\s*-->\s*<template\s+#tab-content-(TAB\d+)", t):
        tab_name[tm.group(2)] = tm.group(1)

# ---------- import 그래프 ----------
ALIASES = {"@/": SRC + os.sep, "@components/": os.path.join(SRC, "components") + os.sep, "@views/": os.path.join(SRC, "views") + os.sep,
           "@store/": os.path.join(SRC, "store") + os.sep, "@web/": os.path.join(SRC, "views", "web") + os.sep, "@realgridData/": os.path.join(SRC, "views", "realgridData") + os.sep, "@plugins/": os.path.join(SRC, "plugins") + os.sep, "@utils/": os.path.join(SRC, "utils") + os.sep, "@assets/": os.path.join(SRC, "assets") + os.sep}


def resolve(base, spec):
    for a, d_ in ALIASES.items():
        if spec.startswith(a):
            p = d_ + spec[len(a):]
            break
    else:
        if not spec.startswith("."):
            return None
        p = os.path.join(os.path.dirname(base), spec)
    p = os.path.normpath(p)
    for c in (p, p + ".vue", p + ".js", os.path.join(p, "index.js")):
        if os.path.isfile(c):
            return c
    return None


IMP = re.compile(r"""(?:import\s+[^'"]*?from\s+|import\(\s*)['"]([^'"]+)['"]""")
imports = {}
parents = defaultdict(set)

# 공통 화면(로그인·메인·메뉴 틀): index.js 의 활성 route + App.vue
idx_clean = re.sub(r"/\*.*?\*/", "", re.sub(r"^\s*//.*$", "", index, flags=re.M), flags=re.S)
for m in re.finditer(r"name:\s*['\"]([^'\"]+)['\"],\s*component:\s*\(\)\s*=>\s*import\(['\"]([^'\"]+)['\"]\)", idx_clean):
    p = os.path.normpath(os.path.join(SRC, "router", m.group(2)))
    if os.path.isfile(p):
        screen.setdefault(p, ("공통", "공통 화면: " + m.group(1)))
screen.setdefault(os.path.join(SRC, "App.vue"), ("공통", "공통 화면: 메뉴·상단 틀"))

# 전역 등록 컴포넌트(태그로만 쓰여 import 가 없는 것): components.js
cj = os.path.join(SRC, "components", "components.js")
cjt = read(cj)
var2file = {m.group(1): resolve(cj, m.group(2)) for m in re.finditer(r"import\s+(\w+)\s+from\s+['\"]([^'\"]+)['\"]", cjt)}
global_tags = {}
for m in re.finditer(r"app\.component\(\s*['\"](\w+)['\"]\s*,\s*(\w+)", cjt):
    f_ = var2file.get(m.group(2))
    if f_:
        kebab = re.sub(r"(?<!^)([A-Z])", r"-\1", m.group(1)).lower()
        global_tags[f_] = re.compile(r"<(?:%s|%s)\b" % (m.group(1), re.escape(kebab)))

# 동적 그리드 정의(gridJs: 'X.js' → require)
js_by_name = defaultdict(list)
for dp, _, fs in os.walk(SRC):
    for fn in fs:
        if fn.endswith(".js"):
            js_by_name[fn].append(os.path.join(dp, fn))
GRIDJS = re.compile(r"""gridJs\s*:\s*['"]([\w\-]+(?:\.js)?)['"]""")

todo = list(screen)
while todo:
    f = todo.pop()
    if f in imports:
        continue
    imports[f] = set()
    t_ = read(f)
    targets = [resolve(f, m.group(1)) for m in IMP.finditer(t_)]
    targets += [g for g, rx in global_tags.items() if rx.search(t_)]
    for m in GRIDJS.finditer(t_):
        nm_ = m.group(1) if m.group(1).endswith(".js") else m.group(1) + ".js"
        targets += [p for p in js_by_name.get(nm_, []) if os.sep + "components" + os.sep in p or os.sep + "popup" + os.sep in p]
    for t in targets:
        if t and t != f and t.endswith((".vue", ".js")) and "exceljs" not in t and os.sep + "node_modules" not in t:
            imports[f].add(t)
            parents[t].add(f)
            todo.append(t)
# 공통(전역) 파일
for g in ("main.js", r"plugins\axios.js", r"utils\axiosErrorHandler.js", r"plugins\popup.js", r"components\PopupComponent.vue", r"utils\toast.js"):
    p = os.path.join(SRC, g)
    imports.setdefault(p, set())


def owners(f, seen=None):
    if f in screen:
        return {f}
    seen = seen or set()
    out = set()
    for p in parents.get(f, ()):
        if p not in seen:
            seen.add(p)
            out |= owners(p, seen)
    return out


def rel(p):
    return os.path.relpath(p, ROOT).replace("\\", "/")


def popup_name(f, txt):
    if f in screen:
        return ""
    m = re.search(r"""<(?:dw-?)?(?:popup|modal|b-modal|DwPopup|DwModal)[^>]*\btitle\s*=\s*["']([^"']+)["']""", txt, re.I)
    base = os.path.splitext(os.path.basename(f))[0]
    return f"{base}" + (f" ({m.group(1)})" if m else "")


# ---------- 문자열 리터럴 ----------
STR = re.compile(r"""'((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)"|`((?:[^`\\]|\\.)*)`""", re.S)
TOAST_TYPES = {"error", "success", "info", "warning", "warn", "default", "", "dark"}


def balanced(txt, i):
    depth, j, q = 0, i, None
    while j < len(txt):
        c = txt[j]
        if q:
            if c == "\\":
                j += 2
                continue
            if c == q:
                q = None
        elif c in "'\"`":
            q = c
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return txt[i + 1:j]
        j += 1
    return txt[i + 1:i + 400]


CALLS = [
    (re.compile(r"(?:\$toast|showToast|store\.\$toast)\s*\("), "알림 토스트(화면 상단)", True),
    (re.compile(r"\$alert\s*\("), "알림창(확인 버튼)", False),
    (re.compile(r"\$confirmYesOrNo\s*\("), "확인창(예/아니오)", False),
    (re.compile(r"\$confirm\s*\("), "확인창(확인/취소)", False),
    (re.compile(r"(?<![\w$.])(?:window\.)?alert\s*\("), "브라우저 기본 알림(alert)", False),
    (re.compile(r"(?<![\w$.])(?:window\.)?confirm\s*\("), "브라우저 기본 확인(confirm)", False),
]
MSGVAR = re.compile(r"""(?:\b(\w*(?:msg|Msg|MSG|message|Message)\w*)\s*(?:=|\+=|:)\s*)(['"`])""")

rows = []
seen = set()


def line_of(txt, pos):
    return txt.count("\n", 0, pos) + 1


def add(f, txt, pos, kind, level, text):
    text = text.strip()
    lg = lang_of(text)
    if not lg:
        return
    if lg == "영문" and (text.lower() in TOAST_TYPES or re.fullmatch(r"[\w.\-/]+", text) and not " " in text and text.lower() not in ("error", "fail", "failed", "success")):
        # 영문 한 단어(키·변수명·경로) 는 제외
        if not re.search(r"[A-Za-z]{3,}\s", text + " ") or re.fullmatch(r"[a-z_]\w*|[\w./\-]+", text):
            return
    ln = line_of(txt, pos)
    key = (f, ln, text)
    if key in seen:
        return
    seen.add(key)
    tr, how = translate(re.sub(r"\$\{[^}]*\}", "{값}", text))
    rows.append(dict(file=f, line=ln, kind=kind, level=level, text=text, lang=lg, tr=tr, how=how,
                     residual="한글 남음" if HANGUL.search(tr) else ("영문 그대로" if lg == "영문" else "")))


for f in sorted(imports):
    if not f.endswith((".vue", ".js")) or os.path.basename(f) == "exceljs.js":
        continue
    txt = read(f)
    # 주석 제거(위치 유지)
    clean = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), txt, flags=re.S)
    clean = re.sub(r"(?<![:'\"\\])//[^\n]*", lambda m: " " * len(m.group(0)), clean)
    clean = re.sub(r"<!--.*?-->", lambda m: re.sub(r"[^\n]", " ", m.group(0)), clean, flags=re.S)
    for rx, kind, typed in CALLS:
        for m in rx.finditer(clean):
            args = balanced(clean, m.end() - 1)
            lits = [(sm.group(1) or sm.group(2) or sm.group(3) or "") for sm in STR.finditer(args)]
            level = ""
            if typed and lits and lits[0].lower() in TOAST_TYPES:
                level = {"error": "오류", "success": "성공", "info": "안내", "warning": "경고", "warn": "경고"}.get(lits[0].lower(), "")
                lits = lits[1:]
            if not lits and typed:
                tm = re.match(r"\s*['\"](\w+)['\"]\s*,\s*(.+)", args, re.S)
                lits = []
                if tm:
                    rows.append(dict(file=f, line=line_of(clean, m.start()), kind=kind, level={"error": "오류", "success": "성공", "info": "안내", "warning": "경고"}.get(tm.group(1), ""),
                                     text="(서버 응답·변수 표시) " + re.sub(r"\s+", " ", tm.group(2))[:120], lang="서버/변수", tr="", how="", residual="확인 필요"))
            for lit in lits:
                add(f, clean, m.start(), kind, level, lit)
    # 팝업 표시용 메시지 변수
    for m in MSGVAR.finditer(clean):
        sm = STR.match(clean, m.end() - 1)
        if sm:
            vn = m.group(1)
            kind = ("엑셀 내보내기 진행창(그리드)" if vn == "progressMessage" else "그리드 빈 화면 안내문" if vn == "emptyMessage"
                    else "메시지 문구(변수→팝업)")
            add(f, clean, m.start(), kind, "", sm.group(1) or sm.group(2) or sm.group(3) or "")

# 팝업 제목(스크립트에서 넘기는 dialogTitle 등)
    for m in re.finditer(r"""\b(dialogTitle|popupTitle|popUpTitle|modalTitle)\s*[:=]\s*(['"`])""", clean):
        sm = STR.match(clean, m.end() - 1)
        if sm:
            add(f, clean, m.start(), "팝업 제목(스크립트)", "", sm.group(1) or sm.group(2) or sm.group(3) or "")

# 전역 확인창 버튼
for lit in ("확인", "취소", "예", "아니오"):
    p = os.path.join(SRC, r"plugins\popup.js")
    t = read(p)
    pos = t.find(f'"{lit}"')
    add(p, t, pos, "확인창 버튼", "", lit)

# ---------- 서버(Java) 응답 메시지 ----------
JROOT = os.path.join(ROOT, r"src\main\java")
JMSG = re.compile(r"""(?:put\(\s*"(?:msg|message|errMsg|errorMsg|resultMsg|MSG|MESSAGE)"\s*,|Exception\(|setMessage\(|setMsg\(|badRequest\(\)\.body\(|\.body\()\s*([^;]*)""")
jrows = []
for dp, _, fs in os.walk(JROOT):
    for fn in fs:
        if not fn.endswith(".java") or fn.startswith("I18n") or re.search(r"\\web\\m\d|\\sample\\", dp):
            continue
        p = os.path.join(dp, fn)
        txt = read(p)
        for m in JMSG.finditer(txt):
            for sm in re.finditer(r'"((?:[^"\\]|\\.)*)"', m.group(1)):
                s = sm.group(1)
                if HANGUL.search(s) or (LATIN_WORD.search(s) and " " in s.strip()):
                    tr, how = translate(s)
                    jrows.append(dict(file=p, line=line_of(txt, m.start()), kind="서버 응답 메시지(Java)", level="", text=s, lang=lang_of(s), tr=tr, how=how, residual="번역 경로 없음"))

# ---------- 프로시저 오류 메시지 (VN) ----------
prows = []
for sub in ("vn_procs",):
    d0 = os.path.join(ROOT, "db", sub)
    latest = {}
    for fn in sorted(os.listdir(d0)):
        if fn.endswith(".sql"):
            if not fn.upper().startswith("UP_"):
                continue
            base = re.sub(r"_fix\d+\w*$", "", os.path.splitext(fn)[0])
            latest[base] = fn
    for base, fn in sorted(latest.items()):
        p = os.path.join(d0, fn)
        txt = read(p)
        for m in re.finditer(r"(?:RAISERROR|THROW)\s*\(?\s*(?:\d+\s*,\s*)?N?'((?:[^']|'')*)'", txt, re.I):
            s = m.group(1)
            if lang_of(s):
                tr, how = translate(s)
                prows.append(dict(file=p, line=line_of(txt, m.start()), kind="프로시저 오류(DB)", level="오류", text=s, lang=lang_of(s), tr=tr, how=how, residual="번역 경로 없음", proc=base))

# ---------- 화면 고정 문구(template) — 사전으로 다 안 바뀌는 것 ----------
trows = []
popup_rows = []
TXT = re.compile(r">([^<>{}]*?)<")
ATTR = re.compile(r"""(?<![:\w-])(?:title|label|placeholder|text|ok-title|cancel-title|header|description)\s*=\s*"([^"]+)\"""")
HDR = re.compile(r"""header\s*:\s*(?:\{\s*text\s*:\s*)?(['"`])((?:(?!\1).)+)\1""")
for f in sorted(imports):
    if not f.endswith((".vue", ".js")):
        continue
    txt = read(f)
    tm = re.search(r"<template>(.*)</template>", txt, re.S)
    found = []
    spans = []  # b-modal 영역 (body 로 옮겨 그려져 화면 번역 처리 밖)
    if tm:
        tpl = re.sub(r"<!--.*?-->", lambda m: re.sub(r"[^\n]", " ", m.group(0)), tm.group(1), flags=re.S)
        off = tm.start(1)
        for mm in re.finditer(r"<b-modal\b([^>]*)>(.*?)</b-modal>", tpl, re.S | re.I):
            tt = re.search(r"""(?<![:\w-])title\s*=\s*"([^"]+)\"""", mm.group(1))
            spans.append((off + mm.start(), off + mm.end(), tt.group(1) if tt else ""))
        for m in TXT.finditer(tpl):
            found.append((off + m.start(1), m.group(1), "화면 문구(버튼·라벨)"))
        for m in ATTR.finditer(tpl):
            found.append((off + m.start(1), m.group(1), "화면 속성(제목·안내문)"))
    direct = bool(re.search(r"new\s+(?:GridView|TreeView)\s*\(", txt))
    for m in HDR.finditer(txt):
        pre = txt[txt.rfind("{", 0, m.start()): m.start()]
        post = txt[m.end(): m.end() + 120]
        if direct:
            found.append((m.start(2), m.group(2), "그리드 머리글(화면이 직접 만든 그리드)"))
        elif re.search(r"\bcolumn\s*:|\bdirection\s*:", pre) or re.match(r"\s*\}?\s*,\s*items\s*:", post):
            found.append((m.start(2), m.group(2), "그리드 그룹 머리글"))      # setColumnLayout → 번역 안 됨
        elif "{" not in m.group(0):
            found.append((m.start(2), m.group(2), "그리드 머리글(문자형)"))   # header:'..' → 번역 안 됨
        else:
            found.append((m.start(2), m.group(2), "그리드 머리글"))
    for m in re.finditer(r"""(?:footer|headerSummary|summary)\s*:\s*\{[^{}]*?\b(?:text|valueText)\s*:\s*(['"`])((?:(?!\1).)+)\1""", txt):
        found.append((m.start(2), m.group(2), "그리드 합계행"))
    for pos, s, kind in found:
        s = s.strip()
        if not s or not lang_of(s) or "{{" in s or s.lower() == "default":
            continue
        lg = lang_of(s)
        if lg == "영문" and (len(s) <= 4 or re.fullmatch(r"[A-Z0-9_ ./()%\-]+", s)):
            continue  # 단위·코드(USD, KRW, PF, QTY 등)
        tr, how = translate(s)
        sp = next((x for x in spans if x[0] <= pos < x[1]), None)
        ptag = re.search(r"<\s*([\w\-]+)[^<>]*>\s*$", txt[:pos]) if kind.endswith("(버튼·라벨)") else None
        comp_owned = bool(ptag and ("-" in ptag.group(1) or ptag.group(1)[:1].isupper()) and ptag.group(1).lower() != "b-modal")
        if sp and not kind.startswith("그리드"):
            ptitle = sp[2] or os.path.splitext(os.path.basename(f))[0]
            popup_rows.append(dict(file=f, line=line_of(txt, pos), kind="팝업창 " + kind.replace("화면 ", ""), level="", text=s, lang=lg,
                                   tr=tr, how=how, popup=ptitle,
                                   residual=("번역 안 됨(팝업창)" if not comp_owned else
                                             "버튼 자체 번역 가능성 있음(화면 확인 필요)" if not HANGUL.search(tr) else "번역 안 됨(사전에 없음)")))
            continue
        if kind in ("그리드 그룹 머리글", "그리드 머리글(문자형)", "그리드 합계행", "그리드 머리글(화면이 직접 만든 그리드)"):
            res = "번역 안 됨(그리드 처리 밖)"
        else:
            res = "한글 남음" if HANGUL.search(tr) else ("영문 그대로" if lg == "영문" and tr.strip() == s else "")
        if res:  # 번역 후에도 한글/영문이 남는 것만
            trows.append(dict(file=f, line=line_of(txt, pos), kind=kind, level="", text=s, lang=lg, tr=tr, how=how, residual=res))

json.dump(dict(popup_rows=popup_rows, rows=rows, jrows=jrows, prows=prows, trows=trows,
               screen={rel(k): v for k, v in screen.items()},
               owners={rel(f): sorted(rel(o) for o in owners(f)) for f in imports},
               popup={rel(f): popup_name(f, read(f)) for f in imports if f.endswith(".vue")},
               menu_path={rel(k): v for k, v in menu_path.items()}, tab_name=tab_name,
               dictinfo=dict(full=len(full), dict=len(dict_), dict_total=len(d))),
          open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent=0, default=str)
print(len(screen), "screens", len(imports), "files", len(rows), "popup msgs", len(jrows), "java", len(prows), "proc", len(trows), "template", len(popup_rows), "popup text")







