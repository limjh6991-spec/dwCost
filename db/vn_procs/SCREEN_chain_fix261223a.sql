-- [fix261223a] VINA 결산 화면(⑧ 재공평가, 제품 수불, 매출원가·판관비)을 실제 결산 체인(_NEW)에 연결 (DWCMSTEST)
--   (적용 완료 — 2026-12-23 개발 DB)
--   시험(12/23, ROLLBACK): 202611·202610 화면 순서 결과 = _NEW 체인 결과(7개 테이블 체크섬 일치). 자료 없음/순서 오류/구분 불일치/마감 시 미반영 확인.
--   화면 소스(jar)는 바꾸지 않음. 화면이 부르는 프로시저 4개의 내용만 변경. scripts/auto_settle/vn_month_run.py 는 _NEW 를 직접 불러 영향 없음.
--   구분자 '--;' (도구 실행용). SSMS 적용 시 GO 로 바꿀 것. 원복: db/vn_procs/bak261223/ (CREATE → ALTER)
SELECT 1 AS fix261223a
--;
ALTER PROCEDURE dbo.UP_VN_WIP_EVAL @YYYYMM varchar(6), @SITE varchar(4), @SEL_CODE varchar(10) AS
/* [fix261223a] 화면 제조원가 집계 ⑧ 재공평가 → 실제 결산 체인 연결
   이전: 구 재공평가(TMP_VN_COST → DOI_COST). 리포트는 doi_vn_cost 를 읽어 화면 실행이 반영되지 않았음.
   변경: MAT_COST_NEW → STOCK_BOH_NEW(제품기초) → RSRW(재검사·재작업) → WIP_EVAL_NEW 를 이 순서로 실행. DOI_COST 는 더 이상 쓰지 않음.
   원복: db/vn_procs/bak261223/UP_VN_WIP_EVAL.sql */
BEGIN
  SET NOCOUNT ON;
  DECLARE @Message nvarchar(max), @err nvarchar(2000), @own bit = 0, @sp bit = 0, @a float, @b float, @c float, @d float, @n int, @list nvarchar(1000);
  DECLARE @PREV varchar(6) = CONVERT(varchar(6), DATEADD(MONTH,-1,CONVERT(date,@YYYYMM+'01')), 112);
  CREATE TABLE #r (n int);   -- _NEW 가 돌려주는 건수 결과를 받아 화면에는 안내문만 보이게 함
  SET @Message = N'[START] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- '+@YYYYMM+N' VINA ⑧ 재공평가 시작';
  BEGIN TRY
    IF @SITE <> 'VN' RAISERROR(N'VINA 전용 단계입니다.',16,1);
    IF EXISTS (SELECT 1 FROM DOI_CLOSING_MONTH WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND IS_CLOSED='Y')
      RAISERROR(N'마감된 월입니다. 마감을 푼 뒤 실행하세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM doi_vn_prod_resc WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE) RAISERROR(N'재공 수불 자료가 없습니다. 자료를 먼저 받으세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE) RAISERROR(N'⑤ 투입배부 결과가 없습니다. ①~⑦을 먼저 실행하세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM doi_cost_unit WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE) RAISERROR(N'⑦ 재공단가 결과가 없습니다. ①~⑦을 먼저 실행하세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM doi_vn_stco WHERE yyyymm=@PREV AND sel_code=@SEL_CODE) RAISERROR(N'전월 제품수불 결과가 없습니다. 전월 결산을 먼저 끝내세요.',16,1);
    IF @@TRANCOUNT = 0 BEGIN BEGIN TRANSACTION; SET @own = 1; END ELSE BEGIN SAVE TRANSACTION sp_vnscr; SET @sp = 1; END
    EXEC UP_VN_MAT_COST_NEW @YYYYMM,@SITE,@SEL_CODE;
    INSERT INTO #r EXEC UP_VN_STOCK_BOH_NEW @YYYYMM,@SITE,@SEL_CODE;
    EXEC UP_VN_RSRW @YYYYMM,@SITE,@SEL_CODE;
    EXEC UP_VN_WIP_EVAL_NEW @YYYYMM,@SITE,@SEL_CODE;
    -- 검증: 투입 = ⑤ 투입배부, 기초 = ⑥ 재공기초
    SELECT @a=SUM(CAST(USC_INPUT_AMT AS float)), @b=SUM(CAST(ISNULL(BOH_LINE_WIP_전_AMT,0)+ISNULL(BOH_LINE_WIP_후_AMT,0)+ISNULL(BOH_LINE_FGS_전_AMT,0)+ISNULL(BOH_LINE_FGS_후_AMT,0)+ISNULL(BOH_B_WIP_전_AMT,0)+ISNULL(BOH_B_WIP_후_AMT,0)+ISNULL(BOH_B_FGS_전_AMT,0)+ISNULL(BOH_B_FGS_후_AMT,0) AS float)), @c=SUM(CAST(ISNULL(EOH_LINE_WIP_전_AMT,0)+ISNULL(EOH_LINE_WIP_후_AMT,0)+ISNULL(EOH_LINE_FGS_전_AMT,0)+ISNULL(EOH_LINE_FGS_후_AMT,0)+ISNULL(EOH_B_WIP_전_AMT,0)+ISNULL(EOH_B_WIP_후_AMT,0)+ISNULL(EOH_B_FGS_전_AMT,0)+ISNULL(EOH_B_FGS_후_AMT,0) AS float)), @n=COUNT(*) FROM doi_vn_cost WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    SELECT @d=SUM(CAST(투입금액 AS float)) FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    IF ABS(ISNULL(@a,0)-ISNULL(@d,0)) > 1 BEGIN SET @err=N'재공 투입 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@a,0) AS money),1),'-0.00','0.00')+N' 이 ⑤ 투입배부 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@d,0) AS money),1),'-0.00','0.00')+N' 과 다릅니다.'; RAISERROR(@err,16,1); END
    SELECT @d=SUM(CAST(BOH AS float)) FROM DOI_COST_BOH WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    IF ABS(ISNULL(@b,0)-ISNULL(@d,0)) > 1 BEGIN SET @err=N'재공 기초 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@b,0) AS money),1),'-0.00','0.00')+N' 가 ⑥ 재공기초 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@d,0) AS money),1),'-0.00','0.00')+N' 와 다릅니다. ⑥부터 다시 실행하세요.'; RAISERROR(@err,16,1); END
    SET @Message=@Message+CHAR(10)+N' [INFO] 재공평가 '+CAST(@n AS varchar(20))+N'행: 기초 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@b,0) AS money),1),'-0.00','0.00')+N' + 투입 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@a,0) AS money),1),'-0.00','0.00')+N' → 기말 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@c,0) AS money),1),'-0.00','0.00');
    IF @own = 1 COMMIT TRANSACTION;
    SET @Message = @Message+CHAR(10)+N'[FINISH] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- ⑧ 재공평가 완료';
    INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
      VALUES (@YYYYMM,@SEL_CODE,@SITE,GETDATE(),@Message,'system',N'제조원가집계','UP_VN_WIP_EVAL','SUCCESS');
    SELECT @Message AS retMessage;
    RETURN 0;
  END TRY
  BEGIN CATCH
    SET @err = ERROR_MESSAGE();
    IF XACT_STATE() = -1 OR (@own = 1 AND @@TRANCOUNT > 0) ROLLBACK TRANSACTION;
    ELSE IF @sp = 1 AND XACT_STATE() = 1 ROLLBACK TRANSACTION sp_vnscr;
    SET @Message = @Message+CHAR(10)+N'[ERROR] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- '+@err+CHAR(10)+N'이번 실행은 반영하지 않았습니다. 이전 결과가 그대로 남아 있습니다.';
    INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
      VALUES (@YYYYMM,@SEL_CODE,@SITE,GETDATE(),@Message,'system',N'제조원가집계','UP_VN_WIP_EVAL','FAIL');
    SELECT @Message AS retMessage;
    RETURN -1;
  END CATCH
END
--;
ALTER PROCEDURE dbo.UP_VN_STOCK_BOH @YYYYMM varchar(6), @SITE varchar(4), @SEL_CODE varchar(10) AS
/* [fix261223a] 화면 매출원가 집계 > 제품 수불 → 실제 결산 체인 연결
   이전: 구 제품기초(DOI_STOCK/DOI_STCO). VINA 는 이 테이블에 자료가 없어 오류로 중단됐음.
   변경: STOCK_COST_NEW(doi_vn_stco) 실행. 제품기초는 ⑧ 재공평가에서 이미 만듦.
   검증: ⑤·⑧ 결과가 서로 맞는지, 재공 완성 금액이 모두 제품 입고로 들어왔는지 확인하고 다르면 반영하지 않음.
   화면은 이 프로시저 뒤에 UP_VN_STOCK_COST 도 부르지만 거기서는 아무 것도 하지 않음.
   원복: db/vn_procs/bak261223/UP_VN_STOCK_BOH.sql */
BEGIN
  SET NOCOUNT ON;
  DECLARE @Message nvarchar(max), @err nvarchar(2000), @own bit = 0, @sp bit = 0, @a float, @b float, @c float, @d float, @n int, @list nvarchar(1000);
  DECLARE @PREV varchar(6) = CONVERT(varchar(6), DATEADD(MONTH,-1,CONVERT(date,@YYYYMM+'01')), 112);
  CREATE TABLE #r (n int);   -- _NEW 가 돌려주는 건수 결과를 받아 화면에는 안내문만 보이게 함
  SET @Message = N'[START] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- '+@YYYYMM+N' VINA 제품 수불 시작';
  BEGIN TRY
    IF @SITE <> 'VN' RAISERROR(N'VINA 전용 단계입니다.',16,1);
    IF EXISTS (SELECT 1 FROM DOI_CLOSING_MONTH WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND IS_CLOSED='Y')
      RAISERROR(N'마감된 월입니다. 마감을 푼 뒤 실행하세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM doi_vn_stock_resc WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE) RAISERROR(N'제품 수불 자료가 없습니다. 자료를 먼저 받으세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM doi_vn_cost WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE) RAISERROR(N'⑧ 재공평가 결과가 없습니다. 제조원가 집계 ①~⑧을 먼저 실행하세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM DOI_STOCK_BOH WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE) RAISERROR(N'제품 기초가 없습니다. ⑧ 재공평가를 다시 실행하세요.',16,1);
    SELECT @c=SUM(CAST(투입금액 AS float)) FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    SELECT @d=SUM(CAST(USC_INPUT_AMT AS float)) FROM doi_vn_cost WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    IF ABS(ISNULL(@c,0)-ISNULL(@d,0)) > 1 RAISERROR(N'⑤ 투입배부가 ⑧ 재공평가보다 새로 실행됐습니다. ⑥~⑧을 다시 실행하세요.',16,1);
    IF @@TRANCOUNT = 0 BEGIN BEGIN TRANSACTION; SET @own = 1; END ELSE BEGIN SAVE TRANSACTION sp_vnscr; SET @sp = 1; END
    EXEC UP_VN_STOCK_COST_NEW @YYYYMM,@SITE,@SEL_CODE;
    -- 검증: 재공 완성(반제품 포함) = 제품 입고. 품번·구분(MP/R&D)이 어긋나면 원가가 빠지므로 멈춤
    ;WITH w AS (SELECT 도우코드, division, SUM(CAST(ISNULL(OUTPUT_A_AMT,0)+ISNULL(ETCOUT_SEMI_PAID_전_AMT,0)+ISNULL(ETCOUT_SEMI_PAID_후_AMT,0)+ISNULL(ETCOUT_SEMI_FREE_전_AMT,0)+ISNULL(ETCOUT_SEMI_FREE_후_AMT,0) AS float)) amt FROM doi_vn_cost WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE GROUP BY 도우코드, division),
          p AS (SELECT 도우코드, division, SUM(CAST(ISNULL(T_INPUT_AMT,0)+ISNULL(ETCIN_SEMI_PAID_AMT,0)+ISNULL(ETCIN_SEMI_FREE_AMT,0) AS float)) amt FROM doi_vn_stco WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE GROUP BY 도우코드, division)
    SELECT @a=SUM(ISNULL(w.amt,0)), @b=SUM(ISNULL(p.amt,0)), @n=SUM(CASE WHEN ABS(ISNULL(w.amt,0)-ISNULL(p.amt,0))>1 THEN 1 ELSE 0 END),
           @list=LEFT(STRING_AGG(CASE WHEN ABS(ISNULL(w.amt,0)-ISNULL(p.amt,0))>1 THEN CAST(ISNULL(w.도우코드,p.도우코드)+N'('+ISNULL(w.division,p.division)+N')' AS nvarchar(max)) END, N', '),600)
    FROM w FULL JOIN p ON p.도우코드=w.도우코드 AND p.division=w.division;
    SET @a=ISNULL(@a,0);
    IF ISNULL(@n,0) > 0 BEGIN SET @err=N'재공 완성 '+REPLACE(CONVERT(varchar(30),CAST(@a AS money),1),'-0.00','0.00')+N' 중 제품 입고로 들어온 금액이 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@b,0) AS money),1),'-0.00','0.00')+N' 입니다. 품번·구분 확인 필요 '+CAST(@n AS varchar(10))+N'개: '+ISNULL(@list,N''); RAISERROR(@err,16,1); END
    SELECT @c=SUM(CAST(T_OUTPUT_AMT AS float)), @d=SUM(CAST(EOH_WH0006_AMT AS float)) FROM doi_vn_stco WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE;
    SET @Message=@Message+CHAR(10)+N' [INFO] 재공 완성 '+REPLACE(CONVERT(varchar(30),CAST(@a AS money),1),'-0.00','0.00')+N' = 제품 입고 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@b,0) AS money),1),'-0.00','0.00')+CHAR(10)+N' [INFO] 매출원가 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@c,0) AS money),1),'-0.00','0.00')+N' / 제품 기말 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@d,0) AS money),1),'-0.00','0.00');
    IF @own = 1 COMMIT TRANSACTION;
    SET @Message = @Message+CHAR(10)+N'[FINISH] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- 제품 수불 완료';
    INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
      VALUES (@YYYYMM,@SEL_CODE,@SITE,GETDATE(),@Message,'system',N'제품 수불','UP_VN_STOCK_BOH','SUCCESS');
    SELECT @Message AS retMessage;
    RETURN 0;
  END TRY
  BEGIN CATCH
    SET @err = ERROR_MESSAGE();
    IF XACT_STATE() = -1 OR (@own = 1 AND @@TRANCOUNT > 0) ROLLBACK TRANSACTION;
    ELSE IF @sp = 1 AND XACT_STATE() = 1 ROLLBACK TRANSACTION sp_vnscr;
    SET @Message = @Message+CHAR(10)+N'[ERROR] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- '+@err+CHAR(10)+N'이번 실행은 반영하지 않았습니다. 이전 결과가 그대로 남아 있습니다.';
    INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
      VALUES (@YYYYMM,@SEL_CODE,@SITE,GETDATE(),@Message,'system',N'제품 수불','UP_VN_STOCK_BOH','FAIL');
    SELECT @Message AS retMessage;
    RETURN -1;
  END CATCH
END
--;
ALTER PROCEDURE dbo.UP_VN_STOCK_COST @YYYYMM varchar(10), @SITE varchar(2), @SEL_CODE varchar(10), @R_Message nvarchar(max) OUTPUT AS
/* [fix261223a] 화면이 UP_VN_STOCK_BOH 바로 뒤에 부르는 단계. 제품수불 금액은 UP_VN_STOCK_BOH 에서 이미 만들었으므로 아무 것도 하지 않음.
   원복: db/vn_procs/bak261223/UP_VN_STOCK_COST.sql */
BEGIN
  SET NOCOUNT ON;
  SET @R_Message = N'제품 수불 금액은 UP_VN_STOCK_BOH 에서 함께 처리합니다.';
  RETURN 0;
END
--;
ALTER PROCEDURE dbo.UP_VN_SALE_COST @YYYYMM varchar(6), @SITE varchar(4), @SEL_CODE varchar(10) AS
/* [fix261223a] 화면 매출원가 집계 > 매출원가·판관비 → 실제 결산 체인 연결
   이전: 구 DOI_STCO 기준. VINA 는 자료가 없어 오류로 중단됐음.
   변경: SALE_COST_NEW(doi_slco, CAPA 미달 배부) → SMCE_COST_NEW(doi_smce_cost).
   로그 이름은 화면 [로그 보기]가 찾는 UP_DOI_SALE_COST 를 그대로 씀.
   원복: db/vn_procs/bak261223/UP_VN_SALE_COST.sql */
BEGIN
  SET NOCOUNT ON;
  DECLARE @Message nvarchar(max), @err nvarchar(2000), @own bit = 0, @sp bit = 0, @a float, @b float, @c float, @d float, @n int, @list nvarchar(1000);
  DECLARE @PREV varchar(6) = CONVERT(varchar(6), DATEADD(MONTH,-1,CONVERT(date,@YYYYMM+'01')), 112);
  CREATE TABLE #r (n int);   -- _NEW 가 돌려주는 건수 결과를 받아 화면에는 안내문만 보이게 함
  SET @Message = N'[START] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- '+@YYYYMM+N' VINA 매출원가·판관비 시작';
  BEGIN TRY
    IF @SITE <> 'VN' RAISERROR(N'VINA 전용 단계입니다.',16,1);
    IF EXISTS (SELECT 1 FROM DOI_CLOSING_MONTH WHERE YYYYMM=@YYYYMM AND SITE=@SITE AND IS_CLOSED='Y')
      RAISERROR(N'마감된 월입니다. 마감을 푼 뒤 실행하세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM doi_vn_stco WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE) RAISERROR(N'제품 수불 결과가 없습니다. 제품 수불을 먼저 실행하세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM DOI_ACCT_EXPEN WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE AND acct_class='CC') RAISERROR(N'판관비 집계가 없습니다. ④ 가공비집계를 먼저 실행하세요.',16,1);
    IF NOT EXISTS (SELECT 1 FROM DOI_INVOICE_RESC WHERE yyyymm=@YYYYMM AND site=@SITE) RAISERROR(N'매출(수출) 자료가 없어 판관비를 배부할 수 없습니다. 자료를 먼저 받으세요.',16,1);
    SELECT @c=SUM(CAST(ISNULL(OUTPUT_A_AMT,0)+ISNULL(ETCOUT_SEMI_PAID_전_AMT,0)+ISNULL(ETCOUT_SEMI_PAID_후_AMT,0)+ISNULL(ETCOUT_SEMI_FREE_전_AMT,0)+ISNULL(ETCOUT_SEMI_FREE_후_AMT,0) AS float)) FROM doi_vn_cost WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    SELECT @d=SUM(CAST(ISNULL(T_INPUT_AMT,0)+ISNULL(ETCIN_SEMI_PAID_AMT,0)+ISNULL(ETCIN_SEMI_FREE_AMT,0) AS float)) FROM doi_vn_stco WHERE yyyymm=@YYYYMM AND sel_code=@SEL_CODE;
    IF ABS(ISNULL(@c,0)-ISNULL(@d,0)) > 1 RAISERROR(N'⑧ 재공평가 결과와 제품 수불이 맞지 않습니다. 제품 수불을 다시 실행하세요.',16,1);
    IF @@TRANCOUNT = 0 BEGIN BEGIN TRANSACTION; SET @own = 1; END ELSE BEGIN SAVE TRANSACTION sp_vnscr; SET @sp = 1; END
    INSERT INTO #r EXEC UP_VN_SALE_COST_NEW @YYYYMM,@SITE,@SEL_CODE;
    INSERT INTO #r EXEC UP_VN_SMCE_COST_NEW @YYYYMM,@SITE,@SEL_CODE;
    SELECT @a=ISNULL(SUM(CAST(OUT_AMT AS float)),0) FROM doi_slco WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    SELECT @b=SUM(CAST(SHORT_AMT AS float)) FROM DOI_VN_CAPA_SHORT_MODEL WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    SELECT @c=SUM(CAST(DIST_AMT AS float)) FROM DOI_SMCE_COST WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
    SELECT @d=SUM(CAST(ACCT_AMT AS float)) FROM DOI_ACCT_EXPEN WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE AND acct_class='CC';
    IF ABS(ISNULL(@c,0)-ISNULL(@d,0)) > 1 BEGIN SET @err=N'판관비 배부 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@c,0) AS money),1),'-0.00','0.00')+N' 가 ④ 집계 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@d,0) AS money),1),'-0.00','0.00')+N' 와 다릅니다.'; RAISERROR(@err,16,1); END
    SET @Message=@Message+CHAR(10)+N' [INFO] 제품 매출원가 '+REPLACE(CONVERT(varchar(30),CAST(@a AS money),1),'-0.00','0.00')+N' / CAPA 미달 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@b,0) AS money),1),'-0.00','0.00')+N' / 판관비 '+REPLACE(CONVERT(varchar(30),CAST(ISNULL(@c,0) AS money),1),'-0.00','0.00');
    IF @own = 1 COMMIT TRANSACTION;
    SET @Message = @Message+CHAR(10)+N'[FINISH] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- 매출원가·판관비 완료';
    INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
      VALUES (@YYYYMM,@SEL_CODE,@SITE,GETDATE(),@Message,'system',N'매출원가/판관비','UP_DOI_SALE_COST','SUCCESS');
    SELECT @Message AS retMessage;
    RETURN 0;
  END TRY
  BEGIN CATCH
    SET @err = ERROR_MESSAGE();
    IF XACT_STATE() = -1 OR (@own = 1 AND @@TRANCOUNT > 0) ROLLBACK TRANSACTION;
    ELSE IF @sp = 1 AND XACT_STATE() = 1 ROLLBACK TRANSACTION sp_vnscr;
    SET @Message = @Message+CHAR(10)+N'[ERROR] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- '+@err+CHAR(10)+N'이번 실행은 반영하지 않았습니다. 이전 결과가 그대로 남아 있습니다.';
    INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
      VALUES (@YYYYMM,@SEL_CODE,@SITE,GETDATE(),@Message,'system',N'매출원가/판관비','UP_DOI_SALE_COST','FAIL');
    SELECT @Message AS retMessage;
    RETURN -1;
  END CATCH
END
