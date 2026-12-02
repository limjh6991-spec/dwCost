select 배부방식, mat_class, 자재대분류, count(*) n, sum(배부금액) amt, sum(in_amt) in_amt, sum(BOH_AMT) boh from doi_mat_cost where yyyymm='202610' and site='HQ' group by 배부방식, mat_class, 자재대분류 order by 1,2,3
--;
select top 3 * from doi_mat_cost where yyyymm='202610' and site='HQ'
--;
select top 5 * from V_DOI_PROD_SUBUL where yyyymm='202610' and site='HQ'
--;
select site, count(*) from doi_mat_cost where yyyymm='202610' group by site
--;
select 구분, 도우코드, 도우모델, BOH_MONTH,IN_MONTH,OUT_MONTH,LOSS_MONTH,EOH_MONTH,기타입고_RMA_RW,타계정입고,타계정출고,OUTETC_MONTH from V_DOI_PROD_SUBUL where yyyymm='202610' and site='HQ' order by 도우모델
--;
select MODEL, xy from DOI_MODEL_MAST where yyyymm='202610' and site='HQ'
