-- [fix261216b] VINA CAPA(활동비율) 반영 2단계 — 미달분 매출원가 직접 반영 + 집계표 3줄 (DWCMSTEST, 미반영)
--   전제: fix261216a(DOI_VN_CAPA_RATE·DOI_VN_CAPA_SHORT·UP_VN_ACCT_EXPEN) 먼저 적용
--   1) DOI_VN_CAPA_SHORT_MODEL 신설, UP_VN_SALE_COST_NEW 끝에서 미달을 모델 배부(제품 매출수량 비율, 없으면 매출원가 금액)
--   2) 부서별·제품별 집계표: (1-1) 공구 및 도구비용-상각, (17) 감가상각비를 (1) 반영 후 / (2) 반영 전(100%) / (2)-(1) 미달 3줄로,
--      당기총제조원가는 반영 후 합계 (장시문 12/15 양식). 부서별은 원천 100% − 미달, 제품별은 배부 결과(반영 후) + 미달 안분
--   3) 제품별 손익계산서(기본·VN 상세): 매출원가·(1) 제품매출원가에 미달 포함, 조업도 미달원가 행 추가, 이익 차감
--   4) 총원가: V 매출원가에 미달 포함 + (3) 조업도 미달원가 행, IV 제조경비 (1-1)·(17)에도 포함 → 총원가·영업이익·고정비 반영
--   CAPA 미반영 달(DOI_VN_CAPA_SHORT 없음)은 결과 불변(3줄은 반영 전 = 반영 후, 미달 0)
--   구분자 '--;' (도구 실행용). SSMS 적용 시 GO 로 바꿀 것.

-- 배부 결과(모델별 미달원가). 결산 UP_VN_SALE_COST_NEW 에서 생성, 손익계산서·총원가가 읽음
IF OBJECT_ID('DOI_VN_CAPA_SHORT_MODEL') IS NULL
CREATE TABLE DOI_VN_CAPA_SHORT_MODEL (
    YYYYMM     CHAR(6)        NOT NULL,
    SITE       VARCHAR(5)     NOT NULL,
    SEL_CODE   VARCHAR(6)     NOT NULL,
    구분       NVARCHAR(20)   NULL,
    MODEL      NVARCHAR(200)  NOT NULL,
    ITEM       NVARCHAR(100)  NOT NULL,   -- 제)공구 및 도구 비용 - 상각비용 / 제)감가상각비
    BASIS      VARCHAR(10)    NOT NULL,   -- SALE_QTY(매출수량) / COGS_AMT(매출수량 없을 때 매출원가 금액)
    BASIS_VAL  DECIMAL(20,4)  NULL,
    SHORT_AMT  DECIMAL(20,2)  NOT NULL,
    EDIT_DT    DATETIME       NOT NULL DEFAULT GETDATE()
);
--;

ALTER PROCEDURE UP_VN_SALE_COST_NEW
    @YYYYMM varchar(6), @SITE varchar(4)='VN', @SEL_CODE varchar(6)='ACTUAL'
AS
BEGIN
    SET NOCOUNT ON;
    -- [fix261216b] 끝에 CAPA 미달원가 모델 배부(DOI_VN_CAPA_SHORT_MODEL) 추가.
    -- [VN 260821] VN 매출원가: 매출원가 = T_OUTPUT_QTY × UNIT_COST (=T_OUTPUT_AMT). 원천 doi_vn_stco.
    -- PK(구분,MODEL,EXPEN_SEL,거래처,Local구분) 기준 집계. 거래처='*'/Local구분='일반수출' 상수.
    DELETE FROM doi_slco WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE;
    INSERT INTO doi_slco
        (YYYYMM, SITE, SEL_CODE, 구분, MODEL, Local구분, 판매단위, 거래처, EXPEN_SEL, EXPEN_SEL명, OUT_qty, OUT_AMT, 도우코드)
    SELECT @YYYYMM, @SITE, @SEL_CODE, 구분, MODEL, N'일반수출', N'CELL', N'*', EXPEN_SEL, MAX(expen_sel명),
        CAST(SUM(CAST(T_OUTPUT_QTY AS float)) AS numeric(18,2)),
        CAST(SUM(CAST(T_OUTPUT_AMT AS float)) AS numeric(18,2)),
        MAX(도우코드)
    FROM doi_vn_stco WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE
    GROUP BY 구분, MODEL, EXPEN_SEL;
    SELECT @@ROWCOUNT AS inserted;

    -- [fix261216b] CAPA 미달원가(DOI_VN_CAPA_SHORT) → 모델 배부. 기준 = 제품 매출수량(국내+해외, 상품 제외),
    --   매출수량이 없으면 제품 매출원가(T_OUTPUT_AMT) 금액. 항목(공구 상각/감가상각비)별 반올림 잔차는 기준값 최대 모델에.
    DELETE FROM DOI_VN_CAPA_SHORT_MODEL WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE;
    IF EXISTS (SELECT 1 FROM DOI_VN_CAPA_SHORT WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND SHORT_AMT<>0)
    BEGIN
        IF OBJECT_ID('tempdb..#CAPA_BASIS') IS NOT NULL DROP TABLE #CAPA_BASIS;
        CREATE TABLE #CAPA_BASIS (구분 NVARCHAR(20), MODEL NVARCHAR(200), BASIS VARCHAR(10), VAL FLOAT);
        ;WITH MERCH AS (
            SELECT DISTINCT 품번 FROM DOI_MATL_RESC
            WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND 품목자산분류=N'상품' AND 품번 IS NOT NULL)
        INSERT INTO #CAPA_BASIS (구분, MODEL, BASIS, VAL)
        SELECT CASE WHEN A.품번 LIKE N'VN%' THEN N'카세트' WHEN RIGHT(LTRIM(RTRIM(A.품번)),1)='P' THEN N'양산' ELSE N'개발' END,
               CASE WHEN LEN(A.품번)>1 THEN LTRIM(RTRIM(A.품번)) ELSE LTRIM(RTRIM(A.품명)) END,
               'SALE_QTY', SUM(CAST(ISNULL(A.수량,0) AS FLOAT))
        FROM (SELECT 품번, 품명, 수량 FROM DOI_SALE_RESC WHERE YYYYMM=@YYYYMM AND SITE=@SITE
              UNION ALL
              SELECT 품번, 품명, 수량 FROM DOI_INVOICE_RESC WHERE YYYYMM=@YYYYMM AND SITE=@SITE) A
        WHERE NOT EXISTS (SELECT 1 FROM MERCH M WHERE M.품번=A.품번)
        GROUP BY CASE WHEN A.품번 LIKE N'VN%' THEN N'카세트' WHEN RIGHT(LTRIM(RTRIM(A.품번)),1)='P' THEN N'양산' ELSE N'개발' END,
                 CASE WHEN LEN(A.품번)>1 THEN LTRIM(RTRIM(A.품번)) ELSE LTRIM(RTRIM(A.품명)) END
        HAVING SUM(CAST(ISNULL(A.수량,0) AS FLOAT))>0;

        IF NOT EXISTS (SELECT 1 FROM #CAPA_BASIS)
            INSERT INTO #CAPA_BASIS (구분, MODEL, BASIS, VAL)
            SELECT MAX(구분), 도우코드, 'COGS_AMT', SUM(CAST(T_OUTPUT_AMT AS FLOAT))
            FROM doi_vn_stco WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE AND ISNULL(도우코드,'')<>''
            GROUP BY 도우코드 HAVING SUM(CAST(T_OUTPUT_AMT AS FLOAT))>0;

        ;WITH S AS (
            SELECT CASE WHEN ACCT='6273110' THEN N'제)공구 및 도구 비용 - 상각비용' ELSE N'제)감가상각비' END ITEM, SUM(SHORT_AMT) AMT
            FROM DOI_VN_CAPA_SHORT WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE
            GROUP BY CASE WHEN ACCT='6273110' THEN N'제)공구 및 도구 비용 - 상각비용' ELSE N'제)감가상각비' END),
        R AS (
            SELECT B.구분, B.MODEL, B.BASIS, B.VAL, S.ITEM, S.AMT,
                   CAST(ROUND(CAST(S.AMT AS FLOAT) * B.VAL / SUM(B.VAL) OVER (PARTITION BY S.ITEM), 2) AS DECIMAL(20,2)) RAW_AMT,
                   ROW_NUMBER() OVER (PARTITION BY S.ITEM ORDER BY B.VAL DESC, B.MODEL) RK
            FROM #CAPA_BASIS B CROSS JOIN S)
        INSERT INTO DOI_VN_CAPA_SHORT_MODEL (YYYYMM, SITE, SEL_CODE, 구분, MODEL, ITEM, BASIS, BASIS_VAL, SHORT_AMT)
        SELECT @YYYYMM, @SITE, @SEL_CODE, 구분, MODEL, ITEM, BASIS, VAL,
               RAW_AMT + CASE WHEN RK=1 THEN AMT - SUM(RAW_AMT) OVER (PARTITION BY ITEM) ELSE 0 END
        FROM R;
        DROP TABLE #CAPA_BASIS;
    END
END

--;
ALTER PROCEDURE VN_ManufacturingExpenseByDept(

	@YYYYMM varchar(10),

	@SITE varchar(4),

	@SEL_CODE varchar(10)

)

AS

BEGIN

	BEGIN TRY

		DECLARE @vColumns NVARCHAR(4000), @vNullCols NVARCHAR(4000), @vSQL NVARCHAR(MAX);



		-- 1) 금액(#vamt) : 재료(원재료=doi_mat_amt 단일) + 노무/경비(doi_dept_cost 세분 브리지)

		--    항목 = 세분(경영계획과목 우선, 없으면 상위계정과목), 섹션 = 계정코드(621/6272재료,622직접노무,627간접경비)

		IF OBJECT_ID('tempdb..#vamt') IS NOT NULL DROP TABLE #vamt;

		SELECT dept_name, sec, item, MIN(iord) iord, SUM(amt) amt

		INTO #vamt

		FROM (

			SELECT N'제조공통' dept_name, 1 sec, case when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'%Glass%' then N'원재료_원장' when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'PF%' then N'원재료_PF' when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'PL%' then N'원재료_PL' when m.품목자산분류=N'Raw Material' and upper(m.자재소분류) like N'%CHEMICAL%' then N'원재료_약액' when m.품목자산분류=N'Sub Material' then N'부재료비 (6272)' else N'원재료_기타' end item, CAST(case when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'%Glass%' then 1 when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'PF%' then 3 when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'PL%' then 4 when m.품목자산분류=N'Raw Material' and upper(m.자재소분류) like N'%CHEMICAL%' then 5 when m.품목자산분류=N'Sub Material' then 6 else 9 end AS bigint) iord, CAST(mc.배부금액 AS float) amt

				FROM (SELECT 항목 자재번호, 투입금액 배부금액 FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE AND 원가구분=N'재료비') mc LEFT JOIN DOI_VN_MATERIAL m ON m.자재번호=mc.자재번호 AND m.yyyymm=@YYYYMM   -- [VN 260801] 구 doi_mat_cost → 신 doi_expn_matl(재료비)

			UNION ALL

			SELECT LTRIM(RTRIM(d.코스트센터)) dept_name,

				CASE WHEN LEFT(d.계정코드,4)='6272' THEN 1

					 WHEN LEFT(d.계정코드,3)='622' THEN 2

					 WHEN LEFT(d.계정코드,3)='627' THEN 3 ELSE 9 END sec,

				CASE WHEN LEFT(d.계정코드,4)='6272' THEN N'부재료비 (6272)' WHEN d.계정과목=N'공구 및 도구비용 - 상각비용' THEN N'제)공구 및 도구 비용 - 상각비용' WHEN d.계정과목=N'공구 및 도구비용 - 일회성비용' THEN N'제)공구 및 도구 비용 -일회성비용' ELSE REPLACE(a.상위계정과목,N'(간접)',N'') END item,

				MIN(TRY_CONVERT(bigint,d.계정코드)) iord,

				SUM(d.차변금액 - d.대변금액) amt

			FROM doi_dept_cost d

			JOIN doi_acct a ON a.yyyymm=d.yyyymm AND a.site=d.site AND a.acct=d.계정코드

			WHERE d.yyyymm=@YYYYMM AND d.site=@SITE AND d.비용구분='제조'

			  AND LTRIM(RTRIM(ISNULL(d.코스트센터,'')))<>''

			  AND LEFT(d.계정코드,3) IN ('622','627') AND LEFT(d.계정코드,4)<>'6272'

			  AND ISNULL(REPLACE(a.상위계정과목,N'(간접)',N''),'')<>''

			GROUP BY LTRIM(RTRIM(d.코스트센터)),

				CASE WHEN LEFT(d.계정코드,4)='6272' THEN 1 WHEN LEFT(d.계정코드,3)='622' THEN 2 WHEN LEFT(d.계정코드,3)='627' THEN 3 ELSE 9 END,

				CASE WHEN LEFT(d.계정코드,4)='6272' THEN N'부재료비 (6272)' WHEN d.계정과목=N'공구 및 도구비용 - 상각비용' THEN N'제)공구 및 도구 비용 - 상각비용' WHEN d.계정과목=N'공구 및 도구비용 - 일회성비용' THEN N'제)공구 및 도구 비용 -일회성비용' ELSE REPLACE(a.상위계정과목,N'(간접)',N'') END

		) t

		WHERE sec IN (1,2,3)

		GROUP BY dept_name, sec, item;

		-- [fix261216b] CAPA: (1-1) 공구 상각·(17) 감가상각비 = 반영 후 금액, 그 아래 반영 전(100%)·미달 2줄(sec 31/32, 합계 제외)
		--   미달 = 결산 때 적용한 비율(DOI_VN_CAPA_SHORT)로 행마다 차변금액 − ROUND(차변금액×비율), 제외여부='N' 행만(결산과 동일)
		DECLARE @vCapa decimal(9,4) = (SELECT MAX(CAPA_RATE) FROM DOI_VN_CAPA_SHORT WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE);
		IF OBJECT_ID('tempdb..#vcapa') IS NOT NULL DROP TABLE #vcapa;
		SELECT LTRIM(RTRIM(d.코스트센터)) dept_name,
		       CASE WHEN d.계정코드='6273110' THEN N'제)공구 및 도구 비용 - 상각비용' ELSE N'제)감가상각비' END item,
		       SUM(CASE WHEN @vCapa IS NULL OR COALESCE(NULLIF(d.제외여부,''),'N')<>'N' THEN 0
		                ELSE ISNULL(d.차변금액,0) - CAST(ROUND(ISNULL(d.차변금액,0)*@vCapa/100,2) AS decimal(20,2)) END) short_amt
		INTO #vcapa
		FROM doi_dept_cost d
		JOIN doi_acct a ON a.yyyymm=d.yyyymm AND a.site=d.site AND a.acct=d.계정코드
		WHERE d.yyyymm=@YYYYMM AND d.site=@SITE AND d.비용구분='제조'
		  AND LTRIM(RTRIM(ISNULL(d.코스트센터,'')))<>''
		  AND (d.계정코드='6273110' OR a.expen_sel='EDEP')
		GROUP BY LTRIM(RTRIM(d.코스트센터)), CASE WHEN d.계정코드='6273110' THEN N'제)공구 및 도구 비용 - 상각비용' ELSE N'제)감가상각비' END;
		INSERT #vamt(dept_name, sec, item, iord, amt)
		SELECT v.dept_name, 31, v.item, v.iord, v.amt FROM #vamt v WHERE v.sec=3 AND v.item IN (N'제)공구 및 도구 비용 - 상각비용', N'제)감가상각비')
		UNION ALL
		SELECT v.dept_name, 32, v.item, v.iord, ISNULL(c.short_amt,0) FROM #vamt v LEFT JOIN #vcapa c ON c.dept_name=v.dept_name AND c.item=v.item
		 WHERE v.sec=3 AND v.item IN (N'제)공구 및 도구 비용 - 상각비용', N'제)감가상각비');
		UPDATE v SET v.amt = v.amt - c.short_amt FROM #vamt v JOIN #vcapa c ON c.dept_name=v.dept_name AND c.item=v.item WHERE v.sec=3;
		DROP TABLE #vcapa;

		-- 1-1) 부재료비(6272)만 -> (6)_TRAY / (7)_기타 분리 (원재료 등 다른 항목 불변)
		--   TRAY = 기타입출고금액조회(통합) DOI_VN_ETC_INOUT 중 부재료(Sub Material)·소분류 TRAY 집계 (제조공통 귀속)
		--   기타 = 부재료비(6272) 전체 - TRAY
		DECLARE @vTrayTot decimal(28,4);
		SELECT @vTrayTot = ISNULL(SUM(금액),0) FROM DOI_VN_ETC_INOUT
		 WHERE yyyymm=@YYYYMM AND 품목자산분류=N'Sub Material' AND UPPER(소분류) LIKE N'%TRAY%';
		INSERT #vamt(dept_name, sec, item, iord, amt)
		SELECT dept_name, 1, N'부재료비 (6272)_TRAY', 62720, CASE WHEN dept_name=N'제조공통' THEN @vTrayTot ELSE 0 END FROM #vamt WHERE sec=1 AND item=N'부재료비 (6272)'
		UNION ALL
		SELECT dept_name, 1, N'부재료비 (6272)_기타', 62721, amt - CASE WHEN dept_name=N'제조공통' THEN @vTrayTot ELSE 0 END FROM #vamt WHERE sec=1 AND item=N'부재료비 (6272)';
		DELETE FROM #vamt WHERE sec=1 AND item=N'부재료비 (6272)';



		-- 2) 부서 목록

		IF OBJECT_ID('tempdb..#vdept') IS NOT NULL DROP TABLE #vdept;

		SELECT dept_name, ord INTO #vdept FROM (

			SELECT DISTINCT dept_name, CASE WHEN dept_name=N'제조공통' THEN 0 ELSE 1 END ord FROM #vamt

			UNION SELECT N'합계', 2

		) t;



		-- 3) 골격(섹션 헤더 + 세분항목, (N) 번호)

		IF OBJECT_ID('tempdb..#vskel') IS NOT NULL DROP TABLE #vskel;

		CREATE TABLE #vskel(rn int, sec int, item nvarchar(200), gubun nvarchar(200));

		INSERT #vskel(rn, sec, item, gubun)

		SELECT sec*10000 + seq*10, sec, item, N'    (' + CAST(seq AS varchar(3)) + N') ' + item

		FROM (VALUES

			(1,1,N'원재료_원장'),(1,2,N'원재료_PF'),(1,3,N'원재료_PL'),(1,4,N'원재료_약액'),(1,5,N'부재료비 (6272)_TRAY'),(1,6,N'부재료비 (6272)_기타'),   -- [VN 260801] 원재료_카세트 부품(비나 무해당) 제거·재번호

			(2,1,N'제)급여-직원'),(2,2,N'제)상여금'),(2,3,N'제)제수당'),(2,4,N'제)퇴직급여'),(2,5,N'제)주식보상비용'),(2,6,N'제)급여-사회보험료'),(2,7,N'제)급여-건강보험'),(2,8,N'제)급여-노동자실업보험료'),(2,9,N'제)급여-노동자노조비'),(2,10,N'제)급여-개인소득세'),(2,11,N'제)급여-기타'),

			(3,1,N'제)직원급여'),(3,2,N'제)상여금'),(3,3,N'제)제수당'),(3,4,N'제)퇴직급여'),(3,5,N'제)주식보상비용'),(3,6,N'제)급여-사회보험료'),(3,7,N'제)급여-건강보험'),(3,8,N'제)급여-노동자실업보험료'),(3,9,N'제)급여-노동자노조비'),(3,10,N'제)급여-개인소득세'),(3,11,N'제)급여-기타'),

			(3,12,N'제)급여-기타비용'),(3,13,N'제)여비교통비'),(3,14,N'제)통신비'),(3,15,N'제)수도광열비'),(3,16,N'제)전력비'),(3,17,N'제)감가상각비'),(3,18,N'제)지급임차료'),(3,19,N'제)수선비'),(3,20,N'제)보험료'),(3,21,N'제)차량유지비'),(3,22,N'제)운반비'),(3,23,N'제)교육훈련비'),

			(3,24,N'제)도서인쇄비'),(3,25,N'제)소모품비'),(3,26,N'제)지급수수료'),(3,27,N'제)외주가공비'),(3,28,N'제)사용권자산감가상각비'),(3,29,N'제)검사비'),(3,30,N'제)견본비'),(3,31,N'기술지원 및 기술이전비')

		) v(sec,seq,item);

		INSERT #vskel(rn, sec, item, gubun) VALUES

			(10000,1,N'__H1',N'  I. 재료비'),

			(20000,2,N'__H2',N'  II. 직접노무비'),

			(30000,3,N'__H3',N'  III. 간접제조경비'),

			(90000,9,N'__T', N'  IV. 당기총제조원가');

		-- 공구 및 도구비용 별도 2항목 ((12) 뒤, 감가상각비에서 제외)

		INSERT #vskel(rn, sec, item, gubun) VALUES

			(30121,3,N'제)공구 및 도구 비용 - 상각비용', N'    (1-1) 제)공구 및 도구 비용 - 상각비용 (1) 반영 후 금액 (Capa 반영)'),
			(30122,31,N'제)공구 및 도구 비용 - 상각비용', N'    (1-1) 제)공구 및 도구 비용 - 상각비용 (2) 반영 전 금액 (100%)'),
			(30123,32,N'제)공구 및 도구 비용 - 상각비용', N'    (1-1) 제)공구 및 도구 비용 - 상각비용 (2)-(1) 미달금액'),
			(30171,31,N'제)감가상각비', N'    (17) 제)감가상각비 (2) 반영 전 금액 (100%)'),
			(30172,32,N'제)감가상각비', N'    (17) 제)감가상각비 (2)-(1) 미달금액'),

			(30126,3,N'제)공구 및 도구 비용 -일회성비용', N'    (1-2) 제)공구 및 도구 비용 -일회성비용');



		UPDATE #vskel SET gubun = gubun + N' (1) 반영 후 금액 (Capa 반영)' WHERE rn=30170;   -- [fix261216b]

		-- 4) 소스테이블

		IF OBJECT_ID('tempdb..#vsource') IS NOT NULL DROP TABLE #vsource;

		;WITH matched AS (SELECT v.dept_name, v.sec, sk.rn, v.amt FROM #vamt v JOIN #vskel sk ON sk.sec=v.sec AND sk.item=v.item),

		 amt_item AS (SELECT dept_name, rn, SUM(amt) amt FROM matched GROUP BY dept_name, rn),

		 amt_hdr AS (SELECT dept_name, sec*10000 rn, SUM(amt) amt FROM matched GROUP BY dept_name, sec),

		 amt_tot AS (SELECT dept_name, 90000 rn, SUM(amt) amt FROM matched WHERE sec<30 GROUP BY dept_name),   -- [fix261216b] 반영 전·미달 줄 제외

		 amt_all AS (SELECT * FROM amt_item UNION ALL SELECT * FROM amt_hdr UNION ALL SELECT * FROM amt_tot)

		SELECT b.dept_name, b.rn, b.gubun, CAST(ISNULL(a.amt,0) AS DECIMAL(18,2)) amt

		INTO #vsource

		FROM (SELECT d.dept_name, sk.rn, sk.gubun FROM #vdept d CROSS JOIN #vskel sk WHERE d.dept_name<>N'합계') b

		LEFT JOIN amt_all a ON a.dept_name=b.dept_name AND a.rn=b.rn;



		-- 5) 동적 PIVOT (부서 컬럼)

		SELECT @vColumns = COALESCE(@vColumns + N'],[', N'') + dept_name FROM (SELECT TOP 500 dept_name FROM #vdept ORDER BY ord, dept_name) x;

		SELECT @vColumns = N'[' + @vColumns + N']';

		SELECT @vNullCols = COALESCE(@vNullCols, N'') + dept_name + N'],0) as [' + dept_name + N'],coalesce([' FROM (SELECT TOP 500 dept_name FROM #vdept ORDER BY ord, dept_name) x;

		SELECT @vNullCols = N'rn, gubun, ' + REPLACE(N'coalesce([' + @vNullCols + N']', N',coalesce([]', N'');

		SET @vSQL = N'

SELECT ' + @vNullCols + N'

FROM ( SELECT dept_name, rn, gubun, amt FROM #vsource

       UNION ALL SELECT N''합계'' dept_name, rn, gubun, SUM(amt) amt FROM #vsource GROUP BY rn, gubun ) AS S

PIVOT ( SUM(amt) FOR dept_name IN (' + @vColumns + N') ) AS P

ORDER BY rn;';

		EXEC sp_executesql @vSQL;



		DROP TABLE #vsource; DROP TABLE #vskel; DROP TABLE #vamt; DROP TABLE #vdept;

	END TRY

	BEGIN CATCH

		SELECT ERROR_MESSAGE() AS ErrorMessage;

	END CATCH;

END


--;
ALTER PROCEDURE VN_ManufacturingExpenseByModel(

	@YYYYMM varchar(10),

	@SITE varchar(4),

	@SEL_CODE varchar(10)

)

AS

BEGIN

	-- [VN 260801] 구 doi_mat_cost/doi_expen_matl → 신 doi_expn_matl 단일 소스로 교체

	--   재료: 원가구분='재료비' (항목=자재번호, 투입금액=배부금액)

	--   경비: 원가구분='가공비' (분류=ACCT_NAME, 투입금액=[in]) → doi_dept_cost/doi_acct 브리지 동일

	--   컬럼목록: doi_expn_matl에 존재하는 (구분,도우코드)만 = 투입 있는 모델

	BEGIN TRY

		BEGIN TRANSACTION;

		DECLARE @Columns NVARCHAR(MAX);

		DECLARE @Null_Columns NVARCHAR(MAX);

		DECLARE @SQL NVARCHAR(MAX);



		-- PIVOT할 열 목록 조회

		SELECT @Columns = COALESCE(@Columns + '], [', '') + model

		FROM (SELECT TOP 500 CONCAT(구분, model) model

				FROM (

					SELECT DISTINCT 구분, model

					FROM (

						SELECT DISTINCT 구분, replace(도우코드,' ','') as model

						FROM doi_expn_matl

						where yyyymm=@YYYYMM and site=@SITE and sel_code=@SEL_CODE

						group by 구분, 도우코드

						UNION

						SELECT 'Z' 구분, CONCAT(구분, '합계') model

						  FROM ( SELECT DISTINCT 구분 FROM doi_expn_matl

								 where yyyymm=@YYYYMM and site=@SITE and sel_code=@SEL_CODE group by 구분 )a

						UNION

						SELECT 'Z' 구분, '합계' model

					) A

				) A

				ORDER BY CASE WHEN 구분 = '양산' THEN 1 ELSE 2 END, 구분

						,CASE WHEN model = '양산합계' THEN 1 ELSE 2 END, model )AS 도우코드 ;

		select @Columns=  '['+@Columns+']';



		SELECT @Null_Columns = COALESCE(@Null_Columns, '') + MODEL +'],0) as ['+MODEL+'],coalesce(['

		FROM (SELECT TOP 500 CONCAT(구분, model) model

				FROM (

					SELECT DISTINCT 구분, model

					FROM (

						SELECT DISTINCT 구분, replace(도우코드,' ','') as model

						  FROM doi_expn_matl

						 where yyyymm=@YYYYMM and site=@SITE and sel_code=@SEL_CODE

						group by 구분, 도우코드

						UNION

						SELECT 'Z' 구분, CONCAT(구분, '합계') model

						  FROM ( SELECT DISTINCT 구분 FROM doi_expn_matl

								 where yyyymm=@YYYYMM and site=@SITE and sel_code=@SEL_CODE group by 구분 )a

						UNION

						SELECT 'Z' 구분, '합계' model

					) A

				) A

				ORDER BY CASE WHEN 구분 = '양산' THEN 1 ELSE 2 END, 구분

						,CASE WHEN model = '양산합계' THEN 1 ELSE 2 END, model )AS 도우코드 ;

		select @Null_Columns=  'rn,gubun,'+ replace('coalesce(['+@Null_Columns+']',',coalesce([]','');



	-- ===== 금액(#amt) + 골격(#skel) + 소스(#sourceTable) =====

	IF OBJECT_ID('tempdb..#amt') IS NOT NULL DROP TABLE #amt;

	SELECT 구분, model, sec, item, MIN(iord) iord, SUM(amt) amt

	INTO #amt

	FROM (

			-- 재료비: doi_expn_matl(원가구분='재료비'), 항목=자재번호

			select mc.구분, replace(mc.도우코드,' ','') model, 1 sec, case when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'%Glass%' then N'원재료_원장' when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'PF%' then N'원재료_PF' when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'PL%' then N'원재료_PL' when m.품목자산분류=N'Raw Material' and upper(m.자재소분류) like N'%CHEMICAL%' then N'원재료_약액' when m.품목자산분류=N'Sub Material' then N'부재료비 (6272)' else N'원재료_기타' end item, CAST(case when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'%Glass%' then 1 when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'PF%' then 3 when m.품목자산분류=N'Raw Material' and m.자재소분류 like N'PL%' then 4 when m.품목자산분류=N'Raw Material' and upper(m.자재소분류) like N'%CHEMICAL%' then 5 when m.품목자산분류=N'Sub Material' then 6 else 9 end AS bigint) iord, mc.배부금액 amt

			from (SELECT 구분, 도우코드, 항목 자재번호, 투입금액 배부금액 FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE AND 원가구분=N'재료비') mc

			left join DOI_VN_MATERIAL m on m.자재번호=mc.자재번호 and m.yyyymm=@YYYYMM

		union all

			-- 경비: doi_expn_matl(원가구분='가공비'), 분류=ACCT_NAME

			select e.구분, replace(e.model,' ','') model,

			       case when left(dc.계정코드,4)='6272' then 1 when left(dc.계정코드,3)='622' then 2 else 3 end sec,

			       case when left(dc.계정코드,4)='6272' then N'부재료비 (6272)' when e.ACCT_NAME=N'공구 및 도구비용 - 상각비용' then N'제)공구 및 도구 비용 - 상각비용' when e.ACCT_NAME=N'공구 및 도구비용 - 일회성비용' then N'제)공구 및 도구 비용 -일회성비용' else REPLACE(a.상위계정과목,N'(간접)',N'') end item,

			       MIN(TRY_CONVERT(bigint, dc.계정코드)) iord,

			       sum(e.[in]) amt

			from (SELECT 구분, 도우코드 model, 분류 ACCT_NAME, 투입금액 [in] FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE AND 원가구분=N'가공비') e

			join (select distinct yyyymm,site,계정과목,계정코드 from doi_dept_cost) dc on dc.yyyymm=@YYYYMM and dc.site=@SITE and dc.계정과목=e.ACCT_NAME

			join doi_acct a on a.yyyymm=@YYYYMM and a.site=@SITE and a.acct=dc.계정코드

			where left(dc.계정코드,3) in ('622','627') and left(dc.계정코드,4)<>'6272'

			  and ISNULL(REPLACE(a.상위계정과목,N'(간접)',N''),'')<>''

			group by e.구분, replace(e.model,' ',''), case when left(dc.계정코드,4)='6272' then 1 when left(dc.계정코드,3)='622' then 2 else 3 end, case when left(dc.계정코드,4)='6272' then N'부재료비 (6272)' when e.ACCT_NAME=N'공구 및 도구비용 - 상각비용' then N'제)공구 및 도구 비용 - 상각비용' when e.ACCT_NAME=N'공구 및 도구비용 - 일회성비용' then N'제)공구 및 도구 비용 -일회성비용' else REPLACE(a.상위계정과목,N'(간접)',N'') end

	) t

	GROUP BY 구분, model, sec, item;



	-- 부재료비(6272)만 -> (6)_TRAY / (7)_기타 분리

	DECLARE @vTrayTot decimal(28,4), @vSubTot decimal(28,4);

	SELECT @vTrayTot = ISNULL(SUM(금액),0) FROM DOI_VN_ETC_INOUT

	 WHERE yyyymm=@YYYYMM AND 품목자산분류=N'Sub Material' AND UPPER(소분류) LIKE N'%TRAY%';

	SELECT @vSubTot = ISNULL(SUM(amt),0) FROM #amt WHERE sec=1 AND item=N'부재료비 (6272)';

	WITH sub AS (
    SELECT 구분, model, CAST(amt AS decimal(18,2)) amt,
      CASE WHEN @vSubTot=0 THEN 0 ELSE CAST(CAST(amt AS float)*@vTrayTot/@vSubTot AS decimal(18,2)) END tray_raw,
      ROW_NUMBER() OVER (ORDER BY CAST(amt AS float) DESC) rn
    FROM #amt WHERE sec=1 AND item=N'부재료비 (6272)'
  ),
  subx AS (SELECT *, SUM(tray_raw) OVER() tray_sum FROM sub)
  INSERT #amt(구분, model, sec, item, iord, amt)
  SELECT 구분, model, 1, N'부재료비 (6272)_TRAY', 62720,
     tray_raw + CASE WHEN rn=1 THEN (@vTrayTot - tray_sum) ELSE 0 END FROM subx
  UNION ALL
  SELECT 구분, model, 1, N'부재료비 (6272)_기타', 62721,
     amt - (tray_raw + CASE WHEN rn=1 THEN (@vTrayTot - tray_sum) ELSE 0 END) FROM subx;
  DELETE FROM #amt WHERE sec=1 AND item=N'부재료비 (6272)';
	-- [fix261216b] CAPA: 모델 금액(배부 결과)은 이미 반영 후. 반영 전(100%)·미달 2줄(sec 31/32, 합계 제외) 추가.
	--   모델 미달 = 항목 미달 합계(DOI_VN_CAPA_SHORT) × 그 항목 반영 후 금액 비율, 잔차는 금액 최대 모델에.
	IF OBJECT_ID('tempdb..#capa_s') IS NOT NULL DROP TABLE #capa_s;
	SELECT CASE WHEN ACCT='6273110' THEN N'제)공구 및 도구 비용 - 상각비용' ELSE N'제)감가상각비' END item, SUM(SHORT_AMT) short_amt
	INTO #capa_s FROM DOI_VN_CAPA_SHORT WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE
	GROUP BY CASE WHEN ACCT='6273110' THEN N'제)공구 및 도구 비용 - 상각비용' ELSE N'제)감가상각비' END;
	;WITH b AS (
	    SELECT a.구분, a.model, a.item, CAST(a.amt AS decimal(18,2)) amt, ISNULL(s.short_amt,0) short_amt,
	           SUM(CAST(a.amt AS float)) OVER (PARTITION BY a.item) tot,
	           ROW_NUMBER() OVER (PARTITION BY a.item ORDER BY CAST(a.amt AS float) DESC, a.model) rk
	    FROM #amt a LEFT JOIN #capa_s s ON s.item=a.item
	    WHERE a.sec=3 AND a.item IN (N'제)공구 및 도구 비용 - 상각비용', N'제)감가상각비')),
	 r AS (SELECT *, CASE WHEN ISNULL(tot,0)=0 THEN CAST(0 AS decimal(18,2)) ELSE CAST(ROUND(CAST(short_amt AS float)*CAST(amt AS float)/tot,2) AS decimal(18,2)) END raw_amt FROM b),
	 x AS (SELECT *, raw_amt + CASE WHEN rk=1 THEN short_amt - SUM(raw_amt) OVER (PARTITION BY item) ELSE 0 END sh FROM r)
	INSERT #amt(구분, model, sec, item, iord, amt)
	SELECT 구분, model, 31, item, 0, amt + sh FROM x
	UNION ALL
	SELECT 구분, model, 32, item, 0, sh FROM x;
	DROP TABLE #capa_s;



	-- 고정 골격 (재료2 + 직접노무11 + 간접경비31)

	IF OBJECT_ID('tempdb..#skel') IS NOT NULL DROP TABLE #skel;

	CREATE TABLE #skel(rn int, sec int, item nvarchar(200), gubun nvarchar(200));

	INSERT #skel(rn, sec, item, gubun)

	SELECT sec*10000 + seq*10, sec, item, N'    (' + CAST(seq AS varchar(3)) + N') ' + item

	FROM (VALUES

		(1,1,N'원재료_원장'),(1,2,N'원재료_PF'),(1,3,N'원재료_PL'),(1,4,N'원재료_약액'),(1,5,N'부재료비 (6272)_TRAY'),(1,6,N'부재료비 (6272)_기타'),   -- [VN 260801] 원재료_카세트 부품(비나 무해당) 제거·재번호

		(2,1,N'제)급여-직원'),(2,2,N'제)상여금'),(2,3,N'제)제수당'),(2,4,N'제)퇴직급여'),(2,5,N'제)주식보상비용'),(2,6,N'제)급여-사회보험료'),(2,7,N'제)급여-건강보험'),(2,8,N'제)급여-노동자실업보험료'),(2,9,N'제)급여-노동자노조비'),(2,10,N'제)급여-개인소득세'),(2,11,N'제)급여-기타'),

		(3,1,N'제)직원급여'),(3,2,N'제)상여금'),(3,3,N'제)제수당'),(3,4,N'제)퇴직급여'),(3,5,N'제)주식보상비용'),(3,6,N'제)급여-사회보험료'),(3,7,N'제)급여-건강보험'),(3,8,N'제)급여-노동자실업보험료'),(3,9,N'제)급여-노동자노조비'),(3,10,N'제)급여-개인소득세'),(3,11,N'제)급여-기타'),

		(3,12,N'제)급여-기타비용'),(3,13,N'제)여비교통비'),(3,14,N'제)통신비'),(3,15,N'제)수도광열비'),(3,16,N'제)전력비'),(3,17,N'제)감가상각비'),(3,18,N'제)지급임차료'),(3,19,N'제)수선비'),(3,20,N'제)보험료'),(3,21,N'제)차량유지비'),(3,22,N'제)운반비'),(3,23,N'제)교육훈련비'),

		(3,24,N'제)도서인쇄비'),(3,25,N'제)소모품비'),(3,26,N'제)지급수수료'),(3,27,N'제)외주가공비'),(3,28,N'제)사용권자산감가상각비'),(3,29,N'제)검사비'),(3,30,N'제)견본비'),(3,31,N'기술지원 및 기술이전비')

	) v(sec,seq,item);

	INSERT #skel(rn, sec, item, gubun) VALUES

		(10000,1,N'__H1',N'  I. 재료비'),

		(20000,2,N'__H2',N'  II. 직접노무비'),

		(30000,3,N'__H3',N'  III. 간접제조경비'),

		(90000,9,N'__T', N'  IV. 당기총제조원가');

	INSERT #skel(rn, sec, item, gubun) VALUES

		(30121,3,N'제)공구 및 도구 비용 - 상각비용', N'    (1-1) 제)공구 및 도구 비용 - 상각비용 (1) 반영 후 금액 (Capa 반영)'),
		(30122,31,N'제)공구 및 도구 비용 - 상각비용', N'    (1-1) 제)공구 및 도구 비용 - 상각비용 (2) 반영 전 금액 (100%)'),
		(30123,32,N'제)공구 및 도구 비용 - 상각비용', N'    (1-1) 제)공구 및 도구 비용 - 상각비용 (2)-(1) 미달금액'),
		(30171,31,N'제)감가상각비', N'    (17) 제)감가상각비 (2) 반영 전 금액 (100%)'),
		(30172,32,N'제)감가상각비', N'    (17) 제)감가상각비 (2)-(1) 미달금액'),

		(30126,3,N'제)공구 및 도구 비용 -일회성비용', N'    (1-2) 제)공구 및 도구 비용 -일회성비용');



	UPDATE #skel SET gubun = gubun + N' (1) 반영 후 금액 (Capa 반영)' WHERE rn=30170;   -- [fix261216b]
	IF OBJECT_ID('tempdb..#sourceTable') IS NOT NULL DROP TABLE #sourceTable;

	;WITH mdl AS (SELECT DISTINCT 구분, model FROM #amt),

	matched AS (SELECT v.구분, v.model, v.sec, sk.rn, v.amt FROM #amt v JOIN #skel sk ON sk.sec=v.sec AND sk.item=v.item),

	amt_item AS (SELECT 구분, model, rn, SUM(amt) amt FROM matched GROUP BY 구분, model, rn),

	amt_hdr  AS (SELECT 구분, model, sec*10000 rn, SUM(amt) amt FROM matched GROUP BY 구분, model, sec),

	amt_tot  AS (SELECT 구분, model, 90000 rn, SUM(amt) amt FROM matched WHERE sec<30 GROUP BY 구분, model),   -- [fix261216b] 반영 전·미달 줄 제외

	amt_all  AS (SELECT * FROM amt_item UNION ALL SELECT * FROM amt_hdr UNION ALL SELECT * FROM amt_tot)

	SELECT m.구분, m.model, sk.rn, sk.gubun, CAST(ISNULL(a.amt,0) AS decimal(18,2)) amt

	INTO #sourceTable

	FROM mdl m CROSS JOIN #skel sk

	LEFT JOIN amt_all a ON a.구분=m.구분 AND a.model=m.model AND a.rn=sk.rn;



	-- 동적 SQL 생성/실행

		SET @SQL = '

SELECT

   '+ @Null_Columns +'

FROM (

	select CONCAT(구분,model) model, rn, gubun, amt from #sourceTable

	union all

	select ''Z합계'' model, rn, gubun, sum(amt) amt from #sourceTable group by rn, gubun

	union all

	select CONCAT(''Z'',구분,''합계'') model, rn, gubun, amt from (

		select rn, gubun, 구분, sum(amt) amt from #sourceTable group by rn, gubun, 구분

	) a

) AS SourceTable

PIVOT

(

	SUM(AMT)

	FOR model IN (' + @Columns + ')

) AS PivotTable

order by 1,2 desc;';

		EXEC sp_executesql @SQL;

		COMMIT TRANSACTION;

		DROP TABLE #sourceTable;

	END TRY

	BEGIN CATCH

		ROLLBACK TRANSACTION;

		SELECT ERROR_MESSAGE() AS ErrorMessage;

	END CATCH;

END;


--;
/* ============================================================================
   [fix261216b] CAPA 미달원가(DOI_VN_CAPA_SHORT_MODEL, 매출수량 비율 배부)를 매출원가·(1) 제품매출원가에 더하고
                (1-1) 조업도 미달원가 행 추가, 매출총이익·영업이익에서 차감.
   [2026-10-12] VN_PL_ByModel — 판관비(SGNA) 모델 배부 누락 수정
   ----------------------------------------------------------------------------
   증상: 제품별손익(PL) 판관비 총계 544,284.49 ≠ 판관비집계표/총원가 544,426.52 (차 142.03).
   원인: 판관비 배부원천 DOI_SMCE_COST 의 구분(=양산717NTT)과 PL #MODEL 의 구분
         (RIGHT(품번,1)='P' 규칙 → 개발717NTT)이 모델 717NTT('KTSX TEST')에서 불일치.
         SGNA 조인이 (model AND 구분) 둘 다를 요구해 구분 불일치 모델의 판관비가 0으로 누락됨.
   수정: 판관비 조인 3곳(rn14 판관비합계 · rn141 영업이익 · PL_SGNA 세부항목)을
         모델 기준 조인으로 변경(구분 조건 제거, 모델그레인으로 사전합산).
         ※ 검증(202608 VN): 모델별 구분 유일(중복 0), 고아 판관비 0 →
           717NTT만 0→142.03, 나머지 11개 모델 불변, 판관비 총계 544,284.49→544,426.52
           (집계표/총원가와 정합), 영업이익 2,798,982.52→2,798,840.49.
   주의: 리포트 SELECT 전용 → ALTER만, 재결산/JAR 불필요. 백업 db/vn/VN_PL_ByModel_bak261012.sql
   ============================================================================ */
ALTER PROCEDURE VN_PL_ByModel --운영

(

    @YYYYMM VARCHAR(6),

    @SITE VARCHAR(4),

    @SEL_CODE VARCHAR(10)

)

AS

BEGIN

    SET NOCOUNT ON;



    BEGIN TRY

        BEGIN TRAN;



       	DECLARE @PivotColumns NVARCHAR(MAX);

        DECLARE @Columns     NVARCHAR(MAX);

        DECLARE @SQL         NVARCHAR(MAX);

       	DECLARE @SCOFTotal DECIMAL(18,2) = 0;

		DECLARE @CostAdj     DECIMAL(18,2) = 0;

		DECLARE @LossAdj     DECIMAL(18,2) = 0;    	



       	DROP TABLE IF EXISTS #MODEL;



        ----------------------------------------------------------------------

        -- 1. 모델 목록 (#MODEL)

        ----------------------------------------------------------------------

		;WITH MERCH_ITEM AS (

		    -- 당월/사업장/SEL 기준 "상품" 품번 목록

		    SELECT DISTINCT M.품번

		    FROM DOI_MATL_RESC M WITH(NOLOCK)

		    WHERE M.YYYYMM   = @YYYYMM

		      AND M.SITE     = @SITE

		      AND M.SEL_CODE = @SEL_CODE

		      AND M.품목자산분류 = N'상품'

		      AND M.품번 IS NOT NULL

		),

		MODEL_LIST AS (

		    -- 국내(매출)

		    SELECT DISTINCT

		        CASE 

		          WHEN A.품번 LIKE N'VN%' THEN N'카세트'

		          WHEN MI.품번 IS NOT NULL THEN N'구매'

		          WHEN RIGHT(A.품번,1)='P' THEN N'양산'

		          ELSE N'개발'

		        END AS 구분,

		        CASE WHEN @SITE = N'VN' AND LEN(A.품번) > 1 THEN A.품번 ELSE A.품명 END AS model

		    FROM DOI_SALE_RESC A

		    LEFT JOIN MERCH_ITEM MI

		      ON MI.품번 = A.품번

		    WHERE A.YYYYMM = @YYYYMM

		      AND A.SITE   = @SITE

		

		    UNION

		

		    -- 해외(인보이스)

		    SELECT DISTINCT

		        CASE 

		          WHEN B.품번 LIKE N'VN%' THEN N'카세트'

		          WHEN MI.품번 IS NOT NULL THEN N'구매'

		          WHEN RIGHT(B.품번,1)='P' THEN N'양산'

		          ELSE N'개발'

		        END AS 구분,

		        CASE WHEN @SITE = N'VN' AND LEN(B.품번) > 1 THEN B.품번 ELSE B.품명 END AS model

		    FROM DOI_INVOICE_RESC B

		    LEFT JOIN MERCH_ITEM MI

		      ON MI.품번 = B.품번

		    WHERE B.YYYYMM = @YYYYMM

		      AND B.SITE   = @SITE

		      

		UNION

		

		SELECT

			O.구분,O.모델 AS model

		FROM DOI_원장상계 O

		WHERE 1=1

		   AND YYYYMM = @YYYYMM

		   AND SITE   = @SITE

		   AND SEL_CODE = @SEL_CODE

		   AND COALESCE(O.매출상계,0) <> 0

		)  

		SELECT DISTINCT

		    model, 구분

		INTO #MODEL

		FROM MODEL_LIST;



		SELECT @SCOFTotal = CAST(COALESCE(SUM(FINAL_AMT),0) AS DECIMAL(18,2))

		FROM DOI_SCOF WITH(NOLOCK)

		WHERE yyyymm   = @YYYYMM

		  AND site     = @SITE

		  AND SEL_CODE = @SEL_CODE;



		SELECT @CostAdj = COALESCE(ABS(SUM(ISNULL(대변금액,0))), 0)

		FROM DOI_DEPT_COST WITH(NOLOCK)

		WHERE YYYYMM   = @YYYYMM

		  AND SITE     = @SITE

		  AND SEL_CODE = @SEL_CODE

		  AND 계정과목 = N'제품매출원가'

		  AND 대변금액 <> 0;		 

		 

		-- DOI_COST LOSS 조정 제거 (@LossAdj=0 유지)

		SET @LossAdj = 0;

		 

		DROP TABLE IF EXISTS #sourceTable;

		 ;WITH MERCH_ITEM AS (

		    -- 당월/사업장/SEL 기준 "상품" 품번 목록

		    SELECT DISTINCT M.품번

		    FROM DOI_MATL_RESC M WITH(NOLOCK)

		    WHERE M.YYYYMM   = @YYYYMM

		      AND M.SITE     = @SITE

		      AND M.SEL_CODE = @SEL_CODE

		      AND M.품목자산분류 = N'상품'

		      AND M.품번 IS NOT NULL

		),

        ----------------------------------------------------------------------

        -- 2~5. 연간 매출 / 매출원가 / 판관비

        ----------------------------------------------------------------------

        SALES_RAW AS (

            ------------------------------------------------------------------

            -- (1) 매출 : 국내/해외

            ------------------------------------------------------------------

		    -- 국내매출

		    SELECT

		          A.SITE

		        , CASE 

			          WHEN A.품번 LIKE N'VN%' THEN N'카세트'

			          WHEN MI.품번 IS NOT NULL THEN N'구매'

			          WHEN RIGHT(A.품번,1)='P' THEN N'양산'

		          	ELSE N'개발'

		          END AS 구분

		        , A.품번

		        , CASE WHEN @SITE = N'VN' AND LEN(A.품번) > 1 THEN A.품번 ELSE A.품명 END AS model

		        , N'국내'          AS 매출구분

		        , CASE WHEN MI.품번 IS NOT NULL THEN N'상품' ELSE N'제품' END AS 매출대분류

		        , A.원화판매금액   AS amt

		    FROM DOI_SALE_RESC A

		    LEFT JOIN MERCH_ITEM MI

		      ON MI.품번 = A.품번

		    WHERE A.YYYYMM = @YYYYMM

		 AND A.SITE   = @SITE

		

		    UNION ALL

		

		    -- 해외매출

		    SELECT

		          B.SITE

		        , CASE 

			          WHEN B.품번 LIKE N'VN%' THEN N'카세트'

			          WHEN MI.품번 IS NOT NULL THEN N'구매'

			       WHEN RIGHT(B.품번,1)='P' THEN N'양산'

		          	ELSE N'개발'

		          END AS 구분

		        , B.품번

		        , CASE WHEN @SITE = N'VN' AND LEN(B.품번) > 1 THEN B.품번 ELSE B.품명 END AS model

		        , N'해외'          AS 매출구분

		        , CASE WHEN MI.품번 IS NOT NULL THEN N'상품' ELSE N'제품' END AS 매출대분류

		        , B.원화판매금액   AS amt

		    FROM DOI_INVOICE_RESC B

		    LEFT JOIN MERCH_ITEM MI

		      ON MI.품번 = B.품번

		    WHERE B.YYYYMM = @YYYYMM

		      AND B.SITE   = @SITE

		

		    /*UNION ALL

		

		    -- 기타매출(원천이 DOI_SLCO면 품번이 없으니 별도 라벨)

		    SELECT

		          S.SITE

				, S.구분 AS 구분

		        , NULL AS 품번

		        , S.model

		        , N'*' AS 매출구분

		        , N'기타' AS 매출대분류

		        , ISNULL(S.out_amt,0) AS amt

		    FROM DOI_SLCO S WITH(NOLOCK)

		    WHERE S.YYYYMM = @YYYYMM

		      AND S.SITE   = @SITE

		      AND S.SEL_CODE = @SEL_CODE

		      AND S.expen_sel명 = N'기타매출'*/

        )

        , SALES_BASE AS (

            ------------------------------------------------------------------

            -- (2) 모델별 매출 집계

            ------------------------------------------------------------------

            SELECT

		          구분

		        , model, 매출대분류

		        , SUM(CASE WHEN 매출대분류 = N'제품' THEN amt ELSE 0 END) AS prod_sale_amt

		        , SUM(CASE WHEN 매출대분류 = N'상품' THEN amt ELSE 0 END) AS merch_sale_amt

		        --, SUM(CASE WHEN 매출대분류 = N'기타' THEN amt ELSE 0 END) AS etc_sale_amt

		        , SUM(amt) AS total_sale_amt

		        , SUM(CASE WHEN 매출구분 = N'국내' THEN amt ELSE 0 END) AS domestic_sale_amt

		        , SUM(CASE WHEN 매출구분 = N'해외' THEN amt ELSE 0 END) AS export_sale_amt

		    FROM SALES_RAW

		    GROUP BY 구분, model, 매출대분류

        )

		, MERCH_SALES AS (

		    SELECT

		          S.구분

		        , S.model

		        , SUM(S.amt) AS merch_sale_amt

		    FROM SALES_RAW S

		    INNER JOIN DOI_MATL_RESC M WITH(NOLOCK)

		      ON M.YYYYMM = @YYYYMM

		     AND M.SITE   = @SITE

		     AND M.SEL_CODE = @SEL_CODE

		     AND M.품목자산분류 = N'상품'

		     AND M.품번 = S.품번

		    WHERE S.품번 IS NOT NULL

		    GROUP BY S.구분, S.model

		)

		, MERCH_SALES_SUM AS (

		    SELECT SUM(merch_sale_amt) AS merch_sale_total

		    FROM MERCH_SALES

		)

		, MERCH_COGS_TOTAL AS (

		    SELECT SUM(ISNULL(출고금액,0)) AS merch_cogs_total

		    FROM DOI_MATL_RESC WITH(NOLOCK)

		    WHERE YYYYMM = @YYYYMM

		      AND SITE   = @SITE

		      AND SEL_CODE = @SEL_CODE

		      AND 품목자산분류 = N'상품'

		)

		, MERCH_COGS_ALLOC AS (

		    SELECT

		          MS.구분

		        , MS.model

		        , CASE

		            WHEN MSS.merch_sale_total = 0 THEN 0

		            ELSE MCT.merch_cogs_total * (MS.merch_sale_amt / MSS.merch_sale_total)

		          END AS merch_cogs_amt

		    FROM MERCH_SALES MS

		    CROSS JOIN MERCH_SALES_SUM MSS

		    CROSS JOIN MERCH_COGS_TOTAL MCT

		)        

		, STCO_BASE AS (

		    SELECT

		        S.구분 AS 구분

		        , S.도우코드 AS model

		        , SUM(ISNULL(S.BOH_AMT, 0)) AS begin_fg_amt

		        , SUM(ISNULL(S.IN_AMT, 0))  AS cur_mfg_cost_amt

		        , CAST(NULL AS DECIMAL(18,2)) AS trans_out_amt

		        , SUM(ISNULL(S.EOH_AMT, 0)) AS end_fg_amt

		        , SUM(S.out_amt) AS prod_cogs_amt --select *

		    FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, T_INPUT_AMT AS IN_AMT, EOH_WH0006_AMT AS EOH_AMT, ETCOUT_TOTAL_AMT AS OUTETC_AMT, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) S

		    WHERE S.YYYYMM   = @YYYYMM

		      AND S.SITE     = @SITE

		      AND S.SEL_CODE = @SEL_CODE

		      AND S.COST_TYPE != 'LOSS'

		    GROUP BY S.구분, S.도우코드

		)

		, STCO_OUTETC AS (

			SELECT

			      구분

			    , 도우코드 AS model

			    , SUM(

			        CASE

			            WHEN 구분 = N'양산'

			            THEN -ISNULL(OUTETC_AMT,0)

			            ELSE  ISNULL(OUTETC_AMT,0)

			        END

			      ) AS outetc_amt

			FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, T_INPUT_AMT AS IN_AMT, EOH_WH0006_AMT AS EOH_AMT, ETCOUT_TOTAL_AMT AS OUTETC_AMT, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) S2

			WHERE YYYYMM = @YYYYMM

			  AND SITE = @SITE

			  AND SEL_CODE = @SEL_CODE

			  AND ISNULL(OUTETC_AMT,0) <> 0

			GROUP BY 구분, 도우코드

		)

		, COGS_BASE AS (

		    -- 1) STCO 있는 모델: 상품원가 붙이기

		    SELECT

		          S.구분

		        , S.model

		        , S.begin_fg_amt

		        , S.cur_mfg_cost_amt

		        , S.trans_out_amt

		        , S.end_fg_amt

		        , ISNULL(MCA.merch_cogs_amt,0) AS merch_cogs_amt

		        , CAST(NULL AS DECIMAL(18,2)) AS merch_purchase_amt

		        , S.prod_cogs_amt

		    FROM STCO_BASE S

		    LEFT JOIN MERCH_COGS_ALLOC MCA

		      ON MCA.구분  = S.구분   

		      AND MCA.model = S.model

		

		    UNION ALL

		

		    -- 2) STCO 없는 모델(상품만 판매된 품명): 행을 새로 만들어서 상품원가만 넣기

		    SELECT

		          MCA.구분

		        , MCA.model

		        , CAST(0 AS DECIMAL(18,2)) AS begin_fg_amt

		        , CAST(0 AS DECIMAL(18,2)) AS cur_mfg_cost_amt

		        , CAST(NULL AS DECIMAL(18,2)) AS trans_out_amt

		        , CAST(0 AS DECIMAL(18,2)) AS end_fg_amt

		        , ISNULL(MCA.merch_cogs_amt,0) AS merch_cogs_amt

		        , CAST(NULL AS DECIMAL(18,2)) AS merch_purchase_amt

		        , CAST(0 AS DECIMAL(18,2)) AS prod_cogs_amt

		    FROM MERCH_COGS_ALLOC MCA

		    WHERE NOT EXISTS (

		        SELECT 1

		        FROM STCO_BASE S

		        WHERE S.구분 = MCA.구분

		      AND S.model = MCA.model

		    )

		)

		, COGS_ADJ AS (

		    SELECT

		        a.구분 AS 구분

		        , a.도우코드 AS model

		        , SUM(a.out_amt) AS adj_amt

		    FROM DOI_SLCO a WITH(NOLOCK)

		    WHERE a.YYYYMM = @YYYYMM

		      AND a.SITE   = @SITE

		      AND a.SEL_CODE = @SEL_CODE

		      AND a.expen_sel명 = N'기타매출'

		    GROUP BY a.구분, a.도우코드

		)

        , SGNA_BASE AS (

            ------------------------------------------------------------------

            -- (4) 판관비

            ------------------------------------------------------------------

            SELECT

            	구분

                , ISNULL(NULLIF(LTRIM(RTRIM(mm.도우코드)),''),S.MODEL) AS model

                , SUB_NAME

                , SUM(ISNULL(DIST_AMT,0)) AS amt      -- 배부된 판관비 금액

            FROM DOI_SMCE_COST S

            LEFT JOIN (SELECT DISTINCT MODEL, 도우코드 FROM DOI_VN_STCO WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE) mm ON mm.MODEL=S.MODEL

            JOIN (SELECT yyyymm,site,계정과목,MIN(계정코드) 계정코드 FROM doi_dept_cost WHERE 비용구분=N'판관' GROUP BY yyyymm,site,계정과목) dc

              ON dc.yyyymm=S.yyyymm AND dc.site=S.site AND dc.계정과목=S.SUB_NAME

            JOIN doi_acct da ON da.yyyymm=S.yyyymm AND da.site=S.site AND da.acct=dc.계정코드

            WHERE S.YYYYMM = @YYYYMM

              AND S.SITE = @SITE

              AND S.SEL_CODE = @SEL_CODE

              AND da.상위계정과목 <> N'비용제외' AND ISNULL(da.상위계정과목,N'') <> N''

            GROUP BY S.구분, ISNULL(NULLIF(LTRIM(RTRIM(mm.도우코드)),''),S.MODEL), S.SUB_NAME

        )

        , SGNA_SUM AS (

            ------------------------------------------------------------------

            -- (5) 모델별 판관비 합계

            ------------------------------------------------------------------

            SELECT

                  구분, model

                , SUM(amt) AS sgna_amt

            FROM SGNA_BASE

            GROUP BY 구분, model

        )

		, SCOF_BASE AS (

		    SELECT

		          M.구분

		        , M.model

		        , CAST(COALESCE(XX.scof_amt,0) AS DECIMAL(18,2)) AS scof_amt

		    FROM #MODEL M

		    LEFT JOIN (

		        SELECT

		              구분

		            , 모델 AS model

		            , SUM(COALESCE(매출상계,0)) AS scof_amt

		        FROM DOI_원장상계

		        where  1=1

				   AND YYYYMM = @YYYYMM

				   AND SITE   = @SITE

				   AND SEL_CODE = @SEL_CODE

		        GROUP BY 구분, 모델

		    ) XX

		       ON XX.model = M.model

		      AND XX.구분 = M.구분

		)        



        ----------------------------------------------------------------------

        -- 6. PL 헤더(I~III, IV 합계, V 영업이익) : PL_HEAD

        ----------------------------------------------------------------------

        , PL_HEAD AS (

            ------------------------------------------------------------------

            --  I. 매출액

            ------------------------------------------------------------------

            SELECT 1 rn, '  I. 매출액' AS gubun, M.구분, M.model, ISNULL(S.total_sale_amt,0) - ISNULL(SC.scof_amt,0) AS amt FROM #MODEL M 

        LEFT JOIN SALES_BASE S ON S.model = M.model and S.구분 = M.구분

			LEFT JOIN SCOF_BASE  SC ON SC.model = M.model AND SC.구분 = M.구분

 			-- WHERE S.매출대분류 != '기타'			

            UNION ALL

   			SELECT 2 rn, '    (1) 제품매출' gubun, M.구분, M.model, ISNULL(S.prod_sale_amt,0) FROM #MODEL M 

            LEFT JOIN SALES_BASE S ON S.model = M.model and S.구분 = M.구분

            UNION ALL

            SELECT 3 rn, '    (2) 유상사급' gubun, M.구분, M.model, ISNULL(SC.scof_amt,0) AS amt FROM #MODEL M 

			LEFT JOIN SCOF_BASE SC ON SC.model = M.model AND SC.구분 = M.구분

            UNION ALL

            SELECT 4 rn, '    (3) 상품매출' gubun, M.구분, M.model, ISNULL(S.merch_sale_amt,0) FROM #MODEL M

            LEFT JOIN SALES_BASE S ON S.model = M.model and S.구분 = M.구분



            ------------------------------------------------------------------

            --  II. 매출원가

            ------------------------------------------------------------------

            UNION ALL

            SELECT 5 rn, '  II. 매출원가' gubun, M.구분, M.model, ISNULL(C.prod_cogs_amt,0) + ISNULL(C.merch_cogs_amt,0) /*- ISNULL(SC.scof_amt,0)*/ + ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0) /*[fix261216b] CAPA 미달*/ AS amt 

            FROM #MODEL M 

            LEFT JOIN COGS_BASE C ON C.model = M.model and C.구분 = M.구분

 			LEFT JOIN STCO_OUTETC E ON E.model = M.model AND E.구분  = M.구분

-- 			LEFT JOIN SCOF_BASE SC ON SC.model = M.model AND SC.구분 = M.구분

            UNION ALL

            SELECT 6 rn, '    (1) 제품매출원가' gubun, M.구분, M.model, ISNULL(C.prod_cogs_amt,0)  + ISNULL(A.adj_amt,0) + ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0) /*[fix261216b]*/ AS amt FROM #MODEL M 

            LEFT JOIN COGS_BASE C ON C.model = M.model and C.구분 = M.구분 and C.구분 = M.구분

            LEFT JOIN COGS_ADJ  A ON A.model = M.model AND A.구분 = M.구분

            LEFT JOIN STCO_OUTETC E ON E.model = M.model AND E.구분  = M.구분

            UNION ALL

            SELECT 7 rn, '    (1-1) 조업도 미달원가 (CAPA)' gubun, M.구분, M.model, ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0) AS amt FROM #MODEL M   -- [fix261216b] (1)에 포함된 금액
            UNION ALL
            SELECT 11 rn, '    (2) 상품매출원가' gubun, M.구분, M.model, C.merch_cogs_amt FROM #MODEL M LEFT JOIN COGS_BASE C ON C.model = M.model and C.구분 = M.구분

            UNION ALL

            SELECT 12 rn, '    (3) 제품매출원가조정' gubun, M.구분, M.model, ISNULL(A.adj_amt,0) AS amt FROM #MODEL M

            LEFT JOIN COGS_ADJ  A ON A.model = M.model AND A.구분 = M.구분       

            ------------------------------------------------------------------

            --  III. 매출총이익 = 매출액 - 매출원가

            ------------------------------------------------------------------

            UNION ALL

            SELECT 13 rn, '  III. 매출총이익' gubun, M.구분, M.model, ISNULL(S.total_sale_amt,0) - ISNULL(SC.scof_amt,0)

            - ( ISNULL(C.prod_cogs_amt,0) + ISNULL(C.merch_cogs_amt,0) + ISNULL(D.adj_amt,0) + ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0) )  AS amt

			FROM #MODEL M

            LEFT JOIN SALES_BASE S ON S.model = M.model and S.구분 = M.구분            

			LEFT JOIN COGS_BASE C ON C.model = M.model and C.구분 = M.구분  --where M.model='818U'

			LEFT JOIN COGS_ADJ D ON D.model = M.model and D.구분 = M.구분

			LEFT JOIN STCO_OUTETC E ON E.model = M.model AND E.구분 = M.구분

			LEFT JOIN SCOF_BASE SC ON SC.model = M.model AND SC.구분 = M.구분

			------------------------------------------------------------------

            --  IV. 판매비와관리비 (전체 합계)

            ------------------------------------------------------------------

            UNION ALL

            SELECT 14 rn, '  IV. 판매비와관리비' gubun, M.구분, M.model, ISNULL(G.sgna_amt,0) AS amt FROM #MODEL M

            LEFT JOIN (SELECT model, SUM(sgna_amt) AS sgna_amt FROM SGNA_SUM GROUP BY model) G ON G.model = M.model   /* [261012] 구분 불일치 모델 판관비 누락 방지: 모델 기준 조인 */

            ------------------------------------------------------------------

            --  V. 영업이익 = 매출총이익 - 판관비

            ------------------------------------------------------------------

            UNION ALL

            SELECT 141 rn, '  V. 영업이익'+REPLICATE(NCHAR(0x3000),7) gubun, M.구분, M.model, ISNULL(S.total_sale_amt,0) - ISNULL(SC.scof_amt,0)

        - ( ISNULL(C.prod_cogs_amt,0) + ISNULL(C.merch_cogs_amt,0) + ISNULL(D.adj_amt,0) + ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0) ) - ISNULL(G.sgna_amt,0)  AS amt 

            FROM #MODEL M

            LEFT JOIN SALES_BASE S ON S.model = M.model and S.구분 = M.구분           

            LEFT JOIN COGS_BASE C ON C.model = M.model and C.구분 = M.구분

			LEFT JOIN COGS_ADJ D ON D.model = M.model and D.구분 = M.구분

            LEFT JOIN (SELECT model, SUM(sgna_amt) AS sgna_amt FROM SGNA_SUM GROUP BY model) G ON G.model = M.model   /* [261012] 구분 불일치 모델 판관비 누락 방지: 모델 기준 조인 */

            LEFT JOIN STCO_OUTETC E ON E.model = M.model AND E.구분 = M.구분

			LEFT JOIN SCOF_BASE SC ON SC.model = M.model AND SC.구분 = M.구분

        )



        ----------------------------------------------------------------------

        -- 7. 판관비 세부 항목(이미지 기준 풀버전) : PL_SGNA

        ----------------------------------------------------------------------

        -- 판관비 세부: 고정 27항목 골격 (집계표 VN_SalesAdminByModel과 동일 목록/순서)

        , SGNA_SKEL AS (

            SELECT seq, item FROM (VALUES

                (1,N'판)직원급여'),(2,N'판)상여금'),(3,N'판)제수당'),(4,N'판)퇴직급여'),(5,N'판)복리후생비'),

                (6,N'판)여비교통비'),(7,N'판)접대비'),(8,N'판)통신비'),(9,N'판)수도광열비'),(10,N'판)감가상각비'),

                (11,N'판)지급임차료'),(12,N'판)수선비'),(13,N'판)보험료'),(14,N'판)차량유지비'),(15,N'판)운반비'),

                (16,N'판)교육훈련비'),(17,N'판)도서인쇄비'),(18,N'판)소모품비'),(19,N'판)지급수수료'),(20,N'판)광고선전비'),

                (21,N'판)무형자산상각비'),(22,N'판)견본비'),(23,N'판)사용권자산감가상각비'),(24,N'판)주식보상비용'),(25,N'판)해외시장개척비'),

                (26,N'판)잡비'),(27,N'기술이전비 및 기술지원비')

            ) v(seq,item)

        )

        , SGNA_AMT AS (

            -- doi_smce_cost → doi_dept_cost(판관) 브리지 → doi_acct.상위계정과목(경영계획 우선), 모델별 dist_amt 합

            SELECT B.구분, ISNULL(NULLIF(LTRIM(RTRIM(mm.도우코드)),''),B.model) AS model,

                   COALESCE(NULLIF(A.경영계획과목,N''),A.상위계정과목) AS item,

                   SUM(ISNULL(B.dist_amt,0)) AS amt

            FROM doi_smce_cost B WITH (NOLOCK)

            LEFT JOIN (SELECT DISTINCT MODEL, 도우코드 FROM DOI_VN_STCO WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE) mm ON mm.MODEL=B.model

            JOIN (SELECT yyyymm, site, 계정과목, MIN(계정코드) AS 계정코드 FROM doi_dept_cost WHERE 비용구분 = N'판관' GROUP BY yyyymm, site, 계정과목) dc

                ON dc.yyyymm = B.yyyymm AND dc.site = B.site AND dc.계정과목 = B.sub_name

            JOIN doi_acct A WITH (NOLOCK)

                ON A.yyyymm = B.yyyymm AND A.site = B.site AND A.acct = dc.계정코드

            WHERE B.YYYYMM = @YYYYMM AND B.SITE = @SITE AND B.SEL_CODE = @SEL_CODE

              AND ISNULL(COALESCE(NULLIF(A.경영계획과목,N''),A.상위계정과목),N'') <> N''

            GROUP BY B.구분, ISNULL(NULLIF(LTRIM(RTRIM(mm.도우코드)),''),B.model), COALESCE(NULLIF(A.경영계획과목,N''),A.상위계정과목)

        )

        , PL_SGNA AS (

            SELECT

                14 + SK.seq AS rn,

                N'    (' + CAST(SK.seq AS varchar(2)) + N') ' + SK.item AS gubun,

                M.구분,

                M.model,

                CAST(ISNULL(SUM(AM.amt), 0) AS DECIMAL(18, 2)) AS amt

            FROM SGNA_SKEL SK

            CROSS JOIN #MODEL M

            LEFT JOIN (SELECT model, item, SUM(amt) AS amt FROM SGNA_AMT GROUP BY model, item) AM ON AM.model = M.model AND AM.item = SK.item   /* [261012] 구분 불일치 모델 판관비 누락 방지: 모델 기준 조인 */

            GROUP BY SK.seq, SK.item, M.구분, M.model

        )



        ----------------------------------------------------------------------

        -- 8. PL_HEAD + PL_SGNA 통합 소스 : PL_SOURCE

        ----------------------------------------------------------------------

        , PL_SOURCE AS (

            SELECT rn, gubun, 구분, model, amt

            FROM PL_HEAD



            UNION ALL



   SELECT rn, gubun, 구분, model, amt

            FROM PL_SGNA

        )



        ----------------------------------------------------------------------

        -- 9. PL_SOURCE → #sourceTable

        ----------------------------------------------------------------------

        SELECT

        	구분

            , model

            , rn

            , gubun

            , amt

        INTO #sourceTable

        FROM PL_SOURCE;

       

        ----------------------------------------------------------------------

        -- 10. Z합계 행 추가

        ----------------------------------------------------------------------

        INSERT INTO #sourceTable (구분, model, rn, gubun, amt)

        SELECT

        	'' as 구분

            ,  N'Z합계' AS model

            , rn

		    , gubun

            , SUM(amt) AS amt

        FROM #sourceTable

        GROUP BY rn, gubun order by rn;

       

--		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)

--		VALUES (N'', N'Z합계', 12, N'    (3) 제품매출원가조정', @CostAdj + @LossAdj);

		

		UPDATE #sourceTable

		SET amt = COALESCE(amt,0) /*+ @CostAdj + @LossAdj*/

		WHERE model = N'Z합계'

		  AND rn = 5;

		

--		UPDATE #sourceTable

--		SET amt = COALESCE(amt,0) - @SCOFTotal--- (@CostAdj + @LossAdj)

--		WHERE model = N'Z합계'

--		  AND rn = 13;

		

		UPDATE #sourceTable

		SET amt = COALESCE(amt,0) -- - (@CostAdj + @LossAdj)

		WHERE model = N'Z합계'

		  AND rn = 141;	



       -- 개발 모델 합계

		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)

		SELECT

		    N'개발' AS 구분,

		    N'Z합계개발' AS model,

		    rn,

		    gubun,

		    SUM(amt) AS amt

		FROM #sourceTable

		WHERE 구분 = N'개발'

		GROUP BY rn, 구분, gubun;

		

		-- 양산 모델 합계

		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)

		SELECT

		    N'양산' AS 구분,

		    N'Z합계양산' AS model,

		    rn,

		    gubun,

		    SUM(amt) AS amt

		FROM #sourceTable

		WHERE 구분 = N'양산'

		GROUP BY rn, 구분, gubun;

	

		-- 카세트 합계

		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)

		SELECT

		    N'카세트',

		    N'Z합계카세트',

		    rn, gubun,

		    SUM(amt)

		FROM #sourceTable

		WHERE 구분 = N'카세트'

		GROUP BY rn, gubun;

		

		-- 구매 합계

		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)

		SELECT

		    N'구매',

		    N'Z합계구매',

		    rn, gubun,

		    SUM(amt)

		FROM #sourceTable

		WHERE 구분 = N'구매'

		GROUP BY rn, gubun;	

	

/*		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)

		VALUES (N'', N'Z합계', 3, N'    (2) 유상사급', @SCOFTotal);

	

		UPDATE #sourceTable

		SET amt = COALESCE(amt,0) - @SCOFTotal

		WHERE model = N'Z합계'

		  AND rn    = 1

		  AND gubun = N'  I. 매출액';*/

       

        ----------------------------------------------------------------------

        -- 11. PIVOT용 컬럼

        ----------------------------------------------------------------------

		;WITH COLS AS (

		    SELECT DISTINCT

		        sort_key = CASE 

		                     WHEN 구분 = N'양산'   THEN 10

		                     WHEN 구분 = N'개발'   THEN 20

		                     WHEN 구분 = N'카세트' THEN 30

		                     WHEN 구분 = N'구매'   THEN 40

		                     ELSE 99

		                   END,

		        model_sort = model,

		        col_name = 구분 + model

		    FROM #MODEL

		    WHERE model != ''  --202604월 이전 유상사급 때문에 

		

		    UNION ALL SELECT 910, N'ZZZ', N'양산Z합계양산'

		    UNION ALL SELECT 920, N'ZZZ', N'개발Z합계개발'

		   UNION ALL SELECT 930, N'ZZZ', N'카세트Z합계카세트'

		    UNION ALL SELECT 940, N'ZZZ', N'구매Z합계구매'

		    UNION ALL SELECT 999, N'ZZZ', N'Z합계'

		)

		SELECT

		    @Columns = STRING_AGG(QUOTENAME(col_name), N', ')

		              WITHIN GROUP (ORDER BY sort_key, model_sort, col_name),

		    @PivotColumns = STRING_AGG(

		                      N'COALESCE(' + QUOTENAME(col_name) + N',0) AS ' + QUOTENAME(col_name),

		                      N', '

		                   )

		                   WITHIN GROUP (ORDER BY sort_key, model_sort, col_name)

		FROM COLS;

        

        ----------------------------------------------------------------------

        -- 12. 동적 PIVOT 실행

        ----------------------------------------------------------------------

        SET @SQL = N'

            SELECT 

                P.rn,

                P.gubun,

                ' + @PivotColumns + '

            FROM (

                SELECT rn, gubun, 구분+model as model, amt

                FROM #sourceTable

         ) AS S

            PIVOT (

                SUM(amt) FOR model IN (' + @Columns + ')

            ) AS P

            ORDER BY P.rn;

     ';

		print @SQL;

        EXEC sp_executesql @SQL;





        DROP TABLE #sourceTable;

        DROP TABLE #MODEL;



        COMMIT TRAN;

    END TRY

    BEGIN CATCH

     IF @@TRANCOUNT > 0

            ROLLBACK TRAN;



        SELECT ERROR_MESSAGE() AS ErrorMessage;

    END CATCH;

END;


--;
ALTER PROCEDURE VN_PL_ByModel_Detail
(
    @YYYYMM VARCHAR(6),
    @SITE VARCHAR(4),
    @SEL_CODE VARCHAR(10)
)
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY
        BEGIN TRAN;

       	DECLARE @PivotColumns NVARCHAR(MAX);
        DECLARE @Columns     NVARCHAR(MAX);
        DECLARE @SQL         NVARCHAR(MAX);
       	DECLARE @SCOFTotal DECIMAL(18,2) = 0;
		DECLARE @CostAdj     DECIMAL(18,2) = 0;
		DECLARE @LossAdj     DECIMAL(18,2) = 0;    	

       	DROP TABLE IF EXISTS #MODEL;

        ----------------------------------------------------------------------
        -- 1. 모델 목록 (#MODEL)
        ----------------------------------------------------------------------
		;WITH MERCH_ITEM AS (
		    -- 당월/사업장/SEL 기준 "상품" 품번 목록
		    SELECT DISTINCT M.품번
		    FROM DOI_MATL_RESC M WITH(NOLOCK)
		    WHERE M.YYYYMM   = @YYYYMM
		      AND M.SITE     = @SITE
		      AND M.SEL_CODE = @SEL_CODE
		      AND M.품목자산분류 = N'상품'
		      AND M.품번 IS NOT NULL
		),
		MODEL_LIST AS (
		    -- 국내(매출)
		    SELECT DISTINCT
		        CASE 
		          WHEN A.품번 LIKE N'VN%' THEN N'카세트'
		          WHEN MI.품번 IS NOT NULL THEN N'구매'
		          WHEN RIGHT(A.품번,1)='P' THEN N'양산'
		          ELSE N'개발'
		        END AS 구분,
		        CASE WHEN @SITE = N'VN' AND LEN(A.품번) > 1 THEN A.품번 ELSE A.품명 END AS model
		    FROM DOI_SALE_RESC A
		    LEFT JOIN MERCH_ITEM MI
		      ON MI.품번 = A.품번
		    WHERE A.YYYYMM = @YYYYMM
		      AND A.SITE   = @SITE
		
		    UNION
		
		    -- 해외(인보이스)
		    SELECT DISTINCT
		        CASE 
		          WHEN B.품번 LIKE N'VN%' THEN N'카세트'
		          WHEN MI.품번 IS NOT NULL THEN N'구매'
		          WHEN RIGHT(B.품번,1)='P' THEN N'양산'
		          ELSE N'개발'
		        END AS 구분,
		        CASE WHEN @SITE = N'VN' AND LEN(B.품번) > 1 THEN B.품번 ELSE B.품명 END AS model
		    FROM DOI_INVOICE_RESC B
		    LEFT JOIN MERCH_ITEM MI
		      ON MI.품번 = B.품번
		    WHERE B.YYYYMM = @YYYYMM
		      AND B.SITE   = @SITE
		      
		 
		
		UNION
		
		SELECT
			O.구분,O.모델 AS model
		FROM DOI_원장상계 O
		WHERE 1=1
		   AND YYYYMM = @YYYYMM
		   AND SITE   = @SITE
		   AND SEL_CODE = @SEL_CODE
		   AND COALESCE(O.매출상계,0) <> 0
		)  
		SELECT DISTINCT
		    model, 구분
		INTO #MODEL
		FROM MODEL_LIST;

		SELECT @SCOFTotal = CAST(COALESCE(SUM(FINAL_AMT),0) AS DECIMAL(18,2))
		FROM DOI_SCOF WITH(NOLOCK)
		WHERE yyyymm   = @YYYYMM
		  AND site     = @SITE
		  AND SEL_CODE = @SEL_CODE;

		SELECT @CostAdj = COALESCE(ABS(SUM(ISNULL(대변금액,0))), 0)
		FROM DOI_DEPT_COST WITH(NOLOCK)
		WHERE YYYYMM   = @YYYYMM
		  AND SITE     = @SITE
		  AND SEL_CODE = @SEL_CODE
		  AND 계정과목 = N'제품매출원가'
		  AND 대변금액 <> 0;		 
		 
		SET @LossAdj = 0; 
		 
		-- ===== 금융/영업외/법인세 (회사 전체 → 총합계 컬럼 전용) =====
		DECLARE @FinInc_Int DECIMAL(18,2)=0, @FinInc_FX DECIMAL(18,2)=0;
		DECLARE @FinCost_Int DECIMAL(18,2)=0, @FinCost_FX DECIMAL(18,2)=0;
		DECLARE @NonOpInc DECIMAL(18,2)=0, @NonOpCost DECIMAL(18,2)=0, @CorpTax DECIMAL(18,2)=0;
		SELECT @FinInc_Int = COALESCE(SUM(CASE WHEN 계정과목=N'이자수익' THEN 대변금액 ELSE 0 END),0),
		       @FinInc_FX  = COALESCE(SUM(CASE WHEN 계정과목 LIKE N'%환차익%' THEN 대변금액 ELSE 0 END),0)
		FROM DOI_DEPT_COST WITH(NOLOCK) WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND LEFT(계정코드,3)=N'515';
		SELECT @FinCost_Int = COALESCE(SUM(CASE WHEN 계정과목 LIKE N'%이자비용%' THEN 차변금액 ELSE 0 END),0),
		       @FinCost_FX  = COALESCE(SUM(CASE WHEN 계정과목 LIKE N'%환차손%' THEN 차변금액 ELSE 0 END),0)
		FROM DOI_DEPT_COST WITH(NOLOCK) WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND LEFT(계정코드,3)=N'635';
		SELECT @NonOpInc  = COALESCE(SUM(대변금액),0) FROM DOI_DEPT_COST WITH(NOLOCK) WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND LEFT(계정코드,3)=N'711';
		SELECT @NonOpCost = COALESCE(SUM(차변금액),0) FROM DOI_DEPT_COST WITH(NOLOCK) WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND LEFT(계정코드,3)=N'811';
		SELECT @CorpTax   = COALESCE(SUM(차변금액),0) FROM DOI_DEPT_COST WITH(NOLOCK) WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND LEFT(계정코드,3)=N'821';
		-- 재고흐름(회사 전체 doi_stco) — 기초/당기제조/타계정/기말 총합계 정확화용
		DECLARE @BOH_T DECIMAL(18,2)=0, @IN_T DECIMAL(18,2)=0, @OUTETC_T DECIMAL(18,2)=0, @EOH_T DECIMAL(18,2)=0, @ETCIN_T DECIMAL(18,2)=0;
		SELECT @BOH_T=COALESCE(SUM(BOH_AMT),0), @IN_T=COALESCE(SUM(IN_AMT),0),
		       @OUTETC_T=COALESCE(SUM(OUTETC_AMT),0), @EOH_T=COALESCE(SUM(EOH_AMT),0),
		       @ETCIN_T=COALESCE(SUM(ETCIN_TOTAL_AMT),0)  -- 타계정에서(기타입고) 총합계 = 매출원가(제품)VN 기타입고
		FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, T_INPUT_AMT AS IN_AMT, EOH_WH0006_AMT AS EOH_AMT, ETCOUT_TOTAL_AMT AS OUTETC_AMT, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) X WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND COST_TYPE<>'LOSS';
		-- 기타매출 = DOI_DEPT_COST 계정코드 5118000 대변금액 합 (회사 전체 → 총합계 전용)
		DECLARE @EtcSale DECIMAL(18,2)=0;
		SELECT @EtcSale = COALESCE(SUM(대변금액),0) FROM DOI_DEPT_COST WITH(NOLOCK)
		WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND 계정코드='5118000';

		-- 판매비 = 6417100+6417200 대변(스펙8). 일반관리비 = 판관비집계표총액 − 판매비(스펙9).
		-- 모델별 컬럼은 모델별 판관비 비중으로 안분 → 총합계는 스펙값과 정확히 일치(판매비+일반관리비=모델별 판관비 유지, 영업이익 불변)
		DECLARE @SellTotal DECIMAL(18,2)=0, @SGNATotal DECIMAL(18,2)=0, @SellRate DECIMAL(18,10)=0;
		SELECT @SellTotal = COALESCE(SUM(대변금액),0) FROM DOI_DEPT_COST WITH(NOLOCK)
		WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SEL_CODE AND 계정코드 IN('6417100','6417200');
		SELECT @SGNATotal = COALESCE(SUM(ISNULL(B.DIST_AMT,0)),0)
		FROM DOI_SMCE_COST B WITH(NOLOCK)
		JOIN (SELECT yyyymm,site,계정과목,MIN(계정코드) AS 계정코드 FROM doi_dept_cost WHERE 비용구분=N'판관' GROUP BY yyyymm,site,계정과목) dc
		  ON dc.yyyymm=B.yyyymm AND dc.site=B.site AND dc.계정과목=B.SUB_NAME
		WHERE B.YYYYMM=@YYYYMM AND B.SITE=@SITE AND B.SEL_CODE=@SEL_CODE AND LEFT(dc.계정코드,3) IN('641','642');
		SET @SellRate = CASE WHEN @SGNATotal=0 THEN 0 ELSE @SellTotal/@SGNATotal END;

		DROP TABLE IF EXISTS #sourceTable;
		 ;WITH MERCH_ITEM AS (
		    -- 당월/사업장/SEL 기준 "상품" 품번 목록
		    SELECT DISTINCT M.품번
		    FROM DOI_MATL_RESC M WITH(NOLOCK)
		    WHERE M.YYYYMM   = @YYYYMM
		      AND M.SITE     = @SITE
		      AND M.SEL_CODE = @SEL_CODE
		      AND M.품목자산분류 = N'상품'
		      AND M.품번 IS NOT NULL
		),
        ----------------------------------------------------------------------
        -- 2~5. 연간 매출 / 매출원가 / 판관비
        ----------------------------------------------------------------------
        SALES_RAW AS (
            ------------------------------------------------------------------
            -- (1) 매출 : 국내/해외
            ------------------------------------------------------------------
		    -- 국내매출
		    SELECT
		          A.SITE
		        , CASE 
			          WHEN A.품번 LIKE N'VN%' THEN N'카세트'
			          WHEN MI.품번 IS NOT NULL THEN N'구매'
			          WHEN RIGHT(A.품번,1)='P' THEN N'양산'
		          	ELSE N'개발'
		          END AS 구분
		        , A.품번
		        , CASE WHEN @SITE = N'VN' AND LEN(A.품번) > 1 THEN A.품번 ELSE A.품명 END AS model
		        , N'국내'          AS 매출구분
		        , CASE WHEN MI.품번 IS NOT NULL THEN N'상품' ELSE N'제품' END AS 매출대분류
		        , A.원화판매금액   AS amt
		    FROM DOI_SALE_RESC A
		    LEFT JOIN MERCH_ITEM MI
		      ON MI.품번 = A.품번
		    WHERE A.YYYYMM = @YYYYMM
		 AND A.SITE   = @SITE
		
		    UNION ALL
		
		    -- 해외매출
		    SELECT
		          B.SITE
		        , CASE 
			          WHEN B.품번 LIKE N'VN%' THEN N'카세트'
			          WHEN MI.품번 IS NOT NULL THEN N'구매'
			       WHEN RIGHT(B.품번,1)='P' THEN N'양산'
		          	ELSE N'개발'
		          END AS 구분
		        , B.품번
		        , CASE WHEN @SITE = N'VN' AND LEN(B.품번) > 1 THEN B.품번 ELSE B.품명 END AS model
		        , N'해외'          AS 매출구분
		        , CASE WHEN MI.품번 IS NOT NULL THEN N'상품' ELSE N'제품' END AS 매출대분류
		        , B.원화판매금액   AS amt
		    FROM DOI_INVOICE_RESC B
		    LEFT JOIN MERCH_ITEM MI
		      ON MI.품번 = B.품번
		    WHERE B.YYYYMM = @YYYYMM
		      AND B.SITE   = @SITE
		
		    /*UNION ALL
		
		    -- 기타매출(원천이 DOI_SLCO면 품번이 없으니 별도 라벨)
		    SELECT
		          S.SITE
				, S.구분 AS 구분
		        , NULL AS 품번
		        , S.model
		        , N'*' AS 매출구분
		        , N'기타' AS 매출대분류
		        , ISNULL(S.out_amt,0) AS amt
		    FROM DOI_SLCO S WITH(NOLOCK)
		    WHERE S.YYYYMM = @YYYYMM
		      AND S.SITE   = @SITE
		      AND S.SEL_CODE = @SEL_CODE
		      AND S.expen_sel명 = N'기타매출'*/
        )
        , SALES_BASE AS (
            ------------------------------------------------------------------
            -- (2) 모델별 매출 집계
            ------------------------------------------------------------------
            SELECT
		          구분
		        , model, 매출대분류
		        , SUM(CASE WHEN 매출대분류 = N'제품' THEN amt ELSE 0 END) AS prod_sale_amt
		        , SUM(CASE WHEN 매출대분류 = N'상품' THEN amt ELSE 0 END) AS merch_sale_amt
		        --, SUM(CASE WHEN 매출대분류 = N'기타' THEN amt ELSE 0 END) AS etc_sale_amt
		        , SUM(amt) AS total_sale_amt
		        , SUM(CASE WHEN 매출구분 = N'국내' THEN amt ELSE 0 END) AS domestic_sale_amt
		        , SUM(CASE WHEN 매출구분 = N'해외' THEN amt ELSE 0 END) AS export_sale_amt
		    FROM SALES_RAW
		    GROUP BY 구분, model, 매출대분류
        )
		, MERCH_SALES AS (
		    SELECT
		          S.구분
		        , S.model
		        , SUM(S.amt) AS merch_sale_amt
		    FROM SALES_RAW S
		    INNER JOIN DOI_MATL_RESC M WITH(NOLOCK)
		      ON M.YYYYMM = @YYYYMM
		     AND M.SITE   = @SITE
		     AND M.SEL_CODE = @SEL_CODE
		     AND M.품목자산분류 = N'상품'
		     AND M.품번 = S.품번
		    WHERE S.품번 IS NOT NULL
		    GROUP BY S.구분, S.model
		)
		, MERCH_SALES_SUM AS (
		    SELECT SUM(merch_sale_amt) AS merch_sale_total
		    FROM MERCH_SALES
		)
		, MERCH_COGS_TOTAL AS (
		    SELECT SUM(ISNULL(출고금액,0)) AS merch_cogs_total
		    FROM DOI_MATL_RESC WITH(NOLOCK)
		    WHERE YYYYMM = @YYYYMM
		      AND SITE   = @SITE
		      AND SEL_CODE = @SEL_CODE
		      AND 품목자산분류 = N'상품'
		)
		, MERCH_COGS_ALLOC AS (
		    SELECT
		          MS.구분
		        , MS.model
		        , CASE
		            WHEN MSS.merch_sale_total = 0 THEN 0
		            ELSE MCT.merch_cogs_total * (MS.merch_sale_amt / MSS.merch_sale_total)
		          END AS merch_cogs_amt
		    FROM MERCH_SALES MS
		    CROSS JOIN MERCH_SALES_SUM MSS
		    CROSS JOIN MERCH_COGS_TOTAL MCT
		)        
		, STCO_BASE AS (
		    SELECT
		        S.구분 AS 구분
		        , S.도우코드 AS model
		        , SUM(ISNULL(S.BOH_AMT, 0)) AS begin_fg_amt
		        , SUM(ISNULL(S.IN_AMT, 0))  AS cur_mfg_cost_amt
		        , CAST(NULL AS DECIMAL(18,2)) AS trans_out_amt
		        , SUM(ISNULL(S.EOH_AMT, 0)) AS end_fg_amt
		        , SUM(S.out_amt) AS prod_cogs_amt --select *
		        , SUM(ISNULL(S.ETCIN_TOTAL_AMT,0)) AS etcin_amt   -- 타계정에서(기타입고)
		        , SUM(ISNULL(S.OUTETC_AMT,0))      AS etcout_amt  -- 타계정으로(기타출고)
		    FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, T_INPUT_AMT AS IN_AMT, EOH_WH0006_AMT AS EOH_AMT, ETCOUT_TOTAL_AMT AS OUTETC_AMT, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) S
		    WHERE S.YYYYMM   = @YYYYMM
		      AND S.SITE     = @SITE
		      AND S.SEL_CODE = @SEL_CODE
		      AND S.COST_TYPE != 'LOSS'
		    GROUP BY S.구분, S.도우코드
		)
		, STCO_OUTETC AS (
			SELECT
			      구분
			    , 도우코드 AS model
			    , SUM(
			        CASE
			            WHEN 구분 = N'양산'
			            THEN -ISNULL(OUTETC_AMT,0)
			            ELSE  ISNULL(OUTETC_AMT,0)
			        END
			      ) AS outetc_amt
			FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, T_INPUT_AMT AS IN_AMT, EOH_WH0006_AMT AS EOH_AMT, ETCOUT_TOTAL_AMT AS OUTETC_AMT, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) S2
			WHERE YYYYMM = @YYYYMM
			  AND SITE = @SITE
			  AND SEL_CODE = @SEL_CODE
			  AND ISNULL(OUTETC_AMT,0) <> 0
			GROUP BY 구분, 도우코드
		)
		, COGS_BASE AS (
		    -- 1) STCO 있는 모델: 상품원가 붙이기
		    SELECT
		          S.구분
		        , S.model
		        , S.begin_fg_amt
		        , S.cur_mfg_cost_amt
		        , S.trans_out_amt
		        , S.end_fg_amt
		        , ISNULL(MCA.merch_cogs_amt,0) AS merch_cogs_amt
		        , CAST(NULL AS DECIMAL(18,2)) AS merch_purchase_amt
		        , S.prod_cogs_amt
		        , S.etcin_amt
		        , S.etcout_amt
		    FROM STCO_BASE S
		    LEFT JOIN MERCH_COGS_ALLOC MCA
		      ON MCA.구분  = S.구분   
		      AND MCA.model = S.model
		
		    UNION ALL
		
		    -- 2) STCO 없는 모델(상품만 판매된 품명): 행을 새로 만들어서 상품원가만 넣기
		    SELECT
		          MCA.구분
		        , MCA.model
		        , CAST(0 AS DECIMAL(18,2)) AS begin_fg_amt
		        , CAST(0 AS DECIMAL(18,2)) AS cur_mfg_cost_amt
		        , CAST(NULL AS DECIMAL(18,2)) AS trans_out_amt
		        , CAST(0 AS DECIMAL(18,2)) AS end_fg_amt
		        , ISNULL(MCA.merch_cogs_amt,0) AS merch_cogs_amt
		        , CAST(NULL AS DECIMAL(18,2)) AS merch_purchase_amt
		        , CAST(0 AS DECIMAL(18,2)) AS prod_cogs_amt
		        , CAST(0 AS DECIMAL(18,2)) AS etcin_amt
		        , CAST(0 AS DECIMAL(18,2)) AS etcout_amt
		    FROM MERCH_COGS_ALLOC MCA
		    WHERE NOT EXISTS (
		        SELECT 1
		        FROM STCO_BASE S
		        WHERE S.구분 = MCA.구분
		      AND S.model = MCA.model
		    )
		)
		, COGS_ADJ AS (
		    SELECT
		        a.구분 AS 구분
		        , a.도우코드 AS model
		        , SUM(a.out_amt) AS adj_amt
		    FROM DOI_SLCO a WITH(NOLOCK)
		    WHERE a.YYYYMM = @YYYYMM
		      AND a.SITE   = @SITE
		      AND a.SEL_CODE = @SEL_CODE
		      AND a.expen_sel명 = N'기타매출'
		    GROUP BY a.구분, a.도우코드
		)
        , SGNA_BASE AS (
            ------------------------------------------------------------------
            -- (4) 판관비
            ------------------------------------------------------------------
            SELECT
            	구분
                                , ISNULL(mm.도우코드, sm.MODEL) AS model
                , SUB_NAME
                , SUM(ISNULL(DIST_AMT,0)) AS amt      -- 배부된 판관비 금액
            FROM DOI_SMCE_COST sm
            LEFT JOIN (SELECT DISTINCT MODEL, 도우코드 FROM DOI_VN_STCO WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE) mm ON mm.MODEL=sm.MODEL
            WHERE YYYYMM 	= @YYYYMM
              AND SITE 		= @SITE
              AND SEL_CODE  = @SEL_CODE 
            GROUP BY 구분, ISNULL(mm.도우코드, sm.MODEL), SUB_NAME
        )
        , SGNA_SUM AS (
            ------------------------------------------------------------------
            -- (5) 모델별 판관비 합계
            ------------------------------------------------------------------
            SELECT
                  구분, model
                , SUM(amt) AS sgna_amt
            FROM SGNA_BASE
            GROUP BY 구분, model
        )
        , SGNA_SPLIT AS (
            -- 판관비 641(판매비)/642(일반관리비) 분할 (doi_dept_cost 계정코드 브리지)
            SELECT B.구분, ISNULL(mm.도우코드,B.MODEL) AS model,
                   SUM(CASE WHEN LEFT(dc.계정코드,3)=N'641' THEN ISNULL(B.DIST_AMT,0) ELSE 0 END) AS sell_amt,
                   SUM(CASE WHEN LEFT(dc.계정코드,3)=N'642' THEN ISNULL(B.DIST_AMT,0) ELSE 0 END) AS admin_amt
            FROM DOI_SMCE_COST B WITH(NOLOCK)
            LEFT JOIN (SELECT DISTINCT MODEL, 도우코드 FROM DOI_VN_STCO WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE) mm ON mm.MODEL=B.MODEL
            JOIN (SELECT yyyymm, site, 계정과목, MIN(계정코드) AS 계정코드
                    FROM doi_dept_cost WHERE 비용구분=N'판관'
                    GROUP BY yyyymm, site, 계정과목) dc
              ON dc.yyyymm=B.yyyymm AND dc.site=B.site AND dc.계정과목=B.SUB_NAME
            WHERE B.YYYYMM=@YYYYMM AND B.SITE=@SITE AND B.SEL_CODE=@SEL_CODE
            GROUP BY B.구분, ISNULL(mm.도우코드,B.MODEL)
        )
		, SCOF_BASE AS (
		    SELECT
		          M.구분
		        , M.model
		        , CAST(COALESCE(XX.scof_amt,0) AS DECIMAL(18,2)) AS scof_amt
		    FROM #MODEL M
		    LEFT JOIN (
		        SELECT
		              구분
		            , 모델 AS model
		            , SUM(COALESCE(매출상계,0)) AS scof_amt
		        FROM DOI_원장상계
		        where  1=1
				   AND YYYYMM = @YYYYMM
				   AND SITE   = @SITE
				   AND SEL_CODE = @SEL_CODE
		        GROUP BY 구분, 모델
		    ) XX
		       ON XX.model = M.model
		      AND XX.구분 = M.구분
		)        

        ----------------------------------------------------------------------
        -- 6. PL 헤더(I~III, IV 합계, V 영업이익) : PL_HEAD
        ----------------------------------------------------------------------
        , PL_HEAD AS (
            ------------------------------------------------------------------
            --  1. 매출액 (= 제품매출 + 기타매출[총합계])
            ------------------------------------------------------------------
            SELECT 100 rn, N'  1. 매출액' gubun, M.구분, M.model,
                   ISNULL(S.total_sale_amt,0) - ISNULL(SC.scof_amt,0) AS amt
            FROM #MODEL M
            LEFT JOIN SALES_BASE S ON S.model=M.model AND S.구분=M.구분
            LEFT JOIN SCOF_BASE  SC ON SC.model=M.model AND SC.구분=M.구분
            UNION ALL
            SELECT 101, N'    (2) 제품매출', M.구분, M.model, ISNULL(S.prod_sale_amt,0)
            FROM #MODEL M LEFT JOIN SALES_BASE S ON S.model=M.model AND S.구분=M.구분
            UNION ALL
            SELECT 102, N'      2. 제품매출-수출', M.구분, M.model, ISNULL(S.export_sale_amt,0)
            FROM #MODEL M LEFT JOIN SALES_BASE S ON S.model=M.model AND S.구분=M.구분
            UNION ALL
            SELECT 103, N'    (3) 기타매출', M.구분, M.model, CAST(0 AS DECIMAL(18,2))
            FROM #MODEL M
            UNION ALL
            SELECT 104, N'      1. 기타매출', M.구분, M.model, CAST(0 AS DECIMAL(18,2))
            FROM #MODEL M

            ------------------------------------------------------------------
            --  2. 매출에누리
            ------------------------------------------------------------------
            UNION ALL
            SELECT 200, N'  2. 매출에누리', M.구분, M.model, CAST(0 AS DECIMAL(18,2))
            FROM #MODEL M

            ------------------------------------------------------------------
            --  3. 순매출액 = 매출액 - 매출에누리
            ------------------------------------------------------------------
            UNION ALL
            SELECT 1000, N'  3. 순매출액', M.구분, M.model,
                   ISNULL(S.total_sale_amt,0) - ISNULL(SC.scof_amt,0)
            FROM #MODEL M
            LEFT JOIN SALES_BASE S ON S.model=M.model AND S.구분=M.구분
            LEFT JOIN SCOF_BASE  SC ON SC.model=M.model AND SC.구분=M.구분

            ------------------------------------------------------------------
            --  4. 매출원가 (재고흐름: 기초 + 당기제조 - 타계정대체 - 기말)
            ------------------------------------------------------------------
            UNION ALL
            SELECT 1100, N'  4. 매출원가', M.구분, M.model, ISNULL(C.prod_cogs_amt,0) + ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0) /*[fix261216b] CAPA 미달*/
            FROM #MODEL M LEFT JOIN COGS_BASE C ON C.model=M.model AND C.구분=M.구분
            UNION ALL
            SELECT 1101, N'    (1) 제품매출원가', M.구분, M.model, ISNULL(C.prod_cogs_amt,0) + ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0)
            FROM #MODEL M LEFT JOIN COGS_BASE C ON C.model=M.model AND C.구분=M.구분
            UNION ALL
            SELECT 1102, N'      1. 기초제품재고액', M.구분, M.model, ISNULL(C.begin_fg_amt,0)
            FROM #MODEL M LEFT JOIN COGS_BASE C ON C.model=M.model AND C.구분=M.구분
            UNION ALL
            SELECT 1103, N'      2. 당기제품제조원가', M.구분, M.model, ISNULL(C.cur_mfg_cost_amt,0)
            FROM #MODEL M LEFT JOIN COGS_BASE C ON C.model=M.model AND C.구분=M.구분
            UNION ALL
            SELECT 1104, N'      3. 타계정에서제품대체액', M.구분, M.model, ISNULL(C.etcin_amt,0)
            FROM #MODEL M LEFT JOIN COGS_BASE C ON C.model=M.model AND C.구분=M.구분
            UNION ALL
            SELECT 1105, N'      4. 타계정으로제품대체액', M.구분, M.model, ISNULL(C.etcout_amt,0)
            FROM #MODEL M LEFT JOIN COGS_BASE C ON C.model=M.model AND C.구분=M.구분
            UNION ALL
            SELECT 1106, N'      5. 기말제품재고액', M.구분, M.model, ISNULL(C.end_fg_amt,0)
            FROM #MODEL M LEFT JOIN COGS_BASE C ON C.model=M.model AND C.구분=M.구분

            ------------------------------------------------------------------
            --  5. 매출이익 = 순매출액 - 매출원가
            ------------------------------------------------------------------
            UNION ALL
            SELECT 1107, N'      6. 조업도 미달원가 (CAPA)', M.구분, M.model, ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0)   -- [fix261216b]
            FROM #MODEL M
            UNION ALL
            SELECT 2000, N'  5. 매출이익', M.구분, M.model,
                   (ISNULL(S.total_sale_amt,0) - ISNULL(SC.scof_amt,0)) - ISNULL(C.prod_cogs_amt,0) - ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0)
            FROM #MODEL M
            LEFT JOIN SALES_BASE S ON S.model=M.model AND S.구분=M.구분
            LEFT JOIN SCOF_BASE  SC ON SC.model=M.model AND SC.구분=M.구분
            LEFT JOIN COGS_BASE  C ON C.model=M.model AND C.구분=M.구분

            ------------------------------------------------------------------
            --  8. 판매비(641) / 9. 일반관리비(642)  — 세부항목은 주석처리
            ------------------------------------------------------------------
            UNION ALL
            SELECT 2400, N'  8. 판매비', M.구분, M.model, (ISNULL(SP.sell_amt,0)+ISNULL(SP.admin_amt,0)) * @SellRate
            FROM #MODEL M LEFT JOIN SGNA_SPLIT SP ON SP.model=M.model AND SP.구분=M.구분
            UNION ALL
            SELECT 2500, N'  9. 일반관리비', M.구분, M.model, (ISNULL(SP.sell_amt,0)+ISNULL(SP.admin_amt,0)) * (1-@SellRate)
            FROM #MODEL M LEFT JOIN SGNA_SPLIT SP ON SP.model=M.model AND SP.구분=M.구분

            ------------------------------------------------------------------
            --  10. 영업이익 = 매출이익 + (재무이익-재무비용) - (판매비+일반관리비)
            --      재무이익/비용은 회사 전체(총합계 전용 행)에서 가감
            ------------------------------------------------------------------
            UNION ALL
            SELECT 3000, N'  10. 영업이익', M.구분, M.model,
                   ((ISNULL(S.total_sale_amt,0) - ISNULL(SC.scof_amt,0)) - ISNULL(C.prod_cogs_amt,0) - ISNULL((SELECT SUM(K.SHORT_AMT) FROM DOI_VN_CAPA_SHORT_MODEL K WHERE K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SEL_CODE AND K.MODEL=M.model),0))
                   - ISNULL(SP.sell_amt,0) - ISNULL(SP.admin_amt,0)
            FROM #MODEL M
            LEFT JOIN SALES_BASE S ON S.model=M.model AND S.구분=M.구분
            LEFT JOIN SCOF_BASE  SC ON SC.model=M.model AND SC.구분=M.구분
            LEFT JOIN COGS_BASE  C ON C.model=M.model AND C.구분=M.구분
            LEFT JOIN SGNA_SPLIT SP ON SP.model=M.model AND SP.구분=M.구분
        )

        ----------------------------------------------------------------------
        -- 7. 판관비 세부 항목(이미지 기준 풀버전) : PL_SGNA
        ----------------------------------------------------------------------
        -- 판관비 세부: 고정 27항목 골격 (집계표 VN_SalesAdminByModel과 동일 목록/순서)
        , SGNA_SKEL AS (
            SELECT seq, item FROM (VALUES
                (1,N'판)직원급여'),(2,N'판)상여금'),(3,N'판)제수당'),(4,N'판)퇴직급여'),(5,N'판)복리후생비'),
                (6,N'판)여비교통비'),(7,N'판)접대비'),(8,N'판)통신비'),(9,N'판)수도광열비'),(10,N'판)감가상각비'),
                (11,N'판)지급임차료'),(12,N'판)수선비'),(13,N'판)보험료'),(14,N'판)차량유지비'),(15,N'판)운반비'),
                (16,N'판)교육훈련비'),(17,N'판)도서인쇄비'),(18,N'판)소모품비'),(19,N'판)지급수수료'),(20,N'판)광고선전비'),
                (21,N'판)무형자산상각비'),(22,N'판)견본비'),(23,N'판)사용권자산감가상각비'),(24,N'판)주식보상비용'),(25,N'판)해외시장개척비'),
                (26,N'판)잡비'),(27,N'기술이전비 및 기술지원비'),(28,N'판)외주용역비')
            ) v(seq,item)
        )
        , SGNA_AMT AS (
            -- doi_smce_cost → doi_dept_cost(판관) 브리지 → doi_acct.상위계정과목(경영계획 우선), 모델별 dist_amt 합
            SELECT B.구분, ISNULL(mm.도우코드,B.model) AS model,
                   COALESCE(NULLIF(A.경영계획과목,N''),A.상위계정과목) AS item,
                   SUM(ISNULL(B.dist_amt,0)) AS amt
            FROM doi_smce_cost B WITH (NOLOCK)
            LEFT JOIN (SELECT DISTINCT MODEL, 도우코드 FROM DOI_VN_STCO WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE) mm ON mm.MODEL=B.model
            JOIN (SELECT yyyymm, site, 계정과목, MIN(계정코드) AS 계정코드 FROM doi_dept_cost WHERE 비용구분 = N'판관' GROUP BY yyyymm, site, 계정과목) dc
                ON dc.yyyymm = B.yyyymm AND dc.site = B.site AND dc.계정과목 = B.sub_name
            JOIN doi_acct A WITH (NOLOCK)
                ON A.yyyymm = B.yyyymm AND A.site = B.site AND A.acct = dc.계정코드
            WHERE B.YYYYMM = @YYYYMM AND B.SITE = @SITE AND B.SEL_CODE = @SEL_CODE
              AND ISNULL(COALESCE(NULLIF(A.경영계획과목,N''),A.상위계정과목),N'') <> N''
            GROUP BY B.구분, ISNULL(mm.도우코드,B.model), COALESCE(NULLIF(A.경영계획과목,N''),A.상위계정과목)
        )
        , PL_SGNA AS (
            SELECT
                40 + SK.seq AS rn,
                N'    (' + CAST(SK.seq AS varchar(2)) + N') ' + SK.item AS gubun,
                M.구분,
                M.model,
                CAST(ISNULL(SUM(AM.amt), 0) AS DECIMAL(18, 2)) AS amt
            FROM SGNA_SKEL SK
            CROSS JOIN #MODEL M
            LEFT JOIN SGNA_AMT AM ON AM.구분 = M.구분 AND AM.model = M.model AND AM.item = SK.item
            GROUP BY SK.seq, SK.item, M.구분, M.model
        )

        /* ======================================================================
           [보류] 판관비 세목(계정과목 단위) — 계산로직만 작성, 화면 미표시(주석)
             경로: doi_smce_cost(모델배부) → doi_dept_cost(판관) → doi_acct 계정과목
             부모 = 상위계정과목(판관 (n)항목), 세목 = ACCT_NAME(또는 경영계획과목)
             활성화 시: 아래 CTE 주석 해제 + rn을 부모(40+seq) 하위로 부여하여
                        PL_SOURCE에 UNION ALL 추가.
        , PL_SGNA_DETAIL AS (
            SELECT
                B.구분, B.model,
                A.상위계정과목 AS 판관항목,           -- 부모 (n) 항목
                COALESCE(NULLIF(A.경영계획과목,N''), A.ACCT_NAME) AS 세목,
                SUM(ISNULL(B.dist_amt,0)) AS amt
            FROM doi_smce_cost B WITH(NOLOCK)
            JOIN (SELECT yyyymm, site, 계정과목, MIN(계정코드) AS 계정코드
                    FROM doi_dept_cost WHERE 비용구분 = N'판관'
                    GROUP BY yyyymm, site, 계정과목) dc
              ON dc.yyyymm = B.yyyymm AND dc.site = B.site AND dc.계정과목 = B.sub_name
            JOIN doi_acct A WITH(NOLOCK)
              ON A.yyyymm = B.yyyymm AND A.site = B.site AND A.acct = dc.계정코드
            WHERE B.YYYYMM = @YYYYMM AND B.SITE = @SITE AND B.SEL_CODE = @SEL_CODE
              AND A.상위계정과목 LIKE N'판)%'
            GROUP BY B.구분, B.model, A.상위계정과목,
                     COALESCE(NULLIF(A.경영계획과목,N''), A.ACCT_NAME)
        )
        ====================================================================== */

        ----------------------------------------------------------------------
        -- 8. PL_HEAD + PL_SGNA 통합 소스 : PL_SOURCE
        ----------------------------------------------------------------------
        , PL_SOURCE AS (
            SELECT rn, gubun, 구분, model, amt
            FROM PL_HEAD
            -- [보류] 판관 세부항목(판)직원급여 등 28항목)은 화면 미표시 — 판매비/일반관리비는 합계만
            -- UNION ALL
            -- SELECT rn, gubun, 구분, model, amt FROM PL_SGNA
        )

        ----------------------------------------------------------------------
        -- 9. PL_SOURCE → #sourceTable
        ----------------------------------------------------------------------
        SELECT
        	구분
            , model
            , rn
            , gubun
            , amt
        INTO #sourceTable
        FROM PL_SOURCE;
       
        ----------------------------------------------------------------------
        -- 10. Z합계 행 추가
        ----------------------------------------------------------------------
        INSERT INTO #sourceTable (구분, model, rn, gubun, amt)
        SELECT
        	'' as 구분
            ,  N'Z합계' AS model
            , rn
		    , gubun
            , SUM(amt) AS amt
        FROM #sourceTable
        GROUP BY rn, gubun order by rn;
       
--		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)
--		VALUES (N'', N'Z합계', 12, N'    (3) 제품매출원가조정', @CostAdj + @LossAdj);
		
		UPDATE #sourceTable
		SET amt = COALESCE(amt,0) /*+ @CostAdj + @LossAdj*/
		WHERE model = N'Z합계'
		  AND rn = 5;
		
--		UPDATE #sourceTable
--		SET amt = COALESCE(amt,0) - @SCOFTotal--- (@CostAdj + @LossAdj)
--		WHERE model = N'Z합계'
--		  AND rn = 13;
		
		UPDATE #sourceTable
		SET amt = COALESCE(amt,0) -- - (@CostAdj + @LossAdj)
		WHERE model = N'Z합계'
		  AND rn = 141;

		-- 재고흐름 5항목: 총합계는 회사 전체 doi_stco 잔액으로 (모델별 컬럼은 출고발생 모델 커버분)
		UPDATE #sourceTable SET amt = @BOH_T     WHERE model=N'Z합계' AND rn=1102;   -- 기초제품재고액
		UPDATE #sourceTable SET amt = @IN_T      WHERE model=N'Z합계' AND rn=1103;   -- 당기제품제조원가
		UPDATE #sourceTable SET amt = @ETCIN_T   WHERE model=N'Z합계' AND rn=1104;   -- 타계정에서제품대체액(기타입고)
		UPDATE #sourceTable SET amt = @OUTETC_T  WHERE model=N'Z합계' AND rn=1105;   -- 타계정으로제품대체액(기타출고) [양수 표시]
		UPDATE #sourceTable SET amt = @EOH_T     WHERE model=N'Z합계' AND rn=1106;   -- 기말제품재고액 [양수 표시]

		-- (3) 기타매출 = 5118000 대변합 (총합계 전용) → 매출액/순매출액/매출이익/영업이익에 가산
		UPDATE #sourceTable SET amt = @EtcSale                     WHERE model=N'Z합계' AND rn IN (103,104);
		UPDATE #sourceTable SET amt = COALESCE(amt,0) + @EtcSale   WHERE model=N'Z합계' AND rn IN (100,1000,2000,3000);  -- 영업이익(3000)은 EtcSale 미가산(총원가 정의)

		-- ===== 6.재무활동이익 / 7.재무활동비용 (회사 전체 → 총합계 컬럼 전용) =====
		INSERT INTO #sourceTable (구분, model, rn, gubun, amt) VALUES
		  (N'', N'Z합계', 2100, N'  6. 재무활동으로 부터의 이익', @FinInc_Int + @FinInc_FX),
		  (N'', N'Z합계', 2200, N'  7. 재무활동으로부터의 비용',  @FinCost_Int + @FinCost_FX),
		  (N'', N'Z합계', 2300, N'    - 재무 비용',               @FinCost_Int);
		-- 10. 영업이익 = 매출이익 − 판관비 (재무활동 미가감: 영업외이므로 영업이익 제외 / 총원가 VIII 영업이익과 일치)
		--     [직전 kyh 버전 로직] 재무이익/비용은 별도 표시행(2100/2200/2300)에만, 영업이익엔 미반영
		-- UPDATE #sourceTable
		--    SET amt = COALESCE(amt,0) + (@FinInc_Int + @FinInc_FX) - (@FinCost_Int + @FinCost_FX)
		--  WHERE model=N'Z합계' AND rn=3000;

       -- 개발 모델 합계
		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)
		SELECT
		    N'개발' AS 구분,
		    N'Z합계개발' AS model,
		    rn,
		    gubun,
		    SUM(amt) AS amt
		FROM #sourceTable
		WHERE 구분 = N'개발'
		GROUP BY rn, 구분, gubun;
		
		-- 양산 모델 합계
		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)
		SELECT
		    N'양산' AS 구분,
		    N'Z합계양산' AS model,
		    rn,
		    gubun,
		    SUM(amt) AS amt
		FROM #sourceTable
		WHERE 구분 = N'양산'
		GROUP BY rn, 구분, gubun;
	
		-- 카세트 합계
		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)
		SELECT
		    N'카세트',
		    N'Z합계카세트',
		    rn, gubun,
		    SUM(amt)
		FROM #sourceTable
		WHERE 구분 = N'카세트'
		GROUP BY rn, gubun;
		
		-- 구매 합계
		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)
		SELECT
		    N'구매',
		    N'Z합계구매',
		    rn, gubun,
		    SUM(amt)
		FROM #sourceTable
		WHERE 구분 = N'구매'
		GROUP BY rn, gubun;	
	
/*		INSERT INTO #sourceTable (구분, model, rn, gubun, amt)
		VALUES (N'', N'Z합계', 3, N'    (2) 유상사급', @SCOFTotal);
	
		UPDATE #sourceTable
		SET amt = COALESCE(amt,0) - @SCOFTotal
		WHERE model = N'Z합계'
		  AND rn    = 1
		  AND gubun = N'  I. 매출액';*/
       
        ----------------------------------------------------------------------
        -- 11. PIVOT용 컬럼
        ----------------------------------------------------------------------
		;WITH COLS AS (
		    SELECT DISTINCT
		        sort_key = CASE 
		                     WHEN 구분 = N'양산'   THEN 10
		                     WHEN 구분 = N'개발'   THEN 20
		                     WHEN 구분 = N'카세트' THEN 30
		                     WHEN 구분 = N'구매'   THEN 40
		                     ELSE 99
		                   END,
		        model_sort = model,
		        col_name = 구분 + model
		    FROM #MODEL
		    WHERE model != ''  --202604월 이전 유상사급 때문에 
		
		    UNION ALL SELECT 910, N'ZZZ', N'양산Z합계양산'
		    UNION ALL SELECT 920, N'ZZZ', N'개발Z합계개발'
		   UNION ALL SELECT 930, N'ZZZ', N'카세트Z합계카세트'
		    UNION ALL SELECT 940, N'ZZZ', N'구매Z합계구매'
		    UNION ALL SELECT 999, N'ZZZ', N'Z합계'
		)
		SELECT
		    @Columns = STRING_AGG(QUOTENAME(col_name), N', ')
		              WITHIN GROUP (ORDER BY sort_key, model_sort, col_name),
		    @PivotColumns = STRING_AGG(
		                      N'COALESCE(' + QUOTENAME(col_name) + N',0) AS ' + QUOTENAME(col_name),
		                      N', '
		                   )
		                   WITHIN GROUP (ORDER BY sort_key, model_sort, col_name)
		FROM COLS;
        
        ----------------------------------------------------------------------
        -- 12. 동적 PIVOT 실행
        ----------------------------------------------------------------------
        SET @SQL = N'
            SELECT 
                P.rn,
                P.gubun,
                ' + @PivotColumns + '
            FROM (
                SELECT rn, gubun, 구분+model as model, amt
                FROM #sourceTable
         ) AS S
            PIVOT (
                SUM(amt) FOR model IN (' + @Columns + ')
            ) AS P
            ORDER BY P.rn;
     ';
		print @SQL;
        EXEC sp_executesql @SQL;


        DROP TABLE #sourceTable;
        DROP TABLE #MODEL;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
     IF @@TRANCOUNT > 0
            ROLLBACK TRAN;

        SELECT ERROR_MESSAGE() AS ErrorMessage;
    END CATCH;
END;

--;
ALTER PROCEDURE VN_TotalCost_Tree
(
    @YYYYMM VARCHAR(6),
    @SITE   VARCHAR(4),
    @SELCODE VARCHAR(6)
)
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY
        BEGIN TRAN;

        DECLARE @Columns         NVARCHAR(MAX) = N'';
        DECLARE @ModelSelectCols NVARCHAR(MAX) = N'';
        DECLARE @SumYangsan      NVARCHAR(MAX) = N'0';
        DECLARE @SumDev          NVARCHAR(MAX) = N'0';
        DECLARE @SumCassette     NVARCHAR(MAX) = N'0';
       	DECLARE @SumPurchase     NVARCHAR(MAX) = N'0';
        DECLARE @SumYangsan_Sale NVARCHAR(MAX)=N'0';
        DECLARE @SumYangsan_Qty  NVARCHAR(MAX)=N'0';
		DECLARE @SumDev_Sale     NVARCHAR(MAX)=N'0';
		DECLARE @SumDev_Qty      NVARCHAR(MAX)=N'0';
		DECLARE @SumCas_Sale     NVARCHAR(MAX)=N'0';
		DECLARE @SumCas_Qty      NVARCHAR(MAX)=N'0';
		DECLARE @SumPur_Sale     NVARCHAR(MAX)=N'0';
		DECLARE @SumPur_Qty      NVARCHAR(MAX)=N'0';
        DECLARE @SumYangsan_Bep NVARCHAR(MAX)=N'0';
		DECLARE @SumDev_Bep     NVARCHAR(MAX)=N'0';  --손익분기점 : Break-Even Point (BEP) Operating Profit
		DECLARE @SumCas_Bep     NVARCHAR(MAX)=N'0';
		DECLARE @SumPur_Bep     NVARCHAR(MAX)=N'0';
		DECLARE @SumYangsan_Cm  NVARCHAR(MAX)=N'0';  -- 한계이익 : Contribution Margin
		DECLARE @SumDev_Cm      NVARCHAR(MAX)=N'0';
		DECLARE @SumCas_Cm      NVARCHAR(MAX)=N'0';
		DECLARE @SumPur_Cm      NVARCHAR(MAX)=N'0';
        DECLARE @SumYangsan_Op NVARCHAR(MAX)=N'0';
		DECLARE @SumDev_Op     NVARCHAR(MAX)=N'0';  -- 영업이익  : Operating Profit
		DECLARE @SumCas_Op     NVARCHAR(MAX)=N'0';
		DECLARE @SumPur_Op     NVARCHAR(MAX)=N'0';
        DECLARE @SumYangsan_FiX  NVARCHAR(MAX)=N'0';
		DECLARE @SumDev_Fix      NVARCHAR(MAX)=N'0';
--		DECLARE @SumCas_Fix      NVARCHAR(MAX)=N'0';
--		DECLARE @SumPur_Fix      NVARCHAR(MAX)=N'0';

        DECLARE @SCOFTotal DECIMAL(18,2) = 0;
        DECLARE @EtcSale DECIMAL(18,2) = 0;

        DECLARE @SQL             NVARCHAR(MAX);

        /*==============================================================
          0) 매출 발생 모델만 추출 (SALES_BASE)
        ==============================================================*/
		;WITH MERCH_ITEM AS (
		    -- 당월/사업장/SEL 기준 "상품" 품번 목록
		    SELECT DISTINCT M.품번
		    FROM DOI_MATL_RESC M WITH(NOLOCK)
		    WHERE M.YYYYMM   = @YYYYMM
		      AND M.SITE     = @SITE
		      AND M.SEL_CODE = @SELCODE
		      AND M.품목자산분류 = N'상품'
		      AND M.품번 IS NOT NULL
		),        
       SALES_RAW AS (
		    -- 국내매출
		    SELECT
		          A.SITE
		        , CASE
			        WHEN MI.품번 IS NOT NULL THEN N'구매'
		            WHEN LEFT(A.품번, 2) = 'VN' THEN N'카세트'
		            WHEN RIGHT(A.품번, 1) = 'P' THEN N'양산'
		            ELSE N'개발'
		          END AS 구분
		        , A.품번
		        , CASE WHEN @SITE = N'VN' AND LEN(A.품번) > 1 THEN A.품번 ELSE A.품명 END AS model
		        , N'국내' AS 매출구분
		        , CASE WHEN MI.품번 IS NOT NULL THEN N'상품' ELSE N'제품' END AS 매출대분류
		        , CAST(A.원화판매금액 AS DECIMAL(18,2)) AS amt
		    FROM DOI_SALE_RESC A WITH(NOLOCK)
		    LEFT JOIN MERCH_ITEM MI
		      ON MI.품번 = A.품번
		    WHERE A.YYYYMM = @YYYYMM
		      AND A.SITE   = @SITE
		
		    UNION ALL
		    -- 해외매출
		    SELECT
		          B.SITE
		        , CASE
			        WHEN MI.품번 IS NOT NULL THEN N'구매'			        
		            WHEN LEFT(B.품번, 2) = 'VN' THEN N'카세트'
		            WHEN RIGHT(B.품번, 1) = 'P' THEN N'양산'
		            ELSE N'개발'
		          END AS 구분
		        , B.품번
		        , CASE WHEN @SITE = N'VN' AND LEN(B.품번) > 1 THEN B.품번 ELSE B.품명 END AS model
		        , N'해외' AS 매출구분
		        , CASE WHEN MI.품번 IS NOT NULL THEN N'상품' ELSE N'제품' END AS 매출대분류
		        , CAST(B.원화판매금액 AS DECIMAL(18,2)) AS amt
		    FROM DOI_INVOICE_RESC B WITH(NOLOCK)
		    LEFT JOIN MERCH_ITEM MI
		      ON MI.품번 = B.품번
		    WHERE B.YYYYMM = @YYYYMM
		      AND B.SITE   = @SITE
		       
		    /*UNION ALL  --2026.02.15 KYH 삭제
		      
            --기타매출
			SELECT
	          S.SITE
	        , S.구분
	        , NULL AS 품번
	        , S.model
	        , N'*'  AS 매출구분
	        , N'기타' AS 매출대분류
	        , CAST(ISNULL(/*S.out_amt*/0,0) AS DECIMAL(18,2)) AS amt
	    FROM DOI_SLCO S WITH(NOLOCK)
	    WHERE S.YYYYMM = @YYYYMM
	      AND S.SITE   = @SITE
	      AND S.SEL_CODE = @SELCODE
	      AND S.expen_sel명 = N'기타매출'*/
	  
	     UNION ALL  
		      
            --기타매출
			SELECT
	          S.SITE
	        , S.구분
	        , NULL AS 품번
	        , S.model
	        , N'*'  AS 매출구분
	        , N'기타' AS 매출대분류
	        , CAST(ISNULL(/*S.out_amt*/0,0) AS DECIMAL(18,2)) AS amt
	    FROM DOI_SLCO S WITH(NOLOCK)
	    WHERE S.YYYYMM = @YYYYMM
	      AND S.SITE   = @SITE
	      AND S.SEL_CODE = @SELCODE
	      AND S.MODEL = 'EXTRA' 
			  
        ),
        SALES_BASE AS (
		    SELECT
		          구분
		        , model
		        , SUM(CASE WHEN 매출대분류 = N'제품' THEN amt ELSE 0 END) AS prod_sale_amt
		        , SUM(CASE WHEN 매출대분류 = N'상품' THEN amt ELSE 0 END) AS merch_sale_amt
		        , SUM(CASE WHEN 매출대분류 = N'기타' THEN amt ELSE 0 END) AS etc_sale_amt
		        , SUM(amt) AS total_sale_amt
		    FROM SALES_RAW
		    GROUP BY 구분, model
        )
        SELECT *
        INTO #SALES_BASE
        FROM SALES_BASE;
        --WHERE COALESCE(total_sale_amt,0) <> 0;

        /*==============================================================
          1) #MODEL : 모델 + 제품구조/카세트 포함
        ==============================================================*/
        ;WITH MODEL_BASE AS (
            SELECT
                  S.model
                , S.구분 AS 구분
                , CASE
	                  WHEN S.구분 = N'구매' THEN N'상품'
                      WHEN S.구분 = N'카세트' THEN N'카세트'
                      WHEN LEFT(S.model, 1) = 'I' THEN 'ITG'
                      WHEN LEFT(S.model, 1) = 'H' THEN 'HTG'
                      WHEN LEFT(S.model, 1) = 'C' THEN 'Coated'
                      ELSE 'UTG'
                  END AS 제품구조
                , CASE
                      WHEN S.구분 = N'카세트' THEN 1
                      WHEN LEFT(S.model, 2) = 'VN' THEN 1   -- 안전장치(모델명이 VN으로 오는 경우)
                      ELSE 0
                  END AS is_cassette
            FROM #SALES_BASE S
        )
        SELECT
              model
            , 구분
            , 제품구조
            , is_cassette
            , (CASE
                  WHEN 구분 = N'카세트' THEN N'카세트'
                  WHEN 구분 = N'개발'   THEN N'개발'
                  WHEN 구분 = N'구매'   THEN N'구매'                  
                  ELSE N'양산'
               END) + model AS pivot_key
			,	CASE
				    WHEN LEFT(model, 1) BETWEEN '0' AND '9' THEN 0
				    ELSE 1
				END AS sort_numeric  
            , CASE
                  WHEN 구분 = N'양산' THEN 1
                  WHEN 구분 = N'개발' THEN 2
                  WHEN 구분 = N'카세트' THEN 3
                  WHEN 구분 = N'구매' THEN 4                  
                  ELSE 9
              END AS sort_group
            , CASE 제품구조
                  WHEN 'UTG' THEN 1
                  WHEN 'ITG' THEN 2
                  WHEN 'HTG' THEN 3
                  WHEN 'Coated' THEN 4
                  WHEN N'카세트' THEN 8
                  WHEN N'상품' THEN 9                  
                  ELSE 9
              END AS sort_structure
        INTO #MODEL
        FROM MODEL_BASE;
       
       SELECT @SCOFTotal = CAST(COALESCE(SUM(FINAL_AMT),0) AS DECIMAL(18,2))
	   FROM DOI_SCOF WITH(NOLOCK)
	   WHERE yyyymm  = @YYYYMM
	    AND site   	 = @SITE
        AND sel_code = @SELCODE

        -- (4)기타매출 = DOI_DEPT_COST 계정코드 5118000 대변금액 합 (회사 전체 → 총합계 전용, PL_Detail과 동일 소스)
        SELECT @EtcSale = CAST(COALESCE(SUM(대변금액),0) AS DECIMAL(18,2))
        FROM DOI_DEPT_COST WITH(NOLOCK)
        WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND SEL_CODE=@SELCODE AND 계정코드='5118000';

        -- [VN 260804] ③ 부재료비(6272) TRAY 비율 (재료비 세부 안분용)
        DECLARE @vTrayRate float = 0;
        ;WITH si AS (
           SELECT ISNULL(SUM(CAST(mc.투입금액 AS float)),0) sub
           FROM doi_expn_matl mc JOIN DOI_VN_MATERIAL m ON m.자재번호=mc.항목 AND m.yyyymm=@YYYYMM
           WHERE mc.yyyymm=@YYYYMM AND mc.site=@SITE AND mc.sel_code=@SELCODE AND mc.원가구분=N'재료비' AND m.품목자산분류=N'Sub Material'),
         tr AS (SELECT ISNULL(SUM(금액),0) tray FROM DOI_VN_ETC_INOUT WHERE yyyymm=@YYYYMM AND 품목자산분류=N'Sub Material' AND UPPER(소분류) LIKE N'%TRAY%')
        SELECT @vTrayRate = CASE WHEN si.sub=0 THEN 0 WHEN tr.tray>si.sub THEN 1 ELSE tr.tray/si.sub END FROM si CROSS JOIN tr;

        -- [fix261126a] 계정과목→계정코드 브리지: 당월 부서별 비용에 없는 계정(기초재고로 넘어온 원가 등)은 다른 달 코드로 보완.
        --   당월만 보면 코드가 비어 재료비·노무비·제조경비 어디에도 안 들어가 V.매출원가와 합계가 어긋났음(7월 104.67, 8월 10,047.59 등).
        IF OBJECT_ID('tempdb..#DC') IS NOT NULL DROP TABLE #DC;
        SELECT DISTINCT CAST(@YYYYMM AS varchar(6)) yyyymm, site, 계정과목, 계정코드
        INTO #DC FROM doi_dept_cost WITH(NOLOCK) WHERE yyyymm=@YYYYMM AND site=@SITE;
        INSERT INTO #DC (yyyymm, site, 계정과목, 계정코드)
        SELECT @YYYYMM, @SITE, x.계정과목, x.계정코드
        FROM (SELECT 계정과목, 계정코드, ROW_NUMBER() OVER(PARTITION BY 계정과목 ORDER BY yyyymm DESC, 계정코드) rk
              FROM doi_dept_cost WITH(NOLOCK)
              WHERE site=@SITE AND yyyymm<>@YYYYMM
                AND 계정과목 IN (SELECT acct_name FROM DOI_VN_STCO WITH(NOLOCK) WHERE yyyymm=@YYYYMM AND sel_code=@SELCODE)) x
        WHERE x.rk=1 AND NOT EXISTS (SELECT 1 FROM #DC d WHERE d.계정과목=x.계정과목);

		/*==============================================================
		  (추가) 1-1) 변동비/고정비 프로시저 결과 받아오기 (세로형)
		==============================================================*/
		IF OBJECT_ID('tempdb..#VAR') IS NOT NULL DROP TABLE #VAR;
		IF OBJECT_ID('tempdb..#FIX') IS NOT NULL DROP TABLE #FIX;
		
		CREATE TABLE #VAR (
		  rn   INT,
		  gubun NVARCHAR(200) COLLATE DATABASE_DEFAULT,
		  구분  NVARCHAR(20)  COLLATE DATABASE_DEFAULT,
		  model NVARCHAR(200) COLLATE DATABASE_DEFAULT,
		  amt  DECIMAL(18,2)
		);
		
		CREATE TABLE #FIX (
		  rn   INT,
		  gubun NVARCHAR(200) COLLATE DATABASE_DEFAULT,
		  구분  NVARCHAR(20)  COLLATE DATABASE_DEFAULT,
		  model NVARCHAR(200) COLLATE DATABASE_DEFAULT,
		  amt  DECIMAL(18,2)
		);
		
		INSERT INTO #VAR (rn, gubun, 구분, model, amt)
		EXEC DOI_변동비_ByModel @YYYYMM=@YYYYMM, @SITE=@SITE , @SELCODE = @SELCODE;
		--EXEC DOI_VariableCostByModel @YYYYMM=@YYYYMM, @SITE=@SITE , @SELCODE = @SELCODE;
		
		INSERT INTO #FIX (rn, gubun, 구분, model, amt)
		EXEC DOI_고정비_ByModel @YYYYMM=@YYYYMM, @SITE=@SITE, @SELCODE = @SELCODE; 
		--EXEC DOI_FixedCostByModel @YYYYMM=@YYYYMM, @SITE=@SITE, @SELCODE = @SELCODE; 

       SELECT @SumYangsan_FiX = CAST(COALESCE(SUM(AMT),0) AS DECIMAL(18,2)) 
       FROM #FIX 
       WHERE 구분=N'양산'

       SELECT @SumDev_Fix = CAST(COALESCE(SUM(AMT),0) AS DECIMAL(18,2)) 
       FROM #FIX 
       WHERE 구분=N'개발'
      
        /*==============================================================
          2) #RN
        ==============================================================*/
        -- 고정 항목 골격 (집계표 VN_ManufacturingExpense* / VN_SalesAdmin* 와 동일 목록/순서)
        IF OBJECT_ID('tempdb..#SKL_LAB') IS NOT NULL DROP TABLE #SKL_LAB;
        IF OBJECT_ID('tempdb..#SKL_EXP') IS NOT NULL DROP TABLE #SKL_EXP;
        IF OBJECT_ID('tempdb..#SKL_SGA') IS NOT NULL DROP TABLE #SKL_SGA;
        SELECT N'12.'+RIGHT(N'0'+CAST(seq AS varchar(2)),2) tree_id, 16+seq rn,
               N'    ('+CAST(seq AS varchar(2))+N') '+item gubun, CAST(item AS nvarchar(200)) item, seq
        INTO #SKL_LAB
        FROM (VALUES (1,N'제)급여-직원'),(2,N'제)상여금'),(3,N'제)제수당'),(4,N'제)퇴직급여'),(5,N'제)주식보상비용'),(6,N'제)급여-사회보험료'),(7,N'제)급여-건강보험'),(8,N'제)급여-노동자실업보험료'),(9,N'제)급여-노동자노조비'),(10,N'제)급여-개인소득세'),(11,N'제)급여-기타')) v(seq,item);
        SELECT CAST(N'13.'+RIGHT(N'0'+CAST(seq AS varchar(2)),2) AS nvarchar(20)) tree_id, 30+seq+CASE WHEN seq>=13 THEN 2 ELSE 0 END rn,
               CAST(N'    ('+CAST(seq AS varchar(2))+N') '+item AS nvarchar(200)) gubun, CAST(item AS nvarchar(200)) item, seq
        INTO #SKL_EXP
        FROM (VALUES (1,N'제)직원급여'),(2,N'제)상여금'),(3,N'제)제수당'),(4,N'제)퇴직급여'),(5,N'제)주식보상비용'),(6,N'제)급여-사회보험료'),(7,N'제)급여-건강보험'),(8,N'제)급여-노동자실업보험료'),(9,N'제)급여-노동자노조비'),(10,N'제)급여-개인소득세'),(11,N'제)급여-기타'),(12,N'제)급여-기타비용'),(13,N'제)여비교통비'),(14,N'제)통신비'),(15,N'제)수도광열비'),(16,N'제)전력비'),(17,N'제)감가상각비'),(18,N'제)지급임차료'),(19,N'제)수선비'),(20,N'제)보험료'),(21,N'제)차량유지비'),(22,N'제)운반비'),(23,N'제)교육훈련비'),(24,N'제)도서인쇄비'),(25,N'제)소모품비'),(26,N'제)지급수수료'),(27,N'제)외주가공비'),(28,N'제)사용권자산감가상각비'),(29,N'제)검사비'),(30,N'제)견본비'),(31,N'기술지원 및 기술이전비')) v(seq,item);
        -- 공구 및 도구비용 별도 2항목 ((12) 뒤 rn43/44, 감가상각비에서 제외)
        INSERT #SKL_EXP(tree_id, rn, gubun, item, seq) VALUES
          (N'13.51', 43, N'    (1-1) 제)공구 및 도구 비용 - 상각비용', N'제)공구 및 도구 비용 - 상각비용', 121),
          (N'13.52', 44, N'    (1-2) 제)공구 및 도구 비용 -일회성비용', N'제)공구 및 도구 비용 -일회성비용', 122);
        SELECT N'16.'+RIGHT(N'0'+CAST(seq AS varchar(2)),2) tree_id, 75+seq rn,
               N'    ('+CAST(seq AS varchar(2))+N') '+item gubun, CAST(item AS nvarchar(200)) item, seq
        INTO #SKL_SGA
        FROM (VALUES (1,N'판)직원급여'),(2,N'판)상여금'),(3,N'판)제수당'),(4,N'판)퇴직급여'),(5,N'판)복리후생비'),(6,N'판)여비교통비'),(7,N'판)접대비'),(8,N'판)통신비'),(9,N'판)수도광열비'),(10,N'판)감가상각비'),(11,N'판)지급임차료'),(12,N'판)수선비'),(13,N'판)보험료'),(14,N'판)차량유지비'),(15,N'판)운반비'),(16,N'판)교육훈련비'),(17,N'판)도서인쇄비'),(18,N'판)소모품비'),(19,N'판)지급수수료'),(20,N'판)광고선전비'),(21,N'판)무형자산상각비'),(22,N'판)견본비'),(23,N'판)사용권자산감가상각비'),(24,N'판)주식보상비용'),(25,N'판)해외시장개척비'),(26,N'판)잡비'),(27,N'기술이전비 및 기술지원비')) v(seq,item);

        SELECT tree_id, rn, gubun
        INTO #RN
        FROM (
            SELECT N'10' tree_id, 1 rn, N'  I. 매출액' gubun UNION ALL
            SELECT N'10.01', 2, N'    (1) 제품매출' UNION ALL
            SELECT N'10.02', 3, N'        수량' UNION ALL
            SELECT N'10.03', 4, N'        단가' UNION ALL
            SELECT N'10.04', 5, N'    (2) 유상사급' UNION ALL
            SELECT N'10.05', 6, N'    (3) 상품매출' UNION ALL
            SELECT N'10.06', 7, N'    (4) 기타매출' UNION ALL
            SELECT N'11', 8, N'  II. 재료비' UNION ALL
            SELECT N'11.01', 9,  N'    (1) 원재료_원장' UNION ALL
            SELECT N'11.02', 10, N'    (2) 원재료_카세트 부품' UNION ALL
            SELECT N'11.03', 11, N'    (3) 원재료_PF' UNION ALL
            SELECT N'11.04', 12, N'    (4) 원재료_PL' UNION ALL
            SELECT N'11.05', 13, N'    (5) 원재료_약액' UNION ALL
            SELECT N'11.06', 14, N'    (6) 부재료비 (6272)_TRAY' UNION ALL
            SELECT N'11.07', 15, N'    (7) 부재료비 (6272)_기타' UNION ALL
            SELECT N'12', 16, N'  III. 노무비' UNION ALL
            SELECT N'13', 30, N'  IV. 제조경비' UNION ALL
            SELECT N'14', 70, N'  V. 매출원가' UNION ALL
            SELECT N'14.01', 71, N'    (1) 제품매출원가' UNION ALL
            SELECT N'14.02', 72, N'    (2) 상품매출원가' UNION ALL
            SELECT N'14.03', 73, N'    (3) 조업도 미달원가 (CAPA)' UNION ALL   -- [fix261216b]
            SELECT N'16', 75, N'  VI. 판관비' UNION ALL
            SELECT N'17', 110, N'  VII. 총원가' UNION ALL
            SELECT N'18', 111, N'  VIII. 영업이익' UNION ALL
            SELECT N'18.01', 112, N'    영업이익률' UNION ALL
            SELECT N'19', 120, N'  IX. 한계이익' UNION ALL
            SELECT N'19.01', 121, N'    한계이익률' UNION ALL
            SELECT N'20', 130, N'  X. 손익분기점'+ REPLICATE(NCHAR(0x3000), 5) UNION ALL
            SELECT tree_id, rn, gubun FROM #SKL_LAB UNION ALL
            SELECT tree_id, rn, gubun FROM #SKL_EXP UNION ALL
            SELECT tree_id, rn, gubun FROM #SKL_SGA
        ) A;
       
        /*==============================================================
          3) FACT (rn/gubun/model/amt)
             - 매출: #SALES_BASE
             - 재료비: doi_mat_cost
             - 노무비/제조경비: doi_expen_matl
             - V 재고조정: DOI_COST + DOI_STCO
             - VI 판관비: DOI_SMCE_COST
             - VII 총원가: 재고조정 + 판관비
             - VIII 영업이익: 매출액 - 총원가 
             - IX~X: 우선 NULL
        ==============================================================*/
        ;WITH MERCH_ITEM AS (
      SELECT DISTINCT M.품번
            FROM DOI_MATL_RESC M WITH(NOLOCK)
            WHERE M.YYYYMM   = @YYYYMM
              AND M.SITE     = @SITE
              AND M.SEL_CODE = @SELCODE
              AND M.품목자산분류 = N'상품'
              AND M.품번 IS NOT NULL
        ),
       SALES_FACT AS (
            SELECT 1 rn, N'  I. 매출액'     AS gubun, 구분, model, total_sale_amt AS amt FROM #SALES_BASE
            UNION ALL
            SELECT 2 rn, N'    (1) 제품매출' AS gubun, 구분, model, prod_sale_amt AS amt FROM #SALES_BASE
   			UNION ALL
    		SELECT 6 rn, N'    (3) 상품매출'   AS gubun, 구분, model, merch_sale_amt  AS amt FROM #SALES_BASE        
           ),
        QTY_BASE AS (
		    SELECT
		          CASE
                      WHEN MI.품번 IS NOT NULL THEN N'구매'     
		              WHEN LEFT(A.품번, 2) = 'VN' THEN N'카세트'
		              WHEN RIGHT(A.품번, 1) = 'P' THEN N'양산'
		              ELSE N'개발'
		          END AS 구분
		        , CASE WHEN @SITE = N'VN' AND LEN(A.품번) > 1 THEN A.품번 ELSE A.품명 END AS model
		        , SUM(A.수량) AS qty
		    FROM (
                SELECT YYYYMM, SITE, 품번, 품명, 수량 FROM DOI_SALE_RESC WHERE YYYYMM = @YYYYMM AND SITE = @SITE
                UNION ALL
                SELECT YYYYMM, SITE, 품번, 품명, 수량 FROM DOI_INVOICE_RESC WHERE YYYYMM = @YYYYMM AND SITE = @SITE
		    ) A
            LEFT JOIN MERCH_ITEM MI ON MI.품번 = A.품번
            GROUP BY
                CASE
                    WHEN MI.품번 IS NOT NULL THEN N'구매'
                    WHEN LEFT(A.품번, 2) = 'VN' THEN N'카세트'
                    WHEN RIGHT(A.품번, 1) = 'P' THEN N'양산'
                    ELSE N'개발'
                END,
                CASE WHEN @SITE = N'VN' AND LEN(A.품번) > 1 THEN A.품번 ELSE A.품명 END
		),
		QTY_FACT AS (
		    SELECT
		          3 AS rn
		        , N'        수량' AS gubun
		        , 구분
		        , model
		        , CAST(qty AS DECIMAL(18,2)) AS amt
		    FROM QTY_BASE
		),
		PRICE_BASE AS (
		    SELECT
		          CASE
		              WHEN MI.품번 IS NOT NULL THEN N'구매'
		              WHEN LEFT(A.품번, 2) = 'VN' THEN N'카세트'
		              WHEN RIGHT(A.품번, 1) = 'P' THEN N'양산'
		              ELSE N'개발'
		          END AS 구분
		        , CASE WHEN @SITE = N'VN' AND LEN(A.품번) > 1 THEN A.품번 ELSE A.품명 END AS model
		        , SUM(A.매출금액) AS sale_amt
		        , SUM(A.수량)     AS qty
		    FROM (
		        SELECT 품번, 품명, 수량, 원화판매금액 AS 매출금액 FROM DOI_SALE_RESC WHERE YYYYMM = @YYYYMM AND SITE = @SITE
		        UNION ALL
		        SELECT 품번, 품명, 수량, 원화판매금액 AS 매출금액 FROM DOI_INVOICE_RESC WHERE YYYYMM = @YYYYMM AND SITE = @SITE
		    ) A
		    LEFT JOIN MERCH_ITEM MI ON MI.품번 = A.품번
		    GROUP BY
		        CASE
		            WHEN MI.품번 IS NOT NULL THEN N'구매'
		            WHEN LEFT(A.품번, 2) = 'VN' THEN N'카세트'
		            WHEN RIGHT(A.품번, 1) = 'P' THEN N'양산'
		            ELSE N'개발'
		        END,
		        CASE WHEN @SITE = N'VN' AND LEN(A.품번) > 1 THEN A.품번 ELSE A.품명 END
		),
		PRICE_FACT AS (
		    SELECT
		          4 AS rn
		        , N'        단가' AS gubun
		        , 구분
		        , model
		        , CAST(
		              CASE WHEN qty = 0 THEN 0
		                   ELSE sale_amt / qty
		              END
		          AS DECIMAL(18,2)) AS amt
		    FROM PRICE_BASE
		),
		SCOF_BASE AS (
		    SELECT
		          5 AS rn
		        , N'    (2) 유상사급' AS gubun
		        , N'총합계' AS 구분
		        , N'총합계' AS model
		        , CAST(COALESCE(SUM(FINAL_AMT),0) AS DECIMAL(18,2)) AS amt
		    FROM DOI_SCOF WITH(NOLOCK)
		    WHERE yyyymm  = @YYYYMM
		      AND site    = @SITE
              AND sel_code= @SELCODE
		),
		ETC_SALE_BASE AS (
            SELECT 7 rn, 
                   N'    매출원가조정' gubun, 
                   구분, 
                 model,
                   SUM(out_amt) AS amt
            FROM doi_slco a WITH(NOLOCK)
            WHERE yyyymm = @YYYYMM
              AND site   = @SITE
              AND sel_code = @SELCODE
              and EXPEN_SEL명 = '기타매출'
            GROUP BY 구분, model
		),		
		MAT_BASE AS (
            SELECT
            	구분
                , 도우코드 AS model
                , acct_name
                , out_amt AS amt --select distinct acct_name
   FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) doi_stco
            WHERE yyyymm = @YYYYMM
              AND site   = @SITE
              AND sel_code = @SELCODE
              and expen_sel IN('MDAX','MIAX')  --직접재료비, 간접재료비
              and out_amt != 0
            -- [VN 260804] ③구조B: 부재료비(6272계정)를 재료비에 포함(627이지만 재료성). 제조경비(EXP_ITEMS)는 6272 미포함이라 이중계상 없음.
            UNION ALL
            SELECT a.구분, a.도우코드 AS model, a.acct_name, a.out_amt AS amt
            FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt FROM DOI_VN_STCO WITH(NOLOCK)) a
            WHERE a.yyyymm=@YYYYMM AND a.site=@SITE AND a.sel_code=@SELCODE
              AND a.expen_sel NOT IN('MDAX','MIAX') AND a.out_amt != 0
              AND EXISTS(SELECT 1 FROM #DC dc WHERE dc.yyyymm=@YYYYMM AND dc.site=@SITE AND dc.계정과목=a.acct_name AND LEFT(dc.계정코드,4)='6272')
        ),
        MAT_AGG AS (
            -- II. 재료비 (MDAX/MIAX + 6272). 세부는 MAT_DETAIL(투입 구성비 안분).
            SELECT 8 rn, N'  II. 재료비' gubun, 구분, model, SUM(amt) amt
            FROM MAT_BASE
            GROUP BY 구분, model
          ),
        -- [VN 260804] ③ 재료비 세부 안분: 투입 재료 구성비(doi_expn_matl 재료비 → DOI_VN_MATERIAL 분류) × 매출원가 재료비(MAT_AGG)
        MAT_INPUT AS (
            SELECT
              SUM(CASE WHEN cat=N'원장'   THEN amt ELSE 0 END) glass,
              SUM(CASE WHEN cat=N'PF'     THEN amt ELSE 0 END) pf,
              SUM(CASE WHEN cat=N'PL'     THEN amt ELSE 0 END) pl,
              SUM(CASE WHEN cat=N'약액'   THEN amt ELSE 0 END) chem,
              SUM(CASE WHEN cat=N'부재료' THEN amt ELSE 0 END) sub,
              NULLIF(SUM(amt),0) tot
            FROM (
              SELECT CASE WHEN m.품목자산분류=N'Raw Material' AND m.자재소분류 LIKE N'%Glass%' THEN N'원장'
                          WHEN m.품목자산분류=N'Raw Material' AND m.자재소분류 LIKE N'PF%' THEN N'PF'
                          WHEN m.품목자산분류=N'Raw Material' AND m.자재소분류 LIKE N'PL%' THEN N'PL'
                          WHEN m.품목자산분류=N'Raw Material' AND UPPER(m.자재소분류) LIKE N'%CHEMICAL%' THEN N'약액'
                          ELSE N'부재료' END cat,
                     CAST(mc.투입금액 AS float) amt
              FROM (SELECT 항목 자재번호, 투입금액 FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SELCODE AND 원가구분=N'재료비') mc
              LEFT JOIN DOI_VN_MATERIAL m ON m.자재번호=mc.자재번호 AND m.yyyymm=@YYYYMM
            ) t
        ),
        MAT_DETAIL AS (
            SELECT rn, gubun, 구분, model, CAST(amt AS decimal(18,2)) amt FROM (
              SELECT 9  rn, N'    (1) 원재료_원장' gubun, ma.구분, ma.model, ma.amt*mi.glass/mi.tot amt FROM MAT_AGG ma CROSS JOIN MAT_INPUT mi
              UNION ALL SELECT 11, N'    (3) 원재료_PF',          ma.구분, ma.model, ma.amt*mi.pf/mi.tot   FROM MAT_AGG ma CROSS JOIN MAT_INPUT mi
              UNION ALL SELECT 12, N'    (4) 원재료_PL',          ma.구분, ma.model, ma.amt*mi.pl/mi.tot   FROM MAT_AGG ma CROSS JOIN MAT_INPUT mi
              UNION ALL SELECT 13, N'    (5) 원재료_약액',        ma.구분, ma.model, ma.amt*mi.chem/mi.tot FROM MAT_AGG ma CROSS JOIN MAT_INPUT mi
              UNION ALL SELECT 14, N'    (6) 부재료비 (6272)_TRAY', ma.구분, ma.model, ma.amt*mi.sub/mi.tot*@vTrayRate     FROM MAT_AGG ma CROSS JOIN MAT_INPUT mi
              UNION ALL SELECT 15, N'    (7) 부재료비 (6272)_기타', ma.구분, ma.model, ma.amt*mi.sub/mi.tot*(1-@vTrayRate) FROM MAT_AGG ma CROSS JOIN MAT_INPUT mi
            ) x
        ),
        LABOR_BASE AS (
         SELECT 16+총원가_순서 rn, N'    ('+CAST(총원가_순서 as varchar(1))+') '+b.상위계정과목 as gubun, a.구분, a.도우코드 AS model,
                   SUM(out_amt) AS amt
            FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) a
            LEFT JOIN #DC dc
                   ON dc.yyyymm=a.yyyymm AND dc.site=a.site AND dc.계정과목=a.acct_name
            inner join doi_acct b on(a.yyyymm=b.yyyymm and a.site=b.site
                   and ( b.acct_name = a.acct_name
                         OR ( b.acct = dc.계정코드
                              AND NOT EXISTS (SELECT 1 FROM doi_acct bx WHERE bx.yyyymm=a.yyyymm AND bx.site=a.site AND bx.acct_name=a.acct_name) ) ) )
            WHERE a.yyyymm = @YYYYMM
              AND a.site   = @SITE
              AND a.sel_code = @SELCODE
              AND b.상위계정과목 in ('제)임원급여','제)직원급여', '제)상여금', '제)제수당', '제)퇴직급여', '제)주식보상비용')
            GROUP BY a.구분, a.도우코드 ,b.상위계정과목,b.총원가_순서
        ),  
        LABOR_AGG AS (
            -- III. 노무비 합계 = doi_stco 622 계정 전체 (상세 LABOR_ITEMS와 동일 소스로 정합)
            SELECT 16 rn, N'  III. 노무비' gubun, a.구분, a.도우코드 AS model, SUM(a.out_amt) AS amt
            FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) a
            JOIN #DC dc
              ON dc.yyyymm=a.yyyymm AND dc.site=a.site AND dc.계정과목=a.acct_name
            WHERE a.yyyymm=@YYYYMM AND a.site=@SITE AND a.sel_code=@SELCODE
              AND LEFT(dc.계정코드,3)='622' AND a.out_amt<>0
            GROUP BY a.구분, a.도우코드
        ),
        EXP_BASE AS (
                 SELECT 22+총원가_순서 rn, N'    ('+CAST(총원가_순서 as varchar(2))+') '+b.상위계정과목 as gubun, a.구분, a.도우코드 AS model,
                   SUM(out_amt) AS amt
            FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) a
            LEFT JOIN #DC dc
                   ON dc.yyyymm=a.yyyymm AND dc.site=a.site AND dc.계정과목=a.acct_name
            inner join doi_acct b on(a.yyyymm=b.yyyymm and a.site=b.site
                   and ( b.acct_name = a.acct_name
                         OR ( b.acct = dc.계정코드
                              AND NOT EXISTS (SELECT 1 FROM doi_acct bx WHERE bx.yyyymm=a.yyyymm AND bx.site=a.site AND bx.acct_name=a.acct_name) ) ) )
            WHERE a.yyyymm = @YYYYMM
              AND a.site   = @SITE
              AND a.sel_code = @SELCODE
              AND b.상위계정과목 in ('제)복리후생비','제)여비교통비','제)통신비','제)수도광열비','제)전력비','제)세금과공과','제)감가상각비','제)지급임차료','제)수선비','제)보험료','제)차량유지비','제)운반비','제)교육훈련비','제)도서인쇄비','제)소모품비','제)지급수수료','제)외주가공비','제)사용권자산감가상각비','제)검사비','제)견본비','제)공구 및 도구비용')
            GROUP BY a.구분, a.도우코드 ,b.상위계정과목,b.총원가_순서
            UNION ALL
            /*SELECT 22 rn, N'  EXTRA' gubun, 구분, model, out_amt
             FROM doi_slco a WITH(NOLOCK)
            WHERE a.yyyymm = @YYYYMM
              AND a.site   = @SITE
              AND a.sel_code = @SELCODE
              AND a.model = 'EXTRA'
            UNION ALL*/
            SELECT 22 rn, N'  기타출고' gubun, 구분, 도우코드 AS model, out_amt
             FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) a
            WHERE a.yyyymm = @YYYYMM
              AND a.site   = @SITE
              AND a.sel_code = @SELCODE
              AND a.acct_name = '*'
              AND a.out_amt != 0
        ),
        EXP_AGG AS (
            SELECT 30 rn, N'  IV. 제조경비' gubun, 구분, model,
                   SUM(amt) AS amt
            FROM EXP_BASE 
            GROUP BY 구분, model
        ),

        /* ====== 상품매출원가 ====== */
        MERCH_COGS AS ( 
            SELECT 99 rn, N'    상품매출원가' gubun, M.구분, M.model,
                   CAST(COALESCE(SUM(R.출고금액),0) AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            LEFT JOIN DOI_MATL_RESC R WITH(NOLOCK)
              ON R.YYYYMM = @YYYYMM
             AND R.SITE   = @SITE
             AND R.SEL_CODE = @SELCODE
             AND R.품목자산분류 = N'상품'
             AND (CASE WHEN @SITE = N'VN' AND LEN(R.품번) > 1 THEN R.품번 ELSE R.품명 END) = M.model
            WHERE M.구분 = N'구매'
            GROUP BY M.구분, M.model
        ),				
		
        /* ====== 제품매출원가(doi_stco OUT, 비LOSS) = 실제 제품출고원가 ====== */
        PROD_COGS AS (
            SELECT 구분, 도우코드 AS model, CAST(SUM(out_amt) AS DECIMAL(18,2)) AS amt
            FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) doi_stco
            WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SELCODE
              AND COST_TYPE <> 'LOSS'
            GROUP BY 구분, 도우코드
        ),
        /* ====== [fix261216b] CAPA 미달원가(DOI_VN_CAPA_SHORT_MODEL, 매출수량 비율 배부) ====== */
        CAPA_ITEM AS (
            SELECT M.구분, M.model, K.ITEM AS item, CAST(SUM(K.SHORT_AMT) AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            JOIN DOI_VN_CAPA_SHORT_MODEL K WITH(NOLOCK)
              ON K.YYYYMM=@YYYYMM AND K.SITE=@SITE AND K.SEL_CODE=@SELCODE AND K.MODEL=M.model
            GROUP BY M.구분, M.model, K.ITEM
        ),
        CAPA_COGS AS (
            SELECT 구분, model, CAST(SUM(amt) AS DECIMAL(18,2)) AS amt FROM CAPA_ITEM GROUP BY 구분, model
        ),
        TOTAL_MFG AS (
            /*SELECT 43 rn, N'    당기총제조원가' gubun, M.구분, M.model,
                   SUM(COALESCE(A.[in],0)) AS amt
            FROM #MODEL M
            LEFT JOIN DOI_COST A  
            ON A.YYYYMM   = @YYYYMM
            AND A.SITE     = @SITE
            AND A.SEL_CODE = @SELCODE
            AND A.model = M.model 
            AND A.구분 = M.구분
            GROUP BY M.구분, M.MODEL*/
            -- V 매출원가 = 제품매출원가(doi_stco 실제출고원가) + 상품매출원가
			SELECT 70 rn, N'  V. 매출원가' gubun, M.구분, M.model,
                   CAST(COALESCE(PC.amt,0) + COALESCE(XX.amt,0) + COALESCE(KC.amt,0) AS DECIMAL(18,2)) AS amt   -- [fix261216b] + CAPA 미달
            FROM #MODEL M
            LEFT JOIN PROD_COGS     PC ON PC.model = M.model AND PC.구분 = M.구분
            LEFT JOIN MERCH_COGS    XX ON XX.model = M.model AND XX.구분 = M.구분
            LEFT JOIN CAPA_COGS     KC ON KC.model = M.model AND KC.구분 = M.구분
            ),
        /* ====== V 매출원가 하위: (1)제품매출원가 (2)상품매출원가 ====== */
        PROD_COGS_FACT AS (
            SELECT 71 rn, N'    (1) 제품매출원가' gubun, M.구분, M.model,
                   CAST(COALESCE(PC.amt,0) AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            LEFT JOIN PROD_COGS PC ON PC.model = M.model AND PC.구분 = M.구분
            ),
        MERCH_COGS_FACT AS (
            SELECT 72 rn, N'    (2) 상품매출원가' gubun, M.구분, M.model,
                   CAST(COALESCE(XX.amt,0) AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            LEFT JOIN MERCH_COGS XX ON XX.model = M.model AND XX.구분 = M.구분
            ),
        ADJ_SALE AS (  --26-02-13 삭제
            SELECT 44 rn, N'    매출원가조정' gubun, M.구분, M.model,
                   COALESCE(E.amt,0) AS amt
            FROM #MODEL M
            LEFT JOIN ETC_SALE_BASE E ON E.model = M.model AND E.구분 = M.구분
        ),
        
        /* ====== V 재고조정 ======
           재고조정 = (기초재공 - 기말재공) + (기초제품 - 기말제품)
                   + (타계정입고(재공/제품) - 타계정출고(재공/제품))
        */
		COST_ADJ AS (  --26-02-13 삭제
		    SELECT
		          YYYYMM, SITE, 구분, MODEL
		        , SUM(COALESCE(BOH+ADJ_BOH,0))       AS BOH
		        , SUM(COALESCE(EOH,0))       AS EOH
		        , SUM(COALESCE(RMAIN_AMT,0)) AS RMAIN_AMT
		    FROM DOI_COST WITH(NOLOCK)
		    WHERE YYYYMM  = @YYYYMM
		      AND SITE    = @SITE
              AND SEL_CODE= @SELCODE
		    GROUP BY YYYYMM, SITE, 구분, MODEL
		),
		STCO_ADJ AS ( 
		    SELECT
		          YYYYMM, SITE, 구분, MODEL
		        , SUM(COALESCE(BOH_AMT,0))    AS BOH_AMT
		        , SUM(COALESCE(EOH_AMT,0))    AS EOH_AMT
		        , SUM(COALESCE(INETC_AMT,0))  AS INETC_AMT
		        , SUM(COALESCE(OUTETC_AMT,0)) AS OUTETC_AMT
		    FROM DOI_STCO WITH(NOLOCK)
		    WHERE YYYYMM = @YYYYMM
		      AND SITE   = @SITE
		      AND SEL_CODE = @SELCODE
		      AND ACCT_NAME != '기타출고'
		    GROUP BY YYYYMM, SITE, 구분, MODEL
		),
		INV_ADJ AS (
		    SELECT
		          45 rn
		        , N'  V. 재고조정' gubun
		        , M.구분
		        , M.model
		        , CAST(
		              (COALESCE(C.BOH,0) - COALESCE(C.EOH,0))
		            + (COALESCE(S.BOH_AMT,0) - COALESCE(S.EOH_AMT,0))
		            /*+ COALESCE(C.RMAIN_AMT,0)*/
		            + COALESCE(S.INETC_AMT,0)
		            - COALESCE(S.OUTETC_AMT,0)
		          AS DECIMAL(18,2)) AS amt
		    FROM #MODEL M
		    LEFT JOIN COST_ADJ C
		           ON C.YYYYMM = @YYYYMM
		          AND C.SITE   = @SITE
		          AND C.MODEL  = M.model
		          AND C.구분    = M.구분
		    LEFT JOIN STCO_ADJ S
		           ON S.YYYYMM = @YYYYMM
		          AND S.SITE   = @SITE
		       AND S.MODEL  = M.model
		          AND S.구분    = M.구분
		),
    /* ====== VI 판관비 ====== */
		SGA_BASE AS (
			SELECT 47+b.총원가_순서 rn,
			       N'    ('+CAST(b.총원가_순서 as varchar(2))+') '+b.상위계정과목 as gubun,
			       a.구분,
			       ISNULL(mm.도우코드,a.model) AS model,
			       SUM(a.dist_amt) AS amt
			FROM doi_smce_cost a WITH(NOLOCK)
			LEFT JOIN (SELECT DISTINCT MODEL,도우코드 FROM DOI_VN_STCO WHERE yyyymm=@YYYYMM AND sel_code=@SELCODE) mm ON mm.MODEL=a.model
			-- VN: sub_name(원장명)은 doi_acct.acct_name과 매칭 안 되므로 doi_dept_cost(판관) 브리지
			left join (select distinct yyyymm, site, 계정과목, 계정코드 from doi_dept_cost where 비용구분=N'판관') dc
			  on @SITE=N'VN' and dc.yyyymm=a.yyyymm and dc.site=a.site and dc.계정과목=a.sub_name
			inner join doi_acct b
			  on (a.yyyymm=b.yyyymm and a.site=b.site
			      and ( (@SITE<>N'VN' and a.sub_name=b.acct_name)
			            or (@SITE=N'VN' and b.acct=dc.계정코드) ))
			WHERE a.yyyymm = CASE WHEN @SITE=N'VN' THEN @YYYYMM ELSE '202508' END
			  AND a.site   = CASE WHEN @SITE=N'VN' THEN @SITE  ELSE 'HQ' END
			  AND a.sel_code = CASE WHEN @SITE=N'VN' THEN @SELCODE ELSE 'ACTUAL' END
			  AND ( (@SITE<>N'VN' AND b.상위계정과목 in (
				'판)임원급여','판)직원급여','판)상여금','판)제수당','판)퇴직급여','판)복리후생비',
				'판)여비교통비','판)접대비','판)통신비','판)수도광열비','판)세금과공과','판)감가상각비',
				'판)지급임차료','판)수선비','판)보험료','판)차량유지비','판)경상연구개발비','판)운반비',
				'판)교육훈련비','판)도서인쇄비','판)소모품비','판)지급수수료','판)광고선전비',
				'판)무형자산상각비','판)견본비','판)사용권자산감가상각비','판)주식보상비용','판)해외시장개척비'
			  ))
			    OR (@SITE=N'VN' AND b.상위계정과목 LIKE N'판)%' AND NULLIF(b.총원가_순서,N'') IS NOT NULL) )
			GROUP BY a.구분, ISNULL(mm.도우코드,a.model), b.상위계정과목, b.총원가_순서
		),
        SGA AS (
      	SELECT
                  75 rn
                , N'  VI. 판관비' gubun
                , CASE WHEN X.MODEL LIKE 'VINA%' THEN '카세트' ELSE M.구분 END 구분
                , M.model
                , CAST(COALESCE(SUM(X.dist_amt),0) AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            LEFT JOIN (SELECT sm.*, mmx.도우코드 AS dwcode FROM DOI_SMCE_COST sm LEFT JOIN (SELECT DISTINCT MODEL,도우코드 FROM DOI_VN_STCO WHERE yyyymm=@YYYYMM AND sel_code=@SELCODE) mmx ON mmx.MODEL=sm.MODEL
                       JOIN (SELECT yyyymm,site,계정과목,MIN(계정코드) 계정코드 FROM doi_dept_cost WHERE 비용구분=N'판관' GROUP BY yyyymm,site,계정과목) dc
                         ON dc.yyyymm=sm.yyyymm AND dc.site=sm.site AND dc.계정과목=sm.SUB_NAME
                       JOIN doi_acct da ON da.yyyymm=sm.yyyymm AND da.site=sm.site AND da.acct=dc.계정코드
                       WHERE da.상위계정과목 <> N'비용제외' AND ISNULL(da.상위계정과목,N'') <> N'') X
            ON X.YYYYMM = @YYYYMM
                  AND X.SITE   = @SITE
                  AND X.SEL_CODE = @SELCODE
                  AND ISNULL(X.dwcode,X.MODEL) = M.model
                  AND M.구분 = CASE WHEN X.MODEL LIKE 'VINA%' THEN '카세트' ELSE M.구분 END
            GROUP BY CASE WHEN X.MODEL LIKE 'VINA%' THEN '카세트' ELSE M.구분 END, M.model
        ),

        TOTAL_COST AS (
            -- VII 총원가 = 당기총제조원가 + 재고조정 + 판관비 + 매출원가조정
			SELECT 110 rn, N'  VII. 총원가' gubun, M.구분, M.model,
                   CAST(COALESCE(A.amt,0) /*+ COALESCE(V.amt,0)*/ + COALESCE(VI.amt,0) /*+ COALESCE(B.amt,0)*/ AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            LEFT JOIN TOTAL_MFG A ON A.model = M.model AND A.구분 = M.구분 
            --LEFT JOIN INV_ADJ V ON V.model = M.model AND V.구분 = M.구분
            LEFT JOIN SGA     VI ON VI.model = M.model AND VI.구분 = M.구분
            --LEFT JOIN ETC_SALE_BASE B ON B.model  = M.model AND B.구분 = M.구분
        ),
        OP_PROFIT AS (
            -- VIII 영업이익 = 매출액 - 총원가
            SELECT 111 rn, N'  VIII. 영업이익' gubun, M.구분, M.model,
                   CAST(COALESCE(SL.total_sale_amt,0) - COALESCE(TC.amt,0) AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            LEFT JOIN #SALES_BASE SL ON SL.model = M.model AND SL.구분 = M.구분
            LEFT JOIN TOTAL_COST TC  ON TC.model = M.model AND TC.구분 = M.구분
        ),
        OP_MARGIN AS (
            -- VIII 영업이익률 = 영업이익 / 매출액
            SELECT 112 rn, N'    영업이익률' gubun, M.구분, M.model,
                   CAST(
                        CASE WHEN COALESCE(SL.total_sale_amt,0) = 0 THEN NULL
                             ELSE (COALESCE(OP.amt,0) / SL.total_sale_amt) * 100
                        END
                   AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            LEFT JOIN #SALES_BASE SL ON SL.model = M.model AND SL.구분 = M.구분
 			LEFT JOIN OP_PROFIT OP   ON OP.model = M.model AND OP.구분 = M.구분
        ),
        /*==============================================================
    (추가) IX~X 계산용: 변동비/고정비 (모델별)
          - (총합계/양산/개발/카세트) 중에서 "현재 모델의 구분"만 매칭
        ==============================================================*/
        VAR_TOTAL AS (
            SELECT
                  M.구분
                , M.model
                , CAST(COALESCE(SUM(V.amt),0) AS DECIMAL(18,2)) AS var_amt
            FROM #MODEL M
            LEFT JOIN #VAR V
                   ON V.model = M.model
                  AND V.구분 = M.구분
                  --AND V.rn    = 1   -- ✅ 변동비 합계 rn
            GROUP BY M.구분, M.model
        ),
        FIX_TOTAL AS (
            -- VN: 고정비 = 총원가 - 변동비 (DOI_고정비_ByModel이 VN 미지원 → #FIX 공백이라 유도)
            SELECT
                  M.구분
                , M.model
                , CAST(COALESCE(TC.amt,0) - COALESCE(VT.var_amt,0) AS DECIMAL(18,2)) AS fix_amt
            FROM #MODEL M
            LEFT JOIN TOTAL_COST TC ON TC.model = M.model AND TC.구분 = M.구분
            LEFT JOIN VAR_TOTAL  VT ON VT.model = M.model AND VT.구분 = M.구분
        ),
        CM_PROFIT AS (
            -- IX. 한계이익 = 매출액 - 변동비
            SELECT
                  120 rn
                , N'  IX. 한계이익' gubun
                , M.구분
                , M.model
                , CAST(COALESCE(SL.total_sale_amt,0) - COALESCE(VT.var_amt,0) AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            LEFT JOIN #SALES_BASE SL ON SL.model = M.model AND SL.구분 = M.구분
            LEFT JOIN VAR_TOTAL VT   ON VT.model = M.model AND VT.구분 = M.구분
        ),
        CM_MARGIN AS (
            -- IX. 한계이익률(%) = 한계이익 / 매출액 * 100
            SELECT
                  121 rn
                , N'    한계이익률' gubun
                , M.구분
                , M.model
        , CAST(
                      CASE WHEN COALESCE(SL.total_sale_amt,0) = 0 THEN NULL
                           ELSE (COALESCE(CM.amt,0) / SL.total_sale_amt) * 100
                      END
                  AS DECIMAL(18,2)) AS amt
      FROM #MODEL M
            LEFT JOIN #SALES_BASE SL ON SL.model = M.model AND SL.구분 = M.구분
            LEFT JOIN CM_PROFIT CM   ON CM.model = M.model AND CM.구분 = M.구분
        ),
        BEP AS (
            -- X. 손익분기점(BEP 매출) = 고정비 / (한계이익/매출액)
            SELECT
  				130 rn
            	, N'  X. 손익분기점' gubun 
                , M.구분
                , M.model
                , CAST(
                      CASE
                        WHEN COALESCE(SL.total_sale_amt,0) = 0 THEN NULL
                        WHEN (COALESCE(CM.amt,0) / NULLIF(SL.total_sale_amt,0)) = 0 THEN NULL
                        ELSE COALESCE(FT.fix_amt,0) / ((COALESCE(CM.amt,0) / SL.total_sale_amt))
                      END  AS DECIMAL(18,2)) AS amt
            FROM #MODEL M
            LEFT JOIN #SALES_BASE SL ON SL.model = M.model AND SL.구분 = M.구분
            LEFT JOIN CM_PROFIT CM   ON CM.model = M.model AND CM.구분 = M.구분
            LEFT JOIN FIX_TOTAL FT   ON FT.model = M.model AND FT.구분 = M.구분
        ),
        /* ===== 세부 항목(집계표 골격): doi_stco(제조 622/627) + doi_smce_cost(판관) 브리지 ===== */
        STCO_OH AS (
            SELECT a.구분, a.도우코드 AS model, LEFT(dc.계정코드,3) code3,
                   CASE WHEN a.acct_name=N'공구 및 도구비용 - 상각비용' THEN N'제)공구 및 도구 비용 - 상각비용' WHEN a.acct_name=N'공구 및 도구비용 - 일회성비용' THEN N'제)공구 및 도구 비용 -일회성비용' ELSE REPLACE(COALESCE(NULLIF(b.경영계획과목,N''),b.상위계정과목),N'(간접)',N'') END item,
                   SUM(a.out_amt) amt
            FROM (SELECT *, @SITE AS site, T_OUTPUT_AMT AS out_amt, CAST('X' AS varchar(10)) AS COST_TYPE FROM DOI_VN_STCO WITH(NOLOCK)) a
            JOIN #DC dc
              ON dc.yyyymm=a.yyyymm AND dc.site=a.site AND dc.계정과목=a.acct_name
            JOIN doi_acct b WITH(NOLOCK)
              ON b.yyyymm=a.yyyymm AND b.site=a.site AND b.acct=dc.계정코드
            WHERE a.yyyymm=@YYYYMM AND a.site=@SITE AND a.sel_code=@SELCODE
              AND LEFT(dc.계정코드,3) IN ('622','627') AND a.out_amt<>0
              AND ISNULL(CASE WHEN a.acct_name=N'공구 및 도구비용 - 상각비용' THEN N'제)공구 및 도구 비용 - 상각비용' WHEN a.acct_name=N'공구 및 도구비용 - 일회성비용' THEN N'제)공구 및 도구 비용 -일회성비용' ELSE REPLACE(COALESCE(NULLIF(b.경영계획과목,N''),b.상위계정과목),N'(간접)',N'') END,N'')<>N''
            GROUP BY a.구분, a.도우코드, LEFT(dc.계정코드,3),
                     CASE WHEN a.acct_name=N'공구 및 도구비용 - 상각비용' THEN N'제)공구 및 도구 비용 - 상각비용' WHEN a.acct_name=N'공구 및 도구비용 - 일회성비용' THEN N'제)공구 및 도구 비용 -일회성비용' ELSE REPLACE(COALESCE(NULLIF(b.경영계획과목,N''),b.상위계정과목),N'(간접)',N'') END
        ),
        LABOR_ITEMS AS (
            SELECT sk.rn, sk.gubun, o.구분, o.model, CAST(SUM(o.amt) AS DECIMAL(18,2)) amt
            FROM STCO_OH o JOIN #SKL_LAB sk ON sk.item=o.item AND o.code3='622'
            GROUP BY sk.rn, sk.gubun, o.구분, o.model
        ),
        EXP_ITEMS AS (
            SELECT sk.rn, sk.gubun, o.구분, o.model, CAST(SUM(o.amt) AS DECIMAL(18,2)) amt
            FROM (SELECT 구분, model, code3, item, amt FROM STCO_OH
                  UNION ALL SELECT 구분, model, '627', item, amt FROM CAPA_ITEM) o   -- [fix261216b] IV 제조경비에 CAPA 미달 포함(요소 합계 = V 매출원가)
            JOIN #SKL_EXP sk ON sk.item=o.item AND o.code3='627'
            GROUP BY sk.rn, sk.gubun, o.구분, o.model
        ),
        SGA_OH AS (
            SELECT a.구분, ISNULL(mm.도우코드,a.model) AS model,
                   COALESCE(NULLIF(b.경영계획과목,N''),b.상위계정과목) item,
                   SUM(a.dist_amt) amt
            FROM doi_smce_cost a WITH(NOLOCK)
			LEFT JOIN (SELECT DISTINCT MODEL,도우코드 FROM DOI_VN_STCO WHERE yyyymm=@YYYYMM AND sel_code=@SELCODE) mm ON mm.MODEL=a.model
            JOIN (SELECT yyyymm,site,계정과목,MIN(계정코드) AS 계정코드 FROM doi_dept_cost WHERE 비용구분=N'판관' GROUP BY yyyymm,site,계정과목) dc
              ON dc.yyyymm=a.yyyymm AND dc.site=a.site AND dc.계정과목=a.sub_name
            JOIN doi_acct b WITH(NOLOCK)
              ON b.yyyymm=a.yyyymm AND b.site=a.site AND b.acct=dc.계정코드
            WHERE a.yyyymm=@YYYYMM AND a.site=@SITE AND a.sel_code=@SELCODE
            GROUP BY a.구분, ISNULL(mm.도우코드,a.model), COALESCE(NULLIF(b.경영계획과목,N''),b.상위계정과목)
        ),
        SGA_ITEMS AS (
            SELECT sk.rn, sk.gubun, o.구분, o.model, CAST(SUM(o.amt) AS DECIMAL(18,2)) amt
            FROM SGA_OH o JOIN #SKL_SGA sk ON sk.item=o.item
            GROUP BY sk.rn, sk.gubun, o.구분, o.model
        ),
        FACT AS (
            SELECT rn, gubun, 구분, model, amt FROM SALES_FACT
    		UNION ALL SELECT rn, gubun, 구분, model, amt FROM QTY_FACT
    		UNION ALL SELECT rn, gubun, 구분, model, amt FROM PRICE_FACT
    		UNION ALL SELECT rn, gubun, 구분, model, amt FROM SCOF_BASE
    		UNION ALL SELECT rn, gubun, 구분, model, amt FROM ETC_SALE_BASE    		    		
    		UNION ALL SELECT rn, gubun, 구분, model, amt FROM MAT_AGG
    		UNION ALL SELECT rn, gubun, 구분, model, amt FROM MAT_DETAIL   -- [VN 260804] ③ 재료비 세부
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM LABOR_AGG
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM LABOR_ITEMS
            -- [VN 260804] ①제조경비 집계오류: 총계(rn30)를 세부(EXP_ITEMS 627·6272제외)합으로 → 총계=세부
            UNION ALL SELECT 30 rn, N'  IV. 제조경비' gubun, 구분, model, SUM(amt) amt FROM EXP_ITEMS GROUP BY 구분, model
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM EXP_ITEMS
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM TOTAL_MFG
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM PROD_COGS_FACT
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM MERCH_COGS_FACT
            UNION ALL SELECT 73 rn, N'    (3) 조업도 미달원가 (CAPA)' gubun, 구분, model, amt FROM CAPA_COGS   -- [fix261216b]
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM ADJ_SALE
--            UNION ALL SELECT rn, gubun, 구분, model, amt FROM INV_ADJ  --26/02/13 KYH삭제
--            UNION ALL SELECT rn, gubun, 구분, model, amt FROM MERCH_COGS    --26/02/13 KYH삭제         
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM SGA        
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM SGA_ITEMS
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM TOTAL_COST
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM OP_PROFIT
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM OP_MARGIN
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM CM_PROFIT
        UNION ALL SELECT rn, gubun, 구분, model, amt FROM CM_MARGIN
            UNION ALL SELECT rn, gubun, 구분, model, amt FROM BEP            
        ),
        BASE AS (
            SELECT
            	R.tree_id
                , R.rn
                , R.gubun
                , M.구분
                , M.model
                , M.pivot_key
                , COALESCE(F.amt, 0) AS amt
            FROM #RN R
            CROSS JOIN #MODEL M
            LEFT JOIN FACT F
                   ON F.rn    = R.rn
                  AND F.gubun = R.gubun
                  AND F.model = M.model
                  AND F.구분 = M.구분
        )
        SELECT 구분, tree_id, rn, gubun, model, pivot_key, amt
        INTO #BASE
        FROM BASE;

        /*==============================================================
          4) 동적 PIVOT + 피벗 후 합계컬럼 생성
             - 총합계 = 양산 + 개발 + 카세트 + 상품매출(NULL) + 기타매출(NULL)
             - (표시는 상품/기타는 NULL, 계산에는 포함 안됨)
        ==============================================================*/
        ;WITH COLS AS (
            SELECT 구분, model, pivot_key, sort_group, sort_structure, sort_numeric FROM #MODEL
        )
        SELECT
              @Columns = STRING_AGG(QUOTENAME(pivot_key), N', ')
           WITHIN GROUP (ORDER BY sort_group, sort_structure, sort_numeric, model)
            , @ModelSelectCols = STRING_AGG(
                    N'COALESCE(Cur.' + QUOTENAME(pivot_key) + N',0) AS ' + QUOTENAME(pivot_key)
                  , N', '
        ) WITHIN GROUP (ORDER BY sort_group, sort_structure, sort_numeric, model)         
        FROM COLS;

        SELECT
            @SumYangsan = COALESCE(
                STRING_AGG(N'COALESCE(Cur.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                    WITHIN GROUP (ORDER BY sort_structure, model),
           N'0'
            )
        FROM #MODEL M
        WHERE M.구분 = N'양산'
          AND is_cassette = 0;

		SELECT @SumYangsan_Sale =
		  COALESCE(STRING_AGG(N'COALESCE(Sales.' + QUOTENAME(pivot_key) + N',0)', N' + ')
		    WITHIN GROUP (ORDER BY sort_structure, model), N'0')
		FROM #MODEL
		WHERE 구분=N'양산' AND is_cassette=0;
		
		SELECT @SumYangsan_Qty =
		  COALESCE(STRING_AGG(N'COALESCE(Qty.' + QUOTENAME(pivot_key) + N',0)', N' + ')
		    WITHIN GROUP (ORDER BY sort_structure, model), N'0')
		FROM #MODEL
		WHERE 구분=N'양산' AND is_cassette=0;
                  
        SELECT
            @SumDev = COALESCE(
          STRING_AGG(N'COALESCE(Cur.' + QUOTENAME(pivot_key) + N',0)', N' + ')
        WITHIN GROUP (ORDER BY sort_structure, model),
                N'0'
            )
        FROM #MODEL M
        WHERE M.구분 = N'개발';

       	SELECT @SumDev_Sale =
		  COALESCE(STRING_AGG(N'COALESCE(Sales.' + QUOTENAME(pivot_key) + N',0)', N' + ')
		    WITHIN GROUP (ORDER BY sort_structure, model), N'0')
		FROM #MODEL
		WHERE 구분=N'개발' AND is_cassette=0;
		
		SELECT @SumDev_Qty =
		  COALESCE(STRING_AGG(N'COALESCE(Qty.' + QUOTENAME(pivot_key) + N',0)', N' + ')
		    WITHIN GROUP (ORDER BY sort_structure, model), N'0')
		FROM #MODEL
		WHERE 구분=N'개발' AND is_cassette=0;
       
        SELECT
            @SumCassette = COALESCE(
                STRING_AGG(N'COALESCE(Cur.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                    WITHIN GROUP (ORDER BY sort_structure, model),
                N'0'
            )
        FROM #MODEL M
        WHERE M.구분 = N'카세트'
           OR is_cassette = 1;

        SELECT
            @SumCas_Sale = COALESCE(
                STRING_AGG(N'COALESCE(Sales.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                    WITHIN GROUP (ORDER BY sort_structure, model),
                N'0'
            )
        FROM #MODEL M
        WHERE M.구분 = N'카세트'
           OR is_cassette = 1;
          
        SELECT
            @SumCas_Qty = COALESCE(
                STRING_AGG(N'COALESCE(Qty.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                    WITHIN GROUP (ORDER BY sort_structure, model),
              N'0'
            )
        FROM #MODEL M
        WHERE M.구분 = N'카세트'
           OR is_cassette = 1;             

        SELECT @SumPurchase = COALESCE(
            STRING_AGG(N'COALESCE(Cur.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                WITHIN GROUP (ORDER BY sort_structure, model), N'0')
        FROM #MODEL M WHERE M.구분 = N'구매';

        SELECT @SumPur_Sale = COALESCE(
            STRING_AGG(N'COALESCE(Sales.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                WITHIN GROUP (ORDER BY sort_structure, model), N'0')
        FROM #MODEL WHERE 구분 = N'구매';

        SELECT @SumPur_Qty = COALESCE(
            STRING_AGG(N'COALESCE(Qty.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                WITHIN GROUP (ORDER BY sort_structure, model), N'0')
        FROM #MODEL WHERE 구분 = N'구매';  
        
        -------------
		SELECT @SumYangsan_Bep =
		  COALESCE(STRING_AGG(N'COALESCE(Bep.' + QUOTENAME(pivot_key) + N',0)', N' + ')
		    WITHIN GROUP (ORDER BY sort_structure, model), N'0')
		FROM #MODEL
		WHERE 구분=N'양산' AND is_cassette=0;

       	SELECT @SumDev_Bep =
		  COALESCE(STRING_AGG(N'COALESCE(Bep.' + QUOTENAME(pivot_key) + N',0)', N' + ')
		    WITHIN GROUP (ORDER BY sort_structure, model), N'0')
		FROM #MODEL
		WHERE 구분=N'개발' AND is_cassette=0;
		
       	SELECT
            @SumCas_Bep = COALESCE(
                STRING_AGG(N'COALESCE(Bep.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                    WITHIN GROUP (ORDER BY sort_structure, model),
              N'0'
            )
        FROM #MODEL M
        WHERE M.구분 = N'카세트'
           OR is_cassette = 1;             

        SELECT @SumPur_Bep = COALESCE(
            STRING_AGG(N'COALESCE(Bep.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                WITHIN GROUP (ORDER BY sort_structure, model), N'0')
        FROM #MODEL M WHERE M.구분 = N'구매';
        ---------------
        -- 한계이익(IX) 모델 합계식 (한계이익률 합계 = 한계이익/매출 계산용)
        SELECT @SumYangsan_Cm =
          COALESCE(STRING_AGG(N'COALESCE(Cm.' + QUOTENAME(pivot_key) + N',0)', N' + ')
            WITHIN GROUP (ORDER BY sort_structure, model), N'0')
        FROM #MODEL WHERE 구분=N'양산' AND is_cassette=0;

        SELECT @SumDev_Cm =
          COALESCE(STRING_AGG(N'COALESCE(Cm.' + QUOTENAME(pivot_key) + N',0)', N' + ')
            WITHIN GROUP (ORDER BY sort_structure, model), N'0')
        FROM #MODEL WHERE 구분=N'개발' AND is_cassette=0;

        SELECT @SumCas_Cm = COALESCE(
            STRING_AGG(N'COALESCE(Cm.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                WITHIN GROUP (ORDER BY sort_structure, model), N'0')
        FROM #MODEL M WHERE M.구분 = N'카세트' OR is_cassette = 1;

        SELECT @SumPur_Cm = COALESCE(
            STRING_AGG(N'COALESCE(Cm.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                WITHIN GROUP (ORDER BY sort_structure, model), N'0')
        FROM #MODEL M WHERE M.구분 = N'구매';
        ---------------
		SELECT @SumYangsan_Op =
		  COALESCE(STRING_AGG(N'COALESCE(Op.' + QUOTENAME(pivot_key) + N',0)', N' + ')
		    WITHIN GROUP (ORDER BY sort_structure, model), N'0')
		FROM #MODEL
		WHERE 구분=N'양산' AND is_cassette=0;

       	SELECT @SumDev_Op =
		  COALESCE(STRING_AGG(N'COALESCE(Op.' + QUOTENAME(pivot_key) + N',0)', N' + ')
		    WITHIN GROUP (ORDER BY sort_structure, model), N'0')
		FROM #MODEL
		WHERE 구분=N'개발' AND is_cassette=0;
		
       	SELECT
            @SumCas_Op = COALESCE(
                STRING_AGG(N'COALESCE(Op.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                    WITHIN GROUP (ORDER BY sort_structure, model),
              N'0'
            )
        FROM #MODEL M
        WHERE M.구분 = N'카세트'
           OR is_cassette = 1;     

        SELECT @SumPur_Op = COALESCE(
            STRING_AGG(N'COALESCE(Op.' + QUOTENAME(pivot_key) + N',0)', N' + ')
                WITHIN GROUP (ORDER BY sort_structure, model), N'0')
        FROM #MODEL M WHERE M.구분 = N'구매';     
          
		SET @SQL = N'
		;WITH P AS (
		    SELECT tree_id, TRY_CONVERT(INT, rn) AS rn, gubun, ' + @Columns + N'
		    FROM (
		        SELECT tree_id, TRY_CONVERT(INT, rn) AS rn, gubun, pivot_key, amt
		        FROM #BASE
		    ) S
		    PIVOT (SUM(amt) FOR pivot_key IN (' + @Columns + N')) PV
		)
		SELECT
			Cur.tree_id
      		, Cur.rn
		    , Cur.gubun
		
		    -- ✅ 총합계: 유상사급/매출액만 특수 처리
		    , CAST(
					CASE
					  WHEN Cur.rn = 5 THEN @SCOF
					  WHEN Cur.rn = 4 THEN
					      ((' + @SumYangsan_Sale + ')+(' + @SumDev_Sale + ')+(' + @SumCas_Sale + ')+(' + @SumPur_Sale + '))
					      / NULLIF(((' + @SumYangsan_Qty + ')+(' + @SumDev_Qty + ')+(' + @SumCas_Qty + ')+(' + @SumPur_Qty + ')),0)
            		  WHEN LTRIM(Cur.gubun) = N''영업이익률'' THEN
						  ((' + @SumYangsan_Op + ')+(' + @SumDev_Op + ')+(' + @SumCas_Op + ')+(' + @SumPur_Op +'))
					      /NULLIF(((' + @SumYangsan_Sale + ')+(' + @SumDev_Sale + ')+(' + @SumCas_Sale + ')+(' + @SumPur_Sale + ')),0)*100
           			  WHEN LTRIM(Cur.gubun) = N''한계이익률'' THEN
						  ((' + @SumYangsan_Cm + ')+(' + @SumDev_Cm + ')+(' + @SumCas_Cm + ')+(' + @SumPur_Cm + '))
					      /NULLIF(((' + @SumYangsan_Sale + ')+(' + @SumDev_Sale + ')+(' + @SumCas_Sale + ')+(' + @SumPur_Sale + ')),0)*100
					  WHEN Cur.rn = 1 THEN ((' + @SumYangsan + ')+(' + @SumDev + ')+(' + @SumCassette + ')+(' + @SumPurchase + ')) - @SCOF + @EtcSale
					  WHEN Cur.rn = 7 THEN ((' + @SumYangsan + ')+(' + @SumDev + ')+(' + @SumCassette + ')+(' + @SumPurchase + ')) + @EtcSale
					  WHEN Cur.rn IN (111,120) THEN ((' + @SumYangsan + ')+(' + @SumDev + ')+(' + @SumCassette + ')+(' + @SumPurchase + ')) + @EtcSale   -- [VN 260804] 기타매출을 매출총액에 합산 → 영업이익·한계이익 정합
					  ELSE ((' + @SumYangsan + ')+(' + @SumDev + ')+(' + @SumCassette + ')+(' + @SumPurchase + '))
					END
		      AS DECIMAL(18,2)) AS [총합계]
		
		    -- ✅ 양산/개발/카세트 합계: 유상사급은 0으로
		    , CAST(
				CASE
				  WHEN Cur.rn = 5 THEN 0
				  WHEN Cur.rn = 4 THEN ((' + @SumYangsan_Sale + ') / NULLIF((' + @SumYangsan_Qty + '),0))
            	  WHEN LTRIM(Cur.gubun) = N''영업이익률'' THEN
						  ((' + @SumYangsan_Op  +'))
					      /NULLIF(((' + @SumYangsan_Sale + ')),0)*100
         		  WHEN LTRIM(Cur.gubun) = N''한계이익률'' THEN
					  (' + @SumYangsan_Cm + ')
				      /NULLIF((' + @SumYangsan_Sale + '),0)*100
				  ELSE (' + @SumYangsan + ')
				END AS DECIMAL(18,2)) AS [양산합계]
			, CAST(
				CASE
				  WHEN Cur.rn = 5 THEN 0
				  WHEN Cur.rn = 4 THEN ((' + @SumDev_Sale + ') / NULLIF((' + @SumDev_Qty + '),0))
            	  WHEN LTRIM(Cur.gubun) = N''영업이익률'' THEN
						  ((' + @SumDev_Op +'))
					      /NULLIF(((' + @SumDev_Sale + ')),0)*100
          		  WHEN LTRIM(Cur.gubun) = N''한계이익률'' THEN
					  (' + @SumDev_Cm + ')
				      /NULLIF((' + @SumDev_Sale + '),0)*100
				  ELSE (' + @SumDev + ')
				END AS DECIMAL(18,2)) AS [개발합계]
			, CAST(	
				CASE
				  WHEN Cur.rn = 5 THEN 0
				  WHEN Cur.rn = 4 THEN ((' + @SumCas_Sale + ') / NULLIF((' + @SumCas_Qty + '),0))
				  ELSE (' + @SumCassette + ')
				END AS DECIMAL(18,2)) AS [카세트합계]

            , CAST( 
                CASE
                  WHEN Cur.rn = 5 THEN 0
                  WHEN Cur.rn = 4 THEN ((' + @SumPur_Sale + ') / NULLIF((' + @SumPur_Qty + '),0))
                  ELSE (' + @SumPurchase + ')
                END AS DECIMAL(18,2)) AS [구매합계]
		
		    -- 요청: 상품/기타매출은 NULL
		    , CAST(NULL AS DECIMAL(18,2)) AS [상품매출]
		    , CAST(NULL AS DECIMAL(18,2)) AS [기타매출]
		
		    , ' + @ModelSelectCols + N'
		FROM P Cur
		LEFT JOIN P Sales ON Sales.rn = 1 
		LEFT JOIN P Qty   ON Qty.rn   = 3
    	LEFT JOIN P Op    ON LTRIM(Op.gubun) = N''VIII. 영업이익''
    	LEFT JOIN P Cm    ON LTRIM(Cm.gubun) = N''IX. 한계이익''
    	LEFT JOIN P Bep   ON LTRIM(Bep.gubun) LIKE N''X. 손익분기점%''
		ORDER BY TRY_CONVERT(INT, Cur.rn);
		';
		
		--SELECT @SQL;
		EXEC sp_executesql @SQL, N'@SCOF DECIMAL(18,2), @EtcSale DECIMAL(18,2)', @SCOF = @SCOFTotal, @EtcSale = @EtcSale;

        DROP TABLE #BASE;
        DROP TABLE #RN;
        DROP TABLE #DC;
        DROP TABLE #MODEL;
        DROP TABLE #SALES_BASE;
        DROP TABLE #VAR;
        DROP TABLE #FIX;
        DROP TABLE #SKL_LAB; DROP TABLE #SKL_EXP; DROP TABLE #SKL_SGA;       

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        SELECT 
         ERROR_NUMBER()  AS ErrorNumber,
        ERROR_SEVERITY() AS ErrorSeverity,
        ERROR_STATE()   AS ErrorState,
        ERROR_LINE()    AS ErrorLine,
        ERROR_PROCEDURE() AS ErrorProcedure,
        ERROR_MESSAGE() AS ErrorMessage;
       
    THROW;   
    END CATCH
END;


