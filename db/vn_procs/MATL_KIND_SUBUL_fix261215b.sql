-- [fix261215b] 재료비 종류별 수불 — 안한별 12/15 사이트별 신규 양식 반영 (VN, DWCMSTEST)
--   1) 종류 6개로 축소. VN: 1 원장 / 2 PF / 3 PL / 4 약액 / 5 부재료(6272)_TRAY / 6 부재료(6272)_기타 (카세트 부품 삭제)
--      KR(본사 프로시저, 사무실 노트북 소스): 1 원장 / 2 카세트 부품 / 3 필름 / 4 약액 / 5 트레이 / 6 기타 — 공통 분할은 1~6만 돈다.
--   2) 재공품·제품에 기타입고·기타출고 열 추가. 입고 = 주 입고만, 출고 = 기초 + 입고 + 기타입고 − 기타출고 − 재고.
--      재공품: 입고 = 당월 투입(USC_INPUT), 기타입고 = ETCIN_* 합, 기타출고 = ETCOUT_* 합, 출고 = 완성 출고 + LOSS
--      제품  : 입고 = T_INPUT, 기타입고 = ETCIN_TOTAL, 기타출고 = ETCOUT_TOTAL, 출고 = T_OUTPUT(매출원가)
--   3) 종류별 기타출고는 재고와 같은 비중((기초 + 입고 + 기타입고)의 종류별 비중)으로 나눈다.
--   기존 열 WIP_IN/FG_IN 은 '주 입고'로 뜻이 바뀐다(기존: 기타입고 포함). 화면도 같이 고쳐야 한다.
--   기존 정의 사본: UP_MATL_KIND_SPLIT_261215_dev.sql, UP_VN_MATL_KIND_SUBUL_261215_dev.sql

IF COL_LENGTH('DOI_MATL_KIND_SUBUL', 'WIP_ETCIN') IS NULL
    ALTER TABLE DOI_MATL_KIND_SUBUL ADD WIP_ETCIN DECIMAL(20,2) NULL, WIP_ETCOUT DECIMAL(20,2) NULL,
                                        FG_ETCIN  DECIMAL(20,2) NULL, FG_ETCOUT  DECIMAL(20,2) NULL;
--;
/* 재료비 종류별 수불 — 공통 분할 계산 (KR·VN 같은 내용) [fix261215b]
   호출한 프로시저가 만든 임시표를 읽고 #R 에 결과를 넣는다.
     #T(TP, MODEL, GB, ELEM, BOH, INA, INB, XOUT, EOH)  모델·원가요소 합계 (INA: 주 입고, INB: 기타입고, XOUT: 기타출고)
     #W1(TP, MODEL, GB, ELEM, K, W)                     주 입고를 나눌 비중 (자재 단위 투입 / 재공 출고)
     #WP(TP, MODEL, GB, ELEM, K, W)                     기초를 나눌 비중 (전월 종류별 기말)
     #SH_SITE(ELEM, K, SH)                              위 둘이 없을 때 쓰는 법인 전체 비중 (요소별 합 1)
   계산: 종류별 기초     = 기초 × 비중(전월 기말 → 주 입고 → 법인)
         종류별 입고     = 주 입고 × 비중(주 입고 → 전월 기말 → 법인)
         종류별 기타입고 = 기타입고 × 기초 비중
         종류별 재고     = 재고     × (종류별 기초 + 입고 + 기타입고) / 합계
         종류별 기타출고 = 기타출고 × (종류별 기초 + 입고 + 기타입고) / 합계
         종류별 출고     = 기초 + 입고 + 기타입고 − 기타출고 − 재고  (호출한 쪽에서 계산)
   단수 차이는 비중이 가장 큰 종류에 넣어 합계를 맞춘다. 종류는 1~6. */
ALTER PROCEDURE dbo.UP_MATL_KIND_SPLIT
    @TP    CHAR(1),
    @SCALE INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT w.MODEL, w.GB, w.ELEM, w.K, CAST(w.W AS FLOAT) / s.SW AS SH
    INTO #N1
    FROM (SELECT MODEL, GB, ELEM, K, SUM(W) W FROM #W1 WHERE TP = @TP GROUP BY MODEL, GB, ELEM, K) w
    JOIN (SELECT MODEL, GB, ELEM, SUM(W) SW FROM #W1 WHERE TP = @TP GROUP BY MODEL, GB, ELEM
          HAVING SUM(W) > 0 AND MIN(W) >= 0) s
      ON s.MODEL = w.MODEL AND s.GB = w.GB AND s.ELEM = w.ELEM;

    SELECT w.MODEL, w.GB, w.ELEM, w.K, CAST(w.W AS FLOAT) / s.SW AS SH
    INTO #NP
    FROM (SELECT MODEL, GB, ELEM, K, SUM(W) W FROM #WP WHERE TP = @TP GROUP BY MODEL, GB, ELEM, K) w
    JOIN (SELECT MODEL, GB, ELEM, SUM(W) SW FROM #WP WHERE TP = @TP GROUP BY MODEL, GB, ELEM
          HAVING SUM(W) > 0 AND MIN(W) >= 0) s
      ON s.MODEL = w.MODEL AND s.GB = w.GB AND s.ELEM = w.ELEM;

    SELECT t.MODEL, t.GB, t.ELEM, k.K,
           CAST(t.BOH AS FLOAT) TB, CAST(t.INA AS FLOAT) INA, CAST(t.INB AS FLOAT) INB,
           CAST(t.XOUT AS FLOAT) TX, CAST(t.EOH AS FLOAT) TE,
           CASE WHEN h1.MODEL IS NOT NULL THEN ISNULL(n1.SH, 0)
                WHEN hp.MODEL IS NOT NULL THEN ISNULL(np.SH, 0)
                ELSE ISNULL(ss.SH, 0) END AS SHA,
           CASE WHEN hp.MODEL IS NOT NULL THEN ISNULL(np.SH, 0)
                WHEN h1.MODEL IS NOT NULL THEN ISNULL(n1.SH, 0)
                ELSE ISNULL(ss.SH, 0) END AS SHB
    INTO #C
    FROM #T t
    CROSS JOIN (VALUES (1),(2),(3),(4),(5),(6)) k(K)
    LEFT JOIN (SELECT DISTINCT MODEL, GB, ELEM FROM #N1) h1 ON h1.MODEL = t.MODEL AND h1.GB = t.GB AND h1.ELEM = t.ELEM
    LEFT JOIN #N1 n1 ON n1.MODEL = t.MODEL AND n1.GB = t.GB AND n1.ELEM = t.ELEM AND n1.K = k.K
    LEFT JOIN (SELECT DISTINCT MODEL, GB, ELEM FROM #NP) hp ON hp.MODEL = t.MODEL AND hp.GB = t.GB AND hp.ELEM = t.ELEM
    LEFT JOIN #NP np ON np.MODEL = t.MODEL AND np.GB = t.GB AND np.ELEM = t.ELEM AND np.K = k.K
    LEFT JOIN #SH_SITE ss ON ss.ELEM = t.ELEM AND ss.K = k.K
    WHERE t.TP = @TP;

    SELECT MODEL, GB, ELEM, K, TB, INA, INB, TX, TE, SHA, SHB,
           CAST(ROUND(TB  * SHB, @SCALE) AS DECIMAL(20,2)) AS B,
           CAST(ROUND(INA * SHA, @SCALE) AS DECIMAL(20,2)) AS IA,
           CAST(ROUND(INB * SHB, @SCALE) AS DECIMAL(20,2)) AS IB,
           CAST(0 AS DECIMAL(20,2)) AS X,
           CAST(0 AS DECIMAL(20,2)) AS E
    INTO #D
    FROM #C;

    ;WITH x AS (SELECT B, TB, ROW_NUMBER() OVER (PARTITION BY MODEL, GB, ELEM ORDER BY SHB DESC, K) rn,
                       SUM(B) OVER (PARTITION BY MODEL, GB, ELEM) sb FROM #D)
    UPDATE x SET B = B + (CAST(ROUND(TB, 2) AS DECIMAL(20,2)) - sb) WHERE rn = 1;

    ;WITH x AS (SELECT IA, INA, ROW_NUMBER() OVER (PARTITION BY MODEL, GB, ELEM ORDER BY ABS(IA) DESC, SHA DESC, K) rn,
                       SUM(IA) OVER (PARTITION BY MODEL, GB, ELEM) si FROM #D)
    UPDATE x SET IA = IA + (CAST(ROUND(INA, 2) AS DECIMAL(20,2)) - si) WHERE rn = 1;

    ;WITH x AS (SELECT IB, INB, ROW_NUMBER() OVER (PARTITION BY MODEL, GB, ELEM ORDER BY ABS(IB) DESC, SHB DESC, K) rn,
                       SUM(IB) OVER (PARTITION BY MODEL, GB, ELEM) si FROM #D)
    UPDATE x SET IB = IB + (CAST(ROUND(INB, 2) AS DECIMAL(20,2)) - si) WHERE rn = 1;

    /* 재고·기타출고: (기초 + 입고 + 기타입고)의 종류별 비중 */
    ;WITH x AS (SELECT E, X, TE, TX, SHB, B + IA + IB AS AV,
                       SUM(B + IA + IB) OVER (PARTITION BY MODEL, GB, ELEM) sav,
                       MIN(B + IA + IB) OVER (PARTITION BY MODEL, GB, ELEM) mnav FROM #D)
    UPDATE x SET E = CAST(ROUND(CASE WHEN sav > 0 AND mnav >= 0 THEN TE * CAST(AV AS FLOAT) / CAST(sav AS FLOAT)
                                     ELSE TE * SHB END, @SCALE) AS DECIMAL(20,2)),
                 X = CAST(ROUND(CASE WHEN sav > 0 AND mnav >= 0 THEN TX * CAST(AV AS FLOAT) / CAST(sav AS FLOAT)
                                     ELSE TX * SHB END, @SCALE) AS DECIMAL(20,2));

    ;WITH x AS (SELECT E, TE, ROW_NUMBER() OVER (PARTITION BY MODEL, GB, ELEM ORDER BY ABS(E) DESC, B + IA + IB DESC, SHB DESC, K) rn,
                       SUM(E) OVER (PARTITION BY MODEL, GB, ELEM) se FROM #D)
    UPDATE x SET E = E + (CAST(ROUND(TE, 2) AS DECIMAL(20,2)) - se) WHERE rn = 1;

    ;WITH x AS (SELECT X, TX, ROW_NUMBER() OVER (PARTITION BY MODEL, GB, ELEM ORDER BY ABS(X) DESC, B + IA + IB DESC, SHB DESC, K) rn,
                       SUM(X) OVER (PARTITION BY MODEL, GB, ELEM) sx FROM #D)
    UPDATE x SET X = X + (CAST(ROUND(TX, 2) AS DECIMAL(20,2)) - sx) WHERE rn = 1;

    INSERT INTO #R (TP, MODEL, GB, ELEM, K, BOH, INA, INB, XOUT, EOH)
    SELECT @TP, MODEL, GB, ELEM, K, B, IA, IB, X, E FROM #D WHERE B <> 0 OR IA <> 0 OR IB <> 0 OR X <> 0 OR E <> 0;
END
--;
/* 재료비 종류별 수불 — VN 계산 (DWCMSTEST) [fix261215b]
   결산이 끝난 뒤 월 순서대로 실행한다. 앞 달을 다시 실행하면 뒤 달도 순서대로 다시 실행한다.
   읽는 자료: 재공 원가(doi_vn_cost), 제품 원가(doi_vn_stco), 자재 단위 투입(doi_expn_matl), 자재 정보(DOI_VN_MATERIAL)
   6종 연결(자재소분류, 안한별 12/15 VN 양식): Glass → 1 원장 / PF → 2 / PL → 3 / CHEMICAL 중 원재료 → 4 약액
                        / TRAY → 5 부재료(6272)_TRAY / 그 밖 → 6 부재료(6272)_기타
                        부재료비(6272) 요소는 자재 내역이 없어 6 기타. 카세트 부품은 VN 해당 없음(양식에서 삭제). */
ALTER PROCEDURE dbo.UP_VN_MATL_KIND_SUBUL
    @YYYYMM   CHAR(6),
    @SEL_CODE VARCHAR(20) = 'ACTUAL'
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @SITE VARCHAR(10) = 'VN';
    DECLARE @PREV CHAR(6) = CONVERT(CHAR(6), DATEADD(MONTH, -1, CAST(@YYYYMM + '01' AS DATE)), 112);

    CREATE TABLE #T (TP CHAR(1), MODEL NVARCHAR(50), GB NVARCHAR(20), ELEM VARCHAR(10),
                     BOH DECIMAL(20,2), INA DECIMAL(20,2), INB DECIMAL(20,2), XOUT DECIMAL(20,2), EOH DECIMAL(20,2));
    CREATE TABLE #W1 (TP CHAR(1), MODEL NVARCHAR(50), GB NVARCHAR(20), ELEM VARCHAR(10), K TINYINT, W DECIMAL(20,2));
    CREATE TABLE #WP (TP CHAR(1), MODEL NVARCHAR(50), GB NVARCHAR(20), ELEM VARCHAR(10), K TINYINT, W DECIMAL(20,2));
    CREATE TABLE #SH_SITE (ELEM VARCHAR(10), K TINYINT, SH FLOAT);
    CREATE TABLE #R (TP CHAR(1), MODEL NVARCHAR(50), GB NVARCHAR(20), ELEM VARCHAR(10), K TINYINT,
                     BOH DECIMAL(20,2), INA DECIMAL(20,2), INB DECIMAL(20,2), XOUT DECIMAL(20,2), EOH DECIMAL(20,2));

    /* 자재 → 종류 */
    SELECT 자재번호,
           CAST(CASE WHEN 자재소분류 LIKE 'Glass%' THEN 1
                     WHEN 자재소분류 LIKE 'PF%'    THEN 2
                     WHEN 자재소분류 LIKE 'PL%'    THEN 3
                     WHEN 자재소분류 LIKE 'CHEMICAL%' AND 품목자산분류 = 'Raw Material' THEN 4
                     WHEN 자재소분류 LIKE 'TRAY%'  THEN 5
                     ELSE 6 END AS TINYINT) AS K
    INTO #MK
    FROM (SELECT 자재번호, 자재소분류, 품목자산분류,
                 ROW_NUMBER() OVER (PARTITION BY 자재번호
                                    ORDER BY CASE WHEN yyyymm <= @YYYYMM THEN 0 ELSE 1 END, yyyymm DESC) rn
          FROM DOI_VN_MATERIAL) m
    WHERE rn = 1;

    /* 모델별 구분(MP / R&D) */
    SELECT MODEL, MAX(GB) GB INTO #G
    FROM (SELECT 도우코드 MODEL, ISNULL(division, '') GB FROM doi_vn_cost
           WHERE YYYYMM = @YYYYMM AND SITE = @SITE AND SEL_CODE = @SEL_CODE
          UNION ALL
          SELECT 도우코드, ISNULL(division, '') FROM doi_vn_stco
           WHERE yyyymm = @YYYYMM AND sel_code = @SEL_CODE) x
    GROUP BY MODEL;

    /* 재공 합계 (모델 × 원가요소) — 출고(완성 출고 + LOSS)는 나머지로 계산 */
    INSERT INTO #T (TP, MODEL, GB, ELEM, BOH, INA, INB, XOUT, EOH)
    SELECT 'W', c.도우코드, g.GB, c.EXPEN_SEL,
           SUM(ISNULL(BOH_LINE_WIP_전_AMT,0)+ISNULL(BOH_LINE_WIP_후_AMT,0)+ISNULL(BOH_LINE_FGS_전_AMT,0)+ISNULL(BOH_LINE_FGS_후_AMT,0)
              +ISNULL(BOH_B_WIP_전_AMT,0)+ISNULL(BOH_B_WIP_후_AMT,0)+ISNULL(BOH_B_FGS_전_AMT,0)+ISNULL(BOH_B_FGS_후_AMT,0)),
           SUM(ISNULL(USC_INPUT_AMT,0)),
           SUM(ISNULL(ETCIN_CODE_AMT,0)+ISNULL(ETCIN_RESORT_AMT,0)+ISNULL(ETCIN_REWORK_AMT,0)+ISNULL(ETCIN_SEMI_AMT,0)+ISNULL(ETCIN_ETC_AMT,0)),
           SUM(ISNULL(ETCOUT_CODE_전_AMT,0)+ISNULL(ETCOUT_CODE_후_AMT,0)+ISNULL(ETCOUT_SEMI_PAID_전_AMT,0)+ISNULL(ETCOUT_SEMI_PAID_후_AMT,0)
              +ISNULL(ETCOUT_SEMI_FREE_전_AMT,0)+ISNULL(ETCOUT_SEMI_FREE_후_AMT,0)+ISNULL(ETCOUT_ETC_전_AMT,0)+ISNULL(ETCOUT_ETC_후_AMT,0)),
           SUM(ISNULL(EOH_LINE_WIP_전_AMT,0)+ISNULL(EOH_LINE_WIP_후_AMT,0)+ISNULL(EOH_LINE_FGS_전_AMT,0)+ISNULL(EOH_LINE_FGS_후_AMT,0)
              +ISNULL(EOH_B_WIP_전_AMT,0)+ISNULL(EOH_B_WIP_후_AMT,0)+ISNULL(EOH_B_FGS_전_AMT,0)+ISNULL(EOH_B_FGS_후_AMT,0))
    FROM doi_vn_cost c
    JOIN #G g ON g.MODEL = c.도우코드
    WHERE c.YYYYMM = @YYYYMM AND c.SITE = @SITE AND c.SEL_CODE = @SEL_CODE
      AND c.EXPEN_SEL IN ('MDAX', 'MIAX', 'MIOX')
    GROUP BY c.도우코드, g.GB, c.EXPEN_SEL;

    /* 자재 단위 투입 → 종류별 */
    INSERT INTO #W1 (TP, MODEL, GB, ELEM, K, W)
    SELECT 'W', e.도우코드, g.GB, e.EXPEN_SEL, ISNULL(mk.K, 6), SUM(ISNULL(e.투입금액, 0))
    FROM doi_expn_matl e
    JOIN #G g ON g.MODEL = e.도우코드
    LEFT JOIN #MK mk ON mk.자재번호 = e.항목
    WHERE e.YYYYMM = @YYYYMM AND e.SITE = @SITE AND e.SEL_CODE = @SEL_CODE
      AND e.EXPEN_SEL IN ('MDAX', 'MIAX')
    GROUP BY e.도우코드, g.GB, e.EXPEN_SEL, ISNULL(mk.K, 6);

    /* 법인 전체 비중 (요소별) — 모델에 내역이 없을 때만 쓴다 */
    INSERT INTO #SH_SITE (ELEM, K, SH)
    SELECT w.ELEM, w.K, CAST(w.W AS FLOAT) / s.SW
    FROM (SELECT ELEM, K, SUM(W) W FROM #W1 GROUP BY ELEM, K) w
    JOIN (SELECT ELEM, SUM(W) SW FROM #W1 GROUP BY ELEM HAVING SUM(W) > 0) s ON s.ELEM = w.ELEM
    WHERE w.W > 0;
    INSERT INTO #SH_SITE (ELEM, K, SH)
    SELECT d.ELEM, d.K, 1 FROM (VALUES ('MDAX', 1), ('MIAX', 6), ('MIOX', 6)) d(ELEM, K)
    WHERE NOT EXISTS (SELECT 1 FROM #SH_SITE s WHERE s.ELEM = d.ELEM);

    /* 전월 종류별 재공 기말 */
    INSERT INTO #WP (TP, MODEL, GB, ELEM, K, W)
    SELECT 'W', p.MODEL, g.GB, p.ELEM, p.KIND_NO, SUM(p.WIP_EOH)
    FROM DOI_MATL_KIND_SUBUL p JOIN #G g ON g.MODEL = p.MODEL
    WHERE p.YYYYMM = @PREV AND p.SITE = @SITE AND p.SEL_CODE = @SEL_CODE
    GROUP BY p.MODEL, g.GB, p.ELEM, p.KIND_NO;

    EXEC dbo.UP_MATL_KIND_SPLIT @TP = 'W', @SCALE = 2;

    /* 제품 합계 (모델 × 원가요소) — 출고(매출원가)는 나머지로 계산 */
    INSERT INTO #T (TP, MODEL, GB, ELEM, BOH, INA, INB, XOUT, EOH)
    SELECT 'F', s.도우코드, g.GB, s.EXPEN_SEL,
           SUM(ISNULL(s.BOH_AMT,0)), SUM(ISNULL(s.T_INPUT_AMT,0)), SUM(ISNULL(s.ETCIN_TOTAL_AMT,0)),
           SUM(ISNULL(s.ETCOUT_TOTAL_AMT,0)), SUM(ISNULL(s.EOH_WH0006_AMT,0))
    FROM doi_vn_stco s
    JOIN #G g ON g.MODEL = s.도우코드
    WHERE s.yyyymm = @YYYYMM AND s.sel_code = @SEL_CODE
      AND s.EXPEN_SEL IN ('MDAX', 'MIAX', 'MIOX')
    GROUP BY s.도우코드, g.GB, s.EXPEN_SEL;

    /* 제품 입고 비중 = 같은 모델·요소의 재공 종류별 출고 */
    INSERT INTO #W1 (TP, MODEL, GB, ELEM, K, W)
    SELECT 'F', MODEL, GB, ELEM, K, BOH + INA + INB - XOUT - EOH FROM #R WHERE TP = 'W';

    INSERT INTO #WP (TP, MODEL, GB, ELEM, K, W)
    SELECT 'F', p.MODEL, g.GB, p.ELEM, p.KIND_NO, SUM(p.FG_EOH)
    FROM DOI_MATL_KIND_SUBUL p JOIN #G g ON g.MODEL = p.MODEL
    WHERE p.YYYYMM = @PREV AND p.SITE = @SITE AND p.SEL_CODE = @SEL_CODE
    GROUP BY p.MODEL, g.GB, p.ELEM, p.KIND_NO;

    EXEC dbo.UP_MATL_KIND_SPLIT @TP = 'F', @SCALE = 2;

    /* 저장 */
    DELETE FROM DOI_MATL_KIND_SUBUL WHERE YYYYMM = @YYYYMM AND SITE = @SITE AND SEL_CODE = @SEL_CODE;

    INSERT INTO DOI_MATL_KIND_SUBUL
        (YYYYMM, SITE, SEL_CODE, MODEL, 구분, ELEM, KIND_NO,
         WIP_BOH, WIP_IN, WIP_ETCIN, WIP_OUT, WIP_ETCOUT, WIP_EOH,
         FG_BOH, FG_IN, FG_ETCIN, FG_OUT, FG_ETCOUT, FG_EOH)
    SELECT @YYYYMM, @SITE, @SEL_CODE, MODEL, GB, ELEM, K,
           SUM(CASE WHEN TP = 'W' THEN BOH ELSE 0 END), SUM(CASE WHEN TP = 'W' THEN INA ELSE 0 END),
           SUM(CASE WHEN TP = 'W' THEN INB ELSE 0 END),
           SUM(CASE WHEN TP = 'W' THEN BOH + INA + INB - XOUT - EOH ELSE 0 END),
           SUM(CASE WHEN TP = 'W' THEN XOUT ELSE 0 END), SUM(CASE WHEN TP = 'W' THEN EOH ELSE 0 END),
           SUM(CASE WHEN TP = 'F' THEN BOH ELSE 0 END), SUM(CASE WHEN TP = 'F' THEN INA ELSE 0 END),
           SUM(CASE WHEN TP = 'F' THEN INB ELSE 0 END),
           SUM(CASE WHEN TP = 'F' THEN BOH + INA + INB - XOUT - EOH ELSE 0 END),
           SUM(CASE WHEN TP = 'F' THEN XOUT ELSE 0 END), SUM(CASE WHEN TP = 'F' THEN EOH ELSE 0 END)
    FROM #R
    GROUP BY MODEL, GB, ELEM, K;
END
