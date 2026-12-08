class_name LanDiscovery
extends RefCounted
# 5.1 局域网合作：UDP 房间发现（端口 47778）增强版。
# 房主：监听 PROBE 应答 + 每 1 秒主动广播房间宣告（不依赖对方探测是否穿透）。
# 客户端：广播探测走「255.255.255.255 + 各网卡定向广播 + 热点网关单播」三路，
# 固定绑定 47778 收应答（同机冲突时回退随机端口），3 秒过期。
# Android 部分机型/省电策略会过滤 255.255.255.255 广播，定向广播与网关单播是兜底；
# 手动 IP 始终是最终兜底。

const PORT := 47778
const PROBE := "TA5?PROBE"
const ROOM := "TA5?ROOM:"
# 5.2：房间过期 3s → 6s、房主宣告 1s → 0.5s、客户端探测 0.8s → 0.4s
# （真机上单个 UDP 包丢失很常见，抖动就消失会让列表一直是空的）。
const EXPIRE_MS := 6000
const ANNOUNCE_MS := 500
const PROBE_MS := 400
# 每轮单播扫描的地址数：广播被过滤 / 热点隔离时靠它兜底找到房间。
const SCAN_PER_ROUND := 32

var udp := PacketPeerUDP.new()
var active := false
var is_host := false
var room_info := {}          # 房主：{"name","port","state","ver","mode"}
var rooms: Dictionary = {}   # 客户端：ip -> {"info": Dictionary, "ts": int}
var last_probe_ms := 0
var last_announce_ms := 0
var scan_cursor := 0
static var _multicast_lock = null


static func _acquire_multicast_lock() -> void:
	# Android 默认会过滤组播/广播包，持有 MulticastLock 才能稳定收到房间宣告。
	# 拿不到（权限/机型差异）就静默降级，靠子网单播扫描与手动 IP 兜底。
	if OS.get_name() != "Android" or _multicast_lock != null:
		return
	if not Engine.has_singleton("JavaClassWrapper"):
		return
	var activity = Engine.get_singleton("GodotActivity")
	if activity == null:
		return
	var wifi = activity.call("getSystemService", "wifi")
	if wifi == null:
		return
	_multicast_lock = wifi.call("newMulticastLock", "TapArenaLan")
	if _multicast_lock == null:
		return
	_multicast_lock.call("setReferenceCounted", true)
	_multicast_lock.call("acquire")


static func _release_multicast_lock() -> void:
	if _multicast_lock != null:
		_multicast_lock.call("release")
		_multicast_lock = null


func start_host(info: Dictionary) -> bool:
	is_host = true
	room_info = info.duplicate()
	var err: int = udp.bind(PORT, "0.0.0.0")
	if err != OK:
		return false
	udp.set_broadcast_enabled(true)
	_acquire_multicast_lock()
	active = true
	return true


func start_client() -> bool:
	is_host = false
	# 固定端口收应答最稳；同机双开占用时退回随机端口。
	var err: int = udp.bind(PORT, "0.0.0.0")
	if err != OK:
		err = udp.bind(0, "0.0.0.0")
	if err != OK:
		return false
	udp.set_broadcast_enabled(true)
	rooms.clear()
	last_probe_ms = 0
	scan_cursor = 0
	_acquire_multicast_lock()
	active = true
	return true


func stop() -> void:
	active = false
	udp.close()
	_release_multicast_lock()


static func local_ipv4s() -> Array:
	# 本机局域网 IPv4，热点/局域网网段优先（192.168 在前，蜂窝 10.x 最后）。
	var out: Array = []
	for ip in IP.get_local_addresses():
		if ip.contains(":"):
			continue
		if ip.begins_with("127.") or ip.begins_with("169.254."):
			continue
		if not out.has(ip):
			out.append(ip)
	out.sort_custom(func(a: String, b: String) -> bool:
		var pa := 0 if a.begins_with("192.168.") else (2 if a.begins_with("10.") else 1)
		var pb := 0 if b.begins_with("192.168.") else (2 if b.begins_with("10.") else 1)
		if pa != pb:
			return pa < pb
		return a < b)
	if out.is_empty():
		out.append("127.0.0.1")
	return out


static func _broadcast_targets() -> Array:
	var targets: Array = ["255.255.255.255"]
	for raw_ip in local_ipv4s():
		var ip := str(raw_ip)
		var parts: PackedStringArray = ip.split(".")
		if parts.size() == 4 and not ip.begins_with("127."):
			targets.append("%s.%s.%s.255" % [parts[0], parts[1], parts[2]])
	# 热点网关候选（部分机型只放行到网关的单播）。
	for gw in ["192.168.43.1", "192.168.137.1"]:
		if not targets.has(gw):
			targets.append(gw)
	return targets


static func _subnet_bases() -> Array:
	var out: Array = []
	for raw_ip in local_ipv4s():
		var ip := str(raw_ip)
		var parts: PackedStringArray = ip.split(".")
		if parts.size() == 4 and not ip.begins_with("127."):
			var base := "%s.%s.%s." % [parts[0], parts[1], parts[2]]
			if not out.has(base):
				out.append(base)
	return out


func _scan_targets() -> Array:
	# 本机每个 /24 网段轮转单播探测 1..254：广播被过滤或热点隔离时靠它找到房间。
	var out: Array = []
	var mine := local_ipv4s()
	for base in _subnet_bases():
		for k in range(SCAN_PER_ROUND):
			var host := 1 + ((scan_cursor + k) % 254)
			var t := str(base) + str(host)
			if not mine.has(t) and not out.has(t):
				out.append(t)
	return out


func poll(now_ms: int) -> void:
	if not active:
		return
	while udp.get_available_packet_count() > 0:
		var data: PackedByteArray = udp.get_packet()
		var ip: String = udp.get_packet_ip()
		var src_port: int = udp.get_packet_port()
		var text := data.get_string_from_utf8()
		if is_host:
			if text == PROBE:
				udp.set_dest_address(ip, src_port)
				udp.put_packet((ROOM + JSON.stringify(room_info)).to_utf8_buffer())
		elif text.begins_with(ROOM):
			var parsed = JSON.parse_string(text.substr(ROOM.length()))
			if typeof(parsed) == TYPE_DICTIONARY:
				rooms[ip] = {"info": parsed, "ts": now_ms}
	# 过期清理
	for ip in rooms.keys():
		if now_ms - int(rooms[ip]["ts"]) > EXPIRE_MS:
			rooms.erase(ip)
	if is_host:
		# 主动宣告：每 0.5 秒广播房间（客户端不必依赖探测命中）。
		if now_ms - last_announce_ms >= ANNOUNCE_MS:
			last_announce_ms = now_ms
			_send_room_all()
	elif now_ms - last_probe_ms >= PROBE_MS:
		last_probe_ms = now_ms
		probe()


func probe() -> void:
	if not active or is_host:
		return
	var targets := _broadcast_targets()
	targets.append_array(_scan_targets())
	scan_cursor = (scan_cursor + SCAN_PER_ROUND) % 254
	for t in targets:
		udp.set_dest_address(t, PORT)
		udp.put_packet(PROBE.to_utf8_buffer())


func _send_room_all() -> void:
	var payload := (ROOM + JSON.stringify(room_info)).to_utf8_buffer()
	for t in _broadcast_targets():
		udp.set_dest_address(t, PORT)
		udp.put_packet(payload)


func live_rooms() -> Array:
	var out: Array = []
	for ip in rooms:
		var info: Dictionary = rooms[ip]["info"]
		out.append({
			"ip": ip,
			"name": str(info.get("name", "萌兽峡谷房间")),
			"port": int(info.get("port", 47777)),
			"state": str(info.get("state", "")),
			"ver": int(info.get("ver", 0)),
			"mode": str(info.get("mode", "3v3")),
			"diff": str(info.get("diff", "easy")),
		})
	return out


static func local_ips() -> Array:
	return local_ipv4s()
