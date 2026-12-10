# Rustvale 작업 규칙

## 그림(디자인 요소)

- **새 디자인 요소는 블렌더로 만든다.** 바위·소품·건물처럼 새로 그리는 것은 `tools/blender_props.py` 에 모델을 추가해 렌더하고,
  `tools/build_sprites.py` 의 `from_render` / `prop_sprite` 로 픽셀 그림으로 줄여 쓴다. 렌더는 `assets/source/own/` 에 둔다.
  - 블렌더 실행: `"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/blender_props.py -- assets/source/own`
  - **작업 PC 에 블렌더가 없으면 설치를 제안한다.** (말없이 손으로 그리는 방식으로 돌아가지 않는다.)
  - 예외: 사람 캐릭터는 블렌더로 줄이면 뭉개져서 지금의 픽셀 캐릭터를 쓴다 (2026-12 시험 결과).
- **질감 점검은 항상 한다.** 그림을 만들거나 고친 뒤에는 매번
  1. 4배 이상 확대해서 돌·나무·쇠 같은 재질의 결이 살아 있는지, 밋밋하거나 뭉개지지 않았는지 보고,
  2. 나무·건물·사람 옆에 놓아 크기와 색·질감이 따로 놀지 않는지 보고,
  3. 게임 화면에 넣어 확인한 뒤에 끝낸다.
