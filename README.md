# 온기

오늘의 작은 선행을 사진·영상으로 남기고 하트로 응원하는 사이트. 정적 프론트(public/) + Supabase(Auth/DB/Storage) + Cloudflare Workers 정적 배포.
웹툰넷과는 별개의 사이트입니다. 저장소, 도메인, Supabase 프로젝트를 섞지 않습니다.

- `public/config.js` 의 url/key가 비면 이 브라우저에만 저장되는 데모 모드로 동작합니다.
- `db/schema.sql`: 테이블, RLS, 저장소(deeds, 파일당 50MB), 하루 5개 제한, 신고 3건 자동 숨김.
- 관리자 지정: Supabase SQL Editor에서 `update public.profiles set is_admin = true where id = '<사용자 uuid>';`
- AI 금지: 올릴 때 동의 체크(DB에서도 강제) + 파일 속 AI 생성 표시 검사(브라우저) + 신고 + 관리자 확인. 표시 없는 AI 결과물은 기술로 완벽히 못 막습니다.
- 사진은 올리기 전에 긴 변 1600px JPEG로 줄여 저장 공간을 아낍니다. 영상은 50MB, 60초 이하.
