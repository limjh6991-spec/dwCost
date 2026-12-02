import sys, collections, openpyxl, pymssql, json
sys.stdout.reconfigure(encoding='utf-8')
sys.path.insert(0, r'C:/dev/dwisCOST/scripts/auto_settle')
import dbq
D = r'C:/dev/dwisCOST/docs/1130_로직변경자료/'
def fx(v):
    if isinstance(v, str):
        try: return v.encode('latin1').decode('cp949')
        except Exception: return v
    return float(v) if v is not None and not isinstance(v,(int,str)) else v
# 1. 투입조회
ws = openpyxl.load_workbook(D+'재료비/2. 10월 품목별투입조회(261107).xlsx', data_only=True).active
inp = []
for r in ws.iter_rows(min_row=4, values_only=True):
    if not r[1]: continue
    pname, pno, _, mname, mno, _, qty, _, amt, acct, pcls, mcls = r
    amt = float(amt or 0)
    if mcls == '제품': cls, way = '제외(제품 재투입)', '-'
    elif mcls in ('원자재','원재료'):
        if 'VINA' in (pname or ''): cls = '카세트부품'
        elif 'AS' in (mname or '') or 'CBG' in (mname or ''): cls = '원장'
        elif 'PF' in (mname or ''): cls = '필름'
        else: cls = '원자재-기타(규칙 밖)'
        way = '직접'
    elif mcls == '약액': cls, way = '약액', '간접'
    elif mcls in ('부자재','부재료'):
        cls = 'TRAY' if 'TRAY' in (mname or '').upper() else '부재료-기타'
        way = '간접'
    else: cls, way = '미분류:'+str(mcls), '?'
    inp.append(dict(pname=pname, pno=pno, mname=mname, mno=mno, amt=amt, cls=cls, way=way, mcls=mcls))
bycls = collections.defaultdict(float)
for x in inp: bycls[(x['way'], x['cls'])] += x['amt']
print('투입조회 분류:', {f'{k[0]}/{k[1]}': round(v) for k,v in bycls.items()}, '합계', round(sum(bycls.values())))
# 2. 새 포멧 환산량
ws = openpyxl.load_workbook(D+'생산실적/2. 10월 재고수불부(261109).xlsx', data_only=True)['재고금액']
newq = {}
for r in ws.iter_rows(min_row=5, values_only=True):
    if not r[2] or r[1] not in ('양산','개발'): continue
    n = lambda i: float(r[i] or 0)
    newq[r[2].strip()] = dict(구분=r[1], OUT=n(10), EOH전=n(41), EOH후=n(42), LOSS전=n(12), LOSS후=n(13), 타출전=n(27), 타출후=n(28), IN=n(9),
        신환산=n(10) + (n(41)+n(27)+n(12))*0.5 + (n(42)+n(28)+n(13))*0.9)
# 3. DB (읽기 전용)
conn = pymssql.connect(autocommit=False, **dbq.load_conn('HQ')); cur = conn.cursor()
def q(sql):
    cur.execute(sql); cols=[c[0] for c in cur.description]
    return [dict(zip(cols,[fx(v) for v in r])) for r in cur.fetchall()]
cm = q("select 도우모델, 구분, 배부방식, 원가자재분류, sum(배부금액) amt, max(환산량) hq, max(case when 배부방식='공통' then 배부율 end) rate from doi_mat_cost where yyyymm='202610' and site='HQ' and sel_code='ACTUAL' group by 도우모델, 구분, 배부방식, 원가자재분류")
sub = q("select 도우코드, 도우모델, 구분, sum(IN_MONTH) i, sum(OUT_MONTH) o, sum(LOSS_MONTH) l, sum(isnull(기타입고_RMA_RW,0)) r from V_DOI_PROD_SUBUL where yyyymm='202610' and site='HQ' and sel_code='ACTUAL' group by 도우코드, 도우모델, 구분")
xy = {r['MODEL']: r['xy'] for r in q("select MODEL, xy from DOI_MODEL_MAST where yyyymm='202610' and site='HQ'")}
fab = q("select model, 구분, sum([in]) amt from doi_expen_matl where yyyymm='202610' and site='HQ' and sel_code='ACTUAL' group by model, 구분")
conn.rollback(); conn.close()
code2key = {}
hq_m = collections.defaultdict(float); hq_f = collections.defaultdict(float); act = collections.defaultdict(float)
for s in sub:
    kk = ('818VT' if s['도우코드']=='818VT' else s['도우모델'], s['구분'])
    code2key[s['도우코드']] = kk
    hq_m[kk] += (s['i'] + s['o'] + max(s['l'], 0) + s['r']) / 2
    hq_f[kk] += (s['i'] + s['o'] + s['l'] + s['r']) / 2
    act[kk] += abs(s['i']) + abs(s['o'])
cur_mat = collections.defaultdict(lambda: collections.defaultdict(float)); rate = {}; hq = {}
for r in cm:
    k = (r['도우모델'], r['구분'])
    cur_mat[k][r['배부방식']+'/'+r['원가자재분류']] += r['amt']
    if r['rate'] is not None: rate[k] = r['rate']
    hq[k] = r['hq']
fabm = collections.defaultdict(float); fab_other = collections.defaultdict(float)
for r in fab:
    if len(r['model']) <= 5: fabm[(r['model'], r['구분'])] += r['amt']
    else: fab_other[r['model']] += r['amt']
print('가공비 UTG 합계', round(sum(fabm.values())), '기타(카세트 등)', {k: round(v) for k,v in fab_other.items()})
# 4. 시산
keys = set(cur_mat) | {code2key.get(c, (c,'?')) for c in newq}
direct = collections.defaultdict(lambda: collections.defaultdict(float)); unmatched = collections.defaultdict(float)
for x in inp:
    if x['way'] != '직접': continue
    k = code2key.get(x['pno'])
    if not k: unmatched[x['pno']] += x['amt']; continue
    direct[k][x['cls']] += x['amt']
print('제품번호 매칭 실패(직접):', dict(unmatched))
pool = {c: v for (w, c), v in bycls.items() if w == '간접'}
pool_tot = sum(pool.values())
# 신규 가중치: 신환산량 × 면적
neww = {}
for code, d in newq.items():
    k = code2key.get(code)
    if not k: print('새 포멧 코드 매칭 실패', code); continue
    m = '818V' if k[0] == '818VT' else k[0]
    neww[k] = neww.get(k, 0) + d['신환산'] * xy.get(m, 0)
    if m not in xy: print('면적 없음', m)
nw_tot = sum(neww.values())
rate = {k: sum(v for kk, v in cur_mat[k].items() if kk.startswith('공통')) for k in cur_mat}
rate_tot = sum(rate.values())
print('현행 공통배부율 합', rate_tot)
out = []
for k in sorted(keys | set(neww)):
    cur_tot = sum(cur_mat[k].values())
    dsum = sum(direct[k].values())
    a = dsum + pool_tot * rate.get(k, 0) / rate_tot
    b = dsum + pool_tot * neww.get(k, 0) / nw_tot
    fcur = fabm.get(k, 0); fnew = sum(fabm.values()) * neww.get(k, 0) / nw_tot
    code = [c for c, kk in code2key.items() if kk == k]
    nq = sum(newq[c]['신환산'] for c in code if c in newq)
    out.append(dict(model=k[0], 구분=k[1], 현환산=hq_m.get(k, 0), 현환산_가공=hq_f.get(k, 0), 신환산=nq, 무활동=act.get(k, 0) == 0,
        현BOM=sum(v for kk, v in cur_mat[k].items() if kk.startswith('BOM')), 현공통=sum(v for kk, v in cur_mat[k].items() if kk.startswith('공통')), 현재료비=cur_tot,
        직접=dsum, 직접_필름=direct[k].get('필름', 0), A간접=a - dsum, A재료비=a, B간접=b - dsum, B재료비=b,
        현공통율=rate.get(k, 0) / rate_tot, 신공통율=neww.get(k, 0) / nw_tot, 현가공비=fcur, 신가공비=fnew))
json.dump(dict(rows=out, bycls={f'{k[0]}|{k[1]}': v for k, v in bycls.items()}, pool=pool, fab_other=fab_other, newq=newq), open(r'%s/sim.json' % sys.argv[1], 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
tot = lambda f: sum(r[f] for r in out)
print('합계 현재료비', round(tot('현재료비')), 'A', round(tot('A재료비')), 'B', round(tot('B재료비')), '현가공', round(tot('현가공비')), '신가공', round(tot('신가공비')))
print(f"{'model':6}{'구분':4}{'현환산':>9}{'신환산':>9}{'현재료비':>13}{'A(재료비만)':>13}{'A-현':>12}{'B(+환산량)':>13}{'B-현':>12}{'가공비차':>13}")
for r in sorted(out, key=lambda r: -abs(r['B재료비'] - r['현재료비'])):
    print(f"{r['model']:6}{r['구분']:4}{r['현환산']:9.1f}{r['신환산']:9.1f}{r['현재료비']:13,.0f}{r['A재료비']:13,.0f}{r['A재료비']-r['현재료비']:12,.0f}{r['B재료비']:13,.0f}{r['B재료비']-r['현재료비']:12,.0f}{r['신가공비']-r['현가공비']:13,.0f}")
