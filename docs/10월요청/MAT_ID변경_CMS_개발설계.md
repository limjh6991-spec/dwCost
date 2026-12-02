# VINA MAT_ID 변경 — CMS 개발 설계 (대표님 로직 기준)

- 작성: 2026-11-07, 바이너리소프트 임종후
- 기준 자료: `mat_id변경 로직.xlsx`(대표님), 10/23 회의자료 `비나_MAT_ID변경_원가흐름_회의자료.pptx`
- 대상 DB: DWCMSTEST(VINA). **아직 DB 변경 없음**(설계 단계)

## 1. 대표님 로직 요약

| # | 이동 | 수량 칸 | 금액 칸 | 보내는 모델(a) 금액 | 받는 모델(b) |
|---|---|---|---|---|---|
| 1 | 재공 → 재공 (공정 중 모델 변경) | 생산수불 change_in / change_out | 재공평가 change_in_amt / change_out_amt | 원가 풀(기초+투입)을 환산수량 `기말/2 + 출고 + 코드변경출고/2`로 나눠 배분. 코드변경출고 = 나머지 | change_in_amt = a의 change_out_amt, b의 원가 풀에 더함 |
| 2 | 창고 → 창고 (제품 모델 변경) | 재고수량 change_in / change_out | 재고평가 change_in_amt / change_out_amt | (기초+입고) ÷ (기말+출고+코드변경출고) × 각 수량 | change_in_amt = a의 change_out_amt |
| 3 | 창고 → 재공 (제품을 다른 모델로 라인 투입) | 재고수량 area_out, 생산수불 from_stock | 재고평가 area_out_amt, 재공평가 from_stock_amt | (기초+입고) ÷ (기말+출고+area_out) × 각 수량 | b 재공의 from_stock_amt = a의 area_out_amt |

엑셀 예시 검산(a: 기초 100·1,000 / 투입 10·100 / 출고 30 / 코드변경출고 40 / LOSS 2 → 기말 38)

| 경우 | 기말 | 출고 | 코드변경출고(이관) |
|---|---|---|---|
| 1 재공→재공 (환산 69 = 19+30+20, 단가 15.942) | 302.90 | 478.26 | 318.84 → b 코드변경입고 |
| 2·3 창고 (수량 108 = 38+30+40) | 387.04 | 305.56 | 407.41 → b 코드변경입고 / from_stock |

세 경우 모두 **보내는 쪽 금액이 받는 쪽으로 그대로 넘어가 회사 전체 원가가 보존**된다.

## 2. 작업 1 — 이력 테이블 추가

`DOI_VN_MATID_HIST` (MAT_ID 변경 이력, 건 단위)

| 칸 | 형식 | 내용 |
|---|---|---|
| yyyymm | varchar(6) | 결산월 (변경일 기준) |
| hist_seq | int identity | 일련번호 |
| chg_dt | datetime | MES 변경 일시 |
| chg_type | varchar(10) | `WIP`(재공→재공) / `STOCK`(창고→창고) / `STOCK_WIP`(창고→재공) |
| from_code / to_code | nvarchar(30) | 변경 전 / 후 도우코드 |
| from_div / to_div | varchar(5) | 변경 전 / 후 구분(MP·R&D) — 개발→양산 전환 기록 |
| stage | char(1) | 재공일 때 공정 위치 `B`(VPM 전) / `A`(VPM 후). 창고는 NULL |
| qty | numeric(18,2) | CELL 수 |
| src | varchar(10) | `MES` / `ERP` / `MANUAL` |
| src_key | nvarchar(50) | MES 이력 번호·ERP 작업실적 번호(타계정 제외용 연결 키) |
| edit_user / edit_dt | | |

이관 금액 결과표 `DOI_VN_MATID_XFER` (결산 때 프로시저가 채움, 원가요소별)
`yyyymm, sel_code, chg_type, from_code, from_div, to_code, to_div, EXPEN_SEL, qty, amt`

## 3. 작업 2 — 테이블 수정 (추가 칸)

| 테이블 | 화면 | 이미 있는 칸 | 추가할 칸 |
|---|---|---|---|
| doi_vn_prod_resc | 생산수불 | ETCIN_CODE, ETCOUT_CODE_전/후 (지금까지 전부 0) | FROM_STOCK |
| doi_vn_stock_resc | 재고수량 | 없음 | CHANGE_IN, CHANGE_OUT, AREA_OUT |
| doi_vn_cost | 재공평가 | ETCIN_CODE_QTY/AMT(금액 0 고정), ETCOUT_CODE_전/후_QTY/AMT | FROM_STOCK_QTY, FROM_STOCK_AMT |
| doi_vn_stco | 재고평가 | 없음 | CHANGE_IN_QTY/AMT, CHANGE_OUT_QTY/AMT, AREA_OUT_QTY/AMT |

- 수량은 이력 테이블을 월·코드별로 합쳐 XFORM(UP_VN_IF_XFORM_WIP_SUBUL / FG_SUBUL)에서 채운다. MES 수불이 같은 칸을 직접 주면 그 값과 이력 합계를 대사한다.
- 수불 검증식(VERIFY)과 화면·엑셀 다운로드에 새 칸을 넣는다(프론트 수정 포함).

## 4. 작업 3 — 재공 로직 수정 (UP_VN_WIP_EVAL_NEW)

- 원가 풀 = 기초 + 당월투입 + R/S·R/W + **코드변경입고 금액 + from_stock 금액** (지금은 코드변경입고 0 고정)
- 분모(환산수량)의 코드변경출고: 대표님 식대로 **기말재공과 같은 환산**(전 0.5 / 후 0.9). 다른 기타출고(반제품·기타)는 지금처럼 완전수량.
- 코드변경출고 금액 = 단가 × 수량 × 환산률. 금액은 원가요소(EXPEN_SEL)별로 `DOI_VN_MATID_XFER`에 기록하고, 받는 코드의 같은 원가요소 ETCIN_CODE_AMT로 넣는다.
- 받는 코드에 그 원가요소 행이 없으면 새로 만든다(키 = 구분+도우코드+EXPEN_SEL).
- 결산 검증 추가: 회사 전체 코드변경출고 금액 = 코드변경입고 금액, 이력 수량 = 수불 수량.

## 5. 작업 4 — 재고평가 로직 수정 (UP_VN_STOCK_COST_NEW)

- 원가 풀 = 기초 + 입고 + 반제품 + RMA + **코드변경입고 금액**
- 분모에 코드변경입고 수량 포함. 코드변경출고·area_out 금액 = 단가 × 수량. 매출원가는 지금처럼 나머지.
- 수량 검증식: `기초+입고+기타입고+코드변경입고 − 출고 − 기타출고 − 코드변경출고 − area_out − LOSS − 기말 = 0`

## 6. 계산 순서 — 반복 계산 필요

경우 3은 순환이 생긴다: 재공 a 완성 → 제품 a 입고 → 제품 a area_out → 재공 b. 지금 체인은 재공평가(전 모델) → 재고평가(전 모델) 한 번씩이라 b가 a의 금액을 받지 못한다.

**제안:** 묶음 프로시저 `UP_VN_MATID_CHAIN`이 `WIP_EVAL_NEW → STOCK_COST_NEW → 이관금액(XFER) 갱신`을 이관 금액이 더 바뀌지 않을 때까지 반복한다(최대 10회).
- 한 방향 연쇄(a→b→c)는 단계 수 + 1회에 정확히 끝난다.
- 같은 달 맞교환(a→b, b→a)도 몇 번 안에 0.01 이내로 수렴한다.
- 이관이 없는 달은 1회로 끝나 지금 결과와 같다.

## 7. 정해야 할 것 (대표님 확인)

1. **경우 3 단가 기준** — 엑셀은 (기초+**당월입고**) 평균. 그대로 하면 6절의 반복 계산이 필요. 대안은 지금 R/S·R/W처럼 **제품 기초단가**로 평가(반복 불필요, 기초가 없는 신규 모델은 0원 문제).
2. **코드변경출고 환산률** — 엑셀은 기말과 같이 1/2. 시스템은 기말을 전 0.5 / 후 0.9로 보므로 이를 따르는 것으로 설계(생산수불에 전/후 칸이 이미 있음).
3. **LOSS 금액** — 엑셀 창고 예시는 LOSS를 분모에서 빼 금액 0. 현행 재고평가는 LOSS도 단가×수량. 현행 유지로 설계.
4. **이력 원천** — MES가 이력(전/후 코드, 공정 위치, 수량)을 API로 줄 수 있는지. 안 되면 화면 수기 입력(`src=MANUAL`)부터.
5. **개발→양산 전환** — 716KD(개발) → 716AP(양산)처럼 구분이 바뀌면 이관 금액은 받는 쪽 구분을 따른다(이력에 from_div/to_div 기록).

## 8. 손대는 대상 (예정)

| 대상 | 내용 |
|---|---|
| DDL | 이력·이관 테이블 신설, 4개 테이블 칸 추가 (+ IF 스테이징 테이블) |
| UP_VN_IF_XFORM_WIP_SUBUL / FG_SUBUL | 이력 합계로 새 수량 칸 채움 |
| UP_VN_WIP_EVAL_NEW | 4절 |
| UP_VN_STOCK_COST_NEW | 5절 |
| UP_VN_MATID_CHAIN (신규) | 6절 반복 |
| UP_VN_COST_BOH / STOCK_BOH_NEW | 다음 달 기초 이월 확인(수량·금액 칸 변화 없음 예상) |
| 화면·리포트 | 생산수불·재고수량·재공평가·재고평가 새 칸, 이력 조회·입력 화면 |

검증: 엑셀 예시 수치를 시험 데이터로 넣어 트랜잭션 안에서 실행 후 원복(드라이런), 이관이 없는 9월은 결과 불변 확인.
