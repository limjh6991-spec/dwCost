-- [fix261217c] VINA 계정명 충돌: 6222130(직접노무 경조사비)과 6271230(간접노무 경조사비)이 ERP에서 같은 이름 (DWCMSTEST, 2026-12-17 적용)
--   ERP/DOI_ACCT_VN.ACCT_KO 둘 다 '기타급여 – 경조사비' → API 변환 후 계정과목이 같아짐(9·11월)
--   리포트(제품별 집계표·총원가)가 계정과목 이름으로 계정코드를 찾기 때문에 두 코드에 모두 붙어 중복 집계됨
--     · 11월 제품별 집계표 당기총제조원가 +138.51, 총원가 요소 합 − 매출원가 +4,864.62(경조사비) −6.61(코드 없는 '재료비')
--   → 6222130 이름을 10월 결산(엑셀)과 같은 '직접 노무비 급여 기타-경조사비'로 (마스터 + 9·11월 부서별 비용)
--   이후 11월은 UP_VN_ACCT_EXPEN 부터 재실행해 이름을 결산 테이블에 반영(금액 불변)
UPDATE DOI_ACCT_VN SET ACCT_KO = N'6222130 - 직접 노무비 급여 기타-경조사비' WHERE ACCT='6222130';
SELECT @@ROWCOUNT AS acct_vn_renamed;
--;
UPDATE DOI_DEPT_COST SET 계정과목 = N'직접 노무비 급여 기타-경조사비'
 WHERE site='VN' AND RTRIM(계정코드)='6222130' AND 계정과목 <> N'직접 노무비 급여 기타-경조사비';
SELECT @@ROWCOUNT AS dept_cost_renamed;
