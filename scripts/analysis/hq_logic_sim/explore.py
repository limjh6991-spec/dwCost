import sys, collections, openpyxl, pymssql
sys.stdout.reconfigure(encoding='utf-8')
sys.path.insert(0, r'C:/dev/dwisCOST/scripts/auto_settle')
import dbq
def fx(v):
    if isinstance(v, str):
        try: return v.encode('latin1').decode('cp949')
        except Exception: return v
    return v
conn = pymssql.connect(autocommit=False, **dbq.load_conn('HQ'))
cur = conn.cursor()
def q(sql):
    cur.execute(sql); cols=[c[0] for c in cur.description]
    return [dict(zip(cols,[fx(v) for v in r])) for r in cur.fetchall()]
rows = q("select 도우모델, 구분, 배부방식, mat_class, 자재대분류, 원가자재분류, sum(배부금액) amt, max(환산량) hq, max(case when 배부방식<>'BOM' then 배부율 end) rate from doi_mat_cost where yyyymm='202610' and site='HQ' group by 도우모델, 구분, 배부방식, mat_class, 자재대분류, 원가자재분류")
byc = collections.defaultdict(float)
for r in rows: byc[(r['배부방식'], r['원가자재분류'])] += float(r['amt'])
for k,v in sorted(byc.items()): print(k, f'{v:,.0f}')
models = sorted({(r['도우모델'], r['구분']) for r in rows})
print(len(models), models)
# 카세트 관련 테이블?
for t in q("select name from sys.tables where name like '%CST%' or name like '%CASS%' or name like '%cassette%'"): print(t)
print(q("select MODEL, xy from DOI_MODEL_MAST where yyyymm='202610' and site='HQ'"))
conn.rollback(); conn.close()
