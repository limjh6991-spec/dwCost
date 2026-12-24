/* ============================================================
   [재현 검증, 조회 전용] VN 재공품·제품 신규 로직 (안한별 12/18 엑셀) — 2026년 10월 예시 4개 모델
   DB 변경 없음 (임시 테이블만 사용). 결과는 docs/VN_재공품제품_신규로직_분석_261221.md 7장.
   엑셀과 같은 조건으로 맞춘 것
     · 재공 기초금액 = 0 (엑셀 예시의 기초금액 칸이 비어 있음)
     · 감가상각비·상각비용 = CAPA 반영 전 금액 (반영 후 금액 + 모델별 미달금액)
     · case_id 'A' = 엑셀 그대로 (718AD 상각비 2행이 구분 MP로 적혀 빠진 상태), 'B' = 718AD 정상 포함
   ============================================================ */
DECLARE @YM varchar(6)='202610', @SITE varchar(4)=(SELECT TOP 1 site FROM doi_expn_matl WHERE yyyymm='202610');
DECLARE @m TABLE (model varchar(20) PRIMARY KEY);
INSERT @m VALUES ('712TP'),('716AP'),('818AP'),('718AD');

/* 1) 수량: 재공 + 제품 */
SELECT p.도우코드 model,
  CAST(p.OUTPUT_A AS float) outq, CAST(p.ETCOUT_TOTAL_전 AS float) eo1, CAST(p.ETCOUT_TOTAL_후 AS float) eo2,
  CAST(p.LOSS_전 AS float) ls1, CAST(p.LOSS_후 AS float) ls2, CAST(0 AS float) ab1, CAST(0 AS float) ab2,   -- 비정상 LOSS: 구분 자료 없음
  CAST(p.TOTAL_EOH_전 AS float) eh1, CAST(p.TOTAL_EOH_후 AS float) eh2,
  CAST(p.ETCOUT_SEMI_PAID_전+p.ETCOUT_SEMI_FREE_전 AS float) sm1, CAST(p.ETCOUT_SEMI_PAID_후+p.ETCOUT_SEMI_FREE_후 AS float) sm2,
  CAST(s.BOH AS float) g_boh, CAST(s.T_INPUT AS float) g_in, CAST(s.ETCIN_TOTAL AS float) g_etc,
  CAST(s.ETCOUT_RESORT AS float) rs, CAST(s.ETCOUT_REWORK AS float) rw,
  CAST(mm.XY AS float) xy,
  ISNULL((SELECT SUM(CAST(boh_amt AS float)) FROM DOI_STOCK_BOH b WHERE b.yyyymm=@YM AND b.site=@SITE AND b.model_type=p.도우코드),0) g_bohamt,
  ISNULL((SELECT SUM(CAST(ETCIN_RMA_AMT AS float)) FROM doi_vn_stco t WHERE t.yyyymm=@YM AND t.sel_code='ACTUAL' AND t.도우코드=p.도우코드),0) g_rmaamt
INTO #q
FROM doi_vn_prod_resc p JOIN @m m ON m.model=p.도우코드
JOIN doi_vn_stock_resc s ON s.yyyymm=p.yyyymm AND s.sel_code=p.sel_code AND s.도우코드=p.도우코드
JOIN DOI_MODEL_MAST mm ON mm.yyyymm=p.yyyymm AND mm.site=@SITE AND mm.MODEL=p.도우코드
WHERE p.yyyymm=@YM AND p.sel_code='ACTUAL';

/* 2) 요소별 원가풀: 자재 소분류로 glass/PF/PL 구분, 나머지 재료 = 간접, 가공비 = CAPA 반영 전 */
SELECT x.도우코드 model,
  SUM(CASE WHEN e='G' THEN amt ELSE 0 END) g, SUM(CASE WHEN e='F' THEN amt ELSE 0 END) f, SUM(CASE WHEN e='L' THEN amt ELSE 0 END) l,
  SUM(CASE WHEN e='I' THEN amt ELSE 0 END) i, SUM(CASE WHEN e='C' THEN amt ELSE 0 END) c, SUM(CASE WHEN dep=1 THEN amt ELSE 0 END) d
INTO #p0
FROM (
  SELECT r.도우코드, CAST(0 AS int) dep, CAST(r.투입금액 AS float) amt,
    CASE WHEN m.품목자산분류=N'Raw Material' AND m.자재소분류 LIKE N'%Glass%' THEN 'G' WHEN m.품목자산분류=N'Raw Material' AND m.자재소분류 LIKE N'PF%' THEN 'F'
         WHEN m.품목자산분류=N'Raw Material' AND m.자재소분류 LIKE N'PL%' THEN 'L' ELSE 'I' END e
  FROM doi_expn_matl r LEFT JOIN DOI_VN_MATERIAL m ON m.자재번호=r.항목 AND m.yyyymm=r.yyyymm
  WHERE r.yyyymm=@YM AND r.sel_code='ACTUAL' AND r.원가구분=N'재료비'
  UNION ALL
  SELECT r.도우코드, CASE WHEN s.short_amt IS NULL THEN 0 ELSE 1 END,
    CAST(r.투입금액 AS float)*(1+ISNULL(s.short_amt/NULLIF(t.tot,0),0)), 'C'
  FROM doi_expn_matl r
  LEFT JOIN (SELECT ACCT_NAME, SUM(CAST(SHORT_AMT AS float)) short_amt FROM DOI_VN_CAPA_SHORT WHERE yyyymm=@YM AND sel_code='ACTUAL' GROUP BY ACCT_NAME) s ON s.ACCT_NAME=r.분류
  LEFT JOIN (SELECT 분류, SUM(CAST(투입금액 AS float)) tot FROM doi_expn_matl WHERE yyyymm=@YM AND sel_code='ACTUAL' AND 원가구분=N'가공비' GROUP BY 분류) t ON t.분류=r.분류
  WHERE r.yyyymm=@YM AND r.sel_code='ACTUAL' AND r.원가구분=N'가공비') x
JOIN @m m ON m.model=x.도우코드 GROUP BY x.도우코드;

SELECT k.case_id, p.model, p.g, p.f, p.l, p.i, CASE WHEN k.case_id='A' AND p.model='718AD' THEN p.c-p.d ELSE p.c END c
INTO #p FROM #p0 p CROSS JOIN (VALUES('A'),('B')) k(case_id);

/* 3) 계산 */
;WITH a AS (SELECT p.*, q.outq,q.eo1,q.eo2,q.ls1,q.ls2,q.ab1,q.ab2,q.eh1,q.eh2,q.sm1,q.sm2,q.g_boh,q.g_in,q.g_etc,q.rs,q.rw,q.xy,q.g_bohamt,q.g_rmaamt,
    q.outq+(q.eo1+q.ls1+q.ab1+q.eh1)*0.5+(q.eo2+q.ls2+q.ab2+q.eh2)*0.9 equ,     -- 생산환산량
    q.eo1+q.ab1+q.eh1 t1, q.eo2+q.ab2+q.eh2 t2                                      -- 배부수량(전/후): 정상 LOSS 제외
  FROM #p p JOIN #q q ON q.model=p.model),
b AS (SELECT *, t1+t2+outq dg, t2+outq df, t1*0.5+t2*0.9+outq di, g+f+l+i+c tot FROM a),
c1 AS (SELECT *, g/NULLIF(dg,0) ug, f/NULLIF(df,0) uf, l/NULLIF(df,0) ul, i/NULLIF(di,0) ui, c/NULLIF(di,0) uc FROM b),
d AS (SELECT *, ug+(ui+uc)*0.5 b50, ug+uf+ul+(ui+uc)*0.9 b90, ug+uf+ul+ui+uc b100,     -- 구간 기본단가
    (ug+(ui+uc)*0.5)/tot r50, (ug+uf+ul+(ui+uc)*0.9)/tot r90, (ug+uf+ul+ui+uc)/tot r100   -- 추가배부율 (요소 비중 = 당월 입고, 기초 0이라 원가풀과 같음)
  FROM c1),
e AS (SELECT *, (g_bohamt+g_rmaamt+sm1*b50+sm2*b90+outq*b100)
      /((g_boh+g_in+g_etc)-(rs+rw)*(sm1*r50+sm2*r90+outq*r100)) pp FROM d)                 -- 제품단가
SELECT case_id, model, equ 생산환산량, xy 면적, b50 기본50, b90 기본90, b100 기본100, 1/r50 배부수량50, 1/r90 배부수량90, 1/r100 배부수량100,
  pp 제품단가, pp*(rs+rw) RSRW금액, b50+pp*(rs+rw)*r50 최종50, b90+pp*(rs+rw)*r90 최종90, b100+pp*(rs+rw)*r100 최종100,
  outq*ug*(1+pp*(rs+rw)/tot) 출고glass, outq*uf*(1+pp*(rs+rw)/tot) 출고PF, outq*ul*(1+pp*(rs+rw)/tot) 출고PL, outq*ui*(1+pp*(rs+rw)/tot) 출고간접, outq*uc*(1+pp*(rs+rw)/tot) 출고가공,
  tot 당월입고, t1*(b50+pp*(rs+rw)*r50)+t2*(b90+pp*(rs+rw)*r90)+outq*(b100+pp*(rs+rw)*r100)-tot-pp*(rs+rw) 재공검산,
  (g_boh+g_in+g_etc)*pp-(g_bohamt+g_rmaamt+sm1*(b50+pp*(rs+rw)*r50)+sm2*(b90+pp*(rs+rw)*r90)+outq*(b100+pp*(rs+rw)*r100)) 제품검산
FROM e ORDER BY case_id, model;

/* 4) 배부 비율 영향: 현재 생산환산량(출고+재고) vs 신규(기타출고·LOSS 포함), 전 모델 */
SELECT p.도우코드 model, p.division, CAST(mm.XY AS float) xy,
  CAST(p.OUTPUT_A AS float)+CAST(p.TOTAL_EOH_전 AS float)*0.5+CAST(p.TOTAL_EOH_후 AS float)*0.9 equ_now,
  CAST(p.OUTPUT_A AS float)+CAST(p.TOTAL_EOH_전+p.ETCOUT_TOTAL_전+p.LOSS_전 AS float)*0.5+CAST(p.TOTAL_EOH_후+p.ETCOUT_TOTAL_후+p.LOSS_후 AS float)*0.9 equ_new
FROM doi_vn_prod_resc p LEFT JOIN DOI_MODEL_MAST mm ON mm.yyyymm=p.yyyymm AND mm.site=@SITE AND mm.MODEL=p.도우코드
WHERE p.yyyymm=@YM AND p.sel_code='ACTUAL' ORDER BY 1;
DROP TABLE #q; DROP TABLE #p0; DROP TABLE #p;
