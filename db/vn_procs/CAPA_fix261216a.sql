-- [fix261216a] VINA CAPA(활동비율) 반영 1단계 — 비율 테이블·미달분 테이블·가공비 원천 집계에 비율 적용 (DWCMSTEST, 미반영)
--   장시문 12/1·12/15 기준
--   - 대상: 제조(AA) 계정 중 공구 및 도구비용-상각(6273110), 제조 감가상각비(EXPEN_SEL='EDEP', 6274xxx)
--   - 반영 후 금액 = ROUND(반영 전 × CAPA 비율 / 100, 2) → 제조경비로 수불(재공·제품)에 반영
--   - 미달 금액 = 반영 전 − 반영 후 → 수불을 거치지 않고 당월 매출원가 직접 반영(2단계: 손익·총원가 배부)
--   - 비율이 없는 달 또는 100% 이상 → 반영 없음(100%)
--   - 비율은 ERP [활동비율등록] 엑셀 업로드(이후 API) → DOI_VN_CAPA_RATE
--   2단계(별도): 제조경비 집계표·제품별 집계표 3줄 표시, 제품별 손익계산서·총원가 미달분 모델 배부(매출수량 비율)

IF OBJECT_ID('DOI_VN_CAPA_RATE') IS NULL
CREATE TABLE DOI_VN_CAPA_RATE (
    YYYYMM     CHAR(6)       NOT NULL CONSTRAINT PK_DOI_VN_CAPA_RATE PRIMARY KEY,
    CAPA_RATE  DECIMAL(9,4)  NOT NULL,           -- %, 예: 76.93
    SRC        VARCHAR(10)   NOT NULL DEFAULT 'EXCEL',  -- EXCEL / API
    ERP_USER   NVARCHAR(100) NULL,               -- ERP 최종작업자
    ERP_DT     DATETIME      NULL,               -- ERP 최종작업일시
    INIT_USER  VARCHAR(50)   NULL,
    INIT_DT    DATETIME      NOT NULL DEFAULT GETDATE()
);
--;
IF OBJECT_ID('DOI_VN_CAPA_SHORT') IS NULL
CREATE TABLE DOI_VN_CAPA_SHORT (
    YYYYMM     CHAR(6)        NOT NULL,
    SITE       VARCHAR(5)     NOT NULL,
    SEL_CODE   VARCHAR(6)     NOT NULL,
    DEPT       VARCHAR(50)    NULL,
    ACCT       VARCHAR(20)    NOT NULL,
    ACCT_NAME  NVARCHAR(200)  NULL,
    EXPEN_SEL  VARCHAR(10)    NULL,
    CAPA_RATE  DECIMAL(9,4)   NOT NULL,
    BEFORE_AMT DECIMAL(20,2)  NOT NULL,   -- 반영 전(100%)
    AFTER_AMT  DECIMAL(20,2)  NOT NULL,   -- 반영 후(CAPA 반영)
    SHORT_AMT  DECIMAL(20,2)  NOT NULL,   -- 미달
    EDIT_DT    DATETIME       NOT NULL DEFAULT GETDATE()
);
--;
-- 장시문 12/15 엑셀(활동비율등록) 1~11월. 12월 행(0, 작업일시 2026-01-16)은 미입력 자리라 넣지 않음.
MERGE DOI_VN_CAPA_RATE t
USING (VALUES ('202601', 11.44, N'KANG JUN SIK', '2026-02-25 17:25:59'), ('202602', 23.60, N'KANG JUN SIK', '2026-03-02 13:34:34'),
              ('202603', 96.29, N'KANG JUN SIK', '2026-04-01 10:25:27'), ('202604', 89.68, N'BAEK SEUNG IK', '2026-04-30 11:35:47'),
              ('202605', 88.51, N'MAI VĂN KIÊN', '2026-06-01 14:07:47'), ('202606', 100.00, N'MAI VĂN KIÊN', '2026-07-01 15:08:48'),
              ('202607', 100.00, N'MAI VĂN KIÊN', '2026-08-01 11:10:54'), ('202608', 100.00, N'MAI VĂN KIÊN', '2026-09-01 13:22:17'),
              ('202609', 100.00, N'MAI VĂN KIÊN', '2026-10-01 08:55:29'), ('202610', 76.93, N'MAI VĂN KIÊN', '2026-11-02 08:30:46'),
              ('202611', 40.75, N'MAI VĂN KIÊN', '2026-12-01 16:22:31')) s(YYYYMM, CAPA_RATE, ERP_USER, ERP_DT)
ON t.YYYYMM = s.YYYYMM
WHEN MATCHED THEN UPDATE SET CAPA_RATE = s.CAPA_RATE, ERP_USER = s.ERP_USER, ERP_DT = s.ERP_DT, SRC = 'EXCEL'
WHEN NOT MATCHED THEN INSERT (YYYYMM, CAPA_RATE, SRC, ERP_USER, ERP_DT, INIT_USER)
                      VALUES (s.YYYYMM, s.CAPA_RATE, 'EXCEL', s.ERP_USER, s.ERP_DT, 'SYSTEM');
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
        CASE WHEN 비용구분='판관' THEN 'CC' WHEN 비용구분='제조' THEN 'AA' ELSE 비용구분 END,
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
