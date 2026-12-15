-- [사본] VINA 개발 DB(DWCMSTEST) 12/15 13:19 사무실 노트북에서 생성된 정의를 그대로 받아 둔 것(원본 소스는 사무실 노트북)

/* 재료비 종류별 수불 — 공통 분할 계산 (KR·VN 같은 내용)
   호출한 프로시저가 만든 임시표를 읽고 #R 에 결과를 넣는다.
     #T(TP, MODEL, GB, ELEM, BOH, INA, INB, EOH)  모델·원가요소 합계 (INA: 주 입고, INB: 기타입고)
     #W1(TP, MODEL, GB, ELEM, K, W)               주 입고를 나눌 비중 (자재 단위 투입 / 재공 출고)
     #WP(TP, MODEL, GB, ELEM, K, W)               기초를 나눌 비중 (전월 종류별 기말)
     #SH_SITE(ELEM, K, SH)                        위 둘이 없을 때 쓰는 법인 전체 비중 (요소별 합 1)
   계산: 종류별 기초 = 기초 × 비중(전월 기말 → 주 입고 → 법인)
         종류별 입고 = 주 입고 × 비중(주 입고 → 전월 기말 → 법인) + 기타입고 × 기초 비중
         종류별 재고 = 재고 × (종류별 기초 + 입고) / 합계
         종류별 출고 = 기초 + 입고 − 재고  (호출한 쪽에서 계산)
   단수 차이는 비중이 가장 큰 종류에 넣어 합계를 맞춘다. */
CREATE   PROCEDURE dbo.UP_MATL_KIND_SPLIT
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
           CAST(t.BOH AS FLOAT) TB, CAST(t.INA AS FLOAT) INA, CAST(t.INB AS FLOAT) INB, CAST(t.EOH AS FLOAT) TE,
           CASE WHEN h1.MODEL IS NOT NULL THEN ISNULL(n1.SH, 0)
                WHEN hp.MODEL IS NOT NULL THEN ISNULL(np.SH, 0)
                ELSE ISNULL(ss.SH, 0) END AS SHA,
           CASE WHEN hp.MODEL IS NOT NULL THEN ISNULL(np.SH, 0)
                WHEN h1.MODEL IS NOT NULL THEN ISNULL(n1.SH, 0)
                ELSE ISNULL(ss.SH, 0) END AS SHB
    INTO #C
    FROM #T t
    CROSS JOIN (VALUES (1),(2),(3),(4),(5),(6),(7)) k(K)
    LEFT JOIN (SELECT DISTINCT MODEL, GB, ELEM FROM #N1) h1 ON h1.MODEL = t.MODEL AND h1.GB = t.GB AND h1.ELEM = t.ELEM
    LEFT JOIN #N1 n1 ON n1.MODEL = t.MODEL AND n1.GB = t.GB AND n1.ELEM = t.ELEM AND n1.K = k.K
    LEFT JOIN (SELECT DISTINCT MODEL, GB, ELEM FROM #NP) hp ON hp.MODEL = t.MODEL AND hp.GB = t.GB AND hp.ELEM = t.ELEM
    LEFT JOIN #NP np ON np.MODEL = t.MODEL AND np.GB = t.GB AND np.ELEM = t.ELEM AND np.K = k.K
    LEFT JOIN #SH_SITE ss ON ss.ELEM = t.ELEM AND ss.K = k.K
    WHERE t.TP = @TP;

    SELECT MODEL, GB, ELEM, K, TB, INA, INB, TE, SHA, SHB,
           CAST(ROUND(TB * SHB, @SCALE) AS DECIMAL(20,2)) AS B,
           CAST(ROUND(INA * SHA + INB * SHB, @SCALE) AS DECIMAL(20,2)) AS I,
           CAST(0 AS DECIMAL(20,2)) AS E
    INTO #D
    FROM #C;

    ;WITH x AS (SELECT B, TB, ROW_NUMBER() OVER (PARTITION BY MODEL, GB, ELEM ORDER BY SHB DESC, K) rn,
                       SUM(B) OVER (PARTITION BY MODEL, GB, ELEM) sb FROM #D)
    UPDATE x SET B = B + (CAST(ROUND(TB, 2) AS DECIMAL(20,2)) - sb) WHERE rn = 1;

    ;WITH x AS (SELECT I, INA, INB, ROW_NUMBER() OVER (PARTITION BY MODEL, GB, ELEM ORDER BY ABS(I) DESC, SHA DESC, K) rn,
                       SUM(I) OVER (PARTITION BY MODEL, GB, ELEM) si FROM #D)
    UPDATE x SET I = I + (CAST(ROUND(INA + INB, 2) AS DECIMAL(20,2)) - si) WHERE rn = 1;

    ;WITH x AS (SELECT E, TE, SHB, B + I AS AV,
                       SUM(B + I) OVER (PARTITION BY MODEL, GB, ELEM) sav,
                       MIN(B + I) OVER (PARTITION BY MODEL, GB, ELEM) mnav FROM #D)
    UPDATE x SET E = CAST(ROUND(CASE WHEN sav > 0 AND mnav >= 0 THEN TE * CAST(AV AS FLOAT) / CAST(sav AS FLOAT)
                                     ELSE TE * SHB END, @SCALE) AS DECIMAL(20,2));

    ;WITH x AS (SELECT E, TE, ROW_NUMBER() OVER (PARTITION BY MODEL, GB, ELEM ORDER BY ABS(E) DESC, B + I DESC, SHB DESC, K) rn,
                       SUM(E) OVER (PARTITION BY MODEL, GB, ELEM) se FROM #D)
    UPDATE x SET E = E + (CAST(ROUND(TE, 2) AS DECIMAL(20,2)) - se) WHERE rn = 1;

    INSERT INTO #R (TP, MODEL, GB, ELEM, K, BOH, INAMT, EOH)
    SELECT @TP, MODEL, GB, ELEM, K, B, I, E FROM #D WHERE B <> 0 OR I <> 0 OR E <> 0;
END

