"""VINA API 오류 리스트 엑셀 (비나 송부 가능 — 내부 프로그램·DB 이름 없음)"""
import sys

import openpyxl
import pymssql
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter

sys.stdout.reconfigure(encoding='utf-8')
sys.path.insert(0, r'C:\dev\dwisCOST\scripts\auto_settle')
import dbq  # noqa: E402

OUT = r'C:\dev\dwisCOST\docs\VINA_API_오류_리스트_261201.xlsx'

# key, API명, 원천, 화면 반영(변환) 여부, 사용 화면/용도
APIS = [
    ('ACCOUNT', '계정코드', 'ERP', True, '계정 기준정보'),
    ('ACCLANG', '언어별 계정항목', 'ERP', False, '계정명 다국어(수신만, 화면 반영 처리 없음)'),
    ('DEPT', '부서코드', 'ERP', True, '부서 기준정보'),
    ('ITEM', '품목(면적기준 정보)', 'ERP', True, '면적기준 정보'),
    ('MATERIAL', '자재코드', 'ERP', True, '자재 기준정보'),
    ('PROCESS', '공정', 'ERP', False, '공정 기준정보(수신만)'),
    ('DEPT_COST', '부서별 계정별 비용', 'ERP', True, '제조경비'),
    ('ITEM_INPUT', '품목별 투입조회', 'ERP', True, '재료비 투입'),
    ('EXP_CLAIM', '수출 Claim', 'ERP', True, 'RMA(재투입)'),
    ('ITEM_PROC_MAT', '제품별 공정별 소요자재', 'ERP', True, 'BOM'),
    ('ETC_INOUT', '기타입출고 금액', 'ERP', True, '기타입출고'),
    ('STOCK_DETAIL', '재고금액 상세', 'ERP', True, '자재 재고'),
    ('WH_STOCK_SUM', '창고별 수불집계', 'ERP', False, '수신만(화면 반영 처리 없음)'),
    ('BIZ_STOCK_SUM', '사업단위별 수불집계', 'ERP', False, '수신만(화면 반영 처리 없음)'),
    ('EXP_SALES', '수출매출 품목', 'ERP', True, '수출매출·제품별 손익·총원가'),
    ('EXP_PERMIT', '수출신고필증', 'ERP', False, '수신만(화면 반영 처리 없음)'),
    ('WIP_SUBUL', '재공 수불', 'MES', True, '재공 수불'),
    ('FG_SUBUL', '제품 수불', 'MES', True, '제품 수불'),
]

conn = pymssql.connect(**dbq.load_conn('VN'))
cur = conn.cursor()
last = {}
for k, *_ in APIS:
    cur.execute(f'SELECT CONVERT(varchar(16), MAX(LOAD_DTTM), 120), COUNT(*) FROM DOI_VN_IF_{k}')
    last[k] = cur.fetchone()
conn.close()

PROBLEM = {
    'ITEM': ('9월 면적기준 정보에 10월 등록 품목 52건이 들어감(9월 검증 오류 건)', '수정 완료(11/5) — 결산월까지 등록된 품목만 반영. 원가 영향 없음'),
    'ETC_INOUT': ('8월 부재료비 27,779.41 누락 — API 자료의 입출고 구분이 베트남어(Xuất kho)라 출고로 인식 못 함', '수정 완료(10/28) — 베트남어 구분값 인식, 8월 재결산'),
    'FG_SUBUL': ('8월 제품 기타출고 중복 계산(매출원가 마이너스 모델 발생) — 기타출고 값이 항목이 아니라 합계로 들어옴 / 반제품 유상·무상 입고 미제공', '수정 완료(10/29) — 기타 = 합계 − 재검사·재작업·무상매출, 반제품 수량 보완'),
    'EXP_SALES': ('6~8월 수출매출이 지워져 제품별 손익계산서·총원가가 빈 화면 — 자료가 없는 상태로 API 반영이 다시 실행됨', '복구 완료(11/23) — 결산 엑셀로 재적재. 재발 방지 미적용(아래 ⚠)'),
    'EXP_CLAIM': ('정상 수신 기록 없음(0건). 원천 단가 항목을 실제 값으로 확인 못 함', 'RMA는 엑셀 값으로 처리 중. API 실호출 확인 필요'),
    'MATERIAL': ('마지막 수신 9/8 이후 없음', '자재 변경 시 재수신 필요 여부 확인'),
    'DEPT_COST': ('마지막 수신 9/7 이후 없음(이후 월은 엑셀 업로드 사용)', '월 결산 시 API 사용 여부 확인'),
}
RISK = ('API가 0건을 돌려주거나 다른 월 자료가 들어 있어도 해당 월 기존 자료를 지운 뒤 다시 넣음 → 그 달 자료가 비게 됨',
        '미적용 — 0건이면 반영하지 않도록 막는 수정 필요')

wb = openpyxl.Workbook()
HEAD = PatternFill('solid', fgColor='1F4E78')
WARN = PatternFill('solid', fgColor='FCE4D6')
hf = Font(bold=True, color='FFFFFF')


def sheet(title, header, rows, widths, warn_col=None):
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
        if warn_col and row[warn_col - 1].value and str(row[warn_col - 1].value).startswith(('미', '⚠')):
            for c in row:
                c.fill = WARN
    ws.freeze_panes = 'A2'
    ws.auto_filter.ref = ws.dimensions
    return ws


# 1. API별 현황
rows = []
for i, (k, name, src, xf, use) in enumerate(APIS, 1):
    dt, n = last[k]
    prob, act = PROBLEM.get(k, ('', ''))
    if xf and k not in ('ACCOUNT', 'ITEM'):
        prob = (prob + '\n' if prob else '') + '⚠ ' + RISK[0]
        act = (act + '\n' if act else '') + RISK[1]
    status = '확인 필요' if k in ('EXP_CLAIM', 'MATERIAL', 'DEPT_COST') else ('수정 완료' if k in PROBLEM else '이상 기록 없음')
    rows.append([i, name, src, use, '예' if xf else '아니오(수신만)', dt or '수신 기록 없음', n, prob, act, status])
sheet('1.API별 현황', ['No', 'API', '원천', '사용처', '화면 자동 반영', '마지막 정상 수신', '수신 건수', '확인된 문제', '조치', '상태'],
      rows, [5, 22, 7, 26, 13, 17, 9, 60, 48, 13])

# 2. 오류 이력
hist = [
    ['2026-10-28', '기타입출고 금액(ERP)', '8월 제조경비 집계표 부재료비 0 (27,779.41 누락)', 'API 자료의 입출고 구분이 베트남어(Xuất kho)로 들어와 출고로 인식 못 함', '베트남어 구분값 인식 추가, 8월 재결산 — 부재료비·당기총제조원가 명세서와 일치', '완료'],
    ['2026-10-29', '제품 수불(MES)', '8월 제품 기타입고/기타출고 금액 오류, 717CD 매출원가 마이너스', '기타출고 값이 항목별이 아닌 합계라 중복 차감 / 반제품 유상·무상 입고가 API에 없음', '기타 = 합계 − 재검사·재작업·무상매출, 반제품 수량 보완, 8월 보정·재결산', '완료'],
    ['2026-11-05', '품목(ERP)', '9월 API 검증: ERP보다 CMS 품목이 많음(353 vs 301)', 'API는 호출 시점 전체 품목을 주는데 등록일 조건이 없어 10월 등록 품목 52건이 9월에 들어감', '결산월까지 등록된 품목만 반영, 9월 52건 정리. 원가 영향 없음', '완료'],
    ['2026-11-23', '수출매출 품목(ERP)', '6~8월 제품별 손익계산서·총원가 빈 화면', '자료가 없는 상태로 API 반영이 다시 실행되어 해당 월 수출매출이 지워짐', '결산 엑셀로 6~8월 재적재(결산 금액 영향 없음)', '복구 완료 / 재발 방지 필요'],
    ['2026-11-02', '수출 Claim(ERP)', 'RMA 원천 단가를 API 값으로 확인 못 함', 'Claim API 정상 수신 기록 없음', 'RMA 금액은 엑셀 단가로 처리', 'API 실호출 확인 필요'],
]
sheet('2.오류 발생 이력', ['확인일', 'API', '증상', '원인', '조치', '상태'], hist, [12, 22, 40, 50, 50, 18])

# 3. 실행 시 오류 메시지 대응표
msgs = [
    ['마감된 월입니다 (YYYYMM / VN).', '마감된 월에 API를 실행', '정상 차단(마감 자료 보호). 재수신이 필요하면 마감 해제 후 실행', '사용자'],
    ['API 호출 실패: ERP 오류(…): 권한 … [보낸값 serviceSeq=…] [ERP원문 Result: …]', 'ERP가 권한·조건 오류를 돌려줌', 'ERP 화면 사용 권한·OpenAPI 등록 확인. 메시지 원문을 그대로 전달 바람', 'VINA IS&S'],
    ['API 호출 실패: MES 오류(코드): 메시지', 'MES가 오류를 돌려줌(success=false)', 'MES 측 확인. 메시지 원문 전달 바람', 'VINA MES'],
    ['API 호출 실패: 응답 본문이 비어 있음', 'ERP/MES가 빈 응답을 보냄', '조회 조건(월)·원천 서버 상태 확인', 'VINA IS&S / 바이너리소프트'],
    ['API 호출 실패: Connect timed out / Read timed out / Connection refused', 'CMS 서버에서 ERP/MES 서버 접속 불가 또는 응답 지연(2분 초과)', '서버 간 네트워크·방화벽, 원천 서버 가동 확인. 대량 조회는 재시도', 'VINA IS&S'],
    ['API 호출 실패: ERP 인증정보 미설정 / base-url 미설정', 'CMS 서버에 ERP 접속 설정이 없음', '서버 설정 확인', '바이너리소프트'],
    ['API 호출 중 오류가 발생했습니다.', '서버 응답 자체를 받지 못함(세션 만료·서버 중단 등)', '재로그인 후 재시도, 계속되면 시각과 함께 전달', '사용자 / 바이너리소프트'],
    ['(오류 없이) 0건 수신·적재되었습니다.', '해당 월 자료가 원천에 없음', '⚠ 이 경우 해당 월 기존 자료가 비워짐 — 자료 확인 전 실행 자제, 재발 방지 수정 예정', '사용자 / 바이너리소프트'],
]
sheet('3.실행 오류 메시지 대응', ['화면 메시지', '발생 상황', '확인·조치', '조치 주체'], msgs, [60, 38, 55, 20])

ws = wb['Sheet']
ws.title = '요약'
lines = [
    'VINA CMS API 오류 리스트 (2026-12-01)',
    '',
    '■ 기준',
    ' - CMS 서버는 API 실행 오류 이력을 따로 저장하지 않아, ① DB에 남은 API별 마지막 정상 수신 기록 ② 결산·검증 중 확인된 오류 이력 ③ 실행 시 나올 수 있는 오류 메시지를 정리했습니다.',
    ' - 실제로 VINA에서 본 오류 화면(메시지 원문·메뉴·실행 시각·대상 월)을 주시면 이 목록과 대조해 원인을 확인하겠습니다.',
    '',
    '■ 주요 내용',
    f' - VN API 18개 중 화면 자동 반영 13개, 수신만 하는 API 5개.',
    ' - 지금까지 확인·수정한 API 오류 4건(기타입출고 베트남어 구분값, 제품 수불 기타출고 합계, 품목 등록월, 수출매출 삭제 복구).',
    ' - 확인 필요 3건: 수출 Claim(정상 수신 기록 없음), 자재코드·부서별 계정별 비용(9월 초 이후 수신 기록 없음).',
    ' - ⚠ 재발 방지 필요: 화면 자동 반영 API 13개 중 11개(계정코드·품목 제외)는 API가 0건을 돌려줘도 해당 월 기존 자료를 지우고 다시 넣습니다(6~8월 수출매출 삭제 원인). 0건이면 반영하지 않도록 수정이 필요합니다.',
    ' - 오류 메시지는 한국어·영어 원문으로 나오며 베트남어로 번역되지 않습니다.',
]
for line in lines:
    ws.append([line])
ws.column_dimensions['A'].width = 140
ws['A1'].font = Font(bold=True, size=13)
wb.save(OUT)
print(OUT)
for r in rows:
    print(r[1], '|', r[5], r[6], '|', r[9])
