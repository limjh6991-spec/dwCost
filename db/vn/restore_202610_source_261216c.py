"""VINA 202610 원천을 결산 때 엑셀(11/10 적재분)로 되돌리는 SQL 생성.
   사용: python -I gen_oct_restore.py <엑셀폴더> <q38.out(컬럼형·계정명)> <출력.sql>
   - 12/09 API 재적재분은 *_bak261216c 로 보관 후 삭제, 엑셀 행 다시 입력 (load_vn_month 와 같은 변환)
   - 재공 수불은 엑셀 → 스테이징(REQUEST_ID EXCEL-WIP-202610-R) → UP_VN_IF_XFORM_WIP_SUBUL, 끝나면 그 스테이징 행 삭제
"""
import sys, types, datetime, decimal, collections
sys.stdout.reconfigure(encoding='utf-8')
sys.modules['pymssql'] = types.ModuleType('pymssql')
sys.path.insert(0, 'C:/dev/dwisCOST/scripts/auto_settle')
import load_vn_month as L
import vn_wip_excel as W

FOLDER, COLS, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
YM, WD, BAK = '202610', '20261031', '_bak261216c'

# q38.out: [1] 컬럼형, [2] 계정명(결산 DOI_ACCT_EXPEN)
types_ = collections.defaultdict(dict); names = {}; sec = 0
for l in open(COLS, encoding='utf-8').read().split('\n'):
    if l.startswith('### '):
        sec += 1; continue
    p = [x.strip() for x in l.split(' | ')]
    if sec == 1 and len(p) == 3 and p[0] != 't':
        types_[p[0]][p[1]] = p[2]
    elif sec == 2 and len(p) == 2 and p[0] != 'ACCT':
        names[p[0]] = p[1]

class Cur:  # same_name_rows 가 table_cols(cur, table) 로 컬럼형을 읽는다
    def execute(self, sql, args): self.t = args[0]
    def fetchall(self): return list(types_[self.t].items())

def lit(v):
    if v is None: return 'NULL'
    if isinstance(v, bool): return '1' if v else '0'
    if isinstance(v, (int, float, decimal.Decimal)): return str(v)
    if isinstance(v, datetime.datetime): return "'" + v.strftime('%Y-%m-%d %H:%M:%S') + "'"
    if isinstance(v, datetime.date): return "'" + v.strftime('%Y-%m-%d') + "'"
    return "N'" + str(v).replace("'", "''") + "'"

def inserts(table, rows):
    if not rows: return ''
    cols = list(rows[0])
    head = f"INSERT INTO {table} ({','.join('[' + c + ']' for c in cols)}) VALUES\n"
    out = []
    for i in range(0, len(rows), 500):
        out.append(head + ',\n'.join('(' + ','.join(lit(r[c]) for c in cols) + ')' for r in rows[i:i + 500]) + ';')
    return '\n'.join(out)

cur = Cur()
F = lambda pat: L.find(FOLDER, pat)
dept = L.dept_cost_rows(F("2. *수익_비용조회*.xlsx"), YM, names)
etc = L.same_name_rows(cur, "DOI_VN_ETC_INOUT", F("3. *기타입출고금액조회*.xlsx"), YM)
stk = L.same_name_rows(cur, "DOI_VN_STOCK_DETAIL", F("3. *재고금액상세조회*.xlsx"), YM, {
    "재고수량(A)": "재고수량A", "결산 후 재고수량(B)": "결산후재고수량B", "차이수량(A-B)": "차이수량A_B",
    "재고금액(C)": "재고금액C", "결산 후 재고금액(D)": "결산후재고금액D", "차이금액(C-D)": "차이금액C_D"})
inp = L.same_name_rows(cur, "DOI_VN_MAT_INPUT", F("10. *품목별투입조회*.xlsx"), YM)
inv = L.invoice_rows(F("4. *수출매출품목조회*.xlsx"), YM)
wip = W.read_rows(F("6. *CMS_WIP_FN*.xlsx"), WD)
fgs_path = F("6. *FGS Inventory*.xlsx")
for r in etc + stk + inp:
    r['edit_user'] = 'EXCEL_RELOAD'
print('부서비용', len(dept), '기타입출고', len(etc), '재고상세', len(stk), '투입', len(inp), '매출', len(inv), '재공', len(wip))

TABLES = [("doi_dept_cost", "yyyymm='202610' AND site='VN'"), ("DOI_VN_ETC_INOUT", "yyyymm='202610'"),
          ("DOI_VN_STOCK_DETAIL", "yyyymm='202610'"), ("DOI_VN_MAT_INPUT", "yyyymm='202610'"),
          ("doi_vn_stock_resc", "yyyymm='202610'"), ("doi_invoice_resc", "yyyymm='202610' AND site='VN'"),
          ("doi_vn_prod_resc", "yyyymm='202610'"), ("DOI_MATL_RESC", "yyyymm='202610' AND site='VN'")]
parts = []
# 1) API 재적재분 보관 → 삭제
for t, w in TABLES:
    parts.append(f"IF OBJECT_ID('{t}{BAK}') IS NOT NULL DROP TABLE {t}{BAK};\nSELECT * INTO {t}{BAK} FROM {t} WHERE {w};\nDELETE FROM {t} WHERE {w};")
# 2) 재공 수불: 스테이징 → 변환 → 스테이징 행 삭제
fields = list(wip[0].keys())
wrows = [dict({"SITE": "VN", "SEL_CODE": "ACTUAL", "LOAD_DTTM": datetime.datetime.now(), "REQUEST_ID": "EXCEL-WIP-202610-R"}, **d) for d in wip]
parts.append(inserts("DOI_VN_IF_WIP_SUBUL", wrows) + "\nEXEC UP_VN_IF_XFORM_WIP_SUBUL '202610', 'ACTUAL', 'VN';\n"
             "DELETE FROM DOI_VN_IF_WIP_SUBUL WHERE REQUEST_ID='EXCEL-WIP-202610-R';")
# 3) 엑셀 6종
for t, rows in (("doi_dept_cost", dept), ("DOI_VN_ETC_INOUT", etc), ("DOI_VN_STOCK_DETAIL", stk), ("DOI_VN_MAT_INPUT", inp), ("doi_invoice_resc", inv)):
    parts.append(inserts(t, rows))
open(OUT, 'w', encoding='utf-8', newline='\n').write('\n--;\n'.join(parts) + '\n')

# 제품수불은 재공 division 이 필요해 SQL 안에서 만든다 → 엑셀 행(코드·숫자)을 그대로 넘기고 division 은 조인
import openpyxl
ws = openpyxl.load_workbook(fgs_path, data_only=True).worksheets[0]
names26 = ["BOH", "IN_NORMAL_LAST", "IN_NORMAL_THIS", "IN_RW_BACKSHIP_SORT", "IN_RW_BACKSHIP_PFRW", "IN_RW_BACKSHIP_PLRW",
           "IN_RW_WHRET_SORT", "IN_RW_WHRET_PFRW", "IN_RW_WHRET_PLRW", "T_INPUT", "ETCIN_RMA", "ETCIN_SEMI_PAID", "ETCIN_SEMI_FREE",
           "ETCIN_ETC", "ETCIN_TOTAL", "OUT_SHIP_A_PAID", "OUT_SHIP_A_FREE", "OUT_SHIP_B", "T_OUTPUT", "ETCOUT_RESORT",
           "ETCOUT_REWORK", "ETCOUT_FREESALE", "ETCOUT_ETC", "ETCOUT_TOTAL", "LOSS", "EOH_WH0006"]
vals = []
for r in ws.iter_rows(values_only=True):
    if r[2] not in ("MP", "R&D") or not r[1]: continue
    code = str(r[1]).strip()
    nums = [str(L.to_num(r[3 + i]) or 0) for i in range(len(names26))]
    vals.append("(N'" + code.replace("'", "''") + "'," + ",".join(nums) + ")")
cols = ",".join(names26)
sql = (f"SELECT * INTO #fgs FROM (VALUES\n" + ",\n".join(vals) + f"\n) v(도우코드,{cols});\n"
       f"INSERT INTO doi_vn_stock_resc (yyyymm, sel_code, 도우코드, division, {cols}, VERIFY, EDIT_USER, EDIT_DT)\n"
       f"SELECT '202610','ACTUAL', f.도우코드, COALESCE((SELECT MAX(division) FROM doi_vn_prod_resc p WHERE p.yyyymm='202610' AND p.sel_code='ACTUAL' AND p.도우코드=f.도우코드),"
       f" CASE WHEN RIGHT(f.도우코드,1)='P' THEN 'MP' ELSE 'R&D' END), {cols}, 0, 'EXCEL_RELOAD', GETDATE() FROM #fgs f;\nDROP TABLE #fgs;")
with open(OUT, 'a', encoding='utf-8', newline='\n') as fp:
    fp.write('--;\n' + sql + '\n')
print('제품수불', len(vals), 'OK', OUT)
