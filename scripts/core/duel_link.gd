class_name DuelLink
extends Node
## 같은 와이파이의 두 휴대폰을 잇는 맞대결 연결과 규칙.
## 공 하나마다 결과만 주고받는다. 던진 공은 투수 쪽이, 스윙과 타구는 타자 쪽이 정하고 상대는 그대로 보여준다.

signal status_changed
signal started
signal lost

const PORT := 47810
const PROTOCOL := 1 # 주고받는 내용이 바뀌면 올린다. 다르면 연결하지 않는다
const EXTRA_INNINGS := 2 # 비기면 두 이닝까지 더 하고 무승부
const MAX_PACKET := 200_000
const EVEN_STAT := 75

var is_host := false
var error_text := ""
var innings := 3
var even := false # 두 사람의 능력치를 똑같이 맞춘다
var mine := {}   # 내 카드 (my_card)
var theirs := {} # 상대 카드. 비어 있으면 아직 인사 전
var inbox: Array[Dictionary] = [] # 경기 화면이 순서대로 꺼내 쓴다
var closed := false

var _peer: ENetMultiplayerPeer = null
var _addresses: Array[String] = [] # 차례로 걸어 볼 주소
var _join_wait := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


# ---------------------------------------------------------------- 연결

## 내 와이파이 주소들. 휴대폰 데이터망이나 PC의 가상 랜카드는 뺀다
static func wifi_addresses() -> Array[String]:
	var good: Array[String] = []
	var rest: Array[String] = []
	for card: Dictionary in IP.get_local_interfaces():
		var label := (String(card.name) + " " + String(card.friendly)).to_lower()
		if ["rmnet", "ccmni", "vethernet", "docker", "tun", "wsl", "virtual", "loopback"].any(func(w: String) -> bool: return label.contains(w)):
			continue
		for a: String in card.addresses:
			if a.begins_with("192.168.") or a.begins_with("10.") or (a.begins_with("172.") and int(a.get_slice(".", 1)) in range(16, 32)):
				(good if ["wlan", "wi-fi", "wifi", "ap", "en0"].any(func(w: String) -> bool: return label.contains(w)) else rest).append(a)
	good.append_array(rest)
	return good


## 방 번호 = 내 주소의 마지막 숫자. 0이면 와이파이가 없다
static func room_number() -> int:
	var all := wifi_addresses()
	return int(all[0].get_slice(".", 3)) if not all.is_empty() else 0


func host() -> bool:
	is_host = true
	_peer = ENetMultiplayerPeer.new()
	if _peer.create_server(PORT, 1) != OK:
		return _fail("방을 만들지 못했어요. 앱을 껐다 켜 주세요")
	_listen()
	return true


func join(room: int) -> void:
	_addresses.clear()
	for a: String in wifi_addresses():
		_addresses.append("%s.%d" % [a.substr(0, a.rfind(".")), room])
	if _addresses.is_empty():
		_fail("와이파이에 연결해 주세요")
		return
	_try_next()


func join_address(address: String) -> void:
	_addresses = [address]
	_try_next()


func _try_next() -> void:
	if _addresses.is_empty():
		_fail("방을 찾지 못했어요. 번호와 와이파이를 확인해 주세요")
		return
	if _peer != null:
		_peer.close()
	_peer = ENetMultiplayerPeer.new()
	_join_wait = 4.0
	if _peer.create_client(_addresses.pop_front(), PORT) != OK:
		_try_next()
		return
	_listen()


func _listen() -> void:
	_peer.peer_connected.connect(func(id: int) -> void:
		_join_wait = 0.0
		# 경기 화면을 여는 동안 잠깐 멈춰도 끊긴 것으로 보지 않는다
		_peer.get_peer(id).set_timeout(32, 12000, 20000)
		send({"k": "hello", "v": PROTOCOL, "card": mine}))
	_peer.peer_disconnected.connect(func(_id: int) -> void: _drop())


func send(msg: Dictionary) -> void:
	if closed or _peer == null or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	_peer.set_target_peer(MultiplayerPeer.TARGET_PEER_BROADCAST)
	_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	_peer.put_packet(var_to_bytes(msg))


func _process(delta: float) -> void:
	if closed or _peer == null:
		return
	_peer.poll()
	while not closed and _peer.get_available_packet_count() > 0:
		var bytes := _peer.get_packet()
		if bytes.size() > MAX_PACKET:
			continue
		var msg: Variant = bytes_to_var(bytes) # 객체는 풀지 않는다
		if msg is Dictionary and valid(msg):
			_receive(msg)
	if _join_wait > 0.0:
		_join_wait -= delta
		if _join_wait <= 0.0 or _peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			_join_wait = 0.0
			_try_next()


func _receive(msg: Dictionary) -> void:
	match msg.k:
		"hello":
			if int(msg.v) != PROTOCOL:
				_fail("서로 게임 버전이 달라요. 둘 다 최신으로 맞춰 주세요")
				return
			theirs = msg.card
			status_changed.emit()
		"start":
			if not is_host and not theirs.is_empty():
				innings = clampi(int(msg.innings), 1, 5)
				even = bool(msg.even)
				started.emit()
		_:
			inbox.append(msg)


## 방장이 경기를 시작한다
func start() -> void:
	if is_host and not theirs.is_empty():
		send({"k": "start", "innings": innings, "even": even})
		started.emit()


func close() -> void:
	closed = true
	if _peer != null:
		_peer.close()


func _drop() -> void:
	if closed:
		return
	if theirs.is_empty(): # 인사하기 전에 끊겼다: 방은 계속 열어 두고, 참가하는 쪽은 다음 주소로 넘어간다
		if not is_host:
			_try_next.call_deferred()
		return
	close()
	error_text = "상대와 연결이 끊겼어요"
	lost.emit()
	status_changed.emit()


func _fail(why: String) -> bool:
	close()
	error_text = why
	status_changed.emit()
	return false


# ---------------------------------------------------------------- 받은 내용 확인

## 받은 내용에 꼭 있어야 하는 것: {종류: {이름: 타입}}
const SHAPES := {
	"hello": {"v": TYPE_INT, "card": TYPE_DICTIONARY},
	"start": {"innings": TYPE_INT, "even": TYPE_BOOL},
	"windup": {},
	"pitch": {"info": TYPE_DICTIONARY, "index": TYPE_INT, "effort": TYPE_FLOAT, "seed": TYPE_INT},
	"take": {"early": TYPE_BOOL},
	"swing": {"t": TYPE_FLOAT, "aim": TYPE_VECTOR2, "dir": TYPE_VECTOR2, "mode": TYPE_STRING, "eval": TYPE_DICTIONARY, "play": TYPE_DICTIONARY},
	"state": {"away": TYPE_INT, "home": TYPE_INT, "inning": TYPE_INT, "top": TYPE_BOOL, "balls": TYPE_INT, "strikes": TYPE_INT, "outs": TYPE_INT, "bases": TYPE_ARRAY},
}
const PITCH_KEYS := {
	"flight_time_sec": TYPE_FLOAT, "speed_kmh": TYPE_FLOAT, "actual_zone_norm": TYPE_VECTOR2, "plate_world": TYPE_VECTOR3,
	"release_world": TYPE_VECTOR3, "break_m": TYPE_VECTOR2, "is_strike": TYPE_BOOL, "pitch_name": TYPE_STRING, "power": TYPE_FLOAT,
}


static func _has(d: Dictionary, shape: Dictionary) -> bool:
	return shape.keys().all(func(key: String) -> bool: return d.has(key) and typeof(d[key]) == shape[key])


static func valid(msg: Dictionary) -> bool:
	if not msg.get("k") is String or not SHAPES.has(msg.k) or not _has(msg, SHAPES[msg.k]):
		return false
	match msg.k:
		"hello":
			return int(msg.v) != PROTOCOL or (msg.card.get("pitcher") is Dictionary and msg.card.get("batter") is Dictionary)
		"pitch":
			return _has(msg.info, PITCH_KEYS) and float(msg.info.flight_time_sec) > 0.05
		"swing":
			return msg.eval.get("outcome") is String and (msg.eval.outcome != "IN_PLAY" or msg.play.get("result_code") is String)
		"state":
			return msg.bases.size() == 3 and msg.bases.all(func(b: Variant) -> bool: return b is bool)
	return true


# ---------------------------------------------------------------- 선수

## 내 커리어 선수를 그대로 담는다: 능력치, 구종, 폼, 특수능력, 이름 붙인 구종, 구단 색.
## 투수 커리어면 타석에는, 타자 커리어면 마운드에는 같은 팀에서 가장 잘하는 동료가 선다.
static func my_card(career: CareerManager) -> Dictionary:
	if career == null or career.state.player == null:
		var arm := PlayerData.create_sample_pitcher("연습 투수")
		var bat := PlayerData.create_sample_batter("연습 타자")
		return {"name": "연습 선수", "pitcher": _pack(arm), "batter": _pack(bat), "c1": Color("205ca8"), "c2": Color.WHITE}
	var st := career.state
	var me := st.player
	var mate: PlayerData = null
	var team: TeamData = st.league.get_team(me.team_id) if st.league != null else null # 아마추어면 팀이 없다
	for p: PlayerData in st.league.get_team_players(me.team_id) if team != null else []:
		if p != me and p.is_pitcher() != me.is_pitcher() and not p.is_injured() and (mate == null or p.overall() > mate.overall()):
			mate = p
	if mate == null:
		mate = PlayerData.create_sample_batter("팀 동료") if me.is_pitcher() else PlayerData.create_sample_pitcher("팀 동료")
		for key: String in PlayerTalent.role_stats(mate): # 팀이 없으면 나와 같은 수준의 동료
			mate.set(key, roundi(me.overall()))
	var mine_packed := _pack(me)
	mine_packed["style"] = st.active_style()
	mine_packed["research"] = st.progress.get("research", {})
	for pair: Array in [["안타 제조기", "contact"], ["장타 본능", "power"]]: # 기록으로 얻은 능력
		if not me.is_pitcher() and pair[0] in st.acquired_traits:
			mine_packed[pair[1]] = mini(100, int(mine_packed[pair[1]]) + 1)
	return {
		"name": me.display_name, "pitcher": mine_packed if me.is_pitcher() else _pack(mate), "batter": _pack(mate) if me.is_pitcher() else mine_packed,
		"c1": team.primary_color if team != null else Color("205ca8"), "c2": team.secondary_color if team != null else Color.WHITE,
	}


static func _pack(p: PlayerData) -> Dictionary:
	return SaveManager._serialize_player(p).merged({"number": p.jersey_number()})


## 받은 카드로 경기용 선수를 만든다. 상대가 보낸 값이므로 범위를 넘지 않게 맞춘다
static func unpack(card: Dictionary, pitcher: bool, equal: bool) -> PlayerData:
	var d: Dictionary = card["pitcher" if pitcher else "batter"]
	var p := SaveManager._deserialize_player(d)
	p.role = PlayerData.RoleType.PITCHER if pitcher else PlayerData.RoleType.BATTER
	p.display_name = p.display_name.left(20) # 얼굴과 체형이 이름으로 정해지므로 바꾸지 않는다
	p.assigned_number = clampi(int(d.get("number", 1)), 0, 99)
	p.height_cm = clampi(p.height_cm, 160, 210)
	p.fatigue = 0.0
	p.match_style = "" if equal else String(d.get("style", ""))
	for key: String in PlayerTalent.PITCHER_STATS + PlayerTalent.BATTER_STATS:
		p.set(key, EVEN_STAT if equal else clampi(int(p.get(key)), 1, 100))
	if pitcher:
		p.pitch_repertoire = p.pitch_repertoire.slice(0, 20)
		if p.pitch_repertoire.is_empty():
			p.pitch_repertoire.append(PitchTypeData.create_preset(PitchTypeData.PitchCategory.FOUR_SEAM, EVEN_STAT))
		for pt: PitchTypeData in p.pitch_repertoire:
			pt.grade = EVEN_STAT if equal else clampi(pt.grade, 1, 99)
	elif not equal and CareerState.BATTER_STYLES.has(p.match_style):
		var stat: String = CareerState.BATTER_STYLES[p.match_style][4]
		if stat != "clutch": # 해결사는 득점권에서만 오르므로 경기 중에 더한다
			p.set(stat, mini(100, int(p.get(stat)) + 2))
	return p


## 0 = 원정(참가한 사람), 1 = 홈(방장)
func card(side: int) -> Dictionary:
	return mine if (side == 1) == is_host else theirs


# ---------------------------------------------------------------- 규칙

## 다음 공을 던지기 전에 경기가 끝났는지 본다. fresh: 방금 공수가 바뀌었다
static func is_over(length: int, inning: int, top: bool, away: int, home: int, fresh: bool) -> bool:
	if not top:
		return inning >= length and home > away # 홈이 이기고 있으면 말 공격은 없다. 끝내기도 여기서 끝난다
	return fresh and inning > length and (home != away or inning > length + EXTRA_INNINGS)
