"""
VINA 베트남어 미번역 문구 330개(중복 합쳐 329) — Claude 번역 초안 사전 등록   [261201a]
요청: 임종후 님 2026-12-01 "번역 초안 만들어서 사전에 넣어줘" (비나 검수 전 초안)
대상: DWCMSTEST DOI_I18N(문장) / DOI_I18N_DICT(단어·조각). CATEGORY='CLAUDE_261201'로 구분.
  1) 문장 사전: 값이 끼어들지 않는 문구 → 신규 INSERT (이미 있으면 건너뜀). 여러 줄 문구는 줄별로도 등록.
  2) 기존 문장 사전 값 수정 5건(UPDATE_EXISTING) — 이전 값은 백업 JSON.
  3) 단어 사전: 실행 시 값이 끼어드는 문구용 조각(FRAG) INSERT (이미 있으면 건너뜀).
  4) 단어 사전 물음표 중복 정리: KO에 '?'가 없는데 VI가 '?'로 끝나는 7건 → 끝 '?' 제거.
원복: --rollback (CATEGORY='CLAUDE_261201' 행 삭제 + 백업 JSON 값으로 되돌림)
사용: python -I db/vn/i18n_claude_261201a.py [--commit | --rollback]
"""
import datetime
import json
import os
import sys

import pymssql

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'scripts', 'auto_settle'))
sys.path.insert(0, os.environ.get('I18N_SRC', ''))
import dbq  # noqa: E402

CAT = 'CLAUDE_261201'
BAK = os.path.join(HERE, 'i18n_claude_261201a_backup.json')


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
            for seq, vi in bak['i18n']:
                cur.execute('UPDATE DOI_I18N SET VI_TEXT=%s WHERE SEQ=%s', (vi, seq))
            for seq, vi in bak['dict']:
                cur.execute('UPDATE DOI_I18N_DICT SET VI_WORD=%s WHERE SEQ=%s', (vi, seq))
            conn.commit()
            print(f'ROLLBACK 완료: 문장 {n1} / 단어 {n2} 삭제, 값 복원 {len(bak["i18n"])}+{len(bak["dict"])}')
            return

        import tr330 as T
        src = json.load(open(os.path.join(os.environ['I18N_SRC'], 'src330.json'), encoding='utf-8'))
        cur.execute('SELECT SEQ, KO_TEXT, VI_TEXT FROM DOI_I18N')
        full = {k.strip(): (s, v) for s, k, v in cur.fetchall()}
        cur.execute('SELECT SEQ, KO_WORD, VI_WORD FROM DOI_I18N_DICT')
        dic = {k: (s, v) for s, k, v in cur.fetchall()}
        cur.execute('SELECT ISNULL(MAX(SEQ),0) FROM DOI_I18N')
        seq1 = cur.fetchone()[0]
        cur.execute('SELECT ISNULL(MAX(SEQ),0) FROM DOI_I18N_DICT')
        seq2 = cur.fetchone()[0]
        now = datetime.datetime.now()
        bak = {'i18n': [], 'dict': []}

        # 1) 문장 사전
        pairs = []
        for r in src:
            no, ko, vi = r['no'], r['src'], T.TR.get(r['no'])
            if vi is None or no in T.TEMPLATE:
                continue
            pairs.append((ko.strip(), vi.strip()))
            kl, vl = ko.strip().split('\n'), vi.strip().split('\n')
            if len(kl) > 1 and len(kl) == len(vl):
                pairs += [(a.strip(), b.strip()) for a, b in zip(kl, vl) if a.strip()]
        ins1 = 0
        seen = set()
        for ko, vi in pairs:
            if ko in full or ko in seen:
                continue
            seen.add(ko)
            seq1 += 1
            cur.execute('INSERT INTO DOI_I18N (SEQ, KO_TEXT, VI_TEXT, CATEGORY, USE_YN, REG_DATE) VALUES (%s,%s,%s,%s,%s,%s)',
                        (seq1, ko, vi, CAT, 'Y', now))
            ins1 += 1

        # 2) 기존 문장 값 수정
        upd1 = 0
        for no, vi in T.UPDATE_EXISTING.items():
            ko = next(r['src'].strip() for r in src if r['no'] == no)
            s, old = full[ko]
            if old != vi:
                bak['i18n'].append((s, old))
                cur.execute('UPDATE DOI_I18N SET VI_TEXT=%s WHERE SEQ=%s', (vi, s))
                upd1 += 1

        # 3) 단어 사전 조각
        ins2 = 0
        for ko, vi in T.FRAG.items():
            if ko in dic:
                continue
            seq2 += 1
            cur.execute('INSERT INTO DOI_I18N_DICT (SEQ, KO_WORD, VI_WORD, FREQUENCY, CATEGORY, USE_YN, REG_DATE, UPD_DATE) '
                        'VALUES (%s,%s,%s,0,%s,%s,%s,NULL)', (seq2, ko, vi, CAT, 'Y', now))
            ins2 += 1

        # 4) 물음표 중복 정리
        upd2 = 0
        for ko, (s, vi) in dic.items():
            if vi and vi.endswith('?') and '?' not in ko and ko.endswith('까'):
                bak['dict'].append((s, vi))
                cur.execute('UPDATE DOI_I18N_DICT SET VI_WORD=%s, UPD_DATE=%s WHERE SEQ=%s', (vi[:-1], now, s))
                upd2 += 1

        cur.execute('SELECT COUNT(*) FROM DOI_I18N WHERE USE_YN=%s', ('Y',))
        n_full = cur.fetchone()[0]
        cur.execute('SELECT COUNT(*) FROM DOI_I18N_DICT WHERE USE_YN=%s', ('Y',))
        n_dict = cur.fetchone()[0]
        print(f'문장 신규 {ins1} / 문장 수정 {upd1} / 단어 조각 신규 {ins2} / 물음표 정리 {upd2} → 문장 {n_full} · 단어 {n_dict}')
        if commit:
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
