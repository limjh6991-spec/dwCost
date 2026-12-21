package com.dowinsys.cost.common.iface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.dowinsys.cost.common.closingmonth.service.CommonService;
import com.dowinsys.cost.common.iface.client.ErpApiClient;
import com.dowinsys.cost.common.iface.client.MesApiClient;
import com.dowinsys.cost.common.iface.config.IfProperties;
import com.dowinsys.cost.common.iface.mapper.IfLoadMapper;
import com.dowinsys.cost.common.iface.service.impl.IfServiceImpl;
import com.dowinsys.cost.common.iface.vo.IfFetchRequest;
import com.dowinsys.cost.common.iface.vo.IfFetchResult;
import java.util.Map;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

/** 0건 수신 시 운영 반영(변환)을 건너뛰어 해당 월 기존 자료가 지워지지 않는지 확인 */
class IfServiceZeroGuardTest {

    private ErpApiClient erp;
    private MesApiClient mes;
    private IfLoadMapper loadMapper;
    private CommonService closing;
    private IfServiceImpl service;

    @BeforeEach
    void setUp() {
        erp = mock(ErpApiClient.class);
        mes = mock(MesApiClient.class);
        loadMapper = mock(IfLoadMapper.class);
        closing = mock(CommonService.class);
        when(closing.isClosedMonth(anyString(), anyString())).thenReturn(false);
        when(erp.call(any(), any())).thenReturn("{\"DataBlock1\":[]}");
        when(mes.call(any(), any())).thenReturn("{\"success\":true,\"data\":[]}");
        service = new IfServiceImpl(erp, mes, loadMapper, mock(IfProperties.class), closing);
    }

    private IfFetchRequest req(String key) {
        IfFetchRequest r = new IfFetchRequest();
        r.setKey(key);
        r.setYyyymm("202611");
        r.setParams(Map.of());
        return r;
    }

    @Test
    void zeroRowsSkipsXformAndFails() {
        when(loadMapper.loadWithSel(anyString(), anyString(), anyString(), anyString())).thenReturn(0);
        IfFetchException ex = assertThrows(IfFetchException.class, () -> service.fetch(req("EXP_SALES")));
        assertTrue(ex.getMessage().contains("수신 0건"));
        verify(loadMapper, never()).runXform(anyString(), anyString(), anyString(), anyString());
    }

    @Test
    void zeroRowsMesSkipsXform() {
        when(loadMapper.loadWithSel(anyString(), anyString(), anyString(), anyString())).thenReturn(0);
        assertThrows(IfFetchException.class, () -> service.fetch(req("WIP_SUBUL")));
        verify(loadMapper, never()).runXform(anyString(), anyString(), anyString(), anyString());
    }

    @Test
    void rowsReceivedRunsXform() {
        when(loadMapper.loadWithSel(anyString(), anyString(), anyString(), anyString())).thenReturn(47);
        IfFetchResult r = service.fetch(req("EXP_SALES"));
        assertEquals("success", r.getStatus());
        assertEquals(47, r.getLoaded());
        verify(loadMapper).runXform("UP_VN_IF_XFORM_EXP_SALES", "202611", "ACTUAL", "VN");
    }

    @Test
    void zeroRowsWithoutXformStillSucceeds() {
        when(loadMapper.loadWithSel(anyString(), anyString(), anyString(), anyString())).thenReturn(0);
        IfFetchResult r = service.fetch(req("EXP_PERMIT"));   // 수신만(변환 없음) — 기존 동작 유지
        assertEquals("success", r.getStatus());
    }

    /** 자재조회(MATERIAL): 품목구분(DataBlock1.WorkingTag) I·M 2회 호출 → DataBlock3 병합 후 1회 적재(원·부자재 누락 방지) */
    @Test
    void materialTwoPassMergesIandM() {
        // 품목구분은 params 의 WorkingTag 로 전달됨(root 아님) → 그 값으로 응답 분기
        when(erp.call(any(), any())).thenAnswer(inv -> {
            Map<?, ?> p = inv.getArgument(1);
            return "M".equals(p.get("WorkingTag"))
                    ? "{\"DataBlock3\":[{\"ItemNo\":\"RAW-1\"},{\"ItemNo\":\"RAW-2\"}]}"
                    : "{\"DataBlock3\":[{\"ItemNo\":\"FIN-1\"}]}";
        });
        when(loadMapper.loadMaster(anyString(), anyString(), anyString())).thenReturn(3);
        ArgumentCaptor<String> jsonCap = ArgumentCaptor.forClass(String.class);
        @SuppressWarnings("rawtypes")
        ArgumentCaptor<Map> paramCap = ArgumentCaptor.forClass(Map.class);

        IfFetchResult r = service.fetch(req("MATERIAL"));

        assertEquals("success", r.getStatus());
        assertEquals(3, r.getLoaded());
        // 2회 호출 + 각 pass 의 DataBlock1.WorkingTag 가 I·M 이었는지
        verify(erp, times(2)).call(any(), paramCap.capture());
        String wtags = paramCap.getAllValues().get(0).get("WorkingTag")
                + "," + paramCap.getAllValues().get(1).get("WorkingTag");
        assertTrue(wtags.contains("I") && wtags.contains("M"), wtags);
        // 병합된 단일 적재 — DataBlock3 에 I·M 행이 모두 담겼는지
        verify(loadMapper).loadMaster(eq("UP_VN_IF_LOAD_MATERIAL"), jsonCap.capture(), anyString());
        String merged = jsonCap.getValue();
        assertTrue(merged.contains("FIN-1"), merged);
        assertTrue(merged.contains("RAW-1") && merged.contains("RAW-2"), merged);
        // 변환 1회 실행
        verify(loadMapper).runXform("UP_VN_IF_XFORM_MATERIAL", "202611", "ACTUAL", "VN");
    }

    /** 자재조회 2-pass 중 한 pass(M) 라도 ERP 오류면 전체 실패(병합·적재 안 함) */
    @Test
    void materialTwoPassFailsOnErpError() {
        when(erp.call(any(), any())).thenAnswer(inv -> {
            Map<?, ?> p = inv.getArgument(1);
            return "M".equals(p.get("WorkingTag"))
                    ? "{\"ErrorMessage\":[{\"Status\":\"50000\",\"Result\":\"50000|권한없음|path|16\"}]}"
                    : "{\"DataBlock3\":[{\"ItemNo\":\"FIN-1\"}]}";
        });

        assertThrows(IfFetchException.class, () -> service.fetch(req("MATERIAL")));
        verify(loadMapper, never()).loadMaster(anyString(), anyString(), anyString());
        verify(loadMapper, never()).runXform(anyString(), anyString(), anyString(), anyString());
    }
}
