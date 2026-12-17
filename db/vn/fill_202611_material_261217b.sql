-- [fix261217b] VINA 2026-11 자재 마스터(DOI_VN_MATERIAL) 보완 (DWCMSTEST, 2026-12-17 적용)
--   원인: 12/08 API 적재분 788행에 Merchandise/Product/Services만 있고 Raw·Sub Material·Tools 가 없음
--         → 투입배부(UP_VN_EXPN_INPUT)가 원재료/부재료를 구분하지 못해 11월 재료비 1,744,306.16 이 배부되지 않음
--   방법: 11월 재고상세(DOI_VN_STOCK_DETAIL)에 있고 11월 마스터에 없는 자재를 채움
--     · 10월 마스터에 있는 자재: 10월 행 전체를 복사(분류 4개 열은 11월 재고상세 값으로)
--     · 10월 마스터에 없는 새 자재: 재고상세의 품명·규격·단위·분류로 생성
--     (10월 검증: 재고상세 품목자산분류·대/중/소분류 = 자재 마스터 1898/1898 일치)
--   edit_user = 'FILL_261217B' → 나중에 API 재호출분으로 바꿀 때 이 값으로 지우면 됨
--   구분자 '--;' (도구 실행용)
SELECT * INTO #m FROM DOI_VN_MATERIAL WHERE 1=0;
INSERT INTO #m SELECT m.* FROM DOI_VN_MATERIAL m
 WHERE m.yyyymm='202610'
   AND m.자재번호 IN (SELECT 품번 FROM DOI_VN_STOCK_DETAIL WHERE yyyymm='202611')
   AND m.자재번호 NOT IN (SELECT 자재번호 FROM DOI_VN_MATERIAL WHERE yyyymm='202611' AND 자재번호 IS NOT NULL);
WITH d AS (SELECT ROW_NUMBER() OVER (PARTITION BY 자재번호 ORDER BY (SELECT 0)) rn FROM #m) DELETE FROM d WHERE rn > 1;
UPDATE m SET m.yyyymm='202611', m.edit_user=N'FILL_261217B', m.edit_date=GETDATE(),
       m.품목자산분류=s.품목자산분류, m.자재대분류=s.대분류, m.자재중분류=s.중분류, m.자재소분류=s.소분류
  FROM #m m JOIN DOI_VN_STOCK_DETAIL s ON s.yyyymm='202611' AND s.품번=m.자재번호;
INSERT INTO DOI_VN_MATERIAL SELECT * FROM #m;
DECLARE @copied int = @@ROWCOUNT;
INSERT INTO DOI_VN_MATERIAL (자재명, 자재번호, 규격, 품목자산분류, 기준단위, 자재대분류, 자재중분류, 자재소분류, yyyymm, edit_user, edit_date)
SELECT s.품명, s.품번, s.규격, s.품목자산분류, s.단위, s.대분류, s.중분류, s.소분류, '202611', N'FILL_261217B', GETDATE()
  FROM DOI_VN_STOCK_DETAIL s
 WHERE s.yyyymm='202611'
   AND s.품번 NOT IN (SELECT 자재번호 FROM DOI_VN_MATERIAL WHERE yyyymm='202611' AND 자재번호 IS NOT NULL);
SELECT 'FILL' tag, @copied copied_from_oct, @@ROWCOUNT new_from_stock_detail;
DROP TABLE #m;
--;
SELECT 'MAT_MASTER_202611' tag, 품목자산분류, edit_user, COUNT(*) n FROM DOI_VN_MATERIAL WHERE yyyymm='202611' GROUP BY 품목자산분류, edit_user ORDER BY 2,3
