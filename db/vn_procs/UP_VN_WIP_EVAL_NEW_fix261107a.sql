/* ============================================================
   UP_VN_WIP_EVAL_NEW fix261107a — MAT_ID 변경(모델 변경) 금액 이관 (대표님 로직)
   근거: `mat_id변경 로직.xlsx` 1·3번, 설계 docs/10월요청/MAT_ID변경_CMS_개발설계.md
   ① 원가 풀 = 기초 + 당월투입 + R/S·R/W + 코드변경입고 금액(XFER WIP) + 창고→재공 금액(XFER STOCK_WIP)
      (종전: 코드변경입고 금액 0 고정 → 보낸 코드의 코드변경출고 금액이 어디에도 안 남음)
   ② 코드변경출고는 분모에 기말재공과 같은 환산(전 0.5 / 후 0.9)으로 넣고, 금액 = 단가 × 수량 × 환산률.
      다른 기타출고(반제품·기타)는 종전대로 완전수량 + eo_f.
   ③ 이관받은 원가요소가 받는 코드에 없으면 행을 새로 만든다(이름은 같은 달 투입 자료에서).
   받는 금액은 DOI_VN_MATID_XFER 에서 읽는다. XFER 가 비어 있으면(이관 없는 달) 결과는 종전과 같다.
   반복 계산은 UP_VN_MATID_CHAIN 이 한다. 원복: db/vn_procs/bak261107a/UP_VN_WIP_EVAL_NEW.sql
   기준: 운영 정의 2026-11-05 14:24:57 (fix261105a)
   ============================================================ */
/* ============================================================
   UP_VN_WIP_EVAL_NEW fix261105a — 같은 단계 기말재고가 없을 때 기타출고 금액을 완전수량으로 평가
   요청: 장시문 프로 2026-11-04 「RE: RE: DWV 2026년도 9월 CMS 결산관련 자료 송부의 件」 7200D
   현상(202609 7200D, R&D): 기타출고-기타(PFL후) 10개 181.33 = 단가 20.147 × 10 × 0.9.
         남은 10%(20.14)가 PFL후 기말재고가 없어 출고(OUTPUT_A) 1,752.79에 얹힘. VINA 검증: 출고 1,732.65 / 기타출고 201.47.
   원인: 기타출고는 분모에 완전수량으로 들어가는데 금액은 전 0.5 / 후 0.9 만 배분. 남는 몫은 같은 단계
         기말재고가 있으면 그 재고로 가고(fix260928b), 없으면 출고 잔차로 흘러갔다.
   수정: 같은 단계 기말재고 수량이 0이면 그 단계 기타출고를 1.0으로 평가(VINA 검증식 DH·DJ와 같음).
   원복: db/vn_procs/bak261105a/UP_VN_WIP_EVAL_NEW.sql
   기준: 운영 정의 2026-10-29 21:05:22 (fix261029a)
   ============================================================ */
/* ============================================================
   UP_VN_WIP_EVAL_NEW fix261029a — 전량 LOSS 시 수량 0인 LOSS 칸에 금액이 남는 문제
   원인: fix260928b 규칙이 LOSS_전 = 기초 전 포지션, LOSS_후 = 나머지(당월 투입분 포함)로 고정해
         LOSS_후 수량이 0이어도 투입 금액이 LOSS_후로 갔다. (202608 716ETT 912.63 / 818NTT 109.58)
   수정: 한쪽 LOSS 수량이 0이면 pool 전액을 다른 쪽에. 둘 다 있으면 기존 규칙 그대로(202607 818PD 불변).
   요청: 도우인시스 VINA 장시문 2026-10-29 메일(8월 재공품 Loss 금액 오류). 원복: bak261029a/
   ============================================================ */
/* ============================================================
   [VN 260801] 신규포맷 재공평가 → doi_vn_cost (doi_vn_prod_resc 미러: 포지션 QTY+AMT + expen_sel)
   현업 로직: 재공단가=(BOH+IN+ETC-IN)금액 / [OUT + ETC-OUT(완전수량) + PL전×0.5 + PL후×0.9]수량 → 단가 정확.
   금액 = 단가 × 포지션수량 × 평가비율: OUT×1.0, ETC-OUT 전×0.5/후×0.9, EOH(PL) 전×0.5/후×0.9. (미배분 잔차는 OUT수량>0→OUTPUT·=0→EOH 흡수). QTY는 물리수량 저장.
   소스: doi_vn_prod_resc + DOI_COST_BOH(BOH) + doi_expn_matl(IN) + DOI_VN_RSRW(ETC-IN=R/S·R/W만)
   BOH 포지션 배분: 환산량(전0.5/후0.9)=EOH와 동일 → 이월품 BOH포지션=EOH포지션.
   잔차: BOH잔차는 값이 가장 큰 BOH포지션이, EOH/OUTPUT잔차는 OUT수량>0이면 OUTPUT_A가·=0이면 값이 가장 큰 EOH포지션이 흡수(음수 방지).
   ============================================================ */
CREATE OR ALTER PROCEDURE UP_VN_WIP_EVAL_NEW @YYYYMM varchar(6), @SITE varchar(4), @SEL_CODE varchar(10) AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @prev varchar(6) = FORMAT(DATEADD(MONTH,-1,CONVERT(date,@YYYYMM+'01')),'yyyyMM');  -- 전월(재공 BOH 전/후 직접 이월용)
  DELETE FROM doi_vn_cost WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE;
  ;WITH
  pe AS (
    SELECT 구분, 도우코드, EXPEN_SEL,
      ISNULL(EOH_LINE_WIP_전_AMT,0) pe_lwB, ISNULL(EOH_LINE_WIP_후_AMT,0) pe_lwA,
      ISNULL(EOH_LINE_FGS_전_AMT,0) pe_lfB, ISNULL(EOH_LINE_FGS_후_AMT,0) pe_lfA,
      ISNULL(EOH_B_WIP_전_AMT,0) pe_bwB, ISNULL(EOH_B_WIP_후_AMT,0) pe_bwA,
      ISNULL(EOH_B_FGS_전_AMT,0) pe_bfB, ISNULL(EOH_B_FGS_후_AMT,0) pe_bfA
    FROM doi_vn_cost WHERE YYYYMM=@prev AND SITE=@SITE AND SEL_CODE=@SEL_CODE),
  q AS (
    SELECT 도우코드, division, CASE WHEN division='MP' THEN N'양산' ELSE N'개발' END 구분,
      SUM(ISNULL([BOH_LINE_WIP_전],0)) [BOH_LINE_WIP_전],
      SUM(ISNULL([BOH_LINE_WIP_후],0)) [BOH_LINE_WIP_후],
      SUM(ISNULL([BOH_LINE_FGS_전],0)) [BOH_LINE_FGS_전],
      SUM(ISNULL([BOH_LINE_FGS_후],0)) [BOH_LINE_FGS_후],
      SUM(ISNULL([BOH_B_WIP_전],0)) [BOH_B_WIP_전],
      SUM(ISNULL([BOH_B_WIP_후],0)) [BOH_B_WIP_후],
      SUM(ISNULL([BOH_B_FGS_전],0)) [BOH_B_FGS_전],
      SUM(ISNULL([BOH_B_FGS_후],0)) [BOH_B_FGS_후],
      SUM(ISNULL([USC_INPUT],0)) [USC_INPUT],
      SUM(ISNULL([ETCIN_CODE],0)) [ETCIN_CODE],
      SUM(ISNULL([ETCIN_RESORT],0)) [ETCIN_RESORT],
      SUM(ISNULL([ETCIN_REWORK],0)) [ETCIN_REWORK],
      SUM(ISNULL([ETCIN_SEMI],0)) [ETCIN_SEMI],
      SUM(ISNULL([ETCIN_ETC],0)) [ETCIN_ETC],
      SUM(ISNULL([OUTPUT_A],0)) [OUTPUT_A],
      SUM(ISNULL([ETCOUT_CODE_전],0)) [ETCOUT_CODE_전],
      SUM(ISNULL([ETCOUT_CODE_후],0)) [ETCOUT_CODE_후],
      SUM(ISNULL([ETCOUT_SEMI_PAID_전],0)) [ETCOUT_SEMI_PAID_전],
      SUM(ISNULL([ETCOUT_SEMI_PAID_후],0)) [ETCOUT_SEMI_PAID_후],
      SUM(ISNULL([ETCOUT_SEMI_FREE_전],0)) [ETCOUT_SEMI_FREE_전],
      SUM(ISNULL([ETCOUT_SEMI_FREE_후],0)) [ETCOUT_SEMI_FREE_후],
      SUM(ISNULL([ETCOUT_ETC_전],0)) [ETCOUT_ETC_전],
      SUM(ISNULL([ETCOUT_ETC_후],0)) [ETCOUT_ETC_후],
      SUM(ISNULL([LOSS_전],0)) [LOSS_전],
      SUM(ISNULL([LOSS_후],0)) [LOSS_후],
      SUM(ISNULL([EOH_LINE_WIP_전],0)) [EOH_LINE_WIP_전],
      SUM(ISNULL([EOH_LINE_WIP_후],0)) [EOH_LINE_WIP_후],
      SUM(ISNULL([EOH_LINE_FGS_전],0)) [EOH_LINE_FGS_전],
      SUM(ISNULL([EOH_LINE_FGS_후],0)) [EOH_LINE_FGS_후],
      SUM(ISNULL([EOH_B_WIP_전],0)) [EOH_B_WIP_전],
      SUM(ISNULL([EOH_B_WIP_후],0)) [EOH_B_WIP_후],
      SUM(ISNULL([EOH_B_FGS_전],0)) [EOH_B_FGS_전],
      SUM(ISNULL([EOH_B_FGS_후],0)) [EOH_B_FGS_후],
      SUM(ISNULL([FROM_STOCK],0)) [FROM_STOCK]   -- [261107a] 창고→재공 수량
    FROM doi_vn_prod_resc WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE GROUP BY 도우코드, division),
  /* [261107a] MAT_ID 변경 이관 금액(받는 쪽): WIP = 코드변경입고, STOCK_WIP = 창고→재공 */
  xi AS (SELECT CASE WHEN to_div='MP' THEN N'양산' ELSE N'개발' END 구분, to_code 도우코드, EXPEN_SEL,
            SUM(CASE WHEN chg_type='WIP' THEN CAST(amt AS float) ELSE 0 END) ci,
            SUM(CASE WHEN chg_type='STOCK_WIP' THEN CAST(amt AS float) ELSE 0 END) fs
         FROM DOI_VN_MATID_XFER WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE AND chg_type IN ('WIP','STOCK_WIP')
         GROUP BY CASE WHEN to_div='MP' THEN N'양산' ELSE N'개발' END, to_code, EXPEN_SEL),
  nm AS (SELECT EXPEN_SEL, MAX(expen_sel명) es명, MAX(분류) an, MAX(항목) it
         FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE GROUP BY EXPEN_SEL),
  bh AS (SELECT 구분,도우코드,EXPEN_SEL,MAX(MODEL) MODEL,MAX(expen_sel명) es명,MAX(ACCT_NAME) an,MAX(ITEM_NAME) it,SUM(CAST(BOH AS float)) boh
         FROM DOI_COST_BOH WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE GROUP BY 구분,도우코드,EXPEN_SEL),
  ip AS (SELECT 구분,도우코드,EXPEN_SEL,MAX(도우모델) MODEL,MAX(expen_sel명) es명,MAX(분류) an,MAX(항목) it,SUM(CAST(투입금액 AS float)) inn
         FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE GROUP BY 구분,도우코드,EXPEN_SEL),
  ei AS (SELECT CASE WHEN 구분='MP' THEN N'양산' ELSE N'개발' END 구분,도우코드,EXPEN_SEL,SUM(CAST(rs_amt AS float)) rs,SUM(CAST(rw_amt AS float)) rw
         FROM DOI_VN_RSRW WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE GROUP BY CASE WHEN 구분='MP' THEN N'양산' ELSE N'개발' END,도우코드,EXPEN_SEL),
  keys AS (SELECT 구분,도우코드,EXPEN_SEL FROM bh UNION SELECT 구분,도우코드,EXPEN_SEL FROM ip UNION SELECT 구분,도우코드,EXPEN_SEL FROM ei
           UNION SELECT 구분,도우코드,EXPEN_SEL FROM xi),   -- [261107a]
  it AS (
    SELECT k.도우코드,
       COALESCE(q.division, CASE WHEN k.구분=N'양산' THEN 'MP' ELSE 'R&D' END) division,
       k.구분, COALESCE(b.MODEL,i.MODEL, CASE WHEN x.도우코드 IS NOT NULL AND LEN(k.도우코드)>1 THEN LEFT(k.도우코드,LEN(k.도우코드)-1) ELSE '' END) MODEL, k.EXPEN_SEL,
       COALESCE(b.es명,i.es명,n.es명,'') expen_sel명,
       COALESCE(b.an,i.an,n.an, CASE WHEN LEFT(k.EXPEN_SEL,1)='M' THEN N'재료비' ELSE N'가공비' END) ACCT_NAME,
       COALESCE(b.it,i.it,n.it,'') ITEM_NAME,
       ISNULL(b.boh,0) boh, ISNULL(i.inn,0) inn, ISNULL(e.rs,0) rs, ISNULL(e.rw,0) rw,
       ISNULL(x.ci,0) ci, ISNULL(x.fs,0) fs, q.[FROM_STOCK],   -- [261107a]
       (q.[ETCOUT_CODE_전]+q.[ETCOUT_CODE_후]) code_qty, (q.[ETCOUT_CODE_전]*0.5+q.[ETCOUT_CODE_후]*0.9) code_eq,
       q.[BOH_LINE_WIP_전],q.[BOH_LINE_WIP_후],q.[BOH_LINE_FGS_전],q.[BOH_LINE_FGS_후],q.[BOH_B_WIP_전],q.[BOH_B_WIP_후],q.[BOH_B_FGS_전],q.[BOH_B_FGS_후],q.[USC_INPUT],q.[ETCIN_CODE],q.[ETCIN_RESORT],q.[ETCIN_REWORK],q.[ETCIN_SEMI],q.[ETCIN_ETC],q.[OUTPUT_A],q.[ETCOUT_CODE_전],q.[ETCOUT_CODE_후],q.[ETCOUT_SEMI_PAID_전],q.[ETCOUT_SEMI_PAID_후],q.[ETCOUT_SEMI_FREE_전],q.[ETCOUT_SEMI_FREE_후],q.[ETCOUT_ETC_전],q.[ETCOUT_ETC_후],q.[LOSS_전],q.[LOSS_후],q.[EOH_LINE_WIP_전],q.[EOH_LINE_WIP_후],q.[EOH_LINE_FGS_전],q.[EOH_LINE_FGS_후],q.[EOH_B_WIP_전],q.[EOH_B_WIP_후],q.[EOH_B_FGS_전],q.[EOH_B_FGS_후],
       (q.[BOH_LINE_WIP_전]+q.[BOH_LINE_WIP_후]+q.[BOH_LINE_FGS_전]+q.[BOH_LINE_FGS_후]+q.[BOH_B_WIP_전]+q.[BOH_B_WIP_후]+q.[BOH_B_FGS_전]+q.[BOH_B_FGS_후]) tboh, (q.[BOH_LINE_WIP_전]*0.5+q.[BOH_LINE_WIP_후]*0.9+q.[BOH_LINE_FGS_전]*0.5+q.[BOH_LINE_FGS_후]*0.9+q.[BOH_B_WIP_전]*0.5+q.[BOH_B_WIP_후]*0.9+q.[BOH_B_FGS_전]*0.5+q.[BOH_B_FGS_후]*0.9) tboh_eq, q.[OUTPUT_A] out_qty, (q.[ETCOUT_CODE_전]+q.[ETCOUT_CODE_후]+q.[ETCOUT_SEMI_PAID_전]+q.[ETCOUT_SEMI_PAID_후]+q.[ETCOUT_SEMI_FREE_전]+q.[ETCOUT_SEMI_FREE_후]+q.[ETCOUT_ETC_전]+q.[ETCOUT_ETC_후]) etcout_qty, (q.[LOSS_전]+q.[LOSS_후]) loss_qty, (q.[EOH_LINE_WIP_전]*0.5+q.[EOH_LINE_WIP_후]*0.9+q.[EOH_LINE_FGS_전]*0.5+q.[EOH_LINE_FGS_후]*0.9+q.[EOH_B_WIP_전]*0.5+q.[EOH_B_WIP_후]*0.9+q.[EOH_B_FGS_전]*0.5+q.[EOH_B_FGS_후]*0.9) eoheq,
       pe.pe_lwB, pe.pe_lwA, pe.pe_lfB, pe.pe_lfA, pe.pe_bwB, pe.pe_bwA, pe.pe_bfB, pe.pe_bfA   -- 전월 EOH 포지션(BOH 직접 이월)
    FROM keys k
      LEFT JOIN bh b ON b.구분=k.구분 AND b.도우코드=k.도우코드 AND b.EXPEN_SEL=k.EXPEN_SEL
      LEFT JOIN ip i ON i.구분=k.구분 AND i.도우코드=k.도우코드 AND i.EXPEN_SEL=k.EXPEN_SEL
      LEFT JOIN ei e ON e.구분=k.구분 AND e.도우코드=k.도우코드 AND e.EXPEN_SEL=k.EXPEN_SEL
      LEFT JOIN q ON q.도우코드=k.도우코드 AND q.구분=k.구분
      LEFT JOIN pe ON pe.구분=k.구분 AND pe.도우코드=k.도우코드 AND pe.EXPEN_SEL=k.EXPEN_SEL
      LEFT JOIN xi x ON x.구분=k.구분 AND x.도우코드=k.도우코드 AND x.EXPEN_SEL=k.EXPEN_SEL   -- [261107a]
      LEFT JOIN nm n ON n.EXPEN_SEL=k.EXPEN_SEL),
  /* [261107a] 풀에 이관 금액(ci·fs), 분모의 코드변경출고는 완전수량 대신 환산수량(code_eq) */
  calc AS (SELECT *, (boh+inn+rs+rw+ci+fs) pool, (out_qty+etcout_qty-code_qty+code_eq+eoheq) denom,
             /* [2026-11-05a] 같은 단계(전/후) 기말재고가 없으면 그 단계 기타출고는 완전수량(1.0)으로 평가 */
             CASE WHEN ([EOH_LINE_WIP_전]+[EOH_LINE_FGS_전]+[EOH_B_WIP_전]+[EOH_B_FGS_전])>0 THEN 0.5 ELSE 1.0 END eo_fB,
             CASE WHEN ([EOH_LINE_WIP_후]+[EOH_LINE_FGS_후]+[EOH_B_WIP_후]+[EOH_B_FGS_후])>0 THEN 0.9 ELSE 1.0 END eo_fA,
             CASE WHEN (out_qty+etcout_qty-code_qty+code_eq+eoheq)>0 THEN (boh+inn+rs+rw+ci+fs)/(out_qty+etcout_qty-code_qty+code_eq+eoheq) ELSE 0 END uc
           FROM it),
  r AS (SELECT *,
      ISNULL(ROUND(boh*[BOH_LINE_WIP_전]*0.5/NULLIF(tboh_eq,0),2),0) AS a_BOH_LINE_WIP_전,
      ISNULL(ROUND(boh*[BOH_LINE_WIP_후]*0.9/NULLIF(tboh_eq,0),2),0) AS a_BOH_LINE_WIP_후,
      ISNULL(ROUND(boh*[BOH_LINE_FGS_전]*0.5/NULLIF(tboh_eq,0),2),0) AS a_BOH_LINE_FGS_전,
      ISNULL(ROUND(boh*[BOH_LINE_FGS_후]*0.9/NULLIF(tboh_eq,0),2),0) AS a_BOH_LINE_FGS_후,
      ISNULL(ROUND(boh*[BOH_B_WIP_전]*0.5/NULLIF(tboh_eq,0),2),0) AS a_BOH_B_WIP_전,
      ISNULL(ROUND(boh*[BOH_B_WIP_후]*0.9/NULLIF(tboh_eq,0),2),0) AS a_BOH_B_WIP_후,
      ISNULL(ROUND(boh*[BOH_B_FGS_전]*0.5/NULLIF(tboh_eq,0),2),0) AS a_BOH_B_FGS_전,
      ISNULL(ROUND(boh*[BOH_B_FGS_후]*0.9/NULLIF(tboh_eq,0),2),0) AS a_BOH_B_FGS_후,
      ISNULL(ROUND(pool*[EOH_LINE_WIP_전]*0.5/NULLIF(denom,0),2),0) AS a_EOH_LINE_WIP_전,
      ISNULL(ROUND(pool*[EOH_LINE_WIP_후]*0.9/NULLIF(denom,0),2),0) AS a_EOH_LINE_WIP_후,
      ISNULL(ROUND(pool*[EOH_LINE_FGS_전]*0.5/NULLIF(denom,0),2),0) AS a_EOH_LINE_FGS_전,
      ISNULL(ROUND(pool*[EOH_LINE_FGS_후]*0.9/NULLIF(denom,0),2),0) AS a_EOH_LINE_FGS_후,
      ISNULL(ROUND(pool*[EOH_B_WIP_전]*0.5/NULLIF(denom,0),2),0) AS a_EOH_B_WIP_전,
      ISNULL(ROUND(pool*[EOH_B_WIP_후]*0.9/NULLIF(denom,0),2),0) AS a_EOH_B_WIP_후,
      ISNULL(ROUND(pool*[EOH_B_FGS_전]*0.5/NULLIF(denom,0),2),0) AS a_EOH_B_FGS_전,
      ISNULL(ROUND(pool*[EOH_B_FGS_후]*0.9/NULLIF(denom,0),2),0) AS a_EOH_B_FGS_후,
      ISNULL(ROUND(uc*[ETCOUT_CODE_전]*0.5,2),0) AS a_ETCOUT_CODE_전,   -- [261107a] 기말과 같은 환산
      ISNULL(ROUND(uc*[ETCOUT_CODE_후]*0.9,2),0) AS a_ETCOUT_CODE_후,
      ISNULL(ROUND(uc*[ETCOUT_SEMI_PAID_전]*eo_fB,2),0) AS a_ETCOUT_SEMI_PAID_전,
      ISNULL(ROUND(uc*[ETCOUT_SEMI_PAID_후]*eo_fA,2),0) AS a_ETCOUT_SEMI_PAID_후,
      ISNULL(ROUND(uc*[ETCOUT_SEMI_FREE_전]*eo_fB,2),0) AS a_ETCOUT_SEMI_FREE_전,
      ISNULL(ROUND(uc*[ETCOUT_SEMI_FREE_후]*eo_fA,2),0) AS a_ETCOUT_SEMI_FREE_후,
      ISNULL(ROUND(uc*[ETCOUT_ETC_전]*eo_fB,2),0) AS a_ETCOUT_ETC_전,
      ISNULL(ROUND(uc*[ETCOUT_ETC_후]*eo_fA,2),0) AS a_ETCOUT_ETC_후
    FROM calc),
  r2 AS (SELECT *,
      CAST(boh AS numeric(18,2)) - (a_BOH_LINE_WIP_전+a_BOH_LINE_WIP_후+a_BOH_LINE_FGS_전+a_BOH_LINE_FGS_후+a_BOH_B_WIP_전+a_BOH_B_WIP_후+a_BOH_B_FGS_전+a_BOH_B_FGS_후) AS b_resid,
      (SELECT MAX(v) FROM (VALUES (a_BOH_LINE_WIP_전),(a_BOH_LINE_WIP_후),(a_BOH_LINE_FGS_전),(a_BOH_LINE_FGS_후),(a_BOH_B_WIP_전),(a_BOH_B_WIP_후),(a_BOH_B_FGS_전),(a_BOH_B_FGS_후)) x(v)) AS bmax,
      (CAST(pool AS numeric(18,2)) - (a_ETCOUT_CODE_전+a_ETCOUT_CODE_후+a_ETCOUT_SEMI_PAID_전+a_ETCOUT_SEMI_PAID_후+a_ETCOUT_SEMI_FREE_전+a_ETCOUT_SEMI_FREE_후+a_ETCOUT_ETC_전+a_ETCOUT_ETC_후) - (a_EOH_LINE_WIP_전+a_EOH_LINE_WIP_후+a_EOH_LINE_FGS_전+a_EOH_LINE_FGS_후+a_EOH_B_WIP_전+a_EOH_B_WIP_후+a_EOH_B_FGS_전+a_EOH_B_FGS_후) - (CASE WHEN denom=0 THEN CAST(pool AS numeric(18,2)) ELSE 0 END)) AS out_resid,
      (SELECT MAX(v) FROM (VALUES (a_EOH_LINE_WIP_전),(a_EOH_LINE_WIP_후),(a_EOH_LINE_FGS_전),(a_EOH_LINE_FGS_후),(a_EOH_B_WIP_전),(a_EOH_B_WIP_후),(a_EOH_B_FGS_전),(a_EOH_B_FGS_후)) x(v)) AS emax,
      (SELECT MAX(v) FROM (VALUES (a_ETCOUT_CODE_전),(a_ETCOUT_CODE_후),(a_ETCOUT_SEMI_PAID_전),(a_ETCOUT_SEMI_PAID_후),(a_ETCOUT_SEMI_FREE_전),(a_ETCOUT_SEMI_FREE_후),(a_ETCOUT_ETC_전),(a_ETCOUT_ETC_후)) x(v)) AS eomax,
      /* [2026-09-28b] 기타출고 미평가분(완전수량-환산수량)을 그 단계(전/후)의 EOH 로 보낸다.
         분모는 기타출고를 완전수량으로 세는데 배분은 전0.5/후0.9 라 전은 50%, 후는 10% 가 남는다.
         종전에는 이 잔차가 '금액이 가장 큰 EOH 포지션'으로 가서 PFL후 건이 PFL전 재고에 얹혔다. */
      /* [261107a] 코드변경출고는 분모가 환산수량이라 미평가분이 없음 → 제외 */
      ISNULL(ROUND(uc*([ETCOUT_SEMI_PAID_전]+[ETCOUT_SEMI_FREE_전]+[ETCOUT_ETC_전])*0.5,2),0) AS eo_res_B,
      ISNULL(ROUND(uc*([ETCOUT_SEMI_PAID_후]+[ETCOUT_SEMI_FREE_후]+[ETCOUT_ETC_후])*0.1,2),0) AS eo_res_A,
      ([EOH_LINE_WIP_전]+[EOH_LINE_FGS_전]+[EOH_B_WIP_전]+[EOH_B_FGS_전])*0.5 AS eoheq_B,
      ([EOH_LINE_WIP_후]+[EOH_LINE_FGS_후]+[EOH_B_WIP_후]+[EOH_B_FGS_후])*0.9 AS eoheq_A,
      (SELECT MAX(v) FROM (VALUES (a_EOH_LINE_WIP_전),(a_EOH_LINE_FGS_전),(a_EOH_B_WIP_전),(a_EOH_B_FGS_전)) x(v)) AS emaxB,
      (SELECT MAX(v) FROM (VALUES (a_EOH_LINE_WIP_후),(a_EOH_LINE_FGS_후),(a_EOH_B_WIP_후),(a_EOH_B_FGS_후)) x(v)) AS emaxA
    FROM r),
  r3a AS (SELECT *,
      CASE WHEN eoheq_B>0 THEN eo_res_B ELSE 0 END AS res_B,
      CASE WHEN eoheq_A>0 THEN eo_res_A ELSE 0 END AS res_A,
      CASE WHEN a_EOH_LINE_WIP_전>=emaxB THEN 1 WHEN a_EOH_LINE_FGS_전>=emaxB THEN 3 WHEN a_EOH_B_WIP_전>=emaxB THEN 5 ELSE 7 END AS emaxposB,
      CASE WHEN a_EOH_LINE_WIP_후>=emaxA THEN 2 WHEN a_EOH_LINE_FGS_후>=emaxA THEN 4 WHEN a_EOH_B_WIP_후>=emaxA THEN 6 ELSE 8 END AS emaxposA
    FROM r2),
  r3 AS (SELECT *, CASE WHEN a_BOH_LINE_WIP_전>=bmax THEN 1 WHEN a_BOH_LINE_WIP_후>=bmax THEN 2 WHEN a_BOH_LINE_FGS_전>=bmax THEN 3 WHEN a_BOH_LINE_FGS_후>=bmax THEN 4 WHEN a_BOH_B_WIP_전>=bmax THEN 5 WHEN a_BOH_B_WIP_후>=bmax THEN 6 WHEN a_BOH_B_FGS_전>=bmax THEN 7 WHEN a_BOH_B_FGS_후>=bmax THEN 8 ELSE 8 END bmaxpos, CASE WHEN a_EOH_LINE_WIP_전>=emax THEN 1 WHEN a_EOH_LINE_WIP_후>=emax THEN 2 WHEN a_EOH_LINE_FGS_전>=emax THEN 3 WHEN a_EOH_LINE_FGS_후>=emax THEN 4 WHEN a_EOH_B_WIP_전>=emax THEN 5 WHEN a_EOH_B_WIP_후>=emax THEN 6 WHEN a_EOH_B_FGS_전>=emax THEN 7 WHEN a_EOH_B_FGS_후>=emax THEN 8 ELSE 8 END emaxpos, CASE WHEN a_ETCOUT_CODE_전>=eomax THEN 1 WHEN a_ETCOUT_CODE_후>=eomax THEN 2 WHEN a_ETCOUT_SEMI_PAID_전>=eomax THEN 3 WHEN a_ETCOUT_SEMI_PAID_후>=eomax THEN 4 WHEN a_ETCOUT_SEMI_FREE_전>=eomax THEN 5 WHEN a_ETCOUT_SEMI_FREE_후>=eomax THEN 6 WHEN a_ETCOUT_ETC_전>=eomax THEN 7 WHEN a_ETCOUT_ETC_후>=eomax THEN 8 ELSE 8 END eomaxpos FROM r3a)
  INSERT INTO doi_vn_cost (YYYYMM, SEL_CODE, SITE, 도우코드, division, 구분, MODEL, EXPEN_SEL, expen_sel명, ACCT_NAME, ITEM_NAME, UNIT_COST, ADJ_YN, [BOH_LINE_WIP_전_QTY], [BOH_LINE_WIP_전_AMT], [BOH_LINE_WIP_후_QTY], [BOH_LINE_WIP_후_AMT], [BOH_LINE_FGS_전_QTY], [BOH_LINE_FGS_전_AMT], [BOH_LINE_FGS_후_QTY], [BOH_LINE_FGS_후_AMT], [BOH_B_WIP_전_QTY], [BOH_B_WIP_전_AMT], [BOH_B_WIP_후_QTY], [BOH_B_WIP_후_AMT], [BOH_B_FGS_전_QTY], [BOH_B_FGS_전_AMT], [BOH_B_FGS_후_QTY], [BOH_B_FGS_후_AMT], [USC_INPUT_QTY], [USC_INPUT_AMT], [ETCIN_CODE_QTY], [ETCIN_CODE_AMT], [ETCIN_RESORT_QTY], [ETCIN_RESORT_AMT], [ETCIN_REWORK_QTY], [ETCIN_REWORK_AMT], [ETCIN_SEMI_QTY], [ETCIN_SEMI_AMT], [ETCIN_ETC_QTY], [ETCIN_ETC_AMT], [OUTPUT_A_QTY], [OUTPUT_A_AMT], [ETCOUT_CODE_전_QTY], [ETCOUT_CODE_전_AMT], [ETCOUT_CODE_후_QTY], [ETCOUT_CODE_후_AMT], [ETCOUT_SEMI_PAID_전_QTY], [ETCOUT_SEMI_PAID_전_AMT], [ETCOUT_SEMI_PAID_후_QTY], [ETCOUT_SEMI_PAID_후_AMT], [ETCOUT_SEMI_FREE_전_QTY], [ETCOUT_SEMI_FREE_전_AMT], [ETCOUT_SEMI_FREE_후_QTY], [ETCOUT_SEMI_FREE_후_AMT], [ETCOUT_ETC_전_QTY], [ETCOUT_ETC_전_AMT], [ETCOUT_ETC_후_QTY], [ETCOUT_ETC_후_AMT], [LOSS_전_QTY], [LOSS_전_AMT], [LOSS_후_QTY], [LOSS_후_AMT], [EOH_LINE_WIP_전_QTY], [EOH_LINE_WIP_전_AMT], [EOH_LINE_WIP_후_QTY], [EOH_LINE_WIP_후_AMT], [EOH_LINE_FGS_전_QTY], [EOH_LINE_FGS_전_AMT], [EOH_LINE_FGS_후_QTY], [EOH_LINE_FGS_후_AMT], [EOH_B_WIP_전_QTY], [EOH_B_WIP_전_AMT], [EOH_B_WIP_후_QTY], [EOH_B_WIP_후_AMT], [EOH_B_FGS_전_QTY], [EOH_B_FGS_전_AMT], [EOH_B_FGS_후_QTY], [EOH_B_FGS_후_AMT], [FROM_STOCK_QTY], [FROM_STOCK_AMT])
  SELECT @YYYYMM,
     @SEL_CODE,
     @SITE,
     도우코드,
     division,
     구분,
     MODEL,
     EXPEN_SEL,
     expen_sel명,
     ACCT_NAME,
     ITEM_NAME,
     CAST(uc AS numeric(24,12)),
     'N',
     CAST([BOH_LINE_WIP_전] AS numeric(18,2)),
     ISNULL(pe_lwB,0),   -- BOH 금액 = 전월 EOH 포지션 직접 이월(전/후 정합)
     CAST([BOH_LINE_WIP_후] AS numeric(18,2)),
     ISNULL(pe_lwA,0),
     CAST([BOH_LINE_FGS_전] AS numeric(18,2)),
     ISNULL(pe_lfB,0),
     CAST([BOH_LINE_FGS_후] AS numeric(18,2)),
     ISNULL(pe_lfA,0),
     CAST([BOH_B_WIP_전] AS numeric(18,2)),
     ISNULL(pe_bwB,0),
     CAST([BOH_B_WIP_후] AS numeric(18,2)),
     ISNULL(pe_bwA,0),
     CAST([BOH_B_FGS_전] AS numeric(18,2)),
     ISNULL(pe_bfB,0),
     CAST([BOH_B_FGS_후] AS numeric(18,2)),
     ISNULL(pe_bfA,0),
     CAST([USC_INPUT] AS numeric(18,2)),
     CAST(inn AS numeric(18,2)),
     CAST([ETCIN_CODE] AS numeric(18,2)),
     CAST(ci AS numeric(18,2)),   -- [261107a] 코드변경입고 금액 = 보낸 코드의 코드변경출고 금액
     CAST([ETCIN_RESORT] AS numeric(18,2)),
     CAST(rs AS numeric(18,2)),
     CAST([ETCIN_REWORK] AS numeric(18,2)),
     CAST(rw AS numeric(18,2)),
     CAST([ETCIN_SEMI] AS numeric(18,2)),
     CAST(0 AS numeric(18,2)),
     CAST([ETCIN_ETC] AS numeric(18,2)),
     CAST(0 AS numeric(18,2)),
     CAST([OUTPUT_A] AS numeric(18,2)),
     ISNULL(ROUND(uc*[OUTPUT_A],2),0) + CASE WHEN eoheq=0 AND out_qty>0 THEN (out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) ELSE 0 END,
     CAST([ETCOUT_CODE_전] AS numeric(18,2)),
     a_ETCOUT_CODE_전 + CASE WHEN eoheq=0 AND out_qty=0 AND etcout_qty>0 AND eomaxpos=1 THEN (out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) ELSE 0 END,
     CAST([ETCOUT_CODE_후] AS numeric(18,2)),
     a_ETCOUT_CODE_후 + CASE WHEN eoheq=0 AND out_qty=0 AND etcout_qty>0 AND eomaxpos=2 THEN (out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) ELSE 0 END,
     CAST([ETCOUT_SEMI_PAID_전] AS numeric(18,2)),
     a_ETCOUT_SEMI_PAID_전 + CASE WHEN eoheq=0 AND out_qty=0 AND etcout_qty>0 AND eomaxpos=3 THEN (out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) ELSE 0 END,
     CAST([ETCOUT_SEMI_PAID_후] AS numeric(18,2)),
     a_ETCOUT_SEMI_PAID_후 + CASE WHEN eoheq=0 AND out_qty=0 AND etcout_qty>0 AND eomaxpos=4 THEN (out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) ELSE 0 END,
     CAST([ETCOUT_SEMI_FREE_전] AS numeric(18,2)),
     a_ETCOUT_SEMI_FREE_전 + CASE WHEN eoheq=0 AND out_qty=0 AND etcout_qty>0 AND eomaxpos=5 THEN (out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) ELSE 0 END,
     CAST([ETCOUT_SEMI_FREE_후] AS numeric(18,2)),
     a_ETCOUT_SEMI_FREE_후 + CASE WHEN eoheq=0 AND out_qty=0 AND etcout_qty>0 AND eomaxpos=6 THEN (out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) ELSE 0 END,
     CAST([ETCOUT_ETC_전] AS numeric(18,2)),
     a_ETCOUT_ETC_전 + CASE WHEN eoheq=0 AND out_qty=0 AND etcout_qty>0 AND eomaxpos=7 THEN (out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) ELSE 0 END,
     CAST([ETCOUT_ETC_후] AS numeric(18,2)),
     a_ETCOUT_ETC_후 + CASE WHEN eoheq=0 AND out_qty=0 AND etcout_qty>0 AND eomaxpos=8 THEN (out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) ELSE 0 END,
     CAST([LOSS_전] AS numeric(18,2)),
     /* [2026-09-28b] 전량 LOSS 시 LOSS 금액 = 기초 포지션 그대로(전=기초전, 후=잔여). 기초가 없으면 완성률 환산비. */
     CASE WHEN denom=0 THEN
            CASE WHEN ISNULL([LOSS_후],0)=0 THEN CAST(pool AS numeric(18,2)) WHEN ISNULL([LOSS_전],0)=0 THEN 0   /* [261029] 한쪽 LOSS 수량이 0이면 금액 전액을 다른 쪽에 */
                 WHEN (ISNULL(pe_lwB,0)+ISNULL(pe_lfB,0)+ISNULL(pe_bwB,0)+ISNULL(pe_bfB,0)+ISNULL(pe_lwA,0)+ISNULL(pe_lfA,0)+ISNULL(pe_bwA,0)+ISNULL(pe_bfA,0)) <> 0
                 THEN CAST(ISNULL(pe_lwB,0)+ISNULL(pe_lfB,0)+ISNULL(pe_bwB,0)+ISNULL(pe_bfB,0) AS numeric(18,2))
                 ELSE ISNULL(ROUND(pool*([LOSS_전]*0.5)/NULLIF([LOSS_전]*0.5+[LOSS_후]*0.9,0),2),0) END
          ELSE 0 END,
     CAST([LOSS_후] AS numeric(18,2)),
     (CASE WHEN denom=0 THEN CAST(pool AS numeric(18,2)) ELSE 0 END) - (CASE WHEN denom=0 THEN
            CASE WHEN ISNULL([LOSS_후],0)=0 THEN CAST(pool AS numeric(18,2)) WHEN ISNULL([LOSS_전],0)=0 THEN 0   /* [261029] 한쪽 LOSS 수량이 0이면 금액 전액을 다른 쪽에 */
                 WHEN (ISNULL(pe_lwB,0)+ISNULL(pe_lfB,0)+ISNULL(pe_bwB,0)+ISNULL(pe_bfB,0)+ISNULL(pe_lwA,0)+ISNULL(pe_lfA,0)+ISNULL(pe_bwA,0)+ISNULL(pe_bfA,0)) <> 0
                 THEN CAST(ISNULL(pe_lwB,0)+ISNULL(pe_lfB,0)+ISNULL(pe_bwB,0)+ISNULL(pe_bfB,0) AS numeric(18,2))
                 ELSE ISNULL(ROUND(pool*([LOSS_전]*0.5)/NULLIF([LOSS_전]*0.5+[LOSS_후]*0.9,0),2),0) END
          ELSE 0 END),
     CAST([EOH_LINE_WIP_전] AS numeric(18,2)),
     a_EOH_LINE_WIP_전 + CASE WHEN eoheq>0 AND emaxposB=1 THEN res_B ELSE 0 END + CASE WHEN eoheq>0 AND emaxpos=1 THEN ((out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) - res_B - res_A) ELSE 0 END,
     CAST([EOH_LINE_WIP_후] AS numeric(18,2)),
     a_EOH_LINE_WIP_후 + CASE WHEN eoheq>0 AND emaxposA=2 THEN res_A ELSE 0 END + CASE WHEN eoheq>0 AND emaxpos=2 THEN ((out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) - res_B - res_A) ELSE 0 END,
     CAST([EOH_LINE_FGS_전] AS numeric(18,2)),
     a_EOH_LINE_FGS_전 + CASE WHEN eoheq>0 AND emaxposB=3 THEN res_B ELSE 0 END + CASE WHEN eoheq>0 AND emaxpos=3 THEN ((out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) - res_B - res_A) ELSE 0 END,
     CAST([EOH_LINE_FGS_후] AS numeric(18,2)),
     a_EOH_LINE_FGS_후 + CASE WHEN eoheq>0 AND emaxposA=4 THEN res_A ELSE 0 END + CASE WHEN eoheq>0 AND emaxpos=4 THEN ((out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) - res_B - res_A) ELSE 0 END,
     CAST([EOH_B_WIP_전] AS numeric(18,2)),
     a_EOH_B_WIP_전 + CASE WHEN eoheq>0 AND emaxposB=5 THEN res_B ELSE 0 END + CASE WHEN eoheq>0 AND emaxpos=5 THEN ((out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) - res_B - res_A) ELSE 0 END,
     CAST([EOH_B_WIP_후] AS numeric(18,2)),
     a_EOH_B_WIP_후 + CASE WHEN eoheq>0 AND emaxposA=6 THEN res_A ELSE 0 END + CASE WHEN eoheq>0 AND emaxpos=6 THEN ((out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) - res_B - res_A) ELSE 0 END,
     CAST([EOH_B_FGS_전] AS numeric(18,2)),
     a_EOH_B_FGS_전 + CASE WHEN eoheq>0 AND emaxposB=7 THEN res_B ELSE 0 END + CASE WHEN eoheq>0 AND emaxpos=7 THEN ((out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) - res_B - res_A) ELSE 0 END,
     CAST([EOH_B_FGS_후] AS numeric(18,2)),
     a_EOH_B_FGS_후 + CASE WHEN eoheq>0 AND emaxposA=8 THEN res_A ELSE 0 END + CASE WHEN eoheq>0 AND emaxpos=8 THEN ((out_resid - ISNULL(ROUND(uc*[OUTPUT_A],2),0)) - res_B - res_A) ELSE 0 END,
     CAST(ISNULL([FROM_STOCK],0) AS numeric(18,2)),   -- [261107a] 창고→재공
     CAST(fs AS numeric(18,2))
  FROM r3;
END

GO
