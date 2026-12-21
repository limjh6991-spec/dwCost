/**
 * VN 인터페이스 레지스트리 (18종).
 * 각 항목: 화면 key, 소스(ERP/MES), 엔드포인트 path(base-url 이후), 적재 프로시저, @selCode 사용여부.
 * 엔드포인트 URL/경로는 비밀정보가 아니므로 코드에 두되, 서버주소·인증정보는 application.yml(env)로 외부화한다.
 */
package com.dowinsys.cost.common.iface;

import java.util.Arrays;
import java.util.EnumMap;
import java.util.EnumSet;
import java.util.Map;
import java.util.Optional;

public enum IfEndpoint {

    // ===== 마스터(원가기준정보) - @selCode 미사용 =====
    ACCOUNT      (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/Wbs.Ylw.Account.BSSDAAccount/Query_Acc",                                    "UP_VN_IF_LOAD_ACCOUNT",       false, "UP_VN_IF_XFORM_ACCOUNT"),
    DEPT         (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/VEN.Ylw.XHR.BssDept/Query",                                                  "UP_VN_IF_LOAD_DEPT",          false, "UP_VN_IF_XFORM_DEPT"),
    ITEM         (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Sales.BSSDAItemInfo/Query",                                          "UP_VN_IF_LOAD_ITEM",          false, "UP_VN_IF_XFORM_ITEM"),  // 품목→면적기준정보 DOI_MODEL_MAST[VN] (장변×단변, DataBlock4 CMF)
    MATERIAL     (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Sales.BSSDAItemInfo/Query",                                          "UP_VN_IF_LOAD_MATERIAL",      false, "UP_VN_IF_XFORM_MATERIAL"),
    PROCESS      (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Production.BSSPDBaseProcess/Query",                                  "UP_VN_IF_LOAD_PROCESS",       false),

    // ===== 트랜잭션/조회 - @selCode 사용 =====
    ACCLANG      (IfSource.ERP, "//Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/Wbs.Ylw.AC.BSSACFSItemForName/Query",                                       "UP_VN_IF_LOAD_ACCLANG",       true),
    DEPT_COST    (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/Wbs.Ylw.Account.BSSACCCtrCostAmtExeList/Query_ACCCtrCostAmtExeList",         "UP_VN_IF_LOAD_DEPT_COST",     true, "UP_VN_IF_XFORM_DEPT_COST"),
    ITEM_INPUT   (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.ESM.BSSESMCProdFMatInputAmt/Query",                                 "UP_VN_IF_LOAD_ITEM_INPUT",    true, "UP_VN_IF_XFORM_ITEM_INPUT"),
    EXP_CLAIM    (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Export.BSSSLExpSalesClaimItemList_DOWOO/Query",                     "UP_VN_IF_LOAD_EXP_CLAIM",     true, "UP_VN_IF_XFORM_EXP_CLAIM"),
    ITEM_PROC_MAT(IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Production.BSSPDROUItemProcMatList/Query",                          "UP_VN_IF_LOAD_ITEM_PROC_MAT", true, "UP_VN_IF_XFORM_ITEM_PROC_MAT"),  // 소요자재→DOI_BOM_MAST[VN] (HQ MATERIAL_HQ 미러)
    ETC_INOUT    (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.ESM.BSSESMCEtcOutAmt/Query",                                        "UP_VN_IF_LOAD_ETC_INOUT",     true, "UP_VN_IF_XFORM_ETC_INOUT"),
    STOCK_DETAIL (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.ESM.BSSESMZStockMonthlyAmt/Query",                                  "UP_VN_IF_LOAD_STOCK_DETAIL",  true, "UP_VN_IF_XFORM_STOCK_DETAIL"),
    WH_STOCK_SUM (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Logistics.BSSLGWHStock/WHStockSumQuery",                            "UP_VN_IF_LOAD_WH_STOCK_SUM",  true),
    BIZ_STOCK_SUM(IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Logistics.BSSLGWHStock/BizStockSumTotalQuery(Dynamic)",             "UP_VN_IF_LOAD_BIZ_STOCK_SUM", true),
    EXP_SALES    (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Sales.BSSSLSalesInfo/ExpSalesItemQuery",                            "UP_VN_IF_LOAD_EXP_SALES",     true, "UP_VN_IF_XFORM_EXP_SALES"),
    EXP_PERMIT   (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Export.BSSSLExpPermitList/ItemQuery",                               "UP_VN_IF_LOAD_EXP_PERMIT",    true),

    // ===== MES(미라콤) - @selCode 사용, data.rows =====
    WIP_SUBUL    (IfSource.MES, "/api/v1/wip_inv", "UP_VN_IF_LOAD_WIP_SUBUL", true, "UP_VN_IF_XFORM_WIP_SUBUL"),
    FG_SUBUL     (IfSource.MES, "/api/v1/fg_inv",  "UP_VN_IF_LOAD_FG_SUBUL",  true, "UP_VN_IF_XFORM_FG_SUBUL"),

    // ===== HQ(본사) - InterFace 정의서 ver1.0 HQ. site()='HQ'(_HQ 접미), ERP=hq-base-url =====
    //   계정코드=ACCOUNT(VN동일 500768), 부서별계정별비용=DEPT_COST(501057, 메서드명 List)
    ACCOUNT_HQ      (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/Wbs.Ylw.Account.BSSDAAccount/Query_Acc",                                     "UP_HQ_IF_LOAD_ACCOUNT",       false, "UP_HQ_IF_XFORM_ACCOUNT"),
    DEPT_COST_HQ    (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/Wbs.Ylw.Account.BSSACCCtrCostAmtExeList/Query_ACCCtrCostAmtExeList",          "UP_HQ_IF_LOAD_DEPT_COST",     true,  "UP_HQ_IF_XFORM_DEPT_COST"),
    STOCK_DETAIL_HQ (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.ESM.BSSESMZStockMonthlyAmt/Query",                                   "UP_HQ_IF_LOAD_STOCK_DETAIL",  true,  "UP_HQ_IF_XFORM_STOCK_DETAIL"),  // 자재투입(재고금액상세)
    WH_STOCK_SUM_HQ (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Logistics.BSSLGWHStock/WHStockSumQuery",                             "UP_HQ_IF_LOAD_WH_STOCK_SUM",  true,  "UP_HQ_IF_XFORM_WH_STOCK_SUM"),         // 제품정보(창고별수불집계)→DOI_STOCK[HQ]
    DEPT_HQ         (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.ESM.BSSDACCtr/Query",                                                "UP_HQ_IF_LOAD_DEPT",          false, "UP_HQ_IF_XFORM_DEPT"),                 // 부서코드(코스트센터)→doi_dept 업서트
    MATERIAL_HQ     (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Production.BSSPDROUItemProcMatList/Query",                           "UP_HQ_IF_LOAD_MATERIAL",      false, "UP_HQ_IF_XFORM_MATERIAL"),             // 자재코드(소요자재)→DOI_BOM_MAST[HQ]
    SALES_HQ        (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Sales.BSSSLInvoiceInfo/ItemQuery",                                   "UP_HQ_IF_LOAD_SALES",         true,  "UP_HQ_IF_XFORM_SALES"),                // 매출정보-거래명세서(국내)→DOI_SALE_RESC[HQ]
    EXP_INVOICE_HQ  (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.Sales.BSSSLInvoiceInfo/ExpInvoiceItemQuery",                         "UP_HQ_IF_LOAD_EXP_INVOICE",   true,  "UP_HQ_IF_XFORM_EXP_INVOICE"),           // 매출정보-수출Invoice→DOI_INVOICE_RESC[HQ]

    // ===== HQ(본사) 추가 2종 (2026-09-18) — 기타입출고금액(ERP)·면적기준(MES). 화면 API 버튼은 SUPERADMIN 전용 노출 =====
    ETC_INOUT_HQ    (IfSource.ERP, "/Angkor.Ylw.Common.HttpExecute/RestOutsideService.svc/OpenApi/WBS.Ylw.ESM.BSSESMCEtcOutAmt/Query",                                          "UP_HQ_IF_LOAD_ETC_INOUT",     true,  "UP_HQ_IF_XFORM_ETC_INOUT"),            // 기타입출고금액조회(통합)→DOI_ETC_INOUT[HQ] (C0007017). VN ETC_INOUT 미러
    PRODUCT_SPEC_HQ (IfSource.MES, "/api/mes/product-spec",                                                                                                                     "UP_HQ_IF_LOAD_PRODUCT_SPEC",  false, "UP_HQ_IF_XFORM_PRODUCT_SPEC");         // 면적기준(모델별 기본정보, MES GET ?models=)→DOI_MODEL_MAST[HQ] 면적(X/Y/XY). 마감무관(마스터)

    private final IfSource source;
    private final String path;
    private final String loadProc;
    private final boolean useSelCode;
    private final String xformProc;   // 적재 후 운영반영 변환 프로시저 (없으면 null)

    IfEndpoint(IfSource source, String path, String loadProc, boolean useSelCode) {
        this(source, path, loadProc, useSelCode, null);
    }

    IfEndpoint(IfSource source, String path, String loadProc, boolean useSelCode, String xformProc) {
        this.source = source;
        this.path = path;
        this.loadProc = loadProc;
        this.useSelCode = useSelCode;
        this.xformProc = xformProc;
    }

    public IfSource source()    { return source; }
    public String  path()       { return path; }
    public String  loadProc()   { return loadProc; }
    public boolean useSelCode() { return useSelCode; }
    public String  xformProc()  { return xformProc; }
    /** 사업장 구분: 엔드포인트명이 _HQ 로 끝나면 본사(HQ), 아니면 비나(VN).
     *  (적재/변환 @site 인자·ERP base-url 선택에 사용 — VN 하드코딩 제거) */
    public String  site()       { return name().endsWith("_HQ") ? "HQ" : "VN"; }

    // ================================================================
    // 영림원 ERP OpenAPI 요청 seq 매핑 (InterFace 정의서 ver1.8 기준).
    //   배열 = {serviceSeq, pgmSeq, methodSeq, userSeq, languageSeq}
    //   - languageSeq=6 : 베트남어(VN). ※HQ 1, VN 6 .
    //   - userSeq : "권한 적용 사용자". 정의서 요청 JSON 샘플의 실동작값 사용.
    //       조회형(부서코드/부서별계정별비용/품목/투입/소요자재/기타입출고/재고상세/창고별수불/수출신고필증)=3,
    //       마스터일괄(계정/언어별계정/자재)·사업단위별수불=1.
    //       ※표 Discription은 전부 1로 찍혀 있으나 신뢰불가(languageSeq도 표=1이나 실제=6) → JSON샘플 우선.
    //       PROCESS/EXP_CLAIM/EXP_SALES 는 정의서 JSON샘플 부재 → 표값(userSeq=1) 유지, 테스트 시 확정.
    // ================================================================
    private static final Map<IfEndpoint, int[]> ERP_SEQ = new EnumMap<>(IfEndpoint.class);
    static {
        ERP_SEQ.put(ACCOUNT,       new int[]{500768,    500167,     1, 1, 6}); // 계정코드
        ERP_SEQ.put(ACCLANG,       new int[]{502221,    503002,     1, 1, 1}); // 언어별계정항목
        ERP_SEQ.put(DEPT,          new int[]{2720265,   2720412,    1, 3, 6}); // 부서코드
        ERP_SEQ.put(ITEM,          new int[]{501631,    500260,     1, 3, 6}); // 품목
        ERP_SEQ.put(MATERIAL,      new int[]{501631,    500261,     1, 1, 6}); // 자재코드
        ERP_SEQ.put(PROCESS,       new int[]{500172,    500173,     1, 1, 6}); // 공정(JSON샘플 없음)
        ERP_SEQ.put(DEPT_COST,     new int[]{501057,    500532,     1, 1, 6}); // 부서별계정별비용 (userSeq=1: Account 메서드 인가 계정)
        ERP_SEQ.put(ITEM_INPUT,    new int[]{501351,    500770,     1, 3, 6}); // 품목별투입조회
        ERP_SEQ.put(EXP_CLAIM,     new int[]{118021152, 118021828,  1, 1, 6}); // 수출Claim(JSON샘플 없음)
        ERP_SEQ.put(ITEM_PROC_MAT, new int[]{501138,    500315,     1, 3, 6}); // 제품별공정별소요자재
        ERP_SEQ.put(ETC_INOUT,     new int[]{520148,    520234,     1, 3, 6}); // 기타입출고금액조회
        ERP_SEQ.put(STOCK_DETAIL,  new int[]{501175,    500675,     1, 3, 6}); // 재고금액상세조회
        ERP_SEQ.put(WH_STOCK_SUM,  new int[]{501534,    501187,     2, 3, 6}); // 창고별수불집계조회
        ERP_SEQ.put(BIZ_STOCK_SUM, new int[]{501534,    521995,    17, 1, 1}); // 사업단위별수불집계
        ERP_SEQ.put(EXP_SALES,     new int[]{501278,    501047,     3, 1, 6}); // 매출정보-수출매출품목조회(JSON샘플 없음)
        ERP_SEQ.put(EXP_PERMIT,    new int[]{501306,    501043,     2, 3, 6}); // 매출정보-수출신고필증조회
        // ===== HQ(본사) — languageSeq=1(한국어), companySeq=1(동일), userSeq는 정의서 Root Param =====
        ERP_SEQ.put(ACCOUNT_HQ,      new int[]{500768,    500167,     1, 1, 1}); // 계정코드(VN과 동일 메서드/seq, 언어만 1)
        ERP_SEQ.put(DEPT_COST_HQ,    new int[]{501057,    500532,     1, 1, 1}); // 부서별계정별비용
        ERP_SEQ.put(STOCK_DETAIL_HQ, new int[]{501175,    500675,     1, 1, 1}); // 자재투입(재고금액상세)
        ERP_SEQ.put(WH_STOCK_SUM_HQ, new int[]{501534,    501187,     2, 1, 1}); // 제품정보(창고별수불집계, method2)
        ERP_SEQ.put(DEPT_HQ,         new int[]{500746,    500517,     1, 1, 1}); // 부서코드(코스트센터)
        ERP_SEQ.put(MATERIAL_HQ,     new int[]{501138,    500315,     1, 1, 1}); // 자재코드(소요자재)
        ERP_SEQ.put(SALES_HQ,        new int[]{501278,    501047,     3, 1, 1}); // 거래명세서(method3)
        ERP_SEQ.put(EXP_INVOICE_HQ,  new int[]{501229,    501032,     4, 1, 1}); // 수출Invoice(method4)
        ERP_SEQ.put(ETC_INOUT_HQ,    new int[]{520148,    520234,     1, 1, 1}); // 기타입출고금액조회(통합) HQ (VN ETC_INOUT 520148/520234, lang=1). userSeq는 실호출 대사시 확정
        // PRODUCT_SPEC_HQ 는 MES → ERP_SEQ 미등록(정상). hasErpSeq()=false, serviceSeq() 등 null.
    }
    public Integer serviceSeq()  { int[] s = ERP_SEQ.get(this); return s == null ? null : s[0]; }
    public Integer pgmSeq()      { int[] s = ERP_SEQ.get(this); return s == null ? null : s[1]; }
    public Integer methodSeq()   { int[] s = ERP_SEQ.get(this); return s == null ? null : s[2]; }
    public Integer userSeq()     { int[] s = ERP_SEQ.get(this); return s == null ? null : s[3]; }
    public Integer languageSeq() { int[] s = ERP_SEQ.get(this); return s == null ? null : s[4]; }

    public boolean hasErpSeq()   { return ERP_SEQ.containsKey(this); }

    // ================================================================
    // 엔드포인트 특성 플래그 (생성자·기존 상수 무변경 — ERP_SEQ와 동일하게 별도 EnumMap 관리).
    //   MES_QUERY          : MES 호출을 POST-body 대신 GET + query string(?k=v)으로 (예: 면적기준 ?models=).
    //   SKIP_CLOSING_GUARD : 마감월 가드 우회 (마스터/마감무관 성격 — 면적기준정보는 월무관 마스터).
    //   미등록 엔드포인트는 전부 false → 기존 25종 무영향.
    // ================================================================
    public enum Trait { MES_QUERY, SKIP_CLOSING_GUARD }

    private static final Map<IfEndpoint, EnumSet<Trait>> FLAGS = new EnumMap<>(IfEndpoint.class);
    static {
        FLAGS.put(PRODUCT_SPEC_HQ, EnumSet.of(Trait.MES_QUERY, Trait.SKIP_CLOSING_GUARD));
    }
    /** MES GET+query string 호출 여부 (기본 false = 기존 POST body) */
    public boolean mesQuery()         { EnumSet<Trait> f = FLAGS.get(this); return f != null && f.contains(Trait.MES_QUERY); }
    /** 마감월 가드 우회 여부 (기본 false = 가드 적용) */
    public boolean skipClosingGuard() { EnumSet<Trait> f = FLAGS.get(this); return f != null && f.contains(Trait.SKIP_CLOSING_GUARD); }

    // ================================================================
    // 복수 품목구분(DataBlock1.WorkingTag) 2-pass 호출 설정.
    //   ERP 자재조회(BSSDAItemInfo)는 DataBlock1 의 WorkingTag 로 품목구분을 거른다(가설, 2026-12 검증중):
    //     I = 완제품·서비스(≈801) / M = 주자재·부자재(≈6,945). 두 조건을 각각 호출해야 전체가 나옴.
    //   ※주의: root workingTag(조회모드)는 품목구분이 아니다 — root 를 "M"으로 주면 조회가 깨져 8건만 반환됨을
    //     실호출로 확인(2026-12-21). 그래서 레버를 DataBlock1.WorkingTag 로 옮김(서비스 erpMultiTag).
    //   기존(단일 "I")에선 원·부자재가 통째로 빠져 결산 자재분류(DOI_VN_MATERIAL)에서 누락 → 2026-12 발견.
    //   값 = {[0]=응답 행 블록명, [1..]=DataBlock1.WorkingTag 로 넣을 품목구분 목록}. 적재 프로시저
    //   (전량 DELETE 후 INSERT)는 1회만 실행돼야 하므로, 서비스가 각 pass 응답의 행 블록을 합쳐 한 번만 적재한다.
    //   ※VN MATERIAL 만 해당. HQ MATERIAL_HQ 는 소요자재(BOM, ITEM_PROC_MAT)라 무관.
    // ================================================================
    private static final Map<IfEndpoint, String[]> MULTI_TAG = new EnumMap<>(IfEndpoint.class);
    static {
        MULTI_TAG.put(MATERIAL, new String[]{"DataBlock3", "I", "M"});   // 자재조회: 품목구분 I·M 으로 DataBlock3 행을 합쳐 적재
    }
    /** 복수 품목구분 2-pass 설정 ([0]=행 블록, [1..]=DataBlock1.WorkingTag 목록). null이면 기존 단일(I 1회) 호출. */
    public String[] multiTag() { return MULTI_TAG.get(this); }

    /** 화면에서 넘어온 key(대소문자 무시)로 조회 */
    public static Optional<IfEndpoint> of(String key) {
        if (key == null) return Optional.empty();
        String k = key.trim().toUpperCase();
        return Arrays.stream(values()).filter(e -> e.name().equals(k)).findFirst();
    }
}
