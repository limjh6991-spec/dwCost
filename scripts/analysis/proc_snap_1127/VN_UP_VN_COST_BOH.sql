CREATE   PROCEDURE dbo.UP_VN_COST_BOH @YYYYMM varchar(6), @SITE varchar(4), @SEL_CODE varchar(10) AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @Message nvarchar(max), @tot float, @cnt int, @prev varchar(6), @hasPrev int;
  DECLARE @재료투입 float, @가공투입 float, @재료율 float;
  SET @Message = '[START] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- '+@YYYYMM+N' VINA 기초금액(DOI_COST_BOH) 시작';
  BEGIN TRY
  SET @prev = FORMAT(DATEADD(MONTH,-1,CONVERT(date,@YYYYMM+'01')),'yyyyMM');

  SELECT @hasPrev = CASE WHEN EXISTS(
      SELECT 1 FROM doi_vn_cost
       WHERE YYYYMM=@prev AND SITE=@SITE AND SEL_CODE=@SEL_CODE
         AND (ISNULL(EOH_LINE_WIP_전_AMT,0)+ISNULL(EOH_LINE_WIP_후_AMT,0)+ISNULL(EOH_LINE_FGS_전_AMT,0)+ISNULL(EOH_LINE_FGS_후_AMT,0)
             +ISNULL(EOH_B_WIP_전_AMT,0)+ISNULL(EOH_B_WIP_후_AMT,0)+ISNULL(EOH_B_FGS_전_AMT,0)+ISNULL(EOH_B_FGS_후_AMT,0)) <> 0
    ) THEN 1 ELSE 0 END;

  DELETE FROM DOI_COST_BOH WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;

  IF @hasPrev = 1
  BEGIN
     INSERT INTO DOI_COST_BOH (YYYYMM,SEL_CODE,SITE,구분,MODEL,도우코드,공정,expen_sel명,ACCT_NAME,ITEM_NAME,EXPEN_SEL,ADJ_YN,BOH_QTY,BOH)
     SELECT @YYYYMM,@SEL_CODE,@SITE, 구분, MAX(MODEL), ISNULL(도우코드,N''), N'*', MAX(expen_sel명), MAX(ACCT_NAME), MAX(ISNULL(ITEM_NAME,N'')), EXPEN_SEL, N'N',
            CAST(MAX(ISNULL(EOH_LINE_WIP_전_QTY,0)+ISNULL(EOH_LINE_WIP_후_QTY,0)+ISNULL(EOH_LINE_FGS_전_QTY,0)+ISNULL(EOH_LINE_FGS_후_QTY,0)
                    +ISNULL(EOH_B_WIP_전_QTY,0)+ISNULL(EOH_B_WIP_후_QTY,0)+ISNULL(EOH_B_FGS_전_QTY,0)+ISNULL(EOH_B_FGS_후_QTY,0)) AS int),
            CAST(SUM(ISNULL(EOH_LINE_WIP_전_AMT,0)+ISNULL(EOH_LINE_WIP_후_AMT,0)+ISNULL(EOH_LINE_FGS_전_AMT,0)+ISNULL(EOH_LINE_FGS_후_AMT,0)
                    +ISNULL(EOH_B_WIP_전_AMT,0)+ISNULL(EOH_B_WIP_후_AMT,0)+ISNULL(EOH_B_FGS_전_AMT,0)+ISNULL(EOH_B_FGS_후_AMT,0)) AS numeric(18,2))
     FROM doi_vn_cost
     WHERE YYYYMM=@prev AND SITE=@SITE AND SEL_CODE=@SEL_CODE
     GROUP BY 구분, ISNULL(도우코드,N''), EXPEN_SEL
     HAVING SUM(ISNULL(EOH_LINE_WIP_전_AMT,0)+ISNULL(EOH_LINE_WIP_후_AMT,0)+ISNULL(EOH_LINE_FGS_전_AMT,0)+ISNULL(EOH_LINE_FGS_후_AMT,0)
                +ISNULL(EOH_B_WIP_전_AMT,0)+ISNULL(EOH_B_WIP_후_AMT,0)+ISNULL(EOH_B_FGS_전_AMT,0)+ISNULL(EOH_B_FGS_후_AMT,0)) <> 0;
  END
  ELSE
  BEGIN
     SELECT @재료투입 = SUM(CASE WHEN 원가구분=N'재료비' THEN CAST(투입금액 AS float) ELSE 0 END),
            @가공투입 = SUM(CASE WHEN 원가구분=N'가공비' THEN CAST(투입금액 AS float) ELSE 0 END)
       FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
     SET @재료율 = ISNULL(@재료투입,0) / NULLIF(ISNULL(@재료투입,0)+ISNULL(@가공투입,0),0);

     IF OBJECT_ID('tempdb..#boh') IS NOT NULL DROP TABLE #boh;
     SELECT b.도우코드, b.도우모델, b.구분, b.pre, ISNULL(pb.boh_qty,0) boh_qty,
            CASE WHEN ISNULL(pb.boh_qty,0)<>0 THEN ROUND(b.pre*@재료율,2) ELSE 0 END AS 재료기초,
            b.pre - CASE WHEN ISNULL(pb.boh_qty,0)<>0 THEN ROUND(b.pre*@재료율,2) ELSE 0 END AS 경비기초
     INTO #boh
     FROM (SELECT MODEL_TYPE 도우코드, MAX(MODEL) 도우모델, MAX(구분) 구분, SUM(CAST(PRE_EOH_AMT AS float)) pre
           FROM doi_boh_amt WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE GROUP BY MODEL_TYPE) b
     LEFT JOIN (SELECT 도우코드, SUM(CAST(ISNULL(BOH_MONTH,0) AS float)) boh_qty FROM V_VN_PROD_SUBUL WHERE yyyymm=@YYYYMM AND site=@SITE GROUP BY 도우코드) pb
            ON pb.도우코드=b.도우코드;

     IF OBJECT_ID('tempdb..#tmpl') IS NOT NULL DROP TABLE #tmpl;
     SELECT EXPEN_SEL, MAX(expen_sel명) expen_sel명, 분류, 항목,
            CAST(SUM(CAST(투입금액 AS float)) / NULLIF(SUM(SUM(CAST(투입금액 AS float))) OVER(),0) AS float) rate,
            ROW_NUMBER() OVER (ORDER BY SUM(CAST(투입금액 AS float)) DESC, EXPEN_SEL, 분류) rn_t
     INTO #tmpl
     FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE AND 원가구분=N'가공비'
     GROUP BY EXPEN_SEL, 분류, 항목;

     ;WITH
     e AS (SELECT 구분,도우코드,도우모델,원가구분,EXPEN_SEL,expen_sel명,분류,항목,CAST(투입금액 AS float) 투입금액,
                  SUM(CAST(투입금액 AS float)) OVER (PARTITION BY 도우코드) tot_inp,
                  ROW_NUMBER() OVER (PARTITION BY 도우코드 ORDER BY CAST(투입금액 AS float) DESC,항목) rn
           FROM doi_expn_matl WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE),
     dist AS (
        SELECT e.구분,e.도우코드,e.도우모델,e.원가구분,e.EXPEN_SEL,e.expen_sel명,e.분류,e.항목,e.rn, b.pre,b.boh_qty,
               CASE WHEN e.tot_inp>0 THEN ROUND(b.pre*e.투입금액/e.tot_inp,2) ELSE 0 END boh_base
        FROM e JOIN #boh b ON b.도우코드=e.도우코드),
     dist2 AS (SELECT *, SUM(boh_base) OVER (PARTITION BY 도우코드) sum_base FROM dist)
     INSERT INTO DOI_COST_BOH (YYYYMM,SEL_CODE,SITE,구분,MODEL,도우코드,공정,expen_sel명,ACCT_NAME,ITEM_NAME,EXPEN_SEL,ADJ_YN,BOH_QTY,BOH)
     SELECT @YYYYMM,@SEL_CODE,@SITE,구분,도우모델,도우코드,N'*',expen_sel명,분류,항목,EXPEN_SEL,'N',CAST(boh_qty AS int),
            CAST(boh_base + CASE WHEN rn=1 THEN (pre - sum_base) ELSE 0 END AS numeric(18,2))
     FROM dist2
     WHERE ABS(boh_base + CASE WHEN rn=1 THEN (pre - sum_base) ELSE 0 END) > 0.0000001;

     INSERT INTO DOI_COST_BOH (YYYYMM,SEL_CODE,SITE,구분,MODEL,도우코드,공정,expen_sel명,ACCT_NAME,ITEM_NAME,EXPEN_SEL,ADJ_YN,BOH_QTY,BOH)
     SELECT @YYYYMM,@SEL_CODE,@SITE, ISNULL(b.구분,N'양산'), b.도우모델, b.도우코드, N'*', N'직접재료비', N'원장', N'기초이월', 'MDAX', 'Y',
            CAST(b.boh_qty AS int), CAST(b.재료기초 AS numeric(18,2))
     FROM #boh b
     WHERE ABS(b.재료기초) > 0.0000001
       AND NOT EXISTS (SELECT 1 FROM doi_expn_matl e WHERE e.yyyymm=@YYYYMM AND e.site=@SITE AND e.sel_code=@SEL_CODE AND e.도우코드=b.도우코드);

     ;WITH nb AS (SELECT b.* FROM #boh b
                  WHERE ABS(b.경비기초)>0.0000001
                    AND NOT EXISTS (SELECT 1 FROM doi_expn_matl e WHERE e.yyyymm=@YYYYMM AND e.site=@SITE AND e.sel_code=@SEL_CODE AND e.도우코드=b.도우코드)),
          d AS (SELECT nb.도우코드,nb.도우모델,nb.구분,nb.boh_qty,nb.경비기초, t.EXPEN_SEL,t.expen_sel명,t.분류,t.항목,t.rn_t,
                       ROUND(nb.경비기초*t.rate,2) bb FROM nb CROSS JOIN #tmpl t),
          d2 AS (SELECT *, SUM(bb) OVER (PARTITION BY 도우코드) sb FROM d)
     INSERT INTO DOI_COST_BOH (YYYYMM,SEL_CODE,SITE,구분,MODEL,도우코드,공정,expen_sel명,ACCT_NAME,ITEM_NAME,EXPEN_SEL,ADJ_YN,BOH_QTY,BOH)
     SELECT @YYYYMM,@SEL_CODE,@SITE, ISNULL(구분,N'양산'), 도우모델, 도우코드, N'*', expen_sel명, 분류, 항목, EXPEN_SEL, 'Y',
            CAST(boh_qty AS int), CAST(bb + CASE WHEN rn_t=1 THEN (경비기초 - sb) ELSE 0 END AS numeric(18,2))
     FROM d2
     WHERE ABS(bb + CASE WHEN rn_t=1 THEN (경비기초 - sb) ELSE 0 END) > 0.0000001;
  END

  SELECT @tot=SUM(CAST(BOH AS float)), @cnt=COUNT(*) FROM DOI_COST_BOH WHERE yyyymm=@YYYYMM AND site=@SITE AND sel_code=@SEL_CODE;
  SET @Message=@Message+CHAR(10)+'[FINISH] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+N'- 기초금액 완료 ('+CAST(@cnt AS varchar(20))+N'행, 기초합 '+CONVERT(varchar(30),CAST(@tot AS money),1)+N', '+CASE WHEN @hasPrev=1 THEN N'전월 doi_vn_cost EOH 이월' ELSE N'초기seed(재료율 '+CONVERT(varchar(20),CAST(ROUND(ISNULL(@재료율,0)*100,2) AS numeric(6,2)))+N'%)' END+N')';
  INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
    VALUES (@YYYYMM,@SEL_CODE,@SITE,getdate(),@Message,'system',N'제조원가집계','UP_VN_COST_BOH','SUCCESS');
  SELECT @Message as retMessage;
  END TRY
  BEGIN CATCH
    SET @Message=@Message+CHAR(10)+'[ERROR] '+CONVERT(varchar(19),GETDATE(),120)+CHAR(9)+ERROR_MESSAGE();
    INSERT INTO doi_execlog (yyyymm,sel_code,site,exec_date,rslt_message,exec_user,menu_id,proc_name,exec_rslt)
      VALUES (@YYYYMM,@SEL_CODE,@SITE,getdate(),@Message,'system',N'제조원가집계','UP_VN_COST_BOH','FAIL');
    SELECT @Message as retMessage;
  END CATCH
END
