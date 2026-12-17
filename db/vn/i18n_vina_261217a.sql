-- VINA 번역 검수 반영 [i18n_vina_261217a]  (DWCMSTEST, 2026-12-17 적용)
-- 요청: 임종후 님 2026-12-17 "네, 반영해줘"
-- 출처: 12/2 바이너리 번역 검수 요청(329행) → 12/16 오기환 차장 회신 엑셀 '비나 확인' 칸 수정안 31건
--       docs/VINA_베트남어_번역초안_261214_VINA회신.xlsx
-- 기준
--   - 엑셀 9행 '에러발생. 다시 작업해주세요.'는 비나 칸에 삭제 완료 문구가 잘못 들어가 있어 초안 유지(미반영)
--   - 앞뒤 탭·공백 제거
--   - 값이 끼어드는 문구 3건(${n}건을 삭제…)은 단어 사전 조각('건을 삭제하시겠습니까?', '건이 삭제되었습니다.')을
--     비나 표현('mục')으로 바꿈 — 숫자가 앞에 오는 조각 구조라 어순은 'N mục. Bạn có muốn xóa không?'
--   - '제품' → 'Sản phẩm'(비나 안). '제품수불'처럼 '제품'이 들어간 다른 사전 항목은 바꾸지 않음
--   - 문장 사전(DOI_I18N)·단어 사전(DOI_I18N_DICT)에 같은 키가 있으면 둘 다 바꿈. CATEGORY는 그대로
-- 원복: 이전 값은 #bak 결과(적용 시 출력)와 이 파일 아래 '이전 값' 목록 참고
SET NOCOUNT ON;
IF OBJECT_ID('tempdb..#v') IS NOT NULL DROP TABLE #v;
CREATE TABLE #v (ko nvarchar(400), vi nvarchar(800), xl_row int);
INSERT INTO #v VALUES
  (N'엑셀 Export중입니다.', N'Đang xuất dữ liệu Excel', 2),
  (N'조회된 데이터가 없습니다.', N'Không có dữ liệu được tìm thấy.', 3),
  (N'엑셀 내보내기가 완료되었습니다!', N'Xuất dữ liệu Excel hoàn tất!', 4),
  (N'년월 선택해주세요.', N'Vui lòng chọn năm/tháng.', 6),
  (N'삭제 중 에러가 발생했습니다.', N'Đã xảy ra lỗi trong quá trình xóa.', 7),
  (N'저장완료', N'Lưu hoàn tất.', 8),
  (N'건을 삭제하시겠습니까?', N' mục. Bạn có muốn xóa không?', 26),
  (N'필수 입력입니다.', N'Đây là trường bắt buộc nhập.', 19),
  (N'중복 입력입니다.', N'Dữ liệu nhập bị trùng lặp.', 21),
  (N'건이 삭제되었습니다.', N' mục đã được xóa.', 23),
  (N'생성이 완료되었습니다.', N'Đã hoàn tất tạo.', 33),
  (N'이월 데이터가 존재하지 않습니다.', N'Không tồn tại dữ liệu chuyển kỳ.', 37),
  (N'데이터 가져오기 성공. 저장 버튼을 눌러야 데이터가 저장됩니다.', N'Lấy dữ liệu thành công. Cần nhấn nút Lưu để lưu dữ liệu.', 41),
  (N'데이터 생성 중 오류가 발생했습니다.', N'Đã xảy ra lỗi trong quá trình tạo dữ liệu.', 42),
  (N'선택된 Role이 없습니다.', N'Chưa có Role nào được chọn.', 44),
  (N'이미 해당월의 데이터가 존재합니다.', N'Dữ liệu của tháng tương ứng đã tồn tại.', 45),
  (N'이월 처리 중 예기치 못한 응답입니다.', N'Phản hồi không mong muốn trong quá trình xử lý chuyển kỳ.', 46),
  (N'년월 선택해 주세요.', N'Vui lòng chọn năm và tháng', 67),
  (N'년월을 선택해 주세요.', N'Vui lòng chọn năm và tháng', 68),
  (N'대상 행 정보를 찾을 수 없습니다.', N'Không tìm thấy thông tin dữ liệu mục tiêu', 69),
  (N'데이터 생성이 완료되었습니다.', N'Đã hoàn tất tạo dữ liệu', 70),
  (N'데이터를 가져오는 중 오류 발생', N'Đã xảy ra lỗi trong quá trình lấy dữ liệu.', 72),
  (N'데이터를 생성 중입니다.', N'Đang tạo dữ liệu.', 73),
  (N'모델 투입비용', N'Chi phí đầu vào theo Model', 75),
  (N'사업구분', N'Phân loại kinh doanh', 76),
  (N'상세 MAT_CLASS별 금액', N'Chi tiết số tiền theo từng MAT_CLASS', 82),
  (N'저장 중 에러가 발생했습니다.', N'Đã xảy ra lỗi trong quá trình lưu.', 98),
  (N'제품', N'Sản phẩm', 99),
  (N'한자리로 입력해주세요.', N'Vui lòng nhập một chữ số.', 101);
SELECT 'BAK_I' t, i.SEQ, i.KO_TEXT ko, i.VI_TEXT old_vi, v.vi new_vi, v.xl_row FROM DOI_I18N i JOIN #v v ON i.KO_TEXT=v.ko
UNION ALL
SELECT 'BAK_D', d.SEQ, d.KO_WORD, d.VI_WORD, v.vi, v.xl_row FROM DOI_I18N_DICT d JOIN #v v ON d.KO_WORD=v.ko
ORDER BY 6;
--;
UPDATE i SET VI_TEXT=v.vi FROM DOI_I18N i JOIN #v v ON i.KO_TEXT=v.ko WHERE i.VI_TEXT<>v.vi;
SELECT @@ROWCOUNT AS i18n_updated;
--;
UPDATE d SET VI_WORD=v.vi, UPD_DATE=GETDATE() FROM DOI_I18N_DICT d JOIN #v v ON d.KO_WORD=v.ko WHERE d.VI_WORD<>v.vi;
SELECT @@ROWCOUNT AS dict_updated;
--;
SELECT v.xl_row, v.ko FROM #v v WHERE NOT EXISTS (SELECT 1 FROM DOI_I18N i WHERE i.KO_TEXT=v.ko) AND NOT EXISTS (SELECT 1 FROM DOI_I18N_DICT d WHERE d.KO_WORD=v.ko);

/* 이전 값 (구분 | SEQ | 한국어 | 이전 베트남어 | 새 베트남어 | 엑셀 행)
BAK_I | 1228 | 엑셀 Export중입니다. | Đang xuất Excel... | Đang xuất dữ liệu Excel | 2
BAK_I | 1229 | 조회된 데이터가 없습니다. | Không có dữ liệu. | Không có dữ liệu được tìm thấy. | 3
BAK_I | 1230 | 엑셀 내보내기가 완료되었습니다! | Xuất Excel hoàn tất! | Xuất dữ liệu Excel hoàn tất! | 4
BAK_I | 1231 | 년월 선택해주세요. | Vui lòng chọn năm tháng. | Vui lòng chọn năm/tháng. | 6
BAK_I | 1232 | 삭제 중 에러가 발생했습니다. | Đã xảy ra lỗi khi xóa. | Đã xảy ra lỗi trong quá trình xóa. | 7
BAK_D | 737 | 저장완료 | Đã lưu | Lưu hoàn tất. | 8
BAK_I | 737 | 저장완료 | Đã lưu | Lưu hoàn tất. | 8
BAK_I | 1240 | 필수 입력입니다. | Đây là mục bắt buộc nhập. | Đây là trường bắt buộc nhập. | 19
BAK_I | 1242 | 중복 입력입니다. | Dữ liệu nhập bị trùng. | Dữ liệu nhập bị trùng lặp. | 21
BAK_D | 1257 | 중복 입력입니다. | Dữ liệu nhập bị trùng. | Dữ liệu nhập bị trùng lặp. | 21
BAK_D | 1228 | 건이 삭제되었습니다. |  bản ghi đã bị xóa. |  mục đã được xóa. | 23
BAK_D | 1229 | 건을 삭제하시겠습니까? |  bản ghi sẽ bị xóa. Bạn có chắc không? |  mục. Bạn có muốn xóa không? | 26
BAK_I | 1248 | 생성이 완료되었습니다. | Đã tạo xong. | Đã hoàn tất tạo. | 33
BAK_I | 1250 | 이월 데이터가 존재하지 않습니다. | Không có dữ liệu chuyển kỳ. | Không tồn tại dữ liệu chuyển kỳ. | 37
BAK_I | 1253 | 데이터 가져오기 성공. 저장 버튼을 눌러야 데이터가 저장됩니다. | Lấy dữ liệu thành công. Vui lòng nhấn nút Lưu để lưu dữ liệu. | Lấy dữ liệu thành công. Cần nhấn nút Lưu để lưu dữ liệu. | 41
BAK_I | 1254 | 데이터 생성 중 오류가 발생했습니다. | Đã xảy ra lỗi khi tạo dữ liệu. | Đã xảy ra lỗi trong quá trình tạo dữ liệu. | 42
BAK_I | 1255 | 선택된 Role이 없습니다. | Chưa chọn Role. | Chưa có Role nào được chọn. | 44
BAK_I | 1256 | 이미 해당월의 데이터가 존재합니다. | Dữ liệu của tháng này đã tồn tại. | Dữ liệu của tháng tương ứng đã tồn tại. | 45
BAK_I | 1257 | 이월 처리 중 예기치 못한 응답입니다. | Phản hồi không mong đợi khi chuyển kỳ. | Phản hồi không mong muốn trong quá trình xử lý chuyển kỳ. | 46
BAK_I | 1273 | 년월 선택해 주세요. | Vui lòng chọn năm tháng. | Vui lòng chọn năm và tháng | 67
BAK_I | 1274 | 년월을 선택해 주세요. | Vui lòng chọn năm tháng. | Vui lòng chọn năm và tháng | 68
BAK_I | 1275 | 대상 행 정보를 찾을 수 없습니다. | Không tìm thấy thông tin dòng đích. | Không tìm thấy thông tin dữ liệu mục tiêu | 69
BAK_I | 1276 | 데이터 생성이 완료되었습니다. | Đã tạo dữ liệu xong. | Đã hoàn tất tạo dữ liệu | 70
BAK_I | 1278 | 데이터를 가져오는 중 오류 발생 | Lỗi khi lấy dữ liệu | Đã xảy ra lỗi trong quá trình lấy dữ liệu. | 72
BAK_I | 1279 | 데이터를 생성 중입니다. | Đang tạo dữ liệu... | Đang tạo dữ liệu. | 73
BAK_I | 1281 | 모델 투입비용 | Chi phí đầu vào theo model | Chi phí đầu vào theo Model | 75
BAK_D | 445 | 사업구분 | Phân loại doanh nghiệp | Phân loại kinh doanh | 76
BAK_I | 445 | 사업구분 | Phân loại doanh nghiệp | Phân loại kinh doanh | 76
BAK_I | 1286 | 상세 MAT_CLASS별 금액 | Chi tiết số tiền theo MAT_CLASS | Chi tiết số tiền theo từng MAT_CLASS | 82
BAK_I | 1292 | 저장 중 에러가 발생했습니다. | Đã xảy ra lỗi khi lưu. | Đã xảy ra lỗi trong quá trình lưu. | 98
BAK_I | 56 | 제품 | Thành phẩm | Sản phẩm | 99
BAK_D | 56 | 제품 | Thành phẩm | Sản phẩm | 99
BAK_I | 1293 | 한자리로 입력해주세요. | Vui lòng nhập 1 ký tự. | Vui lòng nhập một chữ số. | 101
*/
