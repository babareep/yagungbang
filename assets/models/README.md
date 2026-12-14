# 외부 3D 에셋(.glb / .gltf) 교체 가이드

이 프로젝트는 게임 로직과 3D 시각 메시를 완전히 분리한 **VisualSlot 아키텍처**를 사용합니다.

## 1. 캐릭터 모델 교체 (`CharacterVisualSlot`)
- 대상 씬: `res://scenes/visual_slots/character_visual_slot.tscn`
- 교체 방법:
  1. `.glb` 또는 `.gltf` 파일을 `res://assets/models/characters/`에 배치 후 Godot에서 씬(.tscn)으로 저장하거나 직접 `PackedScene`으로 사용합니다.
  2. `CharacterVisualSlot`의 `custom_model_scene` 속성에 해당 씬을 지정(또는 `set_custom_model(packed_scene)` 호출)합니다.
- 권장 표준 노드/애니메이션 규격:
  - `AnimationPlayer` 애니메이션 이름: `idle`, `windup`, `release`, `swing`, `bunt`
  - 소켓 `Marker3D` 이름: `ReleasePoint`(투수 릴리즈 지점), `BatPoint`(타자 임팩트 지점)

## 2. 야구장 모델 교체 (`StadiumVisualSlot`)
- 대상 씬: `res://scenes/visual_slots/stadium_visual_slot.tscn`
- 교체 방법: `custom_stadium_scene`에 `.glb`/`.gltf` 기반 씬 할당.
- 좌표계 규격 (KBO 파크팩터 1.00 통일):
  - 홈플레이트: `(0, 0, 0)`
  - 투수 마운드: `(0, 0.25, -18.44)`
  - 좌/우 폴대: `98m`, 좌중/우중: `115m`, 중앙 펜스: `122m`, 펜스 높이: `3.0m`
