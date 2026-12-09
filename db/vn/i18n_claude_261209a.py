"""
VINA CMS 언어 오류 점검(12/8 재무그룹 CMS_CHECK.xlsx) 1차 반영   [261209a]
요청: 임종후 님 2026-12-09 "가능한 내용은 수정 반영 해줘" (12/9 회신 메일 ①-1)·3) 항목)
대상: DWCMSTEST
  1) 메뉴: VN 메뉴 2개 주소가 MES 화면 경로('/m…', 원가 시스템에 미등록)라 눌러도 열리지 않음
     (2026-07-30 메뉴 정리 때 변경) → 본사와 같은 원가 화면 주소로 수정. 이전 값은 백업 JSON.
     - [총원가] > [총원가] C0004002 '/m0004002' → '/c0009010'
     - [타시스템 I/F&Upload] > [매출 정보] C0007005 '/m0007005' → '/c0007005'
  2) 문장 사전 DOI_I18N: 메뉴·탭·화면 고정 문구 중 번역이 안 되거나 한글이 섞이던 문구 (FULL)
  3) 단어 사전 DOI_I18N_DICT: 조회 결과 구분값·계정 항목·실행 메시지 조각 (WORD)
     - 계정 항목은 VINA 언어별 계정항목(ERP) 베트남어를 우선 사용, 없으면 Claude 초안 → 재무그룹 검수 예정
     - 긴 단어가 먼저 치환되므로 '에이전트'·'기술이전비'처럼 기존 짧은 단어('이전')에 잘못 걸리던 문구도 바로잡힘
  CATEGORY='CLAUDE_261209'로 구분. 이미 있는 키는 건너뜀(UPDATE_DICT만 기존 값 수정, 백업).
원복: --rollback
사용: python -I db/vn/i18n_claude_261209a.py [--commit | --rollback]
"""
import datetime
import json
import os
import sys

import pymssql

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'scripts', 'auto_settle'))
import dbq  # noqa: E402

CAT = 'CLAUDE_261209'
BAK = os.path.join(HERE, 'i18n_claude_261209a_backup.json')

MENU_FIX = [('VN', 'C0004002', '/c0009010'),   # 총원가 > 총원가 (엑셀 IV번)
            ('VN', 'C0007005', '/c0007005')]   # 타시스템 I/F > 매출 정보 (엑셀 II-9번), 원래 '/m0007005'

# 문장 사전 (화면 글자 전체가 이 값과 같을 때)
FULL = {
    # 메뉴·탭
    '결산증빙 자료': 'Tài liệu chứng từ quyết toán',
    '원가 레포트': 'Báo cáo giá thành',
    '언어별계정항목': 'Hạng mục tài khoản theo ngôn ngữ',
    '수출Claim': 'Claim xuất khẩu',
    '품목별투입조회': 'Tìm kiếm đầu vào theo mặt hàng',
    '품목별투입': 'Đầu vào theo mặt hàng',
    '수출매출품목조회': 'Tìm kiếm mặt hàng doanh thu xuất khẩu',
    '창고별수불집계조회': 'Tìm kiếm tổng hợp nhập xuất theo kho',
    '사업단위별수불집계조회': 'Tìm kiếm tổng hợp nhập xuất theo đơn vị kinh doanh',
    '② 재료비원장': '② Sổ chi phí nguyên vật liệu',
    '기타입출고금액조회(통합)': 'Tìm kiếm số tiền nhập xuất khác (Tích hợp)',
    '재고금액상세조회(통합)': 'Tìm kiếm chi tiết giá trị tồn kho (Tích hợp)',
    '기타입출고금액조회': 'Tìm kiếm số tiền nhập xuất khác',
    '기타입출고금액': 'Số tiền nhập xuất khác',
    '부서별경비집계표': 'Bảng tổng hợp chi phí theo phòng ban',
    '재료별투입재료비': 'Chi phí NVL đầu vào theo vật liệu',
    # 화면 머리글·항목
    '1. Re-Sorting(재검사)': '1. Re-Sorting (Kiểm tra lại)',
    'Re-Sorting(재검사)': 'Re-Sorting (Kiểm tra lại)',
    'Re-Sorting (재검사)': 'Re-Sorting (Kiểm tra lại)',
    '(재검사)': '(Kiểm tra lại)',
    'Re-work(재보완)': 'Re-work (Bổ sung lại)',
    '3. 무상반출': '3. Xuất miễn phí',
    'BOH 음수': 'BOH âm',
    'EOH 음수': 'EOH âm',
    'NULL값 존재': 'Có giá trị NULL',
    'PL전 50%': 'Trước PL 50%',
    'PL후 90%': 'Sau PL 90%',
    '결산후금액C': 'Số tiền sau quyết toán C',
    '결산후금액D': 'Số tiền sau quyết toán D',
    '내부Loss율': 'Tỷ lệ Loss nội bộ',
    '내부loss율': 'Tỷ lệ loss nội bộ',
    '외부Loss율': 'Tỷ lệ Loss bên ngoài',
    '외부loss율': 'Tỷ lệ loss bên ngoài',
    'LOSS율': 'Tỷ lệ LOSS',
    '바이어': 'Người mua',
    '에이전트': 'Đại lý',
    '유효기간': 'Thời hạn hiệu lực',
    '클레임번호': 'Số Claim',
    '클레임일자': 'Ngày Claim',
    'SET업체': 'Nhà cung cấp SET',
    'set업체': 'Nhà cung cấp SET',
    '카세트팀': 'Đội Cassette',
    '재료비 단계': 'Bước chi phí nguyên vật liệu',
    '전표': 'Chứng từ',
    '기표여부': 'Đã ghi sổ',
    '총 생산실적': 'Tổng thực tế sản xuất',
    '당월 총 생산실적': 'Tổng thực tế sản xuất trong tháng',
    '총 체크': 'Tổng kiểm tra',
    '총 체크 건수': 'Tổng số lần kiểm tra',
    '총 합계': 'Tổng cộng',
    '충당금기설정액': 'Số dự phòng đã trích lập',
    '충당금잔액': 'Số dư dự phòng',
    '회계조정': 'Điều chỉnh kế toán',
    '회계비가동보상': 'Bồi thường ngừng hoạt động (kế toán)',
    '회계이전가격': 'Giá chuyển nhượng (kế toán)',
    '검증 조회 중 오류가 발생했습니다.': 'Đã xảy ra lỗi khi tìm kiếm xác minh.',
    '데이터 조회 중 오류 발생:': 'Lỗi khi tìm kiếm dữ liệu:',
    '미분류': 'Chưa phân loại',
}

# 단어 사전 (글자 안에 들어 있으면 바꿈, 긴 단어 먼저)
WORD = {
    # 메뉴·화면 조각
    '레포트': 'Báo cáo',
    '증빙 자료': 'Tài liệu chứng từ',
    '(통합)': '(Tích hợp)',
    '년 누계': ' năm lũy kế',
    '(뷰)': '(View)',
    '(역산)': '(Tính ngược)',
    '(검산)': '(Kiểm tra lại)',
    '선택됨 - IN/OUT 버튼으로 상세 조회': 'đã chọn - Xem chi tiết bằng nút IN/OUT',
    '건 조회 완료': ' bản ghi - Tìm kiếm hoàn tất',
    # 실행 로그 (예: '… 완료 (0행)')
    '행)': ' dòng)',
    '건)': ' bản ghi)',
    '건을 금액비율로 경비/재료비로 설정했습니다': ' bản ghi đã được phân loại thành chi phí / chi phí NVL theo tỷ lệ số tiền',
    '건을 배부했습니다': ' bản ghi đã được phân bổ',
    '건을 삭제했습니다': ' bản ghi đã được xóa',
    '건을 삭제 했습니다': ' bản ghi đã được xóa',
    '건을 업데이트 했습니다': ' bản ghi đã được cập nhật',
    '건 업데이트 헸습니다': ' bản ghi đã được cập nhật',
    '건을 입력했습니다': ' bản ghi đã được nhập',
    '건 입력 했습니다': ' bản ghi đã được nhập',
    '건을 집계했습니다': ' bản ghi đã được tổng hợp',
    '건 집계 했습니다': ' bản ghi đã được tổng hợp',
    '건을 처리했습니다': ' bản ghi đã được xử lý',
    '건 가져 왔습니다': ' bản ghi đã được lấy về',
    '행, ': ' dòng, ',
    '건 → 배부 중단': ' bản ghi → Dừng phân bổ',
    '1. 소스 데이터와 타겟 데이터 금액 검증': '1. Xác minh số tiền giữa dữ liệu nguồn và dữ liệu đích',
    '(항목별)': '(Theo hạng mục)',
    '경비항목별': 'Theo hạng mục chi phí',
    '데이터 무결성 검증': 'Kiểm tra tính toàn vẹn dữ liệu',
    '배부된 모델 수': 'Số model đã phân bổ',
    '세부 검증 정보': 'Thông tin xác minh chi tiết',
    '기초금액만 있는 MODEL': 'MODEL chỉ có số tiền đầu kỳ',
    '수불은 없지만 재공 기초금액이 있는 모델': 'Model không có nhập xuất nhưng có số tiền bán thành phẩm đầu kỳ',
    '미등록': 'Chưa đăng ký',
    '미배부': 'Chưa phân bổ',
    '소스금액': 'Số tiền nguồn',
    '소스집계': 'Tổng hợp nguồn',
    '타겟금액': 'Số tiền đích',
    '소스': 'Nguồn',
    '타겟': 'Đích',
    '데이타': 'Dữ liệu',
    '항목명': 'Tên hạng mục',
    # 조회 결과 구분값
    '제)': 'SX-',
    '판)': 'BH&QL-',
    '(간접)': '(Gián tiếp)',
    '원재료비': 'Chi phí nguyên liệu chính',
    '부재료비': 'Chi phí nguyên liệu phụ',
    '원재료': 'Nguyên liệu chính',
    '부재료': 'Nguyên liệu phụ',
    '원장': 'Glass',
    '약액': 'Hóa chất',
    '카세트 부품': 'Linh kiện Cassette',
    '매출총이익률': 'Tỷ suất lợi nhuận gộp',
    '영업이익률': 'Tỷ suất lợi nhuận hoạt động',
    '한계이익률': 'Tỷ suất lãi biên',
    '한계이익': 'Lãi biên',
    '손익분기점': 'Điểm hòa vốn',
    '기초제품재고액': 'Giá trị thành phẩm tồn kho đầu kỳ',
    '기말제품재고액': 'Giá trị thành phẩm tồn kho cuối kỳ',
    '기초재공재고액': 'Giá trị bán thành phẩm đầu kỳ',
    '기말재공재고액': 'Giá trị bán thành phẩm cuối kỳ',
    '매출에누리': 'Giảm giá hàng bán',
    '제품매출-수출': 'Doanh thu thành phẩm - Xuất khẩu',
    '순매출액': 'Doanh thu thuần',
    '타계정에서제품대체액': 'Kết chuyển thành phẩm từ tài khoản khác',
    '타계정으로제품대체액': 'Kết chuyển thành phẩm sang tài khoản khác',
    '당기총제조원가': 'Tổng giá thành sản xuất trong kỳ',
    '판매비와관리비': 'Chi phí bán hàng và quản lý',
    '일반관리비': 'Chi phí quản lý chung',
    '판매비': 'Chi phí bán hàng',
    '이자수익': 'Doanh thu lãi',
    '일반수출': 'Xuất khẩu thông thường',
    '직원': 'Nhân viên',
    '공통': 'Chung',
    '해외': 'Nước ngoài',
    '판관고정비': 'Chi phí cố định BH&QL',
    '판관변동비': 'Chi phí biến đổi BH&QL',
    '고정비': 'Chi phí cố định',
    '변동비': 'Chi phí biến đổi',
    '판관': 'BH&QL',
    '직과': 'Trực tiếp',
    # 계정 항목 (VINA 언어별 계정항목 우선)
    '공구 및 도구 비용': 'Chi phí dụng cụ sản xuất',
    '공구 및 도구비용': 'Chi phí dụng cụ sản xuất',
    '상각비용': 'Chi phí khấu hao',
    '일회성비용': 'Chi phí một lần',
    '사용권자산감가상각비': 'Chi phí khấu hao tài sản quyền sử dụng',
    '무형자산상각비': 'Chi phí khấu hao tài sản vô hình',
    '검사비': 'Chi phí kiểm tra',
    '견본비': 'Chi phí mẫu hàng',
    '교육훈련비': 'Chi phí đào tạo, huấn luyện',
    '개인소득세': 'Thuế TNCN',
    '건강보험': 'Bảo hiểm y tế',
    '기타비용': 'Chi phí khác',
    '노동자노조비': 'Kinh phí công đoàn',
    '노동자실업보험료': 'Bảo hiểm thất nghiệp',
    '사회보험료': 'Bảo hiểm xã hội',
    '도서인쇄비': 'Chi phí sách báo, in ấn',
    '보험료': 'Chi phí bảo hiểm',
    '복리후생비': 'Chi phí phúc lợi',
    '상여금': 'Tiền thưởng',
    '세금과공과': 'Thuế, phí và lệ phí',
    '소모품비': 'Chi phí vật tư tiêu hao',
    '수도광열비': 'Chi phí điện, nước, nhiên liệu',
    '수선비': 'Chi phí sửa chữa',
    '여비교통비': 'Chi phí đi lại, công tác',
    '외주가공비': 'Chi phí gia công thuê ngoài',
    '외주용역비': 'Chi phí dịch vụ mua ngoài',
    '운반비': 'Chi phí vận chuyển',
    '임원급여': 'Lương ban điều hành',
    '직원급여': 'Lương nhân viên',
    '퇴직급여': 'Trợ cấp thôi việc',
    '급여-': 'Lương-',
    '전력비': 'Chi phí điện',
    '제수당': 'Các khoản phụ cấp',
    '주식보상비용': 'Chi phí bồi thường cổ phiếu',
    '지급수수료': 'Chi phí hoa hồng, phí dịch vụ',
    '지급임차료': 'Chi phí thuê',
    '차량유지비': 'Chi phí duy trì xe',
    '통신비': 'Chi phí thông tin liên lạc',
    '경상연구개발비': 'Chi phí nghiên cứu và phát triển',
    '광고선전비': 'Chi phí quảng cáo',
    '잡비': 'Chi phí lặt vặt',
    '접대비': 'Chi phí tiếp khách',
    '해외시장개척비': 'Chi phí phát triển thị trường nước ngoài',
    '기술이전비 및 기술지원비': 'Chi phí chuyển giao công nghệ và hỗ trợ kỹ thuật',
    '기술지원 및 기술이전비': 'Chi phí hỗ trợ kỹ thuật và chuyển giao công nghệ',
    '이전가격': 'Giá chuyển nhượng',
    '충당금': 'Dự phòng',
    '재고자산평가': 'Đánh giá hàng tồn kho',
}


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    commit = '--commit' in sys.argv
    conn = pymssql.connect(autocommit=False, **dbq.load_conn('VN'))
    cur = conn.cursor()
    try:
        if '--rollback' in sys.argv:
            bak = json.load(open(BAK, encoding='utf-8'))
            cur.execute('DELETE FROM DOI_I18N WHERE CATEGORY=%s', (CAT,))
            n1 = cur.rowcount
            cur.execute('DELETE FROM DOI_I18N_DICT WHERE CATEGORY=%s', (CAT,))
            n2 = cur.rowcount
            for site, sid, url in bak['menu']:
                cur.execute('UPDATE DOI_CM_SYS_RESOURCE SET URL=%s WHERE prod_category=%s AND SYS_RESOURCE_ID=%s',
                            (url, site, sid))
            conn.commit()
            print(f'ROLLBACK 완료: 문장 {n1} / 단어 {n2} 삭제, 메뉴 주소 {len(bak["menu"])}건 복원')
            return

        now = datetime.datetime.now()
        bak = {'menu': []}

        # 1) 메뉴 주소
        for site, sid, url in MENU_FIX:
            cur.execute('SELECT URL FROM DOI_CM_SYS_RESOURCE WHERE prod_category=%s AND SYS_RESOURCE_ID=%s', (site, sid))
            old = cur.fetchone()[0]
            if old != url:
                bak['menu'].append((site, sid, old))
                cur.execute('UPDATE DOI_CM_SYS_RESOURCE SET URL=%s, MODI_DT=%s, MODI_USER=%s '
                            'WHERE prod_category=%s AND SYS_RESOURCE_ID=%s', (url, now, 'claude-261209a', site, sid))
                print(f'메뉴 {site} {sid}: {old} → {url}')

        # 2) 문장 사전
        cur.execute('SELECT KO_TEXT FROM DOI_I18N')
        full = {k.strip() for (k,) in cur.fetchall() if k}
        cur.execute('SELECT ISNULL(MAX(SEQ),0) FROM DOI_I18N')
        seq1 = cur.fetchone()[0]
        ins1 = 0
        for ko, vi in FULL.items():
            if ko in full:
                continue
            seq1 += 1
            cur.execute('INSERT INTO DOI_I18N (SEQ, KO_TEXT, VI_TEXT, CATEGORY, USE_YN, REG_DATE) VALUES (%s,%s,%s,%s,%s,%s)',
                        (seq1, ko, vi, CAT, 'Y', now))
            ins1 += 1

        # 3) 단어 사전
        cur.execute('SELECT KO_WORD FROM DOI_I18N_DICT')
        dic = {k for (k,) in cur.fetchall() if k}
        cur.execute('SELECT ISNULL(MAX(SEQ),0) FROM DOI_I18N_DICT')
        seq2 = cur.fetchone()[0]
        ins2 = 0
        for ko, vi in WORD.items():
            if ko in dic:
                continue
            seq2 += 1
            cur.execute('INSERT INTO DOI_I18N_DICT (SEQ, KO_WORD, VI_WORD, FREQUENCY, CATEGORY, USE_YN, REG_DATE, UPD_DATE) '
                        'VALUES (%s,%s,%s,0,%s,%s,%s,NULL)', (seq2, ko, vi, CAT, 'Y', now))
            ins2 += 1

        cur.execute("SELECT COUNT(*) FROM DOI_I18N WHERE USE_YN='Y'")
        n_full = cur.fetchone()[0]
        cur.execute("SELECT COUNT(*) FROM DOI_I18N_DICT WHERE USE_YN='Y'")
        n_dict = cur.fetchone()[0]
        print(f'메뉴 {len(bak["menu"])} / 문장 신규 {ins1}(목록 {len(FULL)}) / 단어 신규 {ins2}(목록 {len(WORD)})'
              f' → 문장 {n_full} · 단어 {n_dict}')
        if commit:
            if os.path.exists(BAK):  # 이전 실행 백업과 합침(먼저 바꾼 값이 원래 값)
                old = json.load(open(BAK, encoding='utf-8'))
                done = {(a, b) for a, b, _ in old['menu']}
                bak['menu'] = old['menu'] + [m for m in bak['menu'] if (m[0], m[1]) not in done]
            json.dump(bak, open(BAK, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
            conn.commit()
            print('### COMMIT (백업:', BAK, ')')
        else:
            conn.rollback()
            print('### ROLLBACK (시험 실행)')
    finally:
        conn.close()


if __name__ == '__main__':
    main()
