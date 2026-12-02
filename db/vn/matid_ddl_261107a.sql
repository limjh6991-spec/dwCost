/* ============================================================
   VINA MAT_ID 변경(모델 변경) — 이력·이관 테이블 신설 + 수불·평가 칸 추가   [261107a]
   대상 DB: DWCMSTEST (VINA)
   근거: 대표님 로직 `mat_id변경 로직.xlsx`, 설계 docs/10월요청/MAT_ID변경_CMS_개발설계.md
   여러 번 실행해도 안전(이미 있으면 건너뜀). 추가 칸은 NULL 허용 + 기본값 0(기존 행 0으로 채움).
   원복: db/vn/rollback_matid_261107a.sql
   ============================================================ */

/* 1. MAT_ID 변경 이력 (건 단위, MES/ERP/수기) */
IF OBJECT_ID('DOI_VN_MATID_HIST','U') IS NULL
CREATE TABLE DOI_VN_MATID_HIST (
    hist_seq   int IDENTITY(1,1) NOT NULL CONSTRAINT PK_DOI_VN_MATID_HIST PRIMARY KEY,
    yyyymm     varchar(6)    NOT NULL,                 -- 결산월(변경일 기준)
    sel_code   varchar(10)   NOT NULL CONSTRAINT DF_VN_MATID_HIST_SEL DEFAULT 'ACTUAL',
    chg_dt     datetime      NULL,                     -- MES 변경 일시
    chg_type   varchar(10)   NOT NULL,                 -- WIP(재공→재공) / STOCK(창고→창고) / STOCK_WIP(창고→재공)
    from_code  nvarchar(30)  NOT NULL,                 -- 변경 전 도우코드
    to_code    nvarchar(30)  NOT NULL,                 -- 변경 후 도우코드
    from_div   varchar(5)    NULL,                     -- 변경 전 구분(MP / R&D) — 기록용
    to_div     varchar(5)    NULL,                     -- 변경 후 구분(MP / R&D) — 기록용
    stage      char(1)       NULL,                     -- 재공일 때 공정 위치 B(VPM 전) / A(VPM 후)
    qty        numeric(18,2) NOT NULL,                 -- CELL 수
    src        varchar(10)   NOT NULL CONSTRAINT DF_VN_MATID_HIST_SRC DEFAULT 'MANUAL',   -- MES / ERP / MANUAL
    src_key    nvarchar(50)  NULL,                     -- MES 이력 번호 · ERP 작업실적 번호(연결 키)
    remark     nvarchar(200) NULL,
    edit_user  varchar(50)   NULL,
    edit_dt    datetime      NOT NULL CONSTRAINT DF_VN_MATID_HIST_DT DEFAULT GETDATE(),
    CONSTRAINT CK_VN_MATID_HIST_TYPE  CHECK (chg_type IN ('WIP','STOCK','STOCK_WIP')),
    CONSTRAINT CK_VN_MATID_HIST_STAGE CHECK ((chg_type='WIP' AND stage IN ('B','A')) OR (chg_type<>'WIP' AND stage IS NULL)),
    CONSTRAINT CK_VN_MATID_HIST_CODE  CHECK (from_code <> to_code),
    CONSTRAINT CK_VN_MATID_HIST_QTY   CHECK (qty > 0)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_DOI_VN_MATID_HIST_YM' AND object_id=OBJECT_ID('DOI_VN_MATID_HIST'))
    CREATE INDEX IX_DOI_VN_MATID_HIST_YM ON DOI_VN_MATID_HIST (yyyymm, sel_code, chg_type);
GO

/* 2. 이관 금액 (결산 때 UP_VN_MATID_CHAIN 이 채움, 원가요소별) */
IF OBJECT_ID('DOI_VN_MATID_XFER','U') IS NULL
CREATE TABLE DOI_VN_MATID_XFER (
    yyyymm     varchar(6)    NOT NULL,
    sel_code   varchar(10)   NOT NULL,
    site       varchar(4)    NOT NULL,
    chg_type   varchar(10)   NOT NULL,
    from_code  nvarchar(30)  NOT NULL,
    from_div   varchar(10)   NOT NULL,
    to_code    nvarchar(30)  NOT NULL,
    to_div     varchar(10)   NOT NULL,
    EXPEN_SEL  varchar(10)   NOT NULL,
    qty        numeric(18,2) NOT NULL,
    amt        numeric(18,2) NOT NULL,
    iter       int           NOT NULL,                 -- 몇 번째 반복에서 정해졌는지
    edit_dt    datetime      NOT NULL CONSTRAINT DF_VN_MATID_XFER_DT DEFAULT GETDATE(),
    CONSTRAINT PK_DOI_VN_MATID_XFER PRIMARY KEY (yyyymm, sel_code, site, chg_type, from_code, to_code, EXPEN_SEL)
);
GO

/* 3. 생산수불: 창고→재공 입고 수량 (코드변경 입고·출고 칸은 이미 있음) */
IF COL_LENGTH('doi_vn_prod_resc','FROM_STOCK') IS NULL
    ALTER TABLE doi_vn_prod_resc ADD FROM_STOCK numeric(18,2) NULL CONSTRAINT DF_vn_prod_resc_FROM_STOCK DEFAULT 0 WITH VALUES;
GO
/* 4. 재고수량(제품수불): 코드변경 입고·출고, 창고→재공 출고 */
IF COL_LENGTH('doi_vn_stock_resc','CHANGE_IN') IS NULL
    ALTER TABLE doi_vn_stock_resc ADD CHANGE_IN numeric(18,2) NULL CONSTRAINT DF_vn_stock_resc_CHANGE_IN DEFAULT 0 WITH VALUES;
IF COL_LENGTH('doi_vn_stock_resc','CHANGE_OUT') IS NULL
    ALTER TABLE doi_vn_stock_resc ADD CHANGE_OUT numeric(18,2) NULL CONSTRAINT DF_vn_stock_resc_CHANGE_OUT DEFAULT 0 WITH VALUES;
IF COL_LENGTH('doi_vn_stock_resc','AREA_OUT') IS NULL
    ALTER TABLE doi_vn_stock_resc ADD AREA_OUT numeric(18,2) NULL CONSTRAINT DF_vn_stock_resc_AREA_OUT DEFAULT 0 WITH VALUES;
GO
/* 5. 재공평가: 창고→재공 입고 수량·금액 (코드변경 입고 금액 칸은 이미 있음, 지금까지 0 고정) */
IF COL_LENGTH('doi_vn_cost','FROM_STOCK_QTY') IS NULL
    ALTER TABLE doi_vn_cost ADD FROM_STOCK_QTY numeric(18,2) NULL CONSTRAINT DF_vn_cost_FROM_STOCK_QTY DEFAULT 0 WITH VALUES;
IF COL_LENGTH('doi_vn_cost','FROM_STOCK_AMT') IS NULL
    ALTER TABLE doi_vn_cost ADD FROM_STOCK_AMT numeric(18,2) NULL CONSTRAINT DF_vn_cost_FROM_STOCK_AMT DEFAULT 0 WITH VALUES;
GO
/* 6. 재고평가 */
IF COL_LENGTH('doi_vn_stco','CHANGE_IN_QTY') IS NULL
    ALTER TABLE doi_vn_stco ADD CHANGE_IN_QTY  numeric(18,2) NULL CONSTRAINT DF_vn_stco_CHANGE_IN_QTY  DEFAULT 0 WITH VALUES;
IF COL_LENGTH('doi_vn_stco','CHANGE_IN_AMT') IS NULL
    ALTER TABLE doi_vn_stco ADD CHANGE_IN_AMT  numeric(18,2) NULL CONSTRAINT DF_vn_stco_CHANGE_IN_AMT  DEFAULT 0 WITH VALUES;
IF COL_LENGTH('doi_vn_stco','CHANGE_OUT_QTY') IS NULL
    ALTER TABLE doi_vn_stco ADD CHANGE_OUT_QTY numeric(18,2) NULL CONSTRAINT DF_vn_stco_CHANGE_OUT_QTY DEFAULT 0 WITH VALUES;
IF COL_LENGTH('doi_vn_stco','CHANGE_OUT_AMT') IS NULL
    ALTER TABLE doi_vn_stco ADD CHANGE_OUT_AMT numeric(18,2) NULL CONSTRAINT DF_vn_stco_CHANGE_OUT_AMT DEFAULT 0 WITH VALUES;
IF COL_LENGTH('doi_vn_stco','AREA_OUT_QTY') IS NULL
    ALTER TABLE doi_vn_stco ADD AREA_OUT_QTY   numeric(18,2) NULL CONSTRAINT DF_vn_stco_AREA_OUT_QTY   DEFAULT 0 WITH VALUES;
IF COL_LENGTH('doi_vn_stco','AREA_OUT_AMT') IS NULL
    ALTER TABLE doi_vn_stco ADD AREA_OUT_AMT   numeric(18,2) NULL CONSTRAINT DF_vn_stco_AREA_OUT_AMT   DEFAULT 0 WITH VALUES;
GO
