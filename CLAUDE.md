# Rustvale 작업 규칙

## 그림(디자인 요소)

- **새 디자인 요소는 블렌더로 만든다.** 바위·소품·건물처럼 새로 그리는 것은 `tools/blender_props.py` 에 모델을 추가해 렌더하고,
  `tools/build_sprites.py` 의 `from_render` / `prop_sprite` 로 픽셀 그림으로 줄여 쓴다. 렌더는 `assets/source/own/` 에 둔다.
  - 블렌더 실행: `"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/blender_props.py -- assets/source/own`
  - **작업 PC 에 블렌더가 없으면 설치를 제안한다.** (말없이 손으로 그리는 방식으로 돌아가지 않는다.)
  - 한 가지만 다시 찍으려면 뒤에 이름을 붙인다: `... -- assets/source/own rock_0 cave_1`
  - 같은 물건이 여러 번 놓이는 것(바위, 동굴 등)은 모양을 두세 가지 만들어 자리마다 섞는다.
  - 예외: 사람 캐릭터는 블렌더로 줄이면 뭉개져서 지금의 픽셀 캐릭터를 쓴다 (2026-12 시험 결과).
- **질감 점검은 항상 한다.** 그림을 만들거나 고친 뒤에는 매번
  1. 4배 이상 확대해서 돌·나무·쇠 같은 재질의 결이 살아 있는지, 밋밋하거나 뭉개지지 않았는지 보고,
  2. 나무·건물·사람 옆에 놓아 크기와 색·질감이 따로 놀지 않는지 보고,
  3. 게임 화면에 넣어 확인한 뒤에 끝낸다.

## 작업 진행

- **점검 후 이상이 없으면 묻지 말고 올린다.** 작업이 끝나면 먼저 점검(시뮬레이션, 게임 화면 확인, 그림은 위의 질감 점검)하고,
  이상이 없으면 커밋·푸시·PR·병합까지 묻지 않고 진행한다. 이상이 있거나 확인하지 못한 것이 있으면 올리기 전에 먼저 알린다.
- main 에 직접 올리지 않는다. 브랜치를 만들고 PR 을 거친다.
- 커밋과 PR 에 Claude 공동 작성자·생성 표시를 넣지 않는다.
- 게임 창을 띄워 시험하거나 시연할 때는 서브 모니터에서 한다: `godot --path . -- --screen=sub`
- 시험할 때는 새 게임으로 확인한다. 이 PC 에서 실제로 하는 게임이 있으니 저장 파일(`%APPDATA%\Godot\app_userdata\Rustvale\` 의 `save.json`, `save.bak.json`)을
  지우지 말고 시험 전에 다른 곳으로 옮겨 두었다가 끝나면 되돌린다. `backups\` 폴더는 건드리지 않는다.
- 바탕화면 바로가기는 `tools/launch.ps1` 을 돈다 (업데이트 → 에셋 가져오기 → 실행, 저장 백업). 다시 만들려면 `powershell -ExecutionPolicy Bypass -File tools\launch.ps1 -Install`.

## 에셋 라이선스

- cuddle bug "Apocalypse Asset Pack" 은 재배포 금지다. 원본(`assets/source/cuddle-bug-apocalypse/`)과
  가공한 사람 그림(`assets/sprites/person_*.png`), `docs/preview_people_sheet.png` 는 커밋하지 않는다 (.gitignore 에 있음).

## 그림 다시 만들기

- 스프라이트: `python -I tools/build_sprites.py` → `godot --path . --import`
- 글꼴: `python -I tools/build_font.py` → `godot --path . --import` (`rustvale.fnt.import` 의 `scaling_mode=1` 은 그대로 둔다)
- 설계 문서는 `docs/GDD.md`. 규칙이나 수치를 바꾸면 같이 고친다.
