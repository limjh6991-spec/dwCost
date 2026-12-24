-- [조회 전용, 2026-12-23 실행: 화면용 4개가 구버전임을 확인] VINA 결산 화면이 부르는 프로시저와 실제 결산에 쓴 _NEW 체인이 같은 결과 테이블을 쓰는지 확인 (DWCMSTEST)
--   배경: 화면 매퍼(C0003000.xml)는 UP_VN_WIP_EVAL / STOCK_BOH / STOCK_COST / SALE_COST를 부르고 RSRW 단계가 없음.
--         저장소 사본(2026-07~08) 기준 이 프로시저들은 DOI_COST / DOI_STCO에 쓰고, 현재 결산 결과는 doi_vn_cost / doi_vn_stco에 있음.
--   구분자 '--;' (도구 실행용)
SELECT o.name, o.modify_date,
       CASE WHEN m.definition LIKE '%[_]NEW%' THEN 'Y' ELSE '' END AS calls_new,
       CASE WHEN m.definition LIKE '%RSRW%' THEN 'Y' ELSE '' END AS has_rsrw,
       CASE WHEN m.definition LIKE '%doi[_]vn[_]cost%' THEN 'Y' ELSE '' END AS vn_cost,
       CASE WHEN m.definition LIKE '%doi[_]vn[_]stco%' THEN 'Y' ELSE '' END AS vn_stco
  FROM sys.objects o JOIN sys.sql_modules m ON m.object_id=o.object_id
 WHERE o.type='P' AND o.name LIKE 'UP[_]VN[_]%' AND o.name NOT LIKE 'UP[_]VN[_]IF%'
 ORDER BY o.name
--;
SELECT * FROM DOI_CM_SYS_RESOURCE WHERE PROD_CATEGORY='VN' AND UPPER_SYS_RESOURCE_ID IN ('C0003001','C0003002') ORDER BY UPPER_SYS_RESOURCE_ID, SEQ
--;
SELECT TOP 80 yyyymm, exec_date, proc_name, exec_user, exec_rslt FROM doi_execlog WHERE site='VN' AND yyyymm IN ('202611','202612') ORDER BY exec_date DESC
--;
SELECT * FROM DOI_EXCHANGE_RATE WHERE yyyymm >= '202601' ORDER BY yyyymm, 통화
