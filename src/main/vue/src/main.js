import { createApp, nextTick, ref } from 'vue'
import App from './App.vue'
import 'vue3-toastify/dist/index.css';
import axios from './plugins/axios.js';
import './assets/styles.css'
import router from './router'
import dwcomponents from './components/components.js';
import { createPinia } from 'pinia';
import utils from './utils/utils';
import _ from "lodash"; // Lodash 전체 import
import { v4 as uuidv4 } from 'uuid';
import showToast from './utils/toast';
import mitt from 'mitt';
import JSZip from 'jszip';
import moment from 'moment';
import BootstrapVue3 from 'bootstrap-vue-3';
import 'bootstrap/dist/css/bootstrap.css';
import 'bootstrap-vue-3/dist/bootstrap-vue-3.css';
import 'bootstrap-icons/font/bootstrap-icons.css';

import RealGrid from 'realgrid';
import popup from './plugins/popup';
import "@assets/style/realgrid.css";
import "@assets/style/font.css";
import zIndexManager from "@/utils/zIndexManager";
// 번역 데이터는 DB API에서 동적 로드 (1차 문장 / 2차 단어 사전) — utils/i18n.js
import { trans, loadTranslations, translateTree, observeOverlays, installGridI18n } from './utils/i18n';

// 그리드 머리글·묶음제목·합계행·빈 화면 안내문·엑셀 진행문구 번역 (직접 생성한 그리드 포함)
installGridI18n();

// 브라우저 기본 알림·확인창 문구 번역
const nativeAlert = window.alert.bind(window);
const nativeConfirm = window.confirm.bind(window);
window.alert = (message) => nativeAlert(trans(message));
window.confirm = (message) => nativeConfirm(trans(message));

//import * as ionicons5 from '@vicons/ionicons5';
//import { LogInOutline } from '@vicons/ionicons5';

window.JSZip = JSZip;

//STYLE
import '@assets/style/dwScss/dwScss.scss'
import '@assets/style/normalize.css'
import '@assets/style/realgrid.css'

const app = createApp(App);
const pinia = createPinia();
const eventBus = mitt();

// RealGrid2 라이선스 적용
RealGrid.setLicenseKey(process.env.VUE_APP_REAL_GRID_2LIC);

// 워닝이 너무 많이 떠서 일단 콘솔 경고 비활성화
app.config.warnHandler = () => {};

//전역 에러 처리
app.config.errorHandler = (err, instance, info) => {
  if (err && err.toString().includes('LicenseError')) {
    console.warn('[RealGrid] 라이선스 만료 - 개발환경에서는 워터마크가 표시됩니다.');
    return;
  }
  console.error(`전역 에러 처리: ${err}`);
  showToast("error","시스템 관리자에게 문의하십시오.\n"+err);
};

// Promise 에러 처리
window.onunhandledrejection = (event) => {
  console.error('전역 Promise 에러:', event.reason);
  showToast("error","시스템 관리자에게 문의하십시오.\nMessage: "+event.reason.message);
};

// 전역 오류 처리
window.onerror = (message, source, lineno, colno, error) => {
  showToast("error","시스템 관리자에게 문의하십시오.\n"+message);
};

app.use(BootstrapVue3);
app.use(dwcomponents);
app.use(router);
app.use(pinia);
app.use(popup);


// Toast를 Pinia에 전역 등록
pinia.use(({ store }) => {
  store.$toast = showToast;
});

app.config.globalProperties.$axios = axios;
app.config.globalProperties.$toast = showToast;
app.config.globalProperties.$utils = utils;
app.config.globalProperties.$_ = _;
app.config.globalProperties.$nextTick = nextTick;
app.config.globalProperties.$ref = ref;
app.config.globalProperties.$uuid = uuidv4;
app.config.globalProperties.$eventBus = eventBus;
app.config.globalProperties.$moment = moment;
app.config.globalProperties.$zIndexManager = zIndexManager;
app.config.globalProperties.$trans = (text) => {
  if (!text) return '';
  return trans(text);
};

// Global Translation Mixin - 2차 사전 기반 단어 단위 번역
app.mixin({
  mounted() {
    this.translateDOM();
  },
  updated() {
    this.translateDOM();
  },
  methods: {
    translateDOM() {
      const currentLang = localStorage.getItem('locale') || 'ko';
      if (document.documentElement.getAttribute('data-app-lang') !== currentLang) {
        document.documentElement.setAttribute('data-app-lang', currentLang);
      }
      if (currentLang !== 'vi') return;
      // 팝업(b-modal)처럼 body로 옮겨 그려지는 컴포넌트는 observeOverlays()가 번역
      if (this.$el && this.$el.nodeType === 1) {
        translateTree(this.$el);
      }
    }
  }
});

// 초기 페인트부터 언어 스코프가 적용되도록 루트 속성 설정
document.documentElement.setAttribute('data-app-lang', localStorage.getItem('locale') || 'ko');

// 번역 로드 후 앱 마운트
loadTranslations().finally(() => {
  observeOverlays();
  app.mount('#app');
});

