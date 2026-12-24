/* ============================================================
   [재현 검증, 조회 전용] KR 재공품·제품 신규 로직 (안한별 12/21 엑셀) — 2026년 10월 예시
   운영 DB 변경 없음 (임시 테이블만 사용). 결과는 docs/KR_재공품제품_신규로직_분석_261221.md 5장.
   · 금액(기초·입고)·출고·제품 기초 = DB, PF 전/후 구분 수량 = 엑셀 값 입력 (DB 수불에는 PF 전/후 구분이 없음)
   · case_id 'A' = 엑셀 그대로: 재공 기초의 PF·TRAY 금액이 간접재료비(약액·부재료 기타)에 합쳐진 상태
     case_id 'B' = 기초도 자재번호로 PF·TRAY 분리
   · 8136P(B급) = 불량판매 100개를 원모델 PF 후(90%) 단가로 넘김 → 단가 = 8136P 기본90
   ============================================================ */
DECLARE @YM varchar(6)='202610';
/* 1) PF 전/후 수량 (엑셀 입력값) : 정상 LOSS 전/후, 불량판매 후, 재고 전/후 */
SELECT * INTO #s FROM (VALUES
 ('818VP',4727.0,6540.0,0.0,7104.0,1390.0),
 ('8136P',6574.0,1035.0,100.0,3115.0,5819.0),
 ('818VD',56.0,113.0,0.0,0.0,13.0),
 ('8195D',0.0,275.0,0.0,0.0,501.0)) v(model,ls1,ls2,sale2,eh1,eh2);

/* 2) 요소별 기초·입고 금액 */
SELECT k.case_id, c.도우코드 model,
  SUM(CASE WHEN c.e='F' THEN c.i ELSE 0 END)+SUM(CASE WHEN c.e='F' AND k.case_id='B' THEN c.b ELSE 0 END) f,
  SUM(CASE WHEN c.e='T' THEN c.i ELSE 0 END)+SUM(CASE WHEN c.e='T' AND k.case_id='B' THEN c.b ELSE 0 END) t,
  SUM(CASE WHEN c.e='I' THEN c.i+c.b ELSE 0 END)+SUM(CASE WHEN c.e IN ('F','T') AND k.case_id='A' THEN c.b ELSE 0 END) i,
  SUM(CASE WHEN c.e='C' THEN c.i+c.b ELSE 0 END) c,
  SUM(CASE WHEN c.e='F' THEN c.i ELSE 0 END) f_in, SUM(CASE WHEN c.e='T' THEN c.i ELSE 0 END) t_in,
  SUM(CASE WHEN c.e='I' THEN c.i ELSE 0 END) i_in, SUM(CASE WHEN c.e='C' THEN c.i ELSE 0 END) c_in,
  SUM(CASE WHEN c.e='?' THEN 1 ELSE 0 END) 미분류
INTO #p
FROM (SELECT d.도우코드, CAST(d.[IN] AS float) i, CAST(d.BOH AS float) b,
        CASE WHEN d.expen_sel명 NOT LIKE N'%재료%' THEN 'C'
             WHEN COALESCE(m.중분류,m2.중분류)=N'필름' THEN 'F'
             WHEN COALESCE(m.중분류,m2.중분류)=N'트레이' THEN 'T'
             WHEN COALESCE(m.중분류,m2.중분류) IN (N'약액',N'원사이트') THEN 'I'   -- 원사이트 = 더미글라스
             ELSE '?' END e
      FROM DOI_COST d
      LEFT JOIN (SELECT 품번, MAX(중분류) 중분류 FROM DOI_MATL_RESC WHERE yyyymm=@YM GROUP BY 품번) m ON m.품번=d.ITEM_NAME
      LEFT JOIN (SELECT 품번, MAX(중분류) 중분류 FROM DOI_MATL_RESC WHERE yyyymm<@YM GROUP BY 품번) m2 ON m2.품번=d.ITEM_NAME
      WHERE d.yyyymm=@YM AND d.도우코드 IN ('818VP','8136P','818VD','8195D')) c
CROSS JOIN (VALUES('A'),('B')) k(case_id)
GROUP BY k.case_id, c.도우코드;

/* 3) 제품 기초·입고, 공정재투입, 면적(도우코드 앞자리 모델) */
SELECT s.model, CAST(u.OUT_MONTH AS float) outq, CAST(u.LOSS_MONTH AS float) lossq, CAST(u.EOH_MONTH AS float) eohq,
  ISNULL(g.boh,0) g_boh, ISNULL(g.ba,0) g_ba, ISNULL(g.inq,0) g_in, ISNULL(g.rw,0) rw,
  (SELECT MAX(CAST(XY AS float)) FROM DOI_MODEL_MAST a WHERE a.yyyymm=@YM AND a.MODEL IN (s.model, LEFT(s.model,LEN(s.model)-1))) xy
INTO #q
FROM #s s JOIN DOI_PROD_SUBUL u ON u.yyyymm=@YM AND u.도우코드=s.model
LEFT JOIN (SELECT 도우코드, MAX(CAST(BOH AS float)) boh, SUM(CAST(BOH_AMT AS float)) ba, MAX(CAST(INPUT AS float)) inq, MAX(CAST(OUT_REWORK_QTY AS float)) rw
           FROM DOI_STCO WHERE yyyymm=@YM GROUP BY 도우코드) g ON g.도우코드=s.model;

/* 4) 계산 */
;WITH a AS (SELECT p.*, q.outq,q.lossq,q.eohq,q.g_boh,q.g_ba,q.g_in,q.rw,q.xy, s.ls1,s.ls2,s.sale2,s.eh1,s.eh2,
     q.outq+(s.ls1+s.eh1)*0.5+(s.ls2+s.sale2+s.eh2)*0.9 equ, s.eh1 t1, s.eh2+s.sale2 t2,
     p.f_in+p.t_in+p.i_in+p.c_in tot_in
   FROM #p p JOIN #s s ON s.model=p.model JOIN #q q ON q.model=p.model),
b AS (SELECT *, NULLIF(t2+outq,0) df, NULLIF(t1*0.5+t2*0.9+outq,0) di FROM a),
c AS (SELECT *, f/df uf, t/df ut, i/di ui, c/di uc, (i_in+c_in)/di/tot_in rk, (f_in+t_in)/df/tot_in rm FROM b),
d AS (SELECT *, (ui+uc)*0.5 b50, uf+ut+(ui+uc)*0.9 b90, uf+ut+ui+uc b100, rk*0.5 r50, rm+rk*0.9 r90, rm+rk r100 FROM c),
e AS (SELECT *, (g_ba+outq*b100)/NULLIF(g_boh+g_in-rw*outq*r100,0) pp FROM d)
SELECT case_id, model, 미분류, equ 생산환산량, xy 면적, b50 기본50, b90 기본90, b100 기본100, 1/r50 배부수량50, 1/r90 배부수량90, 1/r100 배부수량100,
  ISNULL(pp,0) 제품단가, outq*uf 출고PF, outq*ut 출고TRAY, outq*ui 출고간접, outq*uc 출고가공, sale2*b90 불량판매금액, t1*b50+(t2-sale2)*b90 기말금액,
  t1*b50+t2*b90+outq*b100-(f+t+i+c) 재공검산, ls1+ls2-lossq LOSS수량검산, eh1+eh2+sale2-eohq 기말수량검산
FROM e ORDER BY case_id, model;
DROP TABLE #s; DROP TABLE #p; DROP TABLE #q;
