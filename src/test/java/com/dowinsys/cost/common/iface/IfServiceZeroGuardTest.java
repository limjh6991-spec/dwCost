package com.dowinsys.cost.common.iface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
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
}
