/**
 * 인터페이스 수신 오케스트레이션: 소스 클라이언트 호출 → 응답 JSON → 적재 프로시저.
 */
package com.dowinsys.cost.common.iface.service.impl;

import com.dowinsys.cost.common.iface.IfEndpoint;
import com.dowinsys.cost.common.iface.IfFetchException;
import com.dowinsys.cost.common.iface.IfSource;
import com.dowinsys.cost.common.iface.client.ErpApiClient;
import com.dowinsys.cost.common.iface.client.MesApiClient;
import com.dowinsys.cost.common.iface.config.IfProperties;
import com.dowinsys.cost.common.iface.mapper.IfLoadMapper;
import com.dowinsys.cost.common.iface.service.IfService;
import com.dowinsys.cost.common.iface.vo.IfFetchRequest;
import com.dowinsys.cost.common.iface.vo.IfFetchResult;
import com.dowinsys.cost.common.closingmonth.service.CommonService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

@Service("com.dowinsys.cost.common.iface.service.IfService")
public class IfServiceImpl implements IfService {

    private static final Logger log = LoggerFactory.getLogger(IfServiceImpl.class);

    private final ErpApiClient erp;
    private final MesApiClient mes;
    private final IfLoadMapper loadMapper;
    private final IfProperties props;
    private final CommonService closingSvc;    // 마감월 가드
    private final ObjectMapper om = new ObjectMapper();

    public IfServiceImpl(ErpApiClient erp, MesApiClient mes, IfLoadMapper loadMapper, IfProperties props,
                         CommonService closingSvc) {
        this.erp = erp;
        this.mes = mes;
        this.loadMapper = loadMapper;
        this.props = props;
        this.closingSvc = closingSvc;
    }

    @Override
    @Transactional
    public IfFetchResult fetch(IfFetchRequest req) {
        IfEndpoint ep = IfEndpoint.of(req.getKey())
                .orElseThrow(() -> new IllegalArgumentException("알 수 없는 인터페이스 key: " + req.getKey()));

        String requestId = "IF-" + ep.name() + "-" + UUID.randomUUID().toString().substring(0, 8);

        // 화면은 selCode='ACTUAL' + yyyymm 을 분리해 보낸다.
        // VN 인터페이스 적재/운영 반영은 결산코드 'ACTUAL' 고정. (구버전 핸들러 폴백: selCode 자리에 년월)
        String yyyymm  = req.getYyyymm() != null ? req.getYyyymm() : req.getSelCode();
        String selCode = "ACTUAL";           // 적재(스테이징)·운영 공통 결산코드 고정

        // ★마감월 가드: 마감된 (yyyymm, site)는 적재/변환이 운영테이블(doi_*)을 덮어써 결산 데이터를
        //   훼손할 수 있으므로 소스 호출 전에 차단. (결산 프로시저와 달리 적재 인터페이스엔 가드가 없었음)
        //   site = ep.site()(HQ/VN). yyyymm 없으면(마스터 등 예외) 검사 불가 → 통과.
        //   ep.skipClosingGuard()=true(마감무관 마스터, 예: 면적기준 PRODUCT_SPEC_HQ)면 yyyymm이 실려도 우회.
        String ymNorm = (yyyymm == null) ? null : yyyymm.replace("-", "");
        if (!ep.skipClosingGuard() && ymNorm != null && !ymNorm.isBlank() && closingSvc.isClosedMonth(ymNorm, ep.site())) {
            throw new IfFetchException(
                    "마감된 월입니다 (" + ymNorm + " / " + ep.site() + ").", null);
        }

        // 진단용: 실제 전송할 요청(인증정보 마스킹). 서버 로그 미가용 대비 → 실패해도 F12 res.debug 로 확인.
        String maskedReq = (ep.source() == IfSource.ERP) ? safeMaskedReq(ep, req.getParams()) : null;

        // 1) 소스 호출
        String json;
        try {
            if (ep.source() == IfSource.ERP && ep.multiTag() != null) {
                // 자재조회: Root workingTag I(완제품·서비스)·M(주·부자재) 2-pass → 행 블록 병합 후 1회 적재
                json = erpMultiTag(ep, req.getParams(), ep.multiTag());
            } else {
                json = (ep.source() == IfSource.MES)
                        ? mes.call(ep, req.getParams())
                        : erp.call(ep, req.getParams());
            }
        } catch (RuntimeException ex) {
            // 호출 자체 실패(네트워크/cert 미설정 등)도 요청 내용과 함께 화면에 노출
            throw new IfFetchException(ex.getMessage(), debugPayload(maskedReq, null));
        }

        if (json == null || json.isBlank()) {
            throw new IfFetchException("응답 본문이 비어 있음", debugPayload(maskedReq, json));
        }

        // 응답 본문에 오류(ERP ErrorMessage / MES success=false)가 있으면 실패로 처리
        // → "성공 0건"으로 숨기지 않고 실제 메시지 + 요청/응답을 화면(토스트·F12)에 노출
        try {
            assertNoResponseError(ep, json);
        } catch (RuntimeException ex) {
            throw new IfFetchException(ex.getMessage(), debugPayload(maskedReq, json));
        }

        // 2) 적재 프로시저 (SEL_CODE = 'ACTUAL')
        int loaded = ep.useSelCode()
                ? loadMapper.loadWithSel(ep.loadProc(), json, selCode, requestId)
                : loadMapper.loadMaster(ep.loadProc(), json, requestId);

        log.info("[IF] {} 적재 {}건 (yyyymm={}, selCode={}, requestId={})", ep.name(), loaded, yyyymm, selCode, requestId);

        // ★0건 가드: 변환 프로시저 대부분이 해당 월 운영 자료를 DELETE 후 스테이징을 INSERT 하므로,
        //   0건 수신 상태로 변환하면 그 달 자료가 비워진다(2026-11 VN 6~8월 수출매출 삭제 사례).
        //   → 0건이면 변환하지 않고 실패로 돌려 트랜잭션 전체(스테이징 적재 포함)를 롤백, 기존 자료 유지.
        if (ep.xformProc() != null && loaded <= 0) {
            throw new IfFetchException(
                    "수신 0건 — 기존 자료를 유지하고 반영하지 않았습니다 (" + (ymNorm == null ? "" : ymNorm + " / ") + ep.site() + ")."
                            + " 원천(ERP/MES)에 해당 월 자료가 있는지 확인하세요.",
                    debugPayload(maskedReq, json));
        }

        // 3) 운영 반영: 변환 프로시저가 지정된 인터페이스는 적재 직후 자동 실행 (적재→운영 한 흐름, 수동 EXEC 불필요)
        //    ※마스터(useSelCode=false)도 xform 지정 시 실행 — @selCode='ACTUAL' 고정 전달 (예: ACCOUNT/DEPT 업서트)
        if (ep.xformProc() != null) {
            int applied = loadMapper.runXform(ep.xformProc(), yyyymm, selCode, ep.site());  // 사업장(VN/HQ) 파라미터화
            log.info("[IF] {} 변환({}) → 운영({}) {}건", ep.name(), ep.xformProc(), ep.site(), applied);
        }

        IfFetchResult result = IfFetchResult.ok(ep.name(), requestId, loaded);
        // 진단용: 마스킹 요청 + ERP/MES 실응답을 결과에 실어 화면 콘솔(F12)에서 확인 가능
        result.setDebug(debugPayload(maskedReq, json));
        return result;
    }

    /**
     * 복수 품목구분(root workingTag) 2-pass 호출 후 각 응답의 행 블록을 하나로 합쳐 반환.
     * ★레버 = 전문 Root 의 workingTag (자재조회 정의서 v1.0 기준): I=완제품·서비스(≈801) / M=주·부자재(≈6,945).
     *   완제품·서비스(I)만으론 원·부자재(M)가 빠지므로 I·M 을 각각 호출해 행 블록(DataBlock3)을 이어붙인다
     *   → 적재 프로시저(전량 DELETE 후 INSERT)는 1회만 실행.
     * ★또한 정의서 샘플대로 DataBlock1 전체 필드(SMStatus='2001002'(사용중) 등)를 실어 보낸다 —
     *   필드가 빠진 요청에선 M(자재) 조회가 거의 빈 응답이 됐었음(2026-12 교정). DataBlock1.WorkingTag 는 "A" 고정(행작업 태그, 품목구분 아님).
     * 각 pass 는 ERP 오류를 workingTag 와 함께 즉시 드러내고, 병합 결과는 기존 적재/0건 가드/변환 흐름을 그대로 탄다.
     * @param multi [0]=응답 행 블록명, [1..]=Root workingTag 로 넣을 품목구분 목록
     */
    private String erpMultiTag(IfEndpoint ep, Map<String, Object> params, String[] multi) {
        String dataBlock = multi[0];
        ObjectNode base = null;
        ArrayNode merged = om.createArrayNode();
        for (int i = 1; i < multi.length; i++) {
            String tag = multi[i];   // Root workingTag: I=완제품·서비스, M=주·부자재
            // 정의서 DataBlock1 전체 기본값 + 화면 조회조건(params 가 있으면 덮어씀). 원본 params 는 불변.
            Map<String, Object> passParams = materialDataBlock();
            if (params != null) passParams.putAll(params);
            String body = erp.call(ep, passParams, tag);   // tag = Root workingTag
            if (body == null || body.isBlank()) {
                throw new IllegalStateException("자재조회(workingTag=" + tag + ") 응답 본문이 비어 있음");
            }
            assertNoResponseError(ep, body);   // 각 pass 의 ERP 오류(권한 등)를 workingTag 와 함께 즉시 노출
            JsonNode root;
            try {
                root = om.readTree(body);
            } catch (Exception e) {
                throw new IllegalStateException("자재조회(workingTag=" + tag + ") 응답 JSON 파싱 실패: " + e.getMessage());
            }
            JsonNode block = root.path(dataBlock);
            int rows = block.isArray() ? block.size() : 0;
            log.info("[IF] {} workingTag={} 수신 {}행", ep.name(), tag, rows);   // 진단: pass 별 행수(원·부자재 유입 확인)
            if (block.isArray()) {
                merged.addAll((ArrayNode) block);
            }
            if (base == null && root.isObject()) {
                base = ((ObjectNode) root).deepCopy();   // 첫 응답을 틀로(DataBlock1/2 등 보존 — 디버그용)
            }
        }
        if (base == null) base = om.createObjectNode();
        base.set(dataBlock, merged);   // 행 블록을 I·M 합친 배열로 교체 → 적재 프로시저가 전량 INSERT
        try {
            return om.writeValueAsString(base);
        } catch (Exception e) {
            throw new IllegalStateException("자재조회 2-pass 응답 병합 직렬화 실패: " + e.getMessage());
        }
    }

    /**
     * 자재조회(BSSDAItemInfo) DataBlock1 기본 조회조건 — 정의서 v1.0 JSON 샘플과 동일.
     * buildEnvelope 가 채우는 공통 필드(WorkingTag="A"·IDX_NO·DataSeq·Selected·TABLE_NAME·UserName) 외에
     * 정의서가 요구하는 나머지 필드(특히 SMStatus=사용중)를 포함해야 M(자재) 조회가 전체를 돌려준다.
     * 빈 문자열=미필터. 화면 조회조건(ItemName/ItemNo/Spec/AssetName 등)이 오면 그 값으로 덮인다.
     */
    private Map<String, Object> materialDataBlock() {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("Status", 0);
        m.put("Result", "");
        m.put("ROW_IDX", "");
        m.put("IsChangedMst", "0");
        m.put("ItemName", "");
        m.put("AssetSeq", "");
        m.put("AssetName", "");
        m.put("UMItemClass", "");
        m.put("UMItemClassName", "");
        m.put("UMEtcItemClass", "");
        m.put("UMEtcItemClassName", "");
        m.put("UMEtcItemClassValue", "");
        m.put("UMEtcItemClassValueName", "");
        m.put("IsSTDItem", "0");
        m.put("ItemSeq", "");
        m.put("ItemNo", "");
        m.put("Spec", "");
        m.put("SMStatus", "2001002");          // 상태=사용중(Active) — 정의서 샘플 값. 자재(M) 전체 조회의 핵심
        m.put("SMStatusName", "Sử dụng");
        m.put("IsSet", "0");
        m.put("RegDateFr", "");
        m.put("RegDateTo", "");
        m.put("RegUserSeq", "");
        m.put("RegUser", "");
        m.put("EmpSeq", "");
        m.put("DeptSeq", "");
        m.put("UMItemClassL", "");
        m.put("UMItemClassLName", "");
        m.put("UMItemClassM", "");
        m.put("UMItemClassMName", "");
        m.put("InPutType", "");
        m.put("TitleSerl", "");
        m.put("AddText1", "");
        m.put("AddText2", "");
        m.put("AddText3", "");
        m.put("AddText4", "");
        m.put("AddText5", "");
        m.put("AddText6", "0");
        m.put("AddText7", "");
        m.put("AddCd3", "");
        m.put("AddCd5", "");
        return m;
    }

    /**
     * ERP/MES 응답 본문에 오류가 담겨 있으면 예외로 던져 실패 처리한다.
     * (ERP가 권한오류 등을 200 OK + ErrorMessage 로 주고, MES는 success=false 로 주므로
     *  적재 0건 '성공'으로 위장되는 것을 방지 → 실제 메시지를 화면에 노출)
     */
    private void assertNoResponseError(IfEndpoint ep, String json) {
        JsonNode root;
        try {
            root = om.readTree(json);
        } catch (Exception e) {
            return; // 파싱 불가 응답은 적재 단계에 위임
        }
        if (ep.source() == IfSource.MES) {
            JsonNode ok = root.get("success");
            if (ok != null && ok.isBoolean() && !ok.asBoolean()) {
                String code = root.hasNonNull("code") ? root.get("code").asText() : "";
                String msg = root.hasNonNull("message") ? root.get("message").asText() : "";
                throw new IllegalStateException("MES 오류" + (code.isBlank() ? "" : "(" + code + ")") + ": " + msg);
            }
        } else {
            JsonNode err = root.get("ErrorMessage");
            if (err != null && err.isArray() && err.size() > 0) {
                JsonNode first = err.get(0);
                String status = first.hasNonNull("Status") ? first.get("Status").asText() : "";
                String result = first.hasNonNull("Result") ? first.get("Result").asText() : first.toString();
                // Result 형식 예: "50000|권한없음 메시지|서비스경로|16" → 사람이 읽을 부분 추출
                String[] seg = result.split("\\|");
                String msg = seg.length > 1 ? seg[1] : result;
                // 진단: 실제 보낸 라우팅/권한 키(배포 반영 여부·userSeq 확인) + ERP 원문 Result(서비스경로 포함) 노출
                String sent = String.format(" [보낸값 serviceSeq=%s pgmSeq=%s methodSeq=%s userSeq=%s]",
                        ep.serviceSeq(), ep.pgmSeq(), ep.methodSeq(), ep.userSeq());
                throw new IllegalStateException("ERP 오류" + (status.isBlank() ? "" : "(" + status + ")") + ": " + msg
                        + sent + " [ERP원문 Result: " + result + "]");
            }
        }
    }

    /** ERP 마스킹 요청 생성 (실패해도 예외 없이 사유 문자열 반환) */
    private String safeMaskedReq(IfEndpoint ep, Map<String, Object> params) {
        try {
            return erp.maskedRequest(ep, params);
        } catch (Exception e) {
            return "(요청 생성 실패: " + e.getMessage() + ")";
        }
    }

    /** F12 res.debug 용 진단 페이로드: 마스킹 요청 + 실응답 (각 4KB 축약) */
    private String debugPayload(String maskedReq, String response) {
        String req = trunc(maskedReq);
        String res = trunc(response);
        return "REQUEST=" + (req == null ? "" : req) + "\n\nRESPONSE=" + (res == null ? "" : res);
    }

    private static String trunc(String s) {
        if (s == null) return null;
        return s.length() > 4000 ? s.substring(0, 4000) + " ...(truncated)" : s;
    }

    @Override
    public Map<String, Object> status() {
        Map<String, Object> m = new LinkedHashMap<>();

        Map<String, Object> erpM = new LinkedHashMap<>();
        erpM.put("baseUrl", props.getErp().getBaseUrl());
        erpM.put("certConfigured", props.isErpCertConfigured());  // 비밀값 노출 없이 주입 여부만
        m.put("erp", erpM);

        Map<String, Object> mesM = new LinkedHashMap<>();
        mesM.put("baseUrl", props.getMes().getBaseUrl());
        mesM.put("hqBaseUrl", props.getMes().getHqBaseUrl());   // HQ MES(면적기준 등) — baseUrlFor(site) 라우팅
        m.put("mes", mesM);

        List<Map<String, Object>> eps = new ArrayList<>();
        for (IfEndpoint e : IfEndpoint.values()) {
            Map<String, Object> em = new LinkedHashMap<>();
            em.put("key", e.name());
            em.put("source", e.source().name());
            em.put("loadProc", e.loadProc());
            em.put("useSelCode", e.useSelCode());
            eps.add(em);
        }
        m.put("endpoints", eps);

        // 소스별 실호출 가능 여부 (MES=base-url 또는 hq-base-url 중 하나라도, ERP=cert까지)
        Map<String, Object> ready = new LinkedHashMap<>();
        String mesBase = props.getMes().getBaseUrl(), mesHq = props.getMes().getHqBaseUrl();
        ready.put("mes", (mesBase != null && !mesBase.isBlank()) || (mesHq != null && !mesHq.isBlank()));
        ready.put("erp", props.isErpCertConfigured());
        m.put("ready", ready);

        return m;
    }
}
