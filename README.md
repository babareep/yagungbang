# ⚾ 야구방 (Yagungbang) — KBO 3D/2D 하이브리드 야구 시뮬레이션

**Godot 4.7 (GDScript)** 기반의 KBO 리그 3D/2D 하이브리드 모바일 야구 시뮬레이션 게임입니다.  
투수 vs 타자 대결 인게임은 **3D 정밀 조작(투수 숄더뷰 & 타자 PCI 정밀 타격 + 타격 후 광각 야수 토큰·송구 트래킹)** 으로, 구단 운영·세이버메트릭스·스피리츠 육성 커리어·선택지형 시나리오는 쾌적한 **2D 방송형 UI** 로 구현했습니다.

---

## 🎮 게임 모드 (2대 핵심 모드)

### 1. 감독 모드 (GM + 매니저)
* **KBO 리그 규정 완비:** 10개 구단, 정규시즌 144경기(총 720경기, 월요일 휴식), 연장 최대 11회(무승부), 파크팩터 `1.00` 통일 구장 규격
* **KBO 리얼 외국인 3+1 제도:**
  * 일반 외국인 최대 3명 (동일 포지션 최대 2명, 신규 \$100만 상한, 합산 샐러리캡 \$400만, 시즌 교체 최대 2회, **8월 15일 포스트시즌 등록 마감**)
  * **단기 부상 대체 외국인:** 6주(42일)+ 장기 부상 시 정규 교체 횟수 미차감 영입(월 \$10만 상한), 원소속 복귀 시 `계약 종료(교체 0)` vs `정식 전환(교체 1)` 선택
  * **아시아쿼터 (2026 규정):** 아시아/호주 국적 추가 1명(신규 \$20만, 재계약 +\$10만/년, 연 1회 교체) → 총 4명 동시 출장
  * 스카우팅 리포트 오차(복권 요소) + KBO 적응도/향수병/태업 리스크
* **라인업 & 로테이션 직접 편성:** `라인업 & 로테이션` 탭에서 **1~9번 타순·수비 포지션·벤치 교체·5선발 로테이션 순서·불펜 보직(CL/SU/RP/LR)·선수별 투구/타격폼**을 직접 편성하고 실제 시뮬레이션·3D 경기·세이브에 즉시 반영
* **1·2군 로스터 & 동시 스왑 UI:** 1군 29명 등록 / 27명 출장, 말소 후 **10일 재등록 제한 카운트다운**, 2군(퓨처스리그) 자동 육성, 원클릭 1:1 동시 스왑
* **프런트 오피스 & 포스트시즌:** 트레이드(AI 구단 니즈/가치 평가), FA 시장(A/B/C 등급 보상선수·보상금 + 비딩), 신인 드래프트, 구단 재정, **와일드카드~한국시리즈 토너먼트**, MVP·신인왕·골든글러브 시상식, 다년차 시즌 이월
* **경기 개입 3종 & 조건부 인게임 작전:** `3D 직접 풀 매치(상황별 조건부 대타/대주자/도루/고의사구/전진수비/투수교체 + 주자 3D 진루 애니메이션)` / `작전 관전` / `고속 시뮬레이션(1/7/30일)`

### 2. 커리어 모드 (프로야구 스피리츠 '스피리츠' 스타일)
* **입단 분기 시나리오:** 캐릭터 생성 → 신인 드래프트 → 지명 수락(프로 2군 출발) 또는 **지명 포기 후 대학 진학(2학년 수료 얼리 드래프트 / 4년제 대졸 재도전)**
* **스피리츠 육성 루프:** 컨디션(5단계: 절호조~절부진) & 체력 관리, 주간 연습 카드 5종(대성공 판정), **4종 스피리츠 경험치(근력·민첩·기술·정신)** 로 능력치 및 **특수능력(`찬스◎`, `파워히터`, `광각타법`, `탈삼진`, `핀포인트 제구` 등)** 습득
* **투구폼 5종 & 타격폼 5종:** `오버핸드/쓰리쿼터/사이드암/언더핸드/노와인드업` 및 `스탠다드/오픈/클로즈드/하이 레그킥/크라우칭` 선택·교정 가능 (실제 3D 스켈레톤 포즈·릴리즈 타점·물리 보정 반영)
* **3D 본인 타석/등판 & 경기 미션:** 본인 타석/등판만 3D 정밀 조작으로 플레이 후 커리어 기록 자동 누적 및 경기 미션 달성 보너스 지급
* **능동적 이슈 유발 메뉴 5종:** `공개 트레이드 요구`, `연봉 협상 결렬 및 훈련 보이콧(태업)`, `고의 빈볼·벤치클리어링`, `심판 오심 격렬 항의(퇴장 각오)`, `선수노조 파업 주도`

---

## 🛠️ 기술 스택 (Tech Stack)

| 구분 | 기술 / 도구 | 설명 |
|---|---|---|
| **게임 엔진** | **Godot Engine 4.7.2-stable** | `Mobile` 렌더러 (Vulkan/Metal), ETC2/ASTC 텍스처 압축, 가로 1280×720 반응형 `expand` |
| **개발 언어** | **GDScript (정적 타이핑)** | 전체 스크립트 엄격한 정적 타이핑(`var x: Type`, `-> ReturnType`) 적용 |
| **3D / 에셋 아키텍처** | **CC0 외부 `.glb` + VisualSlot** | CC0 Kenney Mini Characters `.glb` (`Skeleton3D` 본 포징 + 야구 장비 부착) 기본 탑재 + 커스텀 `.glb`/`.gltf` 무수정 교체 슬롯 |
| **오디오 엔진** | **프로시저럴 WAV 신시사이저** | 외부 파일 없이 `AudioStreamWAV` 실시간 합성 (`SoundManager` — 배트 크랙, 미트음, 관중 함성, 팡파르 등) |
| **데이터 저장 / 플러그인** | **자체 GDScript 애드온 3종** | `kbo_data_store` (GZIP 압축 JSON 5슬롯 세이브/로드), `kbo_stat_charts` (레이더 차트), `mobile_touch_debugger` |
| **시나리오 엔진** | **JSON 데이터 기반 엔진** | `res://data/events/*.json` 자동 스캔 로드, FM/로그라이크 스타일 선택지 팝업 |
| **세이버메트릭스 엔진** | **커스텀 수학/통계 엔진** | `OBP / SLG / OPS / BABIP / wOBA / wRC+ / WAR`, `WHIP / K9 / BB9 / HR9 / FIP / ERA+ / WAR` |
| **CI / 컨테이너** | **Docker · Docker Compose · GitHub Actions** | Ubuntu 24.04 + Godot 4.7.2 Headless 기반 Phase 1~7 전수 자동 테스트 파이프라인 (300+ Assertions) |

---

## 💻 개발 환경 (Development Environment)

* **OS:** Windows 10/11 (x64) / Linux (Docker Headless CI)
* **Godot Engine:** `v4.7.2-stable` (`Mobile` 렌더러)
* **타겟 플랫폼:** Android (`arm64-v8a`, Immersive Mode), iOS, Windows Desktop (마우스 터치 에뮬레이션 지원)
* **형상 관리:** Git + GitHub CLI (`gh`)

---

## 🚀 로컬 실행 방법

1. [Godot Engine 4.7.2-stable](https://godotengine.org/) 설치
2. 저장소 클론:
   ```bash
   git clone https://github.com/babareep/yagungbang.git
   cd yagungbang
   ```
3. Godot 4.7 에디터에서 `project.godot`을 열고 **F5**로 실행합니다.
   * PC에서도 `emulate_touch_from_mouse=true` 설정으로 모바일 터치 드래그(PCI 조준) 및 홀드/릴리즈(투구) 조작을 그대로 테스트할 수 있습니다.

---

## 🐳 Docker로 자동 테스트 실행 (Headless CI)

로컬에 Godot를 설치하지 않고도 Docker 환경에서 Phase 1~7 전체 헤드리스 자동 검증 스위트(300+개 테스트 케이스)를 실행할 수 있습니다.

```bash
# Docker Compose로 전체 테스트 스위트 실행
docker compose run --rm test
```

또는 단독 Docker 명령어로 실행:

```bash
docker build -t yagungbang-test .
docker run --rm yagungbang-test
```

---

## 📁 프로젝트 구조

```text
yagungbang/
├── project.godot                   # Godot 4.7 프로젝트 설정, Autoload, Mobile 렌더러, 플러그인 활성화
├── export_presets.cfg              # Android (ARM64) / iOS Export 프리셋
├── Dockerfile / docker-compose.yml # Godot 4.7.2 헤드리스 테스트 컨테이너 환경
├── .github/workflows/ci.yml        # GitHub Actions 자동 검증 워크플로우
├── addons/
│   ├── kbo_data_store/             # GZIP 압축 JSON 다중 슬롯 저장/조회 플러그인
│   ├── kbo_stat_charts/            # 2D 레이더 차트 커스텀 컨트롤 플러그인
│   └── mobile_touch_debugger/      # 모바일 터치/드래그 디버거 오버레이 플러그인
├── assets/models/                  # 외부 .glb/.gltf 캐릭터·구장 교체 슬롯 및 가이드(README.md)
├── data/events/                    # JSON 선택지형 시나리오 4대 카테고리 (경기/외국인/노사/커리어)
├── scenes/
│   ├── match3d/                    # 3D 투타 대결 메인 씬
│   ├── visual_slots/               # 외부 3D 모델 교체용 슬롯 씬
│   ├── ui/                         # 로비(2모드), 감독 대시보드, 커리어 대시보드 씬
│   └── tests/                      # Phase 1~6 자동 테스트 씬
└── scripts/
    ├── core/                       # Autoload (GameConfig, EventBus, GameSession, SoundManager, SaveManager)
    ├── data/                       # PlayerData, TeamData, PitchTypeData, BattingLine, PitchingLine
    ├── match3d/                    # 3D 물리, 숄더뷰 카메라, 야수 토큰·송구 트래커, 방송형 HUD
    ├── sim/                        # 로스터, 144G 스케줄러, 고속 시뮬, 세이버메트릭스, 외국인 3+1, 포스트시즌, 커리어, 시나리오
    ├── ui/                         # Broadcast Navy & Gold 테마 및 모든 2D 운영/커리어 UI
    └── tests/                      # Phase 1~6 단위 및 통합 테스트 스크립트
```

---

## 🎨 외부 3D 모델 교체 가이드

게임 로직은 특정 3D 메시 노드에 하드코딩되지 않고 `VisualSlot` 인터페이스로 완전히 분리되어 있습니다.  
외부 `.glb`/`.gltf` 캐릭터 또는 야구장 모델로 교체하는 방법은 [`assets/models/README.md`](assets/models/README.md)를 참고하세요.
