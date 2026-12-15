-- [사본] VINA 개발 DB(DWCMSTEST) 12/15 13:19 사무실 노트북에서 생성된 정의를 그대로 받아 둔 것(원본 소스는 사무실 노트북)

/* 재료비 종류별 수불 — VN 계산 (DWCMSTEST)
   결산이 끝난 뒤 월 순서대로 실행한다. 앞 달을 다시 실행하면 뒤 달도 순서대로 다시 실행한다.
   읽는 자료: 재공 원가(doi_vn_cost), 제품 원가(doi_vn_stco), 자재 단위 투입(doi_expn_matl), 자재 정보(DOI_VN_MATERIAL)
   7종 연결(자재소분류): Glass → 1 원장 / PF → 3 / PL → 4 / CHEMICAL 중 원재료 → 5 약액 / TRAY → 6 / 그 밖 → 7 기타
                        부재료비(6272) 요소는 자재 내역이 없어 7 기타. 2 카세트 부품은 VN 해당 없음. */
CREATE   PROCEDURE dbo.UP_VN_MATL_KIND_SUBUL
    @YYYYMM   CHAR(6),
    @SEL_CODE VARCHAR(20) = 'ACTUAL'
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @SITE VARCHAR(10) = 'VN';
    DECLARE @PREV CHAR(6) = CONVERT(CHAR(6), DATEADD(MONTH, -1, CAST(@YYYYMM + '01' AS DATE)), 112);

    CREATE TABLE #T (TP CHAR(1), MODEL NVARCHAR(50), GB NVARCHAR(20), ELEM VARCHAR(10),
                     BOH DECIMAL(20,2), INA DECIMAL(20,2), INB DECIMAL(20,2), EOH DECIMAL(20,2));
    CREATE TABLE #W1 (TP CHAR(1), MODEL NVARCHAR(50), GB NVARCHAR(20), ELEM VARCHAR(10), K TINYINT, W DECIMAL(20,2));
    CREATE TABLE #WP (TP CHAR(1), MODEL NVARCHAR(50), GB NVARCHAR(20), ELEM VARCHAR(10), K TINYINT, W DECIMAL(20,2));
    CREATE TABLE #SH_SITE (ELEM VARCHAR(10), K TINYINT, SH FLOAT);
    CREATE TABLE #R (TP CHAR(1), MODEL NVARCHAR(50), GB NVARCHAR(20), ELEM VARCHAR(10), K TINYINT,
                     BOH DECIMAL(20,2), INAMT DECIMAL(20,2), EOH DECIMAL(20,2));

    /* 자재 → 종류 */
    SELECT 자재번호,
           CAST(CASE WHEN 자재소분류 LIKE 'Glass%' THEN 1
                     WHEN 자재소분류 LIKE 'PF%'    THEN 3
                     WHEN 자재소분류 LIKE 'PL%'    THEN 4
                     WHEN 자재소분류 LIKE 'CHEMICAL%' AND 품목자산분류 = 'Raw Material' THEN 5
                     WHEN 자재소분류 LIKE 'TRAY%'  THEN 6
                     ELSE 7 END AS TINYINT) AS K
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

    /* 재공 합계 (모델 × 원가요소) */
    INSERT INTO #T (TP, MODEL, GB, ELEM, BOH, INA, INB, EOH)
    SELECT 'W', c.도우코드, g.GB, c.EXPEN_SEL,
           SUM(ISNULL(BOH_LINE_WIP_전_AMT,0)+ISNULL(BOH_LINE_WIP_후_AMT,0)+ISNULL(BOH_LINE_FGS_전_AMT,0)+ISNULL(BOH_LINE_FGS_후_AMT,0)
              +ISNULL(BOH_B_WIP_전_AMT,0)+ISNULL(BOH_B_WIP_후_AMT,0)+ISNULL(BOH_B_FGS_전_AMT,0)+ISNULL(BOH_B_FGS_후_AMT,0)),
           SUM(ISNULL(USC_INPUT_AMT,0)),
           SUM(ISNULL(ETCIN_CODE_AMT,0)+ISNULL(ETCIN_RESORT_AMT,0)+ISNULL(ETCIN_REWORK_AMT,0)+ISNULL(ETCIN_SEMI_AMT,0)+ISNULL(ETCIN_ETC_AMT,0)),
           SUM(ISNULL(EOH_LINE_WIP_전_AMT,0)+ISNULL(EOH_LINE_WIP_후_AMT,0)+ISNULL(EOH_LINE_FGS_전_AMT,0)+ISNULL(EOH_LINE_FGS_후_AMT,0)
              +ISNULL(EOH_B_WIP_전_AMT,0)+ISNULL(EOH_B_WIP_후_AMT,0)+ISNULL(EOH_B_FGS_전_AMT,0)+ISNULL(EOH_B_FGS_후_AMT,0))
    FROM doi_vn_cost c
    JOIN #G g ON g.MODEL = c.도우코드
    WHERE c.YYYYMM = @YYYYMM AND c.SITE = @SITE AND c.SEL_CODE = @SEL_CODE
      AND c.EXPEN_SEL IN ('MDAX', 'MIAX', 'MIOX')
    GROUP BY c.도우코드, g.GB, c.EXPEN_SEL;

    /* 자재 단위 투입 → 종류별 */
    INSERT INTO #W1 (TP, MODEL, GB, ELEM, K, W)
    SELECT 'W', e.도우코드, g.GB, e.EXPEN_SEL, ISNULL(mk.K, 7), SUM(ISNULL(e.투입금액, 0))
    FROM doi_expn_matl e
    JOIN #G g ON g.MODEL = e.도우코드
    LEFT JOIN #MK mk ON mk.자재번호 = e.항목
    WHERE e.YYYYMM = @YYYYMM AND e.SITE = @SITE AND e.SEL_CODE = @SEL_CODE
      AND e.EXPEN_SEL IN ('MDAX', 'MIAX')
    GROUP BY e.도우코드, g.GB, e.EXPEN_SEL, ISNULL(mk.K, 7);

    /* 법인 전체 비중 (요소별) — 모델에 내역이 없을 때만 쓴다 */
    INSERT INTO #SH_SITE (ELEM, K, SH)
    SELECT w.ELEM, w.K, CAST(w.W AS FLOAT) / s.SW
    FROM (SELECT ELEM, K, SUM(W) W FROM #W1 GROUP BY ELEM, K) w
    JOIN (SELECT ELEM, SUM(W) SW FROM #W1 GROUP BY ELEM HAVING SUM(W) > 0) s ON s.ELEM = w.ELEM
    WHERE w.W > 0;
    INSERT INTO #SH_SITE (ELEM, K, SH)
    SELECT d.ELEM, d.K, 1 FROM (VALUES ('MDAX', 1), ('MIAX', 7), ('MIOX', 7)) d(ELEM, K)
    WHERE NOT EXISTS (SELECT 1 FROM #SH_SITE s WHERE s.ELEM = d.ELEM);

    /* 전월 종류별 재공 기말 */
    INSERT INTO #WP (TP, MODEL, GB, ELEM, K, W)
    SELECT 'W', p.MODEL, g.GB, p.ELEM, p.KIND_NO, SUM(p.WIP_EOH)
    FROM DOI_MATL_KIND_SUBUL p JOIN #G g ON g.MODEL = p.MODEL
    WHERE p.YYYYMM = @PREV AND p.SITE = @SITE AND p.SEL_CODE = @SEL_CODE
    GROUP BY p.MODEL, g.GB, p.ELEM, p.KIND_NO;

    EXEC dbo.UP_MATL_KIND_SPLIT @TP = 'W', @SCALE = 2;

    /* 제품 합계 (모델 × 원가요소) */
    INSERT INTO #T (TP, MODEL, GB, ELEM, BOH, INA, INB, EOH)
    SELECT 'F', s.도우코드, g.GB, s.EXPEN_SEL,
           SUM(ISNULL(s.BOH_AMT,0)), SUM(ISNULL(s.T_INPUT_AMT,0)), SUM(ISNULL(s.ETCIN_TOTAL_AMT,0)), SUM(ISNULL(s.EOH_WH0006_AMT,0))
    FROM doi_vn_stco s
    JOIN #G g ON g.MODEL = s.도우코드
    WHERE s.yyyymm = @YYYYMM AND s.sel_code = @SEL_CODE
      AND s.EXPEN_SEL IN ('MDAX', 'MIAX', 'MIOX')
    GROUP BY s.도우코드, g.GB, s.EXPEN_SEL;

    /* 제품 입고 비중 = 같은 모델·요소의 재공 종류별 출고 */
    INSERT INTO #W1 (TP, MODEL, GB, ELEM, K, W)
    SELECT 'F', MODEL, GB, ELEM, K, BOH + INAMT - EOH FROM #R WHERE TP = 'W';

    INSERT INTO #WP (TP, MODEL, GB, ELEM, K, W)
    SELECT 'F', p.MODEL, g.GB, p.ELEM, p.KIND_NO, SUM(p.FG_EOH)
    FROM DOI_MATL_KIND_SUBUL p JOIN #G g ON g.MODEL = p.MODEL
    WHERE p.YYYYMM = @PREV AND p.SITE = @SITE AND p.SEL_CODE = @SEL_CODE
    GROUP BY p.MODEL, g.GB, p.ELEM, p.KIND_NO;

    EXEC dbo.UP_MATL_KIND_SPLIT @TP = 'F', @SCALE = 2;

    /* 저장 */
    DELETE FROM DOI_MATL_KIND_SUBUL WHERE YYYYMM = @YYYYMM AND SITE = @SITE AND SEL_CODE = @SEL_CODE;

    INSERT INTO DOI_MATL_KIND_SUBUL
        (YYYYMM, SITE, SEL_CODE, MODEL, 구분, ELEM, KIND_NO, WIP_BOH, WIP_IN, WIP_OUT, WIP_EOH, FG_BOH, FG_IN, FG_OUT, FG_EOH)
    SELECT @YYYYMM, @SITE, @SEL_CODE, MODEL, GB, ELEM, K,
           SUM(CASE WHEN TP = 'W' THEN BOH ELSE 0 END), SUM(CASE WHEN TP = 'W' THEN INAMT ELSE 0 END),
           SUM(CASE WHEN TP = 'W' THEN BOH + INAMT - EOH ELSE 0 END), SUM(CASE WHEN TP = 'W' THEN EOH ELSE 0 END),
           SUM(CASE WHEN TP = 'F' THEN BOH ELSE 0 END), SUM(CASE WHEN TP = 'F' THEN INAMT ELSE 0 END),
           SUM(CASE WHEN TP = 'F' THEN BOH + INAMT - EOH ELSE 0 END), SUM(CASE WHEN TP = 'F' THEN EOH ELSE 0 END)
    FROM #R
    GROUP BY MODEL, GB, ELEM, K;
END

