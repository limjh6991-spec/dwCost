-- [fix261222a] VINA 11월 부서비용 6417100(물류비) 107.67 부서 미입력 보완 (DWCMSTEST, 폐기 — 12/24 12:33 ERP 재적재로 부서가 Xuất-Nhập khẩu로 채워져 불필요, 실행 금지)
--   근거: 장시문 12/21 수정본(2. DWV_수익_비용조회_20261221.xlsx) — 12/19본에서 이 한 건만 부서 공란 → 'Bán hàng'
--   증상: 부서별 판관비 집계표 합계 559,537.41 = 제품별 손익계산서 판관비 559,645.08 − 107.67 (부서 공란 행이 집계에서 빠짐)
--   영향: 부서별 화면만. 원가·판관비 배부·손익 금액은 그대로(계정 합계 불변 → 재결산 필요 없음)
--   구분자 '--;' (도구 실행용)
UPDATE DOI_DEPT_COST SET 차변금액 = 차변금액 + 107.67
 WHERE site='VN' AND sel_code='ACTUAL' AND yyyymm='202611' AND RTRIM(계정코드)='6417100' AND LTRIM(RTRIM(코스트센터))=N'Bán hàng'
   AND 차변금액=2012.03
   AND EXISTS (SELECT 1 FROM DOI_DEPT_COST b WHERE b.site='VN' AND b.sel_code='ACTUAL' AND b.yyyymm='202611' AND RTRIM(b.계정코드)='6417100' AND LTRIM(RTRIM(ISNULL(b.코스트센터,'')))='' AND b.차변금액=107.67 AND ISNULL(b.대변금액,0)=0)
--;
DELETE b FROM DOI_DEPT_COST b
 WHERE b.site='VN' AND b.sel_code='ACTUAL' AND b.yyyymm='202611' AND RTRIM(b.계정코드)='6417100' AND LTRIM(RTRIM(ISNULL(b.코스트센터,'')))='' AND b.차변금액=107.67 AND ISNULL(b.대변금액,0)=0
   AND EXISTS (SELECT 1 FROM DOI_DEPT_COST a WHERE a.site='VN' AND a.sel_code='ACTUAL' AND a.yyyymm='202611' AND RTRIM(a.계정코드)='6417100' AND LTRIM(RTRIM(a.코스트센터))=N'Bán hàng' AND a.차변금액=2119.70)
--;
SELECT 코스트센터, 차변금액, 대변금액 FROM DOI_DEPT_COST WHERE site='VN' AND sel_code='ACTUAL' AND yyyymm='202611' AND RTRIM(계정코드)='6417100'
--;
SELECT 비용구분, SUM(차변금액) dr, SUM(대변금액) cr FROM DOI_DEPT_COST WHERE site='VN' AND sel_code='ACTUAL' AND yyyymm='202611' AND ISNULL(제외여부,'')<>N'제외' AND 비용구분 IN (N'제조',N'판관') GROUP BY 비용구분
--;
EXEC VN_SalesAdminByDept @YYYYMM='202611', @SITE='VN'
