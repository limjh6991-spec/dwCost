"""VINA 202610 CAPA(76.93%) 반영 영향 드라이런 — 항상 ROLLBACK"""
import sys, os
sys.path.insert(0, r"C:\dev\dwisCOST\scripts\auto_settle")
import pymssql, dbq
sys.stdout.reconfigure(encoding="utf-8")
YM = "202610"; RATE = 0.7693
CHAIN = ["UP_VN_ACCT_EXPEN", "UP_VN_EXPN_INPUT", "UP_VN_MAT_COST_NEW", "UP_VN_COST_BOH", "UP_VN_COST_UNIT", "UP_VN_STOCK_BOH_NEW",
         "UP_VN_RSRW", "UP_VN_WIP_EVAL_NEW", "UP_VN_STOCK_COST_NEW", "UP_VN_SALE_COST_NEW", "UP_VN_SMCE_COST_NEW"]
EOH = "EOH_LINE_WIP_전_AMT+EOH_LINE_WIP_후_AMT+EOH_LINE_FGS_전_AMT+EOH_LINE_FGS_후_AMT+EOH_B_WIP_전_AMT+EOH_B_WIP_후_AMT+EOH_B_FGS_전_AMT+EOH_B_FGS_후_AMT"
M = {
 "제조경비(AA)": "SELECT SUM(ACCT_AMT) FROM DOI_ACCT_EXPEN WHERE yyyymm=%s AND site='VN' AND sel_code='ACTUAL' AND ACCT_CLASS='AA'",
 "투입(expn_matl)": "SELECT SUM(투입금액) FROM doi_expn_matl WHERE yyyymm=%s AND site='VN' AND sel_code='ACTUAL'",
 "재공 출고": "SELECT SUM(OUTPUT_A_AMT) FROM doi_vn_cost WHERE yyyymm=%s AND site='VN'",
 "재공 기타출고·LOSS": "SELECT SUM(ETCOUT_CODE_전_AMT+ETCOUT_CODE_후_AMT+ETCOUT_SEMI_PAID_전_AMT+ETCOUT_SEMI_PAID_후_AMT+ETCOUT_SEMI_FREE_전_AMT+ETCOUT_SEMI_FREE_후_AMT+ETCOUT_ETC_전_AMT+ETCOUT_ETC_후_AMT+LOSS_전_AMT+LOSS_후_AMT) FROM doi_vn_cost WHERE yyyymm=%s AND site='VN'",
 "재공 기말": f"SELECT SUM({EOH}) FROM doi_vn_cost WHERE yyyymm=%s AND site='VN'",
 "제품 입고": "SELECT SUM(T_INPUT_AMT) FROM doi_vn_stco WHERE yyyymm=%s",
 "매출원가(T_OUTPUT)": "SELECT SUM(T_OUTPUT_AMT) FROM doi_vn_stco WHERE yyyymm=%s",
 "제품 기타출고": "SELECT SUM(ETCOUT_TOTAL_AMT) FROM doi_vn_stco WHERE yyyymm=%s",
 "제품 LOSS": "SELECT SUM(LOSS_AMT) FROM doi_vn_stco WHERE yyyymm=%s",
 "제품 기말": "SELECT SUM(EOH_WH0006_AMT) FROM doi_vn_stco WHERE yyyymm=%s",
 "판관비 배부": "SELECT SUM(DIST_AMT) FROM doi_smce_cost WHERE yyyymm=%s AND site='VN'",
}
def q(c, s, p=()):
    c.execute(s, p); return c.fetchall()
def drain(c):
    while True:
        if c.description: c.fetchall()
        if not c.nextset(): break
def snap(c):
    return {k: float(q(c, s, (YM,))[0][0] or 0) for k, s in M.items()}
def model_cogs(c):
    return {r[0]: float(r[1] or 0) for r in q(c, "SELECT 도우코드, SUM(T_OUTPUT_AMT) FROM doi_vn_stco WHERE yyyymm=%s GROUP BY 도우코드", (YM,))}
def run(c):
    for p in CHAIN:
        c.execute(f"EXEC {p} %s, 'VN', 'ACTUAL'", (YM,)); drain(c)
        if q(c, "SELECT @@TRANCOUNT")[0][0] == 0: raise SystemExit(p + " 트랜잭션 끊김")
conn = pymssql.connect(autocommit=False, **dbq.load_conn("VN")); c = conn.cursor()
try:
    print("마감:", q(c, "SELECT IS_CLOSED FROM DOI_CLOSING_MONTH WHERE YYYYMM=%s", (YM,)))
    c.execute("BEGIN TRAN")
    a = snap(c); ma = model_cogs(c)
    run(c); b = snap(c)
    c.execute("""UPDATE DOI_DEPT_COST SET 차변금액 = ROUND(차변금액*%s,2)
        WHERE yyyymm=%s AND site='VN' AND 비용구분=N'제조' AND (계정코드='6273110' OR 계정코드 LIKE '62741%%' OR 계정코드 LIKE '6274[2-9]%%')""", (RATE, YM))
    print("수정 행:", c.rowcount)
    run(c); d = snap(c); md = model_cogs(c)
    print(f"{'항목':<16}{'현재':>16}{'재실행(대조)':>16}{'CAPA반영':>16}{'차이':>16}")
    for k in M:
        print(f"{k:<16}{a[k]:>16,.2f}{b[k]:>16,.2f}{d[k]:>16,.2f}{d[k]-b[k]:>16,.2f}")
    diff = sorted(((m, md.get(m, 0) - ma.get(m, 0)) for m in set(ma) | set(md)), key=lambda x: x[1])
    print("매출원가 감소 상위 모델:", [(m, round(v, 2)) for m, v in diff[:10]])
    print("모델 수(매출원가 변동):", sum(1 for _, v in diff if abs(v) > 0.01))
finally:
    conn.rollback(); conn.close(); print("### ROLLBACK")
