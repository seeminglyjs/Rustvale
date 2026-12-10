# 에셋 출처

| 폴더 | 내용 | 출처 | 라이선스 |
|---|---|---|---|
| `source/isometric-village-builder` | 집 3종, 나무, 땅 타일, 돌담, 바위, 상자, 가로등 | khaledpng, "Isometric Village Builder" — https://opengameart.org/content/isometric-village-builder | CC0 |
| `source/pixelfx` | 작업 임펙트 시트 (`impacts/hit-spark`, `impacts/blunt-hit`, `spawn/poof` 를 렌더한 것) | patch-gg/pixelfx — https://github.com/patch-gg/pixelfx | MIT (`source/pixelfx/LICENSE`, `NOTICE.md`) |
| `source/cuddle-bug-apocalypse` | 생존자 캐릭터 (서기·걷기·찌르기, 4방향, 32x32) | cuddle bug, "Apocalypse Asset Pack" — https://cuddle-bug.itch.io/apocalypse | 상업적 사용·수정 가능, **재배포 금지** (`readme.txt`). 원본과 만든 시트(`sprites/person_*.png`)는 저장소에 올리지 않는다 |

`sprites/` 의 PNG는 `python -I tools/build_sprites.py` 로 위 원본을 가공하거나 직접 그려서 만든다.
건물(쉼터, 고철 작업장, 폐건물, 빗물 수집기, 텃밭, 장작 패는 곳), 난로는 원본 없이 스크립트로 그린 것이다.
생존자는 위 캐릭터를 `build_sprites.py` 가 직업·성별·머리색별로 다시 칠해서 만든다 (원본을 받아 `source/cuddle-bug-apocalypse` 에 넣어야 한다).
원본 에셋에서 온 것은 땅 타일, 나무, 잔해 더미, 상자, 가로등이다.
