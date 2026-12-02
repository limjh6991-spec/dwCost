WITH m AS (
 SELECT 도우코드,
  MAX(OUTPUT_A_QTY) o,
  MAX(EOH_LINE_WIP_전_QTY+EOH_LINE_FGS_전_QTY+EOH_B_WIP_전_QTY+EOH_B_FGS_전_QTY) e1,
  MAX(EOH_LINE_WIP_후_QTY+EOH_LINE_FGS_후_QTY+EOH_B_WIP_후_QTY+EOH_B_FGS_후_QTY) e2,
  MAX(ETCOUT_CODE_전_QTY+ETCOUT_SEMI_PAID_전_QTY+ETCOUT_SEMI_FREE_전_QTY+ETCOUT_ETC_전_QTY+LOSS_전_QTY) x1,
  MAX(ETCOUT_CODE_후_QTY+ETCOUT_SEMI_PAID_후_QTY+ETCOUT_SEMI_FREE_후_QTY+ETCOUT_ETC_후_QTY+LOSS_후_QTY) x2
 FROM doi_vn_cost WHERE yyyymm='202610' AND site='VN' GROUP BY 도우코드),
w AS (SELECT *, o+e1*0.5+e2*0.9 old_w, o+(e1+x1)*0.5+(e2+x2)*0.9 new_w FROM m)
SELECT TOP 15 도우코드, o, e1, e2, x1, x2, old_w, new_w,
 CAST(100.0*old_w/SUM(old_w) OVER() AS decimal(6,2)) old_pct,
 CAST(100.0*new_w/SUM(new_w) OVER() AS decimal(6,2)) new_pct
FROM w ORDER BY ABS(new_w/SUM(new_w) OVER()-old_w/SUM(old_w) OVER()) DESC
--;
SELECT SUM(OUTPUT_A_QTY) FROM (SELECT 도우코드, MAX(OUTPUT_A_QTY) OUTPUT_A_QTY FROM doi_vn_cost WHERE yyyymm='202610' AND site='VN' GROUP BY 도우코드) t
