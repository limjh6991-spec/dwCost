-- [fix261216d] VINA API 부서별 비용 비용구분 MFG/SG&A → 제조/판관 (DWCMSTEST, 2026-12-17 19:03 반영)
--   1) UP_VN_IF_XFORM_DEPT_COST: 변환 시 MFG→제조, SG&A→판관 (엑셀 업로드와 같은 값)
--   2) UP_VN_ACCT_EXPEN: 비용구분이 영문으로 남아 있어도 AA/CC 로 인식 (CAPA·판관비 배부 보호)
--   3) 이미 들어온 9·11·12월 부서별 비용의 영문값을 제조/판관으로 변경
--   9월 비용집계(DOI_ACCT_EXPEN)의 MFG/SG&A 는 손대지 않음(원천이 결산 때와 달라 별도 확인 필요)
--   구분자 '--;' (도구 실행용). SSMS 적용 시 GO 로 바꿀 것.

-- =============================================================================
-- 다운스트림 변환: DOI_VN_IF_DEPT_COST (스테이징) → DOI_DEPT_COST (운영)
--   부서별계정별비용. 엑셀 업로드(C0007001 uploadExcel)를 API 적재분으로 대체.
--   멱등: 동일 (site, yyyymm, sel_code) 삭제 후 재적재.
--
-- 매핑 결정(2026-08-28 보강):
--   · [fix261216d] 비용구분: UMCostTypeName MFG→제조, SG&A→판관 (엑셀 업로드와 같은 값. 그대로 두면 판관비 배부·CAPA·부서별 집계표가 0)
--   · 계정코드←AccNo, 비용구분←UMCostTypeName(SG&A/MFG), 차변/대변←DrAmt/CrAmt, 코스트센터←CCtrName
--   · ★계정과목: 결산에 사용됨(VN_TotalCost_Tree 가 dc.계정과목 = DOI_VN_STCO.acct_name 로
--     노무비/제조경비 브리지). ERP 원문(베트남어+코드접두)이면 브리지 실패→총원가 0.
--     → **계정마스터 DOI_ACCT_VN.ACCT_KO(한국어명, 계정코드=ACCT)에서 직접 조회 + 정규화**
--       (엔대시 U+2013→하이픈, 선두 'NNNNNNN -' 코드접두 스트립). 이월(월의존) 대신 단일 마스터.
--       DOI_ACCT_VN 이 doi_dept_cost 계정코드 110/110 커버, 정규화 후 STCO 브리지 32/35(원장/트레이 제외).
--     · 마스터에 없는 계정(예외): 원문 AccName 접두/대시만 정규화(폴백, 베트남어 잔존 가능).
--   · ★코스트센터분류/코스트센터유형/제외여부 는 ERP 전수 공란(RAW_JSON UMCCtrKindName=''/
--     SMSourceTypeName='' 44/44 확인) → 도우 큐레이션. **전월(직전 큐레이션월) 이월**로 채움.
--     - 코스트센터분류/유형 ← 전월(코스트센터 1:1, 혼재 0)
--     - 제외여부 ← 전월(계정코드+코스트센터 그레인). 같은 계정도 코스트센터별 제외/포함 갈림
--       (202607 91계정 혼재)→계정코드 단독이면 과도제외. 규칙식은 원재료비(CC공란 포함) 예외로 부적합.
--   · 신규(전월에 없던) 코스트센터: 분류/제외 공란(화면 수기), 코스트센터유형은 CCtrName 있으면 'Dept.'
-- =============================================================================
ALTER PROCEDURE UP_VN_IF_XFORM_DEPT_COST
    @yyyymm  VARCHAR(6),
    @selCode VARCHAR(6) = N'ACTUAL',
    @site    VARCHAR(4) = N'VN'
AS
BEGIN
    SET NOCOUNT ON;

    DELETE FROM DOI_DEPT_COST
    WHERE site = @site AND yyyymm = @yyyymm AND sel_code = @selCode;

    -- 1) ERP 원문 적재 (계정과목=AccName 원문, 큐레이션 컬럼=NULL)
    INSERT INTO DOI_DEPT_COST
        (yyyymm, sel_code, site,
         코스트센터, 코스트센터분류, 코스트센터유형,
         계정코드, 계정과목, 비용구분,
         차변금액, 대변금액, 제외여부, 기타매출구분)
    SELECT
        @yyyymm, @selCode, @site,
        s.CCtrName,                           -- 코스트센터
        NULL, NULL,                           -- 코스트센터분류/유형 (아래 이월)
        s.AccNo,                              -- 계정코드
        MAX(s.AccName),                       -- 계정과목 (원문 → 아래 마스터조회로 교체)
        CASE MAX(LTRIM(RTRIM(s.UMCostTypeName)))        -- 비용구분 (계정당 단일)
             WHEN N'MFG'  THEN N'제조'                    -- [fix261216d] ERP 영문 → 결산·리포트 기준값(제조/판관)
             WHEN N'SG&A' THEN N'판관'
             ELSE MAX(s.UMCostTypeName) END,
        SUM(CAST(s.DrAmt AS numeric(15,2))),
        SUM(CAST(s.CrAmt AS numeric(15,2))),
        NULL, NULL                            -- 제외여부/기타매출구분 (아래 이월)
    FROM DOI_VN_IF_DEPT_COST s
    WHERE s.SITE = @site
      AND ISNULL(s.SEL_CODE, N'') = ISNULL(@selCode, N'')
    GROUP BY s.CCtrName, s.AccNo;   -- ★(코스트센터,계정코드) 그레인 집계: ERP 세부 다행→PK 위반 방지

    -- 2) ★계정과목: 계정마스터 DOI_ACCT_VN.ACCT_KO(한국어)에서 계정코드로 직접 조회 + 정규화
    --    (엔대시→하이픈, 선두 'NNNNNNN -'(공백유무 무관) 코드접두 스트립). 이월 아님.
    UPDATE d
       SET d.계정과목 =
           LTRIM(CASE
             WHEN REPLACE(v.ACCT_KO, NCHAR(8211), '-') LIKE '[0-9][0-9][0-9][0-9][0-9][0-9][0-9]%-%'
             THEN STUFF(REPLACE(v.ACCT_KO, NCHAR(8211), '-'), 1,
                        CHARINDEX('-', REPLACE(v.ACCT_KO, NCHAR(8211), '-')), '')
             ELSE REPLACE(v.ACCT_KO, NCHAR(8211), '-')
           END)
      FROM DOI_DEPT_COST d
      JOIN (SELECT ACCT, MAX(ACCT_KO) AS ACCT_KO
              FROM DOI_ACCT_VN WHERE ISNULL(ACCT_KO, N'') <> N'' GROUP BY ACCT) v
        ON RTRIM(v.ACCT) = RTRIM(d.계정코드)
     WHERE d.site=@site AND d.sel_code=@selCode AND d.yyyymm=@yyyymm;

    -- 2f) 폴백: 마스터에 없는 계정 — 원문 계정과목의 엔대시→하이픈, 코드접두 스트립
    UPDATE DOI_DEPT_COST SET 계정과목 = REPLACE(계정과목, NCHAR(8211), '-')
     WHERE site=@site AND sel_code=@selCode AND yyyymm=@yyyymm AND 계정과목 LIKE '%'+NCHAR(8211)+'%';
    UPDATE DOI_DEPT_COST SET 계정과목 = LTRIM(SUBSTRING(계정과목, LEN(계정코드)+4, LEN(계정과목)))
     WHERE site=@site AND sel_code=@selCode AND yyyymm=@yyyymm AND 계정과목 LIKE 계정코드 + ' - %';

    -- 3) 코스트센터분류/유형/제외여부: 전월(직전 큐레이션월) 이월
    DECLARE @prevYm VARCHAR(6);
    SELECT @prevYm = MAX(yyyymm)
      FROM DOI_DEPT_COST
     WHERE site = @site AND sel_code = @selCode AND yyyymm < @yyyymm
       AND (ISNULL(코스트센터분류, N'') <> N'' OR ISNULL(제외여부, N'') <> N'');

    IF @prevYm IS NOT NULL
    BEGIN
        -- 3a) 코스트센터분류/유형 ← 전월(코스트센터 1:1)
        UPDATE d SET d.코스트센터분류 = p.코스트센터분류,
                     d.코스트센터유형 = p.코스트센터유형
          FROM DOI_DEPT_COST d
          JOIN (SELECT LTRIM(RTRIM(코스트센터)) AS cc,
                       MAX(코스트센터분류) AS 코스트센터분류,
                       MAX(코스트센터유형) AS 코스트센터유형
                  FROM DOI_DEPT_COST
                 WHERE site=@site AND sel_code=@selCode AND yyyymm=@prevYm AND ISNULL(코스트센터,N'')<>N''
                 GROUP BY LTRIM(RTRIM(코스트센터))) p
            ON p.cc = LTRIM(RTRIM(d.코스트센터))
         WHERE d.site=@site AND d.sel_code=@selCode AND d.yyyymm=@yyyymm;

        -- 3b) 제외여부 ← 전월 (계정코드+코스트센터 그레인 필수)
        UPDATE d SET d.제외여부 = p.제외여부
          FROM DOI_DEPT_COST d
          JOIN (SELECT 계정코드, LTRIM(RTRIM(코스트센터)) AS cc, MAX(제외여부) AS 제외여부
                  FROM DOI_DEPT_COST
                 WHERE site=@site AND sel_code=@selCode AND yyyymm=@prevYm
                 GROUP BY 계정코드, LTRIM(RTRIM(코스트센터))) p
            ON RTRIM(p.계정코드) = RTRIM(d.계정코드)
           AND p.cc = LTRIM(RTRIM(d.코스트센터))
         WHERE d.site=@site AND d.sel_code=@selCode AND d.yyyymm=@yyyymm
           AND ISNULL(p.제외여부,N'')<>N'';
    END

    -- 4) 코스트센터유형 파생(전월에 없던 신규 코스트센터, 아직 NULL): CCtrName 있으면 'Dept.'
    UPDATE DOI_DEPT_COST SET 코스트센터유형 = N'Dept.'
     WHERE site=@site AND sel_code=@selCode AND yyyymm=@yyyymm
       AND ISNULL(코스트센터유형,N'')=N'' AND ISNULL(코스트센터,N'')<>N'';

    SELECT @@ROWCOUNT AS transformed;
END;

--;

ALTER PROCEDURE dbo.UP_VN_ACCT_EXPEN
(
    @YYYYMM varchar(10),
    @SITE   varchar(5),
    @SEL_CODE varchar(6)
)
AS
/* [VN 리팩토링 260731] 가공비 원천 집계 전용 → doi_acct_expen
   UP_VN_EXPEN_MATL 에서 "doi_acct_expen 생성까지"만 분리(부서/계정 투입비용).
   이후 배부(doi_expen_matl)·기초분리(doi_boh_amt)는 신규 파이프라인(UP_VN_EXPN_INPUT/UP_VN_COST_BOH)이 대체.
   포함: 마감체크 + 기본데이터 체크 + ADJ_DOI_PROD_SUBUL(생산수불 조정) + DOI_ACCT_EXPEN 재생성.
   [fix261216a] CAPA 반영: 제조 6273110·감가상각비(EDEP)는 CAPA 비율만큼만 DOI_ACCT_EXPEN 에 넣고,
                미달분은 DOI_VN_CAPA_SHORT 에 남긴다(매출원가 직접 반영용). 비율 없음/100% 이상이면 반영 없음. */
BEGIN
    SET NOCOUNT ON;
    SET LOCK_TIMEOUT 10000;
    SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
    DECLARE @Message NVARCHAR(MAX)='', @CNT INT=0, @CHECK BIT=0;
    DECLARE @CAPA DECIMAL(9,4) = NULL;

    IF EXISTS (SELECT 1 FROM DOI_CLOSING_MONTH WHERE YYYYMM=@YYYYMM AND IS_CLOSED='Y')
    BEGIN
        RAISERROR(N'마감된 결산월(%s)은 실행할 수 없습니다.', 16, 1, @YYYYMM); RETURN;
    END

    BEGIN TRY
    SET @Message = '[START] '+CONVERT(VARCHAR(19),GETDATE(),120)+CHAR(9)+N'- 부서/원가항목별 투입비용(DOI_ACCT_EXPEN) '+@YYYYMM+N'월 '
                 + CASE WHEN @SITE='HQ' THEN N'본사' ELSE N'VINA' END + N' 집계 시작';

    -- 기본데이터 체크
    SELECT @CNT=COUNT(*) FROM DOI_ACCT WHERE yyyymm=@YYYYMM AND site=@SITE;
    IF @CNT=0 BEGIN SET @Message=@Message+CHAR(10)+'[ERROR] 원가계정정보(DOI_ACCT) 없음'; SET @CHECK=1; END
    SELECT @CNT=COUNT(*) FROM DOI_DEPT WHERE yyyymm=@YYYYMM AND site=@SITE;
    IF @CNT=0 BEGIN SET @Message=@Message+CHAR(10)+'[ERROR] 부서정보(DOI_DEPT) 없음'; SET @CHECK=1; END
    SELECT @CNT=COUNT(*) FROM DOI_DEPT_COST WHERE yyyymm=@YYYYMM AND site=@SITE;
    IF @CNT=0 BEGIN SET @Message=@Message+CHAR(10)+'[ERROR] 부서별·계정별 투입비용(DOI_DEPT_COST) 없음'; SET @CHECK=1; END
    SELECT @CNT=COUNT(*) FROM V_VN_PROD_SUBUL WHERE yyyymm=@YYYYMM AND site=@SITE;
    IF @CNT=0 BEGIN SET @Message=@Message+CHAR(10)+'[ERROR] 생산수불(DOI_PROD_SUBUL) 없음'; SET @CHECK=1; END
    SELECT @CNT=COUNT(*) FROM DOI_MODEL_MAST WHERE yyyymm=@YYYYMM AND site=@SITE;
    IF @CNT=0 BEGIN SET @Message=@Message+CHAR(10)+'[ERROR] 면적정보(DOI_MODEL_MAST) 없음'; SET @CHECK=1; END
    IF @CHECK=1 BEGIN SELECT @Message as retMessage; RETURN -1; END

    -- 창고 입고수량으로 생산수불 FAB OUT/EOH 조정
    DECLARE @Ret_M nvarchar(MAX)='';
    EXEC ADJ_DOI_PROD_SUBUL @YYYYMM=@YYYYMM, @SITE=@SITE, @R_Message=@Ret_M OUTPUT;
    SET @Message = @Message + @Ret_M;

    -- DOI_ACCT_EXPEN 재생성
    DELETE FROM DOI_ACCT_EXPEN WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    SET @Message = @Message + CHAR(10)+' [INFO] '+CONVERT(VARCHAR(19),GETDATE(),120)+CHAR(9)+N'- 기존 '+CAST(@@ROWCOUNT AS VARCHAR)+N'건 삭제';

    INSERT INTO DOI_ACCT_EXPEN
       (YYYYMM, SEL_CODE, SITE, ACCT_CLASS, DEPT, ACCT, ACCT_NAME, ITEM_NAME, ACCT_AMT, DBT_AMT, CRT_AMT, EXPEN_SEL, EXPEN_SEL명, DISP_SEQ)
    SELECT a.yyyymm, @SEL_CODE, a.site,
        CASE WHEN 비용구분 IN (N'판관','SG&A') THEN 'CC' WHEN 비용구분 IN (N'제조','MFG') THEN 'AA' ELSE 비용구분 END,   -- [fix261216d] API 영문값도 인식
        b.dept, a.계정코드, a.계정과목, c.소분류, 차변금액, 차변금액, 대변금액, c.expen_sel, c.expen_sel명, c.disp_seq
    FROM DOI_DEPT_COST a
    LEFT JOIN (SELECT DISTINCT dept, dept_name FROM doi_dept WHERE yyyymm=@YYYYMM AND site=@SITE) b ON (a.코스트센터=b.dept_name)
    LEFT JOIN doi_acct c ON (a.yyyymm=c.yyyymm AND a.sel_code=c.sel_code AND a.site=c.site AND a.계정코드=c.acct)
    WHERE a.yyyymm=@YYYYMM AND a.site=@SITE AND COALESCE(NULLIF(a.제외여부,''),'N')='N';
    SET @Message = @Message + CHAR(10)+' [INFO] '+CONVERT(VARCHAR(19),GETDATE(),120)+CHAR(9)+N'- DOI_ACCT_EXPEN '+CAST(@@ROWCOUNT AS VARCHAR)+N'건 입력';

    -- [fix261216a] CAPA 반영
    DELETE FROM DOI_VN_CAPA_SHORT WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    IF @SITE = 'VN'
        SELECT @CAPA = CAPA_RATE FROM DOI_VN_CAPA_RATE WHERE YYYYMM = @YYYYMM;
    IF @CAPA IS NOT NULL AND @CAPA >= 0 AND @CAPA < 100
    BEGIN
        INSERT INTO DOI_VN_CAPA_SHORT (YYYYMM, SITE, SEL_CODE, DEPT, ACCT, ACCT_NAME, EXPEN_SEL, CAPA_RATE, BEFORE_AMT, AFTER_AMT, SHORT_AMT)
        SELECT YYYYMM, SITE, SEL_CODE, DEPT, ACCT, ACCT_NAME, EXPEN_SEL, @CAPA,
               SUM(ISNULL(ACCT_AMT,0)),
               SUM(CAST(ROUND(ISNULL(ACCT_AMT,0) * @CAPA / 100, 2) AS DECIMAL(20,2))),
               SUM(ISNULL(ACCT_AMT,0)) - SUM(CAST(ROUND(ISNULL(ACCT_AMT,0) * @CAPA / 100, 2) AS DECIMAL(20,2)))
        FROM DOI_ACCT_EXPEN
        WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE AND ACCT_CLASS='AA'
          AND (ACCT = '6273110' OR EXPEN_SEL = 'EDEP')
        GROUP BY YYYYMM, SITE, SEL_CODE, DEPT, ACCT, ACCT_NAME, EXPEN_SEL;

        UPDATE DOI_ACCT_EXPEN
           SET ACCT_AMT = CAST(ROUND(ISNULL(ACCT_AMT,0) * @CAPA / 100, 2) AS DECIMAL(20,2)),
               DBT_AMT  = CAST(ROUND(ISNULL(DBT_AMT,0)  * @CAPA / 100, 2) AS DECIMAL(20,2))
         WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE AND ACCT_CLASS='AA'
           AND (ACCT = '6273110' OR EXPEN_SEL = 'EDEP');

        SET @Message = @Message + CHAR(10)+' [INFO] '+CONVERT(VARCHAR(19),GETDATE(),120)+CHAR(9)+N'- CAPA '
                     + CAST(@CAPA AS VARCHAR(20)) + N'% 반영: 미달 '
                     + CONVERT(VARCHAR(30), (SELECT ISNULL(SUM(SHORT_AMT),0) FROM DOI_VN_CAPA_SHORT WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE), 1)
                     + N' (매출원가 직접 반영)';
    END
    ELSE IF @SITE = 'VN'
        SET @Message = @Message + CHAR(10)+' [INFO] '+CONVERT(VARCHAR(19),GETDATE(),120)+CHAR(9)+N'- CAPA 비율 '
                     + ISNULL(CAST(@CAPA AS VARCHAR(20)) + '%', N'없음') + N' → 반영 없음';

    SET @Message = @Message + CHAR(10)+'[FINISH] '+CONVERT(VARCHAR(19),GETDATE(),120)+CHAR(9)+N'- 가공비 원천집계(DOI_ACCT_EXPEN) 완료';
    INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
      VALUES (@YYYYMM,@SEL_CODE,@SITE,getdate(),@Message,'system',N'제조원가집계','UP_VN_ACCT_EXPEN','SUCCESS');
    SELECT @Message as retMessage; RETURN 0;
    END TRY
    BEGIN CATCH
       SET @Message = @Message + CHAR(10)+'[ERROR] '+CONVERT(VARCHAR(19),GETDATE(),120)+CHAR(9)+ERROR_MESSAGE();
       INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
         VALUES (@YYYYMM,@SEL_CODE,@SITE,getdate(),@Message,'system',N'제조원가집계','UP_VN_ACCT_EXPEN','FAIL');
       SELECT @Message as retMessage; RETURN -1;
    END CATCH
END

--;
-- 이미 들어온 API 영문값 정리(9·11·12월 부서별 비용). 금액·행 불변, 비용구분 글자만 바꿈
UPDATE DOI_DEPT_COST SET 비용구분 = CASE 비용구분 WHEN 'MFG' THEN N'제조' WHEN 'SG&A' THEN N'판관' END
WHERE site='VN' AND 비용구분 IN ('MFG','SG&A');
SELECT @@ROWCOUNT AS dept_cost_relabeled;
