import { createApp } from "vue";
import PopupComponent from "@components/PopupComponent.vue";
import { trans } from "@/utils/i18n";

export default {
  install(app) {
    const modalComponent = createApp(PopupComponent);
    const modalDiv = document.createElement("div");
    modalDiv.id = "global-modal";
    document.body.appendChild(modalDiv);

    const modalInstance = modalComponent.mount(modalDiv);

    // 별도 앱으로 떠서 화면 번역이 닿지 않으므로 제목·내용·버튼을 여기서 번역
    // $alert
    const $alert = function (title, message, callback) {
      modalInstance.show({
        title: trans(title),
        message: trans(message),
        mode: "alert",
        confirmText: trans("확인"),
        callback,
      });
    };

    // $confirm
    const $confirm = function (title, message, callback) {
      modalInstance.show({
        title: trans(title),
        message: trans(message),
        mode: "confirm",
        confirmText: trans("확인"),
        cancelText: trans("취소"),
        callback,
      });
    };

    // $confirmYesOrNo
    const $confirmYesOrNo = function (title, message, callback) {
      modalInstance.show({
        title: trans(title),
        message: trans(message),
        mode: "confirmYesOrNo",
        confirmText: trans("예"),
        cancelText: trans("아니오"),
        callback,
      });
    };

    // 각 전역 속성에 등록
    app.config.globalProperties.$alert = $alert;
    app.config.globalProperties.$confirm = $confirm;
    app.config.globalProperties.$confirmYesOrNo = $confirmYesOrNo;
  },
};
