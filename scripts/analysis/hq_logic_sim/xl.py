import json, sys, openpyxl
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.utils import get_column_letter
d = json.load(open(sys.argv[1] + '/sim.json', encoding='utf-8')); R = d['rows']; NQ = d['newq']
out = sys.argv[2]
wb = openpyxl.Workbook(); H = Font(bold=True); F = PatternFill('solid', fgColor='DDEBF7'); W = PatternFill('solid', fgColor='FCE4D6')
def sheet(ws, head, rows, widths=None, numfmt='#,##0'):
    ws.append(head)
    for c in ws[ws.max_row]: c.font = H; c.fill = F; c.alignment = Alignment(wrap_text=True, vertical='center')
    for r in rows: ws.append(r)
    for row in ws.iter_rows(min_row=2):
        for c in row:
            if isinstance(c.value, float): c.number_format = numfmt
    for i, w in enumerate(widths or [], 1): ws.column_dimensions[get_column_letter(i)].width = w
    ws.freeze_panes = 'C2'
ws = wb.active; ws.title = '요약'
tot = lambda f, rs=R: sum(r[f] for r in rs)
idle = [r for r in R if r['무활동']]
lines = [
 ['본사(HQ) 202610 시산 — 재료비 투입기준·생산환산량 변경 (2026-12-01, 운영 DB 조회만, 변경 없음)'], [],
 ['기준 자료'], ['- 재료비: 재경그룹 11/30 송부 「10월 품목별투입조회(261107)」 245행 270,640,522원'],
 ['- 환산량: 같은 날 송부 「10월 재고수불부(261109)」 재고금액 시트(새 포멧, PF 전/후 구분) 53개 모델'],
 ['- 현행: CMS 운영 202610 결산값(재료비 배부·가공비 배부)'], [],
 ['시나리오'],
 ['A. 재료비만 변경: 원자재(필름·원장·카세트부품) = 투입조회 제품별 실투입 직과 / 약액·TRAY·부재료 기타 = 현행 공통 배부비율(현행 환산량 × 면적)'],
 ['B. 재료비 + 환산량 변경: A의 직과 + 간접은 새 환산량 × 면적. 가공비(UTG 부서)도 새 환산량 × 면적으로 다시 나눔'],
 ['   새 환산량 = 출고 + (PF전 기말재고 + 기타출고 + LOSS) × 50% + (PF후 기말재고 + 기타출고 + LOSS) × 90%'],
 ['   현행 환산량 = (입고 + 출고 + LOSS + RMA 재투입) ÷ 2 (재료비는 LOSS<0 제외)'],
 ['   면적 반영 여부는 재경그룹 확인 전이라 현행처럼 면적을 곱함. 카세트(VINA CST)·RMA 재투입 행은 현행 그대로라 대상에서 뺌'], [],
 ['합계 대조', '현행', 'A', 'B'],
 ['재료비 당월 배부(원)', tot('현재료비'), tot('A재료비'), tot('B재료비')],
 ['가공비 당월 배부(원, UTG)', tot('현가공비'), tot('현가공비'), tot('신가공비')],
 ['모델 간 이동액(증가분 합)', None, sum(max(r['A재료비'] - r['현재료비'], 0) for r in R), sum(max(r['B재료비'] + r['신가공비'] - r['현재료비'] - r['현가공비'], 0) for r in R)], [],
 ['투입조회 분류', '배부', '금액(원)']]
for k, v in sorted(d['bycls'].items(), key=lambda x: -x[1]):
    w, c = k.split('|'); lines.append([c, w, v])
lines += [[],
 ['주요 결과'],
 ['1) 재료비만 바꾸면(A) 총액은 같고 모델 간 이동은 약 722만 원. BOM 필름 배부와 실투입 차이: 818V 양산 −1,246만, 8136 −620만, 8197 −479만, 8196 +221만. TRAY가 간접으로 바뀌며 상당 부분 상쇄됨'],
 ['2) 환산량까지 바꾸면(B) 가공비 24.2억이 크게 재배분됨(이동 약 1.74억). 8196 +7,954만(기초재공 10,575개를 당월 완성 — 출고 전량 반영), 820A −4,118만, 820B −2,782만, 8136 −2,207만'],
 [f'3) 10월 입고·출고가 없는 모델 {len(idle)}개(기초재공이 그대로 남거나 LOSS만 있음)가 기말재공 × 90% 때문에 매월 가공비를 받음: 가공비 {tot("현가공비", idle):,.0f} → {tot("신가공비", idle):,.0f}원, 재료비 {tot("현재료비", idle):,.0f} → {tot("B재료비", idle):,.0f}원. 예: 7110 +1,465만, 8085 +1,334만, 8176 +1,218만, 7102 +1,035만'],
 ['   → 새 환산량은 평균법(기초 미차감)이라 오래 머문 재공이 매월 원가를 다시 받음. 비나와 같은 식이지만 본사는 정체 재공이 많아 영향이 큼. 기초재공 차감(선입선출식) 또는 당월 작업분만 반영할지 재경그룹 확인 필요'],
 ['4) LOSS가 마이너스(불량 R/W 회수)인 8176(PF후 −83)·0295·8213·824Y·824W·824Z는 환산량이 줄어듦. 824Y는 PF전 LOSS 580 / PF후 −514로 구간 간 이동이 LOSS에 섞여 있음 — 새 포멧 작성 기준 확인 필요'],
 ['5) 직과 결과 8202·0286은 10월 필름 실투입이 없어 필름 재료비 0(현행 BOM 배부 64.9만·37.6만)'],
 [], ['이 시산은 당월 배부액만 비교함. 재공 평가·제품 원가·매출원가까지의 영향은 체인 재실행 드라이런이 필요함(미실시)']]
for l in lines: ws.append(l)
ws['A1'].font = Font(bold=True, size=12)
for row in ws.iter_rows():
    for c in row:
        if isinstance(c.value, (int, float)) and not isinstance(c.value, bool): c.number_format = '#,##0'
ws.column_dimensions['A'].width = 34; ws.column_dimensions['B'].width = 16; ws.column_dimensions['C'].width = 16; ws.column_dimensions['D'].width = 16
ws2 = wb.create_sheet('모델별 비교')
head = ['모델', '구분', '10월 입·출고 없음', '현행 환산량(재료비)', '새 환산량', '현행 BOM 배부', '현행 공통 배부', '현행 재료비', '직과(투입조회)',
        'A 간접', 'A 재료비', 'A−현행', 'B 간접', 'B 재료비', 'B−현행', '현행 가공비', 'B 가공비', '가공비 차이', '현행 재료+가공', 'B 재료+가공', '합계 차이', '차이율']
rows = []
for r in sorted(R, key=lambda r: -abs(r['B재료비'] + r['신가공비'] - r['현재료비'] - r['현가공비'])):
    c = r['현재료비'] + r['현가공비']; n = r['B재료비'] + r['신가공비']
    rows.append([r['model'], r['구분'], '예' if r['무활동'] else '', float(r['현환산']), float(r['신환산']), float(r['현BOM']), float(r['현공통']), float(r['현재료비']), float(r['직접']),
                 float(r['A간접']), float(r['A재료비']), float(r['A재료비'] - r['현재료비']), float(r['B간접']), float(r['B재료비']), float(r['B재료비'] - r['현재료비']),
                 float(r['현가공비']), float(r['신가공비']), float(r['신가공비'] - r['현가공비']), float(c), float(n), float(n - c), (n - c) / c if c else None])
sheet(ws2, head, rows, [8, 6, 9] + [13] * 19)
for row in ws2.iter_rows(min_row=2):
    row[21].number_format = '0.0%'; row[3].number_format = row[4].number_format = '#,##0.0'
    if row[2].value == '예':
        for c in row: c.fill = W
ws2.append([]); ws2.append(['합계', None, None] + [sum(r[i] for r in rows if isinstance(r[i], float)) for i in range(3, 21)])
for c in ws2[ws2.max_row]: c.font = H; c.number_format = '#,##0'
ws3 = wb.create_sheet('새 환산량 내역')
rows = [[k, v['구분'], v['IN'], v['OUT'], v['EOH전'], v['EOH후'], v['LOSS전'], v['LOSS후'], v['타출전'], v['타출후'], v['신환산']] for k, v in NQ.items()]
sheet(ws3, ['도우코드', '구분', '입고', '출고', '기말 PF전', '기말 PF후', 'LOSS PF전', 'LOSS PF후', '기타출고 PF전', '기타출고 PF후', '새 환산량'], [[x if not isinstance(x, (int, float)) else float(x) for x in r] for r in rows], [10, 6] + [11] * 9, '#,##0.0')
wb.save(out); print('saved', out)
