class_name UiIcons
extends RefCounted
## 능력치와 버튼에 쓰는 선 아이콘 모음 (24x24 SVG). 버튼은 글자를 보고 알맞은 아이콘을 고른다.

const PATHS: Dictionary = {
	# 능력치
	"velocity": "<path d='M4 17a8.5 8.5 0 1 1 16 0'/><path d='M12 15l5-6'/><circle cx='12' cy='15' r='1.6' fill='#fff'/>",
	"control": "<circle cx='12' cy='12' r='8'/><circle cx='12' cy='12' r='2.5' fill='#fff'/><path d='M12 1.5v5M12 17.5v5M1.5 12h5M17.5 12h5'/>",
	"stuff": "<path d='M12 2c1 4 6 6 6 12a6 6 0 0 1-12 0c0-3 1.500-4.500 3-6 0 2 .5 3 1.500 3.500C11.500 9 10.500 5 12 2z'/>",
	"movement": "<path d='M3 5c9 0 14 4 15 13'/><path d='M13.500 15.500L18 20l3.500-5.500'/><circle cx='4' cy='5' r='1.8' fill='#fff'/>",
	"stamina": "<path d='M12 20.500C4 15 2.500 11 3.500 7.800 4.800 4 9.500 3.500 12 7.500c2.500-4 7.200-3.500 8.500.3 1 3.200-.5 7.200-8.500 12.700z'/><path d='M6 12h3l1.500-3 2.500 5.500 1.500-2.500H18'/>",
	"composure": "<path d='M12 2.500l8 3v6c0 5-3.500 8.500-8 10-4.500-1.500-8-5-8-10v-6z'/><path d='M8.500 12l2.500 2.500 4.500-5'/>",
	"contact": "<path d='M4 20L14 10' stroke-width='3.500'/><circle cx='18' cy='6' r='3'/><path d='M14 2.500l.5 1.500M21.500 10l-1.500-.5'/>",
	"power": "<path d='M12 1.500l2.200 5.300L19.500 4l-2 5.500 5 2.500-5 2.500 2 5.500-5.300-2.800L12 22.500l-2.200-5.300L4.500 20l2-5.500-5-2.500 5-2.500-2-5.500 5.300 2.800z'/>",
	"eye": "<path d='M1.500 12C5 6.500 8.500 5 12 5s7 1.500 10.500 7C19 17.500 15.500 19 12 19s-7-1.500-10.500-7z'/><circle cx='12' cy='12' r='3' fill='#fff'/>",
	"speed": "<circle cx='15' cy='4' r='2' fill='#fff'/><path d='M8 8.500l4-1.500 3 3 4 .5M12 7l-2 6 4 3v5.500M10 13l-2 4H3.500M2 10h3M1 13.500h3'/>",
	"fielding": "<path d='M6 20c-2-3-3.500-7-3.500-10 0-2 2.500-2 3 0l.5 2V5c0-2 3-2 3 0v5-6.500c0-2 3-2 3 0V10 5c0-2 3-2 3 0v6l2-2.500c1.500-1.500 3.500 0 2.500 2C18 14 17.500 17 16 20z'/>",
	"overall": "<path d='M12 2l3 6.500 7 .8-5.200 4.800 1.400 7L12 17.600 5.800 21.100l1.400-7L2 9.300l7-.8z'/>",
	# 경기
	"ball": "<circle cx='12' cy='12' r='9'/><path d='M6 5.500c3 4 3 9 0 13M18 5.500c-3 4-3 9 0 13'/>",
	"bat": "<path d='M4.500 19.500L11 13' stroke-width='2.500'/><path d='M11 13l8-8.500' stroke-width='5'/><path d='M3 18l3 3'/>",
	"bunt": "<path d='M2.500 15L21 10' stroke-width='4'/><circle cx='10' cy='6' r='2.5'/>",
	"walk": "<circle cx='11' cy='4' r='2' fill='#fff'/><path d='M11 7.500V14l-3 7M11 14l4 3v4M7 12l1-3.500 3-1 3 3.500 3 1'/>",
	"infield": "<path d='M12 4l8 8-8 8-8-8z'/><path d='M12 9v7M9 13l3 3 3-3'/>",
	"stadium": "<path d='M12 21L2.500 10.500C7 4 17 4 21.500 10.500z'/><path d='M12 21l-4-4.500 4-4.500 4 4.500z'/>",
	"glove": "<path d='M6 20c-2-3-3.500-7-3.500-10 0-2 2.500-2 3 0l.5 2V5c0-2 3-2 3 0v5-6.500c0-2 3-2 3 0V10 5c0-2 3-2 3 0v6l2-2.500c1.500-1.500 3.500 0 2.500 2C18 14 17.500 17 16 20z'/>",
	"flag": "<path d='M5 22V3M5 4h13l-3 4 3 4H5'/>",
	# 메뉴
	"back": "<path d='M20 12H5M11 5l-7 7 7 7'/>",
	"next": "<path d='M4 12h15M13 5l7 7-7 7'/>",
	"menu": "<path d='M4 6h16M4 12h16M4 18h16'/>",
	"settings": "<circle cx='12' cy='12' r='3.2'/><path d='M12 2.8v2.4M12 18.8v2.4M2.8 12h2.4M18.8 12h2.4M5.5 5.5l1.7 1.7M16.8 16.8l1.7 1.7M18.5 5.5l-1.7 1.7M7.2 16.8l-1.7 1.7'/>",
	"close": "<path d='M5 5l14 14M19 5L5 19'/>",
	"check": "<path d='M4 13l5 5L20 6' stroke-width='3'/>",
	"play": "<path d='M7 4l13 8-13 8z' fill='#fff'/>",
	"skip": "<path d='M3 5l8 7-8 7zM12 5l8 7-8 7z' fill='#fff'/>",
	"calendar": "<rect x='3' y='5' width='18' height='16' rx='2'/><path d='M3 10h18M8 2.500v5M16 2.500v5M9 15.500h6M12.500 13l2.500 2.500-2.500 2.500'/>",
	"help": "<circle cx='12' cy='12' r='9.5'/><path d='M9 9.200a3 3 0 1 1 4.200 2.800c-.8.4-1.200 1-1.200 1.800v1.200'/><circle cx='12' cy='18' r='1.300' fill='#fff'/>",
	"shop": "<path d='M3 10l2-6h14l2 6M4 13v7h16v-7M9 20v-6h6v6M3 10a3 3 0 0 0 6 0a3 3 0 0 0 6 0a3 3 0 0 0 6 0M9 10l1-6M15 10l-1-6'/>",
	"save": "<path d='M4 4h13l3 3v13H4zM8 4v5h7V4M7 20v-7h10v7'/>",
	"home": "<path d='M3 11.500L12 4l9 7.500M5.500 10v10h5v-6h3v6h5V10'/>",
	"person": "<circle cx='12' cy='7.500' r='4'/><path d='M4 21c.5-5 3.500-7.500 8-7.500s7.500 2.500 8 7.500'/>",
	"people": "<circle cx='8.500' cy='8' r='3.5'/><path d='M2 20c.4-4.500 2.800-6.500 6.500-6.500S14.600 15.500 15 20M16 5a3.500 3.500 0 0 1 0 6.500M18 14c2.500.8 3.800 2.800 4 6'/>",
	"megaphone": "<path d='M3 10v4h4l10 5V5L7 10zM7 14l1.500 6h3L10 15.500M20 9.500c1.500 1.500 1.500 3.500 0 5'/>",
	"contract": "<path d='M6 2.500h9l4 4V21.500H6zM9.500 8h4M9.500 12h6M9 17.500c1.500-2.500 2.500-2 3 0 1-1 2-1 3.500 0'/>",
	"swap": "<path d='M4 8h15M15 4l4 4-4 4M20 16H5M9 12l-4 4 4 4'/>",
	"exit": "<path d='M10 3H4v18h6M9 12h12M16.500 7.500L21 12l-4.500 4.500'/>",
	"sound": "<path d='M3 9.500v5h4l5 4.500V5L7 9.500zM15.500 9c1.500 2 1.500 4 0 6M18.500 6.500c3 3.500 3 7.500 0 11'/>",
	"mute": "<path d='M3 9.500v5h4l5 4.500V5L7 9.500zM16 9.500l5 5M21 9.500l-5 5'/>",
	"gym": "<path d='M7 12h10' stroke-width='3'/><path d='M5.500 6.500v11M18.500 6.500v11' stroke-width='3.5'/><path d='M2.500 9.500v5M21.500 9.500v5' stroke-width='2.5'/>",
	"school": "<path d='M1.500 9.500L12 5l10.500 4.500L12 14zM6 12v5c3.500 2.500 8.500 2.500 12 0v-5M22 10v6'/>",
	"trophy": "<path d='M7 3h10v7a5 5 0 0 1-10 0zM7 5H3c0 4 1.500 6 4.500 6M17 5h4c0 4-1.500 6-4.500 6M12 15v4M8 21h8'/>",
	"refresh": "<path d='M20 11a8 8 0 1 0-2 6.500M20.500 5v6h-6'/>",
	"up": "<path d='M12 20V5M5 11l7-7 7 7'/>",
	"down": "<path d='M12 4v15M5 13l7 7 7-7'/>",
	"chart": "<path d='M3 21h18M6 17v-5M11 17V7M16 17v-7M20 17V4' stroke-width='2.5'/>",
	"sort": "<path d='M4 6h16M4 12h11M4 18h6'/>",
	"trash": "<path d='M4 6.500h16M9 6.500V3.500h6v3M6 6.500l1 14h10l1-14M10 10.500v6M14 10.500v6'/>",
	"spark": "<path d='M12 2c.8 6 3.500 9 10 10-6.500 1-9.200 4-10 10-.8-6-3.500-9-10-10 6.500-1 9.200-4 10-10z'/>",
	"energy": "<path d='M13.500 1.500L4 13.500h6.500L9 22.500 19.500 10H13z' fill='#fff'/>",
	"dice": "<rect x='3.500' y='3.500' width='17' height='17' rx='3'/><g fill='#fff' stroke='none'><circle cx='8' cy='8' r='1.7'/><circle cx='16' cy='8' r='1.7'/><circle cx='12' cy='12' r='1.7'/><circle cx='8' cy='16' r='1.7'/><circle cx='16' cy='16' r='1.7'/></g>",
}

## [버튼 글자에 들어 있는 말, 아이콘]. 위에서부터 처음 맞는 것을 쓴다.
const WORDS: Array[Array] = [
	["원툴", "up"], ["구종 수집가", "movement"], ["연습벌레", "gym"], ["승부사", "composure"], ["대기만성", "next"], ["조기 완성", "spark"],
	["오버핸드", "up"], ["쓰리쿼터", "ball"], ["사이드암", "swap"], ["언더핸드", "down"], ["노와인드업", "velocity"],
	["강속구", "velocity"], ["장타", "power"], ["정교함", "contact"], ["발과 수비", "speed"],
	["마무리", "composure"], ["셋업", "ball"], ["중간", "ball"], ["롱릴리프", "stamina"], ["구원", "composure"],
	["포수", "glove"], ["루수", "infield"], ["유격수", "infield"], ["익수", "stadium"], ["스탠", "bat"], ["레그킥", "up"], ["크라우칭", "down"], ["견수", "stadium"], ["동료", "people"],
	["그만", "close"], ["전국대학", "trophy"],
	["진루", "speed"], ["귀루", "back"],
	["뒤로", "back"], ["닫기", "close"], ["취소", "close"], ["메뉴", "menu"], ["설정", "settings"], ["로비", "home"],
	["고의사구", "walk"], ["전진", "infield"], ["대주자", "speed"], ["도루", "speed"], ["대타", "bat"],
	["투수로", "glove"], ["타자로", "bat"], ["강공", "power"], ["포수에게", "glove"],
	["포스트시즌", "trophy"], ["한국시리즈", "trophy"], ["대회", "trophy"], ["시리즈", "trophy"],
	["선수 상점", "shop"], ["자동 훈련", "gym"], ["실전 챌린지","trophy"], ["성장 기록","trophy"], ["경기 일정","calendar"], ["스킵", "skip"], ["배속", "skip"], ["자동", "skip"], ["관전", "eye"],
	["30일", "calendar"], ["7일", "calendar"], ["1일", "calendar"], ["다음 날", "calendar"], ["마치기", "check"], ["차기 시즌", "calendar"],
	["이어하기", "play"], ["계속", "play"], ["저장", "save"], ["도움말", "help"], ["불러오기", "save"], ["삭제", "trash"], ["방출", "trash"],
	["종료", "exit"], ["나가기", "exit"], ["보이콧", "exit"], ["미션", "flag"], ["SFX", "sound"], ["OFF", "mute"],
	["우리 팀", "trophy"], ["내 정보", "person"], ["특수능력", "spark"], ["습득", "spark"], ["이슈", "megaphone"], ["항의", "megaphone"], ["파업", "people"], ["벤치클리어링", "power"],
	["트레이드", "swap"], ["교체", "swap"], ["스왑", "swap"], ["전환", "swap"], ["범위", "swap"],
	["지명 구단", "contract"], ["대학", "school"], ["드래프트", "flag"], ["지명", "flag"],
	["계약", "contract"], ["입찰", "contract"], ["영입", "contract"], ["입단", "contract"],
	["세이버", "chart"], ["정렬", "sort"], ["위로", "up"], ["콜업", "up"], ["아래", "down"], ["말소", "down"],
	["다시 뽑기", "dice"], ["갱신", "refresh"], ["생성", "refresh"], ["복귀", "refresh"], ["후보", "people"],
	["자유 타격","bat"], ["헬스장", "gym"], ["들기", "gym"], ["불펜", "glove"], ["기술 훈련", "control"], ["구종", "movement"], ["배팅 케이지", "contact"],
	["경기", "stadium"], ["직접 플레이", "stadium"], ["훈련", "gym"], ["시즌", "calendar"], ["커리어", "person"],
	["타격폼", "bat"], ["투구폼", "ball"], ["던지기", "ball"], ["투구", "ball"], ["지금!", "ball"], ["투수", "ball"], ["타자", "bat"],
	["구속", "velocity"], ["제구", "control"], ["구위", "stuff"], ["변화", "movement"], ["체력", "stamina"], ["위기", "composure"], ["클러치", "composure"],
	["컨택", "contact"], ["파워", "power"], ["선구", "eye"], ["주루", "speed"], ["수비", "fielding"], ["종합", "overall"],
	["번트", "bunt"], ["선발", "ball"], ["다음", "next"], ["시작", "play"], ["적용", "check"], ["편성", "check"],
]

static var _cache: Dictionary = {}


static func get_icon(kind: String) -> Texture2D:
	if not _cache.has(kind):
		var img := Image.new()
		img.load_svg_from_string("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' width='24' height='24' fill='none' stroke='#fff' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'>%s</svg>" % PATHS[kind], 4.0)
		img.generate_mipmaps()
		_cache[kind] = ImageTexture.create_from_image(img)
	return _cache[kind]


## 글자에 맞는 아이콘 이름. 없으면 빈 글자. 설명은 빼고 제목(첫 줄, | 앞)만 본다.
static func kind_for(text: String) -> String:
	var title: String = text.get_slice("\n", 0).get_slice("|", 0)
	for pair: Array in WORDS:
		if title.contains(pair[0]):
			return pair[1]
	return ""


const GAP: float = 4.0
const SPACE_ONLY: String = "-" # 그림은 화면이 직접 그리고 자리만 비워 둔다


## 버튼 글자를 바꾸고 아이콘도 맞춘다.
static func set_text(btn: Button, text: String, kind: String = "") -> void:
	btn.text = text
	btn.set_meta("icon_kind", kind if not kind.is_empty() else kind_for(text))
	_layout(btn)


## 아이콘을 글자 바로 위에 붙여 둘을 한 덩어리로 가운데에 놓는다. px가 0이면 버튼 크기에 맞춘다.
static func style(btn: Button, px: int) -> void:
	btn.set_meta("icon_px", px)
	if not btn.resized.is_connected(_layout.bind(btn)):
		btn.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		btn.resized.connect(_layout.bind(btn))
		btn.theme_changed.connect(_layout.bind(btn)) # 버튼 모양이나 글씨 크기가 바뀌어도 자리를 다시 잡는다
		btn.draw.connect(_draw_icon.bind(btn))
	_layout(btn)


## 그림을 직접 그리는 버튼: 글자 위에 px만큼 자리만 비운다
static func reserve(btn: Button, px: int) -> void:
	btn.set_meta("icon_kind", SPACE_ONLY if px > 0 else "")
	style(btn, px)


static func _icon_px(btn: Button) -> float:
	if btn.has_meta("cover"): return maxf(44,btn.size.y-124)
	var px: float = btn.get_meta("icon_px", 0)
	return px if px > 0.0 else clampf(minf(btn.size.y * 0.30, btn.size.x * 0.45), 44.0, 110.0)


static func _layout(btn: Button) -> void:
	var has_icon: bool = not String(btn.get_meta("icon_kind", "")).is_empty()
	for st: String in ["normal", "hover", "pressed", "disabled"]:
		if btn.has_theme_stylebox_override(st):
			var box: StyleBox = btn.get_theme_stylebox(st)
			var top: float = box.get_margin(SIDE_BOTTOM) + (_icon_px(btn) + GAP if has_icon else 0.0)
			if not is_equal_approx(box.content_margin_top, top): # 값을 바꾸면 theme_changed가 다시 온다
				box.content_margin_top = top
	btn.queue_redraw()


static func _draw_icon(btn: Button) -> void:
	if btn.has_meta("cover"): return
	var kind: String = btn.get_meta("icon_kind", "")
	if PATHS.has(kind):
		var tint: Color = btn.get_meta("icon_color", Color.WHITE) # 밝은 버튼에서는 아이콘을 어둡게 칠한다
		tint.a = 0.35 if btn.disabled else 1.0
		btn.draw_texture_rect(get_icon(kind), icon_rect(btn), false, tint)


## 글자 바로 위, 아이콘이 들어갈 자리
static func icon_rect(btn: Button) -> Rect2:
	var px: float = _icon_px(btn)
	var text_h: float = btn.get_theme_font("font").get_multiline_string_size(btn.text, HORIZONTAL_ALIGNMENT_CENTER, -1, btn.get_theme_font_size("font_size")).y
	return Rect2((btn.size.x - px) / 2.0, (btn.size.y - px - GAP - text_h) / 2.0, px, px)


## 능력치 이름 옆 등에 놓는 그림
static func make_rect(kind: String, px: int, col: Color = Color.WHITE) -> TextureRect:
	var r := TextureRect.new()
	r.texture = get_icon(kind)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(px, px)
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.modulate = col
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
