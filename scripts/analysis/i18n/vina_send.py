"""비나 송부용 엑셀: 내부 프로그램·DB 이름 제거, 참고 번역을 운영 중인 VINA 사전으로 재계산"""
import re
import sys

import openpyxl
import pymssql
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter

sys.stdout.reconfigure(encoding='utf-8')
sys.path.insert(0, r'C:\dev\dwisCOST\scripts\auto_settle')
import dbq  # noqa: E402

SRC = r'C:\dev\dwisCOST\docs\VINA_베트남어_미번역_리스트_261201.xlsx'
OUT = r'C:\dev\dwisCOST\docs\VINA_베트남어_미번역_문구_번역요청_261201.xlsx'

conn = pymssql.connect(**dbq.load_conn('VN'))
cur = conn.cursor()
cur.execute("SELECT KO_TEXT, VI_TEXT FROM DOI_I18N WHERE USE_YN='Y'")
full = {k.strip(): v for k, v in cur.fetchall() if k and v}
cur.execute("SELECT KO_WORD, VI_WORD FROM DOI_I18N_DICT WHERE USE_YN='Y' ORDER BY LEN(KO_WORD) DESC")
dic = [(k, v) for k, v in cur.fetchall() if k and v]
conn.close()
HANGUL = re.compile('[\uac00-\ud7a3]')


def tr_line(t):
    s = t.strip()
    if not s:
        return t
    if s in full:
        return full[s]
    if not HANGUL.search(s):
        return t
    for k, v in dic:
        if k in s:
            s = v.join(s.split(k))
    return s


def tr(t):
    if not isinstance(t, str):
        return t
    if t.strip() in full:
        return full[t.strip()]
    parts = re.split(r'(\r?\n|<br\s*/?>)', t)
    return ''.join(p if i % 2 else tr_line(p) for i, p in enumerate(parts))


def state(src, res):
    if src.strip() in full:
        return '문장 번역 있음(검수 필요)'
    if HANGUL.search(res or ''):
        return '한글 남음 → 번역 필요'
    if res == src:
        return '영문 그대로 → 번역 필요'
    return '단어 조합 번역 → 문장 번역 필요'


def clean(v):
    if not isinstance(v, str):
        return v
    v = re.sub(r'\s*\((?:DOI|UP|VN|TB)_[A-Za-z0-9_]+\)', '', v)
    v = re.sub(r'#tab-content-#\{[^}]*\}', '', v)
    v = re.sub(r'그리드:\s*\w+', '', v)
    v = re.sub(r'\bTAB\d{6}\w*', '', v)
    v = re.sub(r'\bC\d{7}TAB(\d+)\b', r'\1번째 탭', v)
    v = re.sub(r'^탭\s*$', '', v.strip())
    return re.sub(r'\s{2,}', ' ', v).strip(' ,')


src = openpyxl.load_workbook(SRC)
wb = openpyxl.Workbook()
HEAD = PatternFill('solid', fgColor='1F4E78')
INPUT = PatternFill('solid', fgColor='FFF2CC')
hf = Font(bold=True, color='FFFFFF')


def sheet(title, header, rows, widths, input_col=None):
    ws = wb.create_sheet(title)
    ws.append(header)
    for c in ws[1]:
        c.fill, c.font = HEAD, hf
        c.alignment = Alignment(wrap_text=True, vertical='center')
    for r in rows:
        ws.append(r)
    for i, w in enumerate(widths, 1):
        ws.column_dimensions[get_column_letter(i)].width = w
    for row in ws.iter_rows(min_row=2):
        for c in row:
            c.alignment = Alignment(wrap_text=True, vertical='top')
        if input_col:
            row[input_col - 1].fill = INPUT
    ws.freeze_panes = 'A2'
    ws.auto_filter.ref = ws.dimensions
    return ws


# 1) 번역 요청 문구 (중복 제거)
s5 = src['5.문구별 집계(번역 요청용)']
req = []
for r in s5.iter_rows(min_row=2, values_only=True):
    if not r[0]:
        continue
    res = tr(r[0])
    req.append([len(req) + 1, r[0], r[1], r[2], clean(r[4]), r[5], res, state(r[0], res), None])
sheet('1.번역 요청 문구',
      ['No', '원문(한글·영문)', '언어', '사용 건수', '사용 화면', '표시 형태',
       '참고: 현재 사전 적용 결과(기계 치환)', '상태', '베트남어 번역\n(VINA 작성)'],
      req, [6, 45, 10, 9, 45, 22, 45, 24, 45], input_col=9)

# 2) 화면별 위치 (1~3 시트 통합)
loc = []
for name, cols in (('1.알림·확인창 메시지', (1, 2, 3, 5)), ('2.팝업창 문구', (1, 2, 3, 5)),
                   ('3.화면 고정문구', (1, 2, 3, 5))):
    for r in src[name].iter_rows(min_row=2, values_only=True):
        if not r[3]:
            continue
        where = clean(r[2]) if name != '3.화면 고정문구' else clean(r[2])
        kind = r[5]
        loc.append([clean(r[1]), where or '', r[3], r[4], kind])
sheet('2.화면별 위치(참고)', ['화면명', '팝업·탭', '문구', '언어', '표시 위치'], loc, [30, 26, 50, 10, 26])

# 3) 서버 메시지 (아직 번역 경로 없음)
srv = []
for r in src['4.서버·DB 메시지'].iter_rows(min_row=2, values_only=True):
    if not r[2]:
        continue
    srv.append([clean(r[1]), r[2], r[3], '서버 처리 결과·오류' if 'Java' in (r[4] or '') else '결산 실행 처리 결과·오류', None])
sheet('3.서버 메시지(별도 개선)', ['화면명', '문구', '언어', '구분', '베트남어 번역\n(VINA 작성)'], srv,
      [30, 60, 10, 22, 45], input_col=5)

# 안내
ws = wb['Sheet']
ws.title = '안내'
info = [
    'VINA 원가시스템 베트남어 미번역 문구 — 번역 요청 (2026-12-01)',
    '',
    '■ 프로그램 수정(12/1 반영)',
    ' - 알림창(상단 알림·확인창·브라우저 알림), 팝업창(제목·라벨·안내문·버튼), 그리드(묶음 제목·합계행·조회 결과 없음 안내·엑셀 진행 문구)가',
    '   베트남어 선택 시 번역 사전을 거치도록 공통 처리를 수정했습니다.',
    ' - 다만 사전에 문장이 없으면 단어만 바뀐 문장(한글·베트남어 혼합)으로 보이므로, 아래 문구의 정식 번역이 필요합니다.',
    '',
    '■ 시트 안내',
    f' - 1.번역 요청 문구 ({len(req)}개): 화면에 나오는 문구(중복 제거). 노란 칸에 베트남어 번역을 작성해 주십시오.',
    '   "참고: 현재 사전 적용 결과"는 현재 사전으로 기계 치환한 결과이며 참고용입니다(어순·오역 검수 필요).',
    f' - 2.화면별 위치(참고) ({len(loc)}건): 각 문구가 어느 화면·팝업에서 나오는지 확인용.',
    f' - 3.서버 메시지(별도 개선) ({len(srv)}건): 파일 업로드·결산 실행 결과처럼 서버에서 내려오는 문구로, 이번 수정 범위 밖입니다.',
    '   번역을 주시면 별도로 반영 방법을 정해 적용하겠습니다.',
    '',
    '■ 기준',
    ' - 프로그램 소스 기준으로 추출했습니다. 데이터 값(제품명·코드명 등)과 메뉴명은 대상이 아닙니다.',
]
for line in info:
    ws.append([line])
ws.column_dimensions['A'].width = 130
ws['A1'].font = Font(bold=True, size=13)
wb.save(OUT)
print(OUT, len(req), len(loc), len(srv), '사전', len(full), len(dic))
from collections import Counter
print(Counter(r[7] for r in req))
