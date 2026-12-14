class_name BattingLine
extends RefCounted
## 타자 기본 기록 라인 (시즌/통산 공용). 비율 지표는 저장하지 않고 항상 원시 카운트에서 계산한다.

const FIELDS: PackedStringArray = [
	"g", "pa", "ab", "h", "doubles", "triples", "hr", "rbi", "r",
	"bb", "hbp", "so", "sb", "cs", "e", "sf", "sh", "gidp",
]

var g: int = 0
var pa: int = 0
var ab: int = 0
var h: int = 0
var doubles: int = 0
var triples: int = 0
var hr: int = 0
var rbi: int = 0
var r: int = 0
var bb: int = 0
var hbp: int = 0
var so: int = 0
var sb: int = 0
var cs: int = 0
var e: int = 0
var sf: int = 0
var sh: int = 0
var gidp: int = 0


func singles() -> int:
	return h - doubles - triples - hr


func total_bases() -> int:
	return singles() + doubles * 2 + triples * 3 + hr * 4


func avg() -> float:
	return float(h) / float(ab) if ab > 0 else 0.0


func obp() -> float:
	var denom: int = ab + bb + hbp + sf
	return float(h + bb + hbp) / float(denom) if denom > 0 else 0.0


func slg() -> float:
	return float(total_bases()) / float(ab) if ab > 0 else 0.0


func ops() -> float:
	return obp() + slg()


func babip() -> float:
	var denom: int = ab - so - hr + sf
	return float(h - hr) / float(denom) if denom > 0 else 0.0


func add(other: BattingLine) -> void:
	for f: String in FIELDS:
		set(f, int(get(f)) + int(other.get(f)))


func to_dict() -> Dictionary:
	var d: Dictionary = {}
	for f: String in FIELDS:
		d[f] = int(get(f))
	return d


static func from_dict(d: Dictionary) -> BattingLine:
	var line: BattingLine = BattingLine.new()
	for f: String in FIELDS:
		line.set(f, int(d.get(f, 0)))
	return line
