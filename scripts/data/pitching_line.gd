class_name PitchingLine
extends RefCounted
## 투수 기본 기록 라인 (시즌/통산 공용). 이닝은 아웃카운트(outs) 정수로 저장해 부동소수 오차를 방지한다.

const FIELDS: PackedStringArray = [
	"g", "gs", "outs", "w", "l", "sv", "hld", "h", "hr",
	"bb", "hbp", "so", "r", "er", "bf", "pitches",
]

var g: int = 0
var gs: int = 0
var outs: int = 0
var w: int = 0
var l: int = 0
var sv: int = 0
var hld: int = 0
var h: int = 0
var hr: int = 0
var bb: int = 0
var hbp: int = 0
var so: int = 0
var r: int = 0
var er: int = 0
var bf: int = 0
var pitches: int = 0


func ip() -> float:
	return float(outs) / 3.0


## KBO 표기식 이닝 문자열 (예: 6이닝 2아웃 -> "6 2/3")
func ip_display() -> String:
	var whole: int = outs / 3
	var rem: int = outs % 3
	if rem == 0:
		return str(whole)
	return "%d %d/3" % [whole, rem]


func era() -> float:
	return float(er) * 9.0 / ip() if outs > 0 else 0.0


func whip() -> float:
	return float(bb + h) / ip() if outs > 0 else 0.0


func k9() -> float:
	return float(so) * 9.0 / ip() if outs > 0 else 0.0


func bb9() -> float:
	return float(bb) * 9.0 / ip() if outs > 0 else 0.0


func hr9() -> float:
	return float(hr) * 9.0 / ip() if outs > 0 else 0.0


func add(other: PitchingLine) -> void:
	for f: String in FIELDS:
		set(f, int(get(f)) + int(other.get(f)))


func to_dict() -> Dictionary:
	var d: Dictionary = {}
	for f: String in FIELDS:
		d[f] = int(get(f))
	return d


static func from_dict(d: Dictionary) -> PitchingLine:
	var line: PitchingLine = PitchingLine.new()
	for f: String in FIELDS:
		line.set(f, int(d.get(f, 0)))
	return line
