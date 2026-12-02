import json, os, re, sys
from collections import defaultdict, Counter
from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter

d = json.load(open(sys.argv[1], encoding="utf-8"))
OUT = sys.argv[2]
ROOT = "C:\\dev\\dwisCOST\\"
HANGUL = re.compile(r"[\uac00-\ud7a3]")
screen = d["screen"]  # rel path -> [id, name]
owners = d["owners"]
popup = d["popup"]
mp = d["menu_path"]
tabn = d["tab_name"]
def clean_name(s):
    s = re.sub(r"\s+-\s+.*$", "", s)
    s = re.sub(r"\s*\((?:[^()]*?,\s*)?DOI_\w+\)", "", s)
    s = re.sub(r"\(\s*본사\s*\)", "", s)
    return s.strip()


for k, v in list(screen.items()):
    screen[k] = [v[0], clean_name(mp.get(k, v[1]))]


def rel(p):
    return p.replace(ROOT, "").replace("\\", "/")


POPUP_KO = {"UploadPopup": "엑셀 업로드 팝업", "ExchangeRatePopup": "환율관리 팝업", "CmDialog1": "목록 조회 팝업(공통)",
            "CmDialog2": "검색 조회 팝업(공통)", "ExeclogPopup": "실행 로그 팝업", "SearchUserPopup": "사용자 검색 팝업",
            "PasswordChangePopup": "비밀번호 변경 팝업", "PopupComponent": "알림·확인창(공통)", "popup": "알림·확인창(공통)",
            "FileAttachPopup": "파일 첨부 팝업"}


def popup_of(r):
    b0 = os.path.splitext(os.path.basename(r))[0]
    if b0 in POPUP_KO:
        return POPUP_KO[b0]
    if "/components/js/" in r:
        return "목록 조회 팝업(공통) 그리드: " + b0
    return None


def where(f):
    r = rel(f)
    base = os.path.basename(r)
    if r in screen:
        sid, nm = screen[r]
        return sid, nm, "", ""
    own = owners.get(r, [])
    pk = popup_of(r)
    if pk:
        ids = sorted({screen[o][0] for o in own if o in screen})
        names = sorted({screen[o][1] for o in own if o in screen})
        if not ids or len(ids) > 6 or r.endswith(("plugins/popup.js", "PopupComponent.vue")):
            return "공통", "공통(여러 화면)", "팝업: " + pk, (f"{len(ids)}개 화면에서 사용" if ids else "전 화면 공통")
        return ", ".join(ids), ", ".join(names), "팝업: " + pk, ""
    if r.endswith(("main.js", "axiosErrorHandler.js", "plugins/axios.js", "plugins/popup.js", "PopupComponent.vue", "utils/toast.js")) or len(own) > 4:
        note = f"{len(own)}개 화면에서 사용" if own else "전 화면 공통"
        return "공통", "공통(전 화면)", popup.get(r, "") if "popup" in r.lower() or "Popup" in base else "", note
    ids = [screen[o][0] for o in own if o in screen]
    names = [screen[o][1] for o in own if o in screen]
    pn = popup.get(r, "")
    is_popup = bool(re.search(r"popup|modal|dialog", r, re.I))
    b0 = os.path.splitext(base)[0]
    sub = pn if is_popup else ((f"탭 {b0} " + tabn.get(b0, "")).strip() if "/tab/" in r else b0)
    return ", ".join(ids) or "-", ", ".join(names) or "(메뉴 연결 없음)", ("팝업: " if is_popup else "") + sub, ""


thin = Side(style="thin", color="BFBFBF")
B = Border(left=thin, right=thin, top=thin, bottom=thin)
HF = PatternFill("solid", fgColor="1F4E78")
HFont = Font(bold=True, color="FFFFFF")
YEL = PatternFill("solid", fgColor="FFF2CC")
RED = PatternFill("solid", fgColor="FCE4D6")


def sheet(ws, header, rows, widths, wrap_cols=()):
    ws.append(header)
    for c in ws[1]:
        c.fill, c.font, c.border = HF, HFont, B
        c.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
    for r in rows:
        ws.append(r)
    for row in ws.iter_rows(min_row=2):
        for c in row:
            c.border = B
            c.alignment = Alignment(vertical="top", wrap_text=c.column in wrap_cols)
    for i, w in enumerate(widths, 1):
        ws.column_dimensions[get_column_letter(i)].width = w
    ws.freeze_panes = "A2"
    ws.auto_filter.ref = ws.dimensions
    ws.row_dimensions[1].height = 30


wb = Workbook()
ws0 = wb.active
ws0.title = "요약"

# ---------- 1. 팝업·메시지 ----------
order = {"오류": 0, "경고": 1, "안내": 2, "성공": 3, "": 4}
prow = []
for r in d["rows"]:
    sid, nm, sub, note = where(r["file"])
    dyn = r["lang"] == "서버/변수"
    gap = "" if dyn else ("Y" if HANGUL.search(r["tr"]) or r["lang"] == "영문" else "")
    cause = "서버 응답 그대로 표시 → 번역 안 됨" if dyn else "팝업·알림에 번역 미적용(프로그램)" + (" + 번역 사전에 없음" if gap else "")
    if r["kind"].startswith("메시지 문구"):
        note = (note + " / " if note else "") + "변수에 담아 팝업·안내로 표시(추정)"
    prow.append([sid, nm, sub, r["text"], r["lang"], r["kind"], r["level"], cause,
                 "" if dyn else r["tr"], gap, f'{rel(r["file"])}:{r["line"]}', note])
prow.sort(key=lambda x: (x[0] == "공통", x[0], x[2], x[10]))
ws1 = wb.create_sheet("1.알림·확인창 메시지")
sheet(ws1, ["화면ID", "화면명", "팝업·탭명", "미번역 문구\n(베트남어 선택 시에도 그대로 표시)", "언어", "표시 형태", "메시지 종류",
            "원인", "참고: 현재 번역사전 적용 시 결과", "번역사전\n보완 필요", "소스 위치", "비고"],
      prow,[11, 18, 22, 48, 9, 20, 9, 30, 44, 9, 42, 26], wrap_cols=(4, 8, 9))
for row in ws1.iter_rows(min_row=2):
    if row[9].value == "Y":
        row[3].fill = YEL
    if row[4].value == "영문":
        row[3].fill = RED

# ---------- 2. 팝업창 문구 ----------
poprow = []
keep = []
for x in prow:
    if x[5] == "팝업 제목(스크립트)":
        poprow.append([x[0], x[1], "팝업 제목", x[3], x[4], "팝업 제목", "번역 안 됨(팝업창)", x[8], "팝업 머리줄은 화면 번역 처리 밖", x[10], x[11]])
    else:
        keep.append(x)
prow = keep
ws1.delete_rows(2, ws1.max_row)
for r_ in prow:
    ws1.append(r_)
for row in ws1.iter_rows(min_row=2):
    for c in row:
        c.border = B
        c.alignment = Alignment(vertical="top", wrap_text=c.column in (4, 8, 9))
    if row[9].value == "Y":
        row[3].fill = YEL
    if row[4].value == "영문":
        row[3].fill = RED
ws1.auto_filter.ref = ws1.dimensions
for r in d["popup_rows"]:
    sid, nm, sub, note = where(r["file"])
    if not sub:
        sub = "팝업: " + r["popup"]
    cause = {"번역 안 됨(팝업창)": "팝업창은 화면 밖(body)에 따로 그려져 화면 번역 처리가 닿지 않음",
             "번역 안 됨(사전에 없음)": "버튼은 자체 번역되나 번역사전에 없음"}.get(r["residual"], "버튼은 자체 번역될 수 있음 — 화면에서 확인 필요")
    poprow.append([sid, nm, sub, r["text"], r["lang"], r["kind"], r["residual"], r["tr"], cause, f'{rel(r["file"])}:{r["line"]}', note])

# ---------- 3. 화면 고정 문구 ----------
trow = []
GRID_CAUSE = {"그리드 그룹 머리글": "표 묶음 제목(2단 머리글)은 번역 처리 안 함",
              "그리드 머리글(문자형)": "머리글을 문자로만 지정 → 번역 처리 안 함",
              "그리드 합계행": "표 합계행 문구는 번역 처리 안 함",
              "그리드 머리글(화면이 직접 만든 그리드)": "화면이 표를 직접 만들어 번역 처리를 거치지 않음"}
for r in d["trows"]:
    sid, nm, sub, note = where(r["file"])
    cause = GRID_CAUSE.get(r["kind"]) or ("번역사전에 없음(일부/전체)" if r["residual"] == "한글 남음" else "영문은 번역 대상 아님(사전이 한글만 바꿈)")
    if "PopupComponent" in r["file"]:
        cause = "공통 팝업창은 화면 번역 처리 밖에 있음(프로그램)"
    row_ = [sid, nm, sub, r["text"], r["lang"], r["kind"], r["residual"], r["tr"], cause, f'{rel(r["file"])}:{r["line"]}', note]
    (poprow if sub.startswith("팝업") else trow).append(row_)
trow.sort(key=lambda x: (x[0] == "공통", x[0], x[2], x[9]))
poprow.sort(key=lambda x: (x[2], x[0], x[9]))
ws2 = wb.create_sheet("2.팝업창 문구")
sheet(ws2, ["화면ID", "사용 화면", "팝업명", "미번역 문구", "언어", "위치", "현재 상태", "참고: 현재 번역사전 적용 결과", "원인", "소스 위치", "비고"],
      poprow, [14, 26, 30, 36, 9, 18, 16, 36, 40, 42, 18], wrap_cols=(2, 4, 8, 9))
ws2b = wb.create_sheet("3.화면 고정문구")
sheet(ws2b, ["화면ID", "화면명", "탭명", "미번역 문구", "언어", "위치", "현재 상태", "현재 번역사전 적용 결과", "원인", "소스 위치", "비고"],
      trow, [11, 18, 22, 36, 9, 22, 16, 40, 34, 42, 20], wrap_cols=(4, 8, 9))
# ---------- 3. 서버·DB 메시지 ----------
srow = []
for r in d["jrows"]:
    fn = os.path.basename(r["file"])
    m = re.match(r"(C\d{7})", fn)
    sid = m.group(1) if m else "공통"
    nm = next((v[1] for v in screen.values() if v[0] == sid), sid) if m else "공통(서버)"
    srow.append([sid, nm, r["text"], r["lang"], "서버(Java) 응답·오류", fn, "서버 메시지는 번역 경로 없음",
                 r["tr"] if r["lang"] != "영문" else "", f'{rel(r["file"])}:{r["line"]}'])
for r in d["prows"]:
    srow.append(["공통", "결산 실행 화면(원가계산)", r["text"], r["lang"], "DB 프로시저 오류", r["proc"], "DB 오류 문구는 번역 경로 없음",
                 r["tr"], f'{rel(r["file"])}:{r["line"]}'])
srow.sort(key=lambda x: (x[0] == "공통", x[0], x[5]))
ws3 = wb.create_sheet("4.서버·DB 메시지")
sheet(ws3, ["화면ID", "화면명", "미번역 문구", "언어", "구분", "발생 위치(프로그램)", "원인", "참고: 현재 번역사전 적용 결과", "소스 위치"],
      srow, [11, 18, 50, 9, 20, 30, 28, 40, 50], wrap_cols=(3, 8))

# ---------- 4. 문구별 집계 (번역 작업용) ----------
agg = defaultdict(lambda: dict(n=0, scr=set(), kinds=set(), lang="", tr=""))
for sid, nm, sub, text, lang, kind, lvl, cause, tr, gap, loc, note in prow:
    if lang == "서버/변수":
        continue
    a = agg[text]
    a["n"] += 1; a["scr"].add(nm); a["kinds"].add(kind); a["lang"] = lang; a["tr"] = tr
for sid, nm, sub, text, lang, kind, res, tr, cause, loc, note in trow + poprow:
    a = agg[text]
    a["n"] += 1; a["scr"].add(nm); a["kinds"].add(kind); a["lang"] = lang; a["tr"] = tr
for sid, nm, text, lang, kind, fn, cause, tr, loc in srow:
    a = agg[text]
    a["n"] += 1; a["scr"].add(nm); a["kinds"].add(kind); a["lang"] = lang; a["tr"] = tr
arow = sorted(([t, a["lang"], a["n"], len(a["scr"]), ", ".join(sorted(a["scr"]))[:300], ", ".join(sorted(a["kinds"])), a["tr"], ""]
               for t, a in agg.items()), key=lambda x: (-x[2], x[0]))
ws4 = wb.create_sheet("5.문구별 집계(번역 요청용)")
sheet(ws4, ["미번역 문구(원문)", "언어", "발생 건수", "화면 수", "사용 화면", "표시 형태", "참고: 현재 번역사전 적용 결과\n(기계 치환, 검수 필요)", "베트남어 번역\n(비나 작성)"],
      arow, [48, 9, 9, 8, 40, 30, 44, 44], wrap_cols=(1, 5, 7, 8))
for row in ws4.iter_rows(min_row=2):
    row[7].fill = YEL

# ---------- 요약 ----------
c1 = Counter(r[5] for r in prow)
c1l = Counter(r[4] for r in prow)
scr_cnt = Counter(r[1] for r in prow + poprow + trow)
cp = Counter(r[2] for r in poprow)
ct = Counter(r[5] for r in trow)
n_scr = sum(1 for v in screen.values() if v[0] != "공통")
lines = [
    ("VINA 베트남어 미번역 문구 리스트 (소스 기준)", None),
    ("작성일: 2026-12-01 / 대상: 메뉴에 연결된 원가시스템 화면 %d개 + 공통 화면(로그인·메인 등) + 각 화면의 탭·팝업·공통 부품 (프로그램 파일 %d개)" % (n_scr, len(owners)), None),
    ("", None),
    ("■ 집계 (중복 포함)", "h"),
    ("1. 알림·확인창 메시지: %d건" % len(prow), None),
]
for k, v in c1.most_common():
    lines.append(("     - %s: %d건" % (k, v), None))
lines.append(("     - 언어: " + ", ".join(f"{k} {v}건" for k, v in c1l.most_common()), None))
lines.append(("2. 팝업창 문구: %d건 (팝업 %d종)" % (len(poprow), len(cp)), None))
for k, v in cp.most_common():
    lines.append(("     - %s: %d건" % (k.replace("팝업: ", ""), v), None))
lines.append(("3. 화면 고정문구(버튼·라벨·표 머리글): %d건" % len(trow), None))
for k, v in ct.most_common():
    lines.append(("     - %s: %d건" % (k, v), None))
lines += [
    ("4. 서버·DB 메시지(오류 응답): %d건" % len(srow), None),
    ("5. 문구별 집계(중복 제거): %d개 문구 → 비나에서 베트남어 번역 입력용" % len(arow), None),
    ("", None),
    ("■ 원인 (프로그램 구조)", "h"),
    ("① 화면 번역은 '화면이 그려진 뒤 그 화면 영역 안의 한글을 번역사전으로 바꾸는' 방식", None),
    ("② 팝업창은 화면 영역 밖(문서 맨 아래)에 따로 그려져 이 처리가 닿지 않음 → 팝업 제목·안내문·라벨이 한글 그대로 (2번 시트)", None),
    ("   - 팝업 안의 버튼(닫기·확인·저장 등)은 버튼 자체가 번역될 수 있어 화면 확인 필요로 표시", None),
    ("③ 상단 알림(토스트)·확인창(확인/취소, 예/아니오)·브라우저 기본 알림은 번역을 전혀 거치지 않음 (1번 시트). 확인창 버튼(확인·취소·예·아니오)도 고정 한글", None),
    ("④ 표(그리드): 기본 머리글만 번역. 묶음 제목(2단 머리글)·합계행·빈 화면 안내문·엑셀 내보내기 진행 문구는 번역 안 됨. 표를 화면이 직접 만든 4개 화면은 머리글도 번역 안 됨", None),
    ("⑤ 서버·DB가 돌려주는 오류 문구는 번역 경로가 없음 (4번 시트)", None),
    ("⑥ 번역사전은 한글만 바꾸므로 영문 문구는 그대로. 사전에 없는 단어가 섞이면 '{값}건을 Xóa하시겠습니까?'처럼 섞인 문장이 됨", None),
    ("", None),
    ("■ 조치 방향 (제안)", "h"),
    ("① 공통 처리 보완(화면별 수정 없이): 알림·확인창 표시 함수, 팝업창 열릴 때 번역, 표 묶음 제목·합계행·빈 화면 안내문 번역", None),
    ("② 5번 시트 문구를 비나에서 베트남어로 번역 → 번역사전(문장 단위)에 등록", None),
    ("③ 서버 오류 문구는 자주 나오는 것부터 사전 등록 후 화면에서 번역", None),
    ("④ 번역사전 오역 점검 (예: '양산'(대량생산) → 'dù che nắng'(햇빛 가리는 양산), '기타'(그 밖의) → 'đàn ghi-ta'(악기 기타). '기타입출고 업로드' → 'đàn ghi-ta입Xuất kho Tải lên')", None),
    ("⑤ 오픈 전 실제 화면 점검: 공통 처리 보완 후 베트남어로 화면·팝업을 하나씩 열어 확인", None),
    ("", None),
    ("■ 기준·한계", "h"),
    ("- 프로그램 소스에서 문구를 뽑은 것. 실제 화면에서 한 건씩 눌러 본 결과가 아님", None),
    ("- 팝업창이 번역되지 않는 것은 프로그램 구조(팝업을 화면 밖에 따로 그림)로 확인. 실제 화면 확인은 접속 가능할 때 진행", None),
    ("- 번역사전은 저장소 사본(2026-07-29, 문장 %d건·단어 %d건) 기준. 운영 중인 사전(DB)과 다를 수 있어 재대조 필요" % (d["dictinfo"]["full"], d["dictinfo"]["dict"]), None),
    ("- '(서버 응답·변수 표시)' 행은 문구가 실행 중에 정해져 소스로는 내용을 알 수 없음. 비나 캡처로 보완", None),
    ("- 표 안의 데이터 값(구분·계정명 등 DB에 저장된 한글)은 대상 밖", None),
    ("", None),
    ("■ 화면별 건수 (1~3번 시트 합, 상위)", "h"),
]
for k, v in scr_cnt.most_common(15):
    lines.append((f"   {k}: {v}건", None))
for i, (t, h) in enumerate(lines, 1):
    c = ws0.cell(row=i, column=1, value=t)
    if i == 1:
        c.font = Font(bold=True, size=14)
    elif h:
        c.font = Font(bold=True, color="1F4E78")
ws0.column_dimensions["A"].width = 120
wb.save(OUT)
print(len(prow), len(trow), len(srow), len(arow))





