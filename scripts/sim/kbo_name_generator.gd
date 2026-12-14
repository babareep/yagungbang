class_name KboNameGenerator
extends RefCounted
## 가상 선수 이름 생성기 (국내 / 일반 외국인 / 아시아쿼터). 실존 인물과의 일치는 의도하지 않는다.

const SURNAMES: PackedStringArray = [
	"김", "이", "박", "최", "정", "강", "조", "윤", "장", "임", "한", "오", "서", "신", "권",
	"황", "안", "송", "전", "홍", "유", "고", "문", "양", "손", "배", "백", "허", "노", "하",
]
const GIVEN_FIRST: PackedStringArray = [
	"민", "준", "서", "도", "현", "지", "우", "재", "성", "태", "승", "동", "영", "정", "진",
	"상", "한", "기", "석", "용", "원", "형", "찬", "호", "규", "건", "윤", "시", "주", "종",
]
const GIVEN_SECOND: PackedStringArray = [
	"혁", "호", "준", "우", "민", "현", "석", "수", "영", "훈", "진", "빈", "재", "원", "규",
	"찬", "범", "성", "율", "열", "환", "기", "욱", "택", "용", "철", "형", "후", "선", "균",
]
const FOREIGN_FIRST: PackedStringArray = [
	"타일러", "조시", "라이언", "카일", "오스틴", "브랜든", "코디", "데릭", "에릭", "제이크",
	"로건", "메이슨", "닉", "라몬", "카를로스", "루이스", "호세", "미겔", "안드레", "마커스",
	"딜런", "헌터", "조던", "트레버", "웨스", "잭", "콜", "드류", "셰인", "브렛",
]
const FOREIGN_LAST: PackedStringArray = [
	"존슨", "스미스", "윌리엄스", "브라운", "데이비스", "밀러", "윌슨", "무어", "테일러", "앤더슨",
	"토머스", "잭슨", "화이트", "해리스", "마틴", "톰프슨", "가르시아", "마르티네스", "로드리게스", "로페즈",
	"곤잘레스", "에르난데스", "페레즈", "산체스", "라미레즈", "토레스", "리베라", "크루즈", "레예스", "모랄레스",
]
const FOREIGN_NATIONS: PackedStringArray = ["USA", "USA", "USA", "DOM", "VEN", "CUB", "MEX", "PUR", "CAN", "PAN"]

const JPN_LAST: PackedStringArray = ["다나카", "스즈키", "사토", "다카하시", "와타나베", "이토", "야마모토", "나카무라", "고바야시", "가토"]
const JPN_FIRST: PackedStringArray = ["쇼타", "유키", "다이키", "겐타", "료", "하야토", "쇼헤이", "가즈키", "소라", "렌"]
const AUS_FIRST: PackedStringArray = ["잭", "리암", "노아", "올리버", "해리슨", "쿠퍼", "루카스", "에단"]
const AUS_LAST: PackedStringArray = ["톰슨", "켈리", "라이언", "워커", "휴즈", "미첼", "베넷", "클라크"]
const TWN_LAST: PackedStringArray = ["린", "천", "황", "장", "왕", "우", "차이", "류"]
const TWN_GIVEN: PackedStringArray = ["웨이룬", "즈하오", "쥔제", "관위", "보원", "청한", "위안", "하오천"]

var _rng: RandomNumberGenerator = null


func _init(rng: RandomNumberGenerator) -> void:
	_rng = rng


func _pick(arr: PackedStringArray) -> String:
	return arr[_rng.randi_range(0, arr.size() - 1)]


func korean_name() -> String:
	return _pick(SURNAMES) + _pick(GIVEN_FIRST) + _pick(GIVEN_SECOND)


## 반환: { "name": String, "nationality": String }
func foreign_name() -> Dictionary:
	return {"name": "%s %s" % [_pick(FOREIGN_FIRST), _pick(FOREIGN_LAST)], "nationality": _pick(FOREIGN_NATIONS)}


## 아시아쿼터 (일본 / 호주 / 대만 등 아시아·호주 국적)
func asian_quota_name() -> Dictionary:
	var roll: float = _rng.randf()
	if roll < 0.5:
		return {"name": "%s %s" % [_pick(JPN_LAST), _pick(JPN_FIRST)], "nationality": "JPN"}
	elif roll < 0.78:
		return {"name": "%s %s" % [_pick(AUS_FIRST), _pick(AUS_LAST)], "nationality": "AUS"}
	return {"name": "%s %s" % [_pick(TWN_LAST), _pick(TWN_GIVEN)], "nationality": "TWN"}
