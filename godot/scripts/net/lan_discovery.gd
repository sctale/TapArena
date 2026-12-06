class_name LanDiscovery
extends RefCounted
# 5.0 局域网合作：UDP 广播房间发现（47778）。
# 房主监听探测并应答房间信息（名称/版本/端口/状态）；
# 客户端广播探测、收集应答（3 秒过期）。手动 IP 始终作为兜底。

const PORT := 47778
const PROBE := "TA5?PROBE"
const ROOM := "TA5?ROOM:"

var udp := PacketPeerUDP.new()
var active := false
var is_host := false
var room_info := {}          # 房主：{"name": str, "port": int, "state": str, "ver": int}
var rooms: Dictionary = {}   # 客户端：ip -> {"info": Dictionary, "ts": int}
var last_probe_ms := 0


func start_host(info: Dictionary) -> bool:
	is_host = true
	room_info = info.duplicate()
	var err: int = udp.bind(PORT, "0.0.0.0")
	if err != OK:
		# 端口被占（同机双开等）：发现不可用，手动 IP 兜底。
		return false
	udp.set_broadcast_enabled(true)
	active = true
	return true


func start_client() -> bool:
	is_host = false
	var err: int = udp.bind(0, "0.0.0.0")
	if err != OK:
		return false
	udp.set_broadcast_enabled(true)
	active = true
	return true


func stop() -> void:
	active = false
	udp.close()


func poll(now_ms: int) -> void:
	if not active:
		return
	while udp.get_available_packet_count() > 0:
		var data: PackedByteArray = udp.get_packet()
		var ip: String = udp.get_packet_ip()
		var text := data.get_string_from_utf8()
		if is_host:
			if text == PROBE:
				var payload := ROOM + JSON.stringify(room_info)
				udp.set_dest_address(ip, udp.get_packet_port())
				udp.put_packet(payload.to_utf8_buffer())
		elif text.begins_with(ROOM):
			var parsed = JSON.parse_string(text.substr(ROOM.length()))
			if typeof(parsed) == TYPE_DICTIONARY:
				rooms[ip] = {"info": parsed, "ts": now_ms}
	# 清理过期房间
	for ip in rooms.keys():
		if now_ms - int(rooms[ip]["ts"]) > 3000:
			rooms.erase(ip)
	if not is_host and now_ms - last_probe_ms >= 800:
		last_probe_ms = now_ms
		probe()


func probe() -> void:
	if not active or is_host:
		return
	udp.set_dest_address("255.255.255.255", PORT)
	udp.put_packet(PROBE.to_utf8_buffer())


func live_rooms() -> Array:
	# 返回 [{"ip","name","port","state","ver"}...]（按发现顺序）。
	var out: Array = []
	for ip in rooms:
		var info: Dictionary = rooms[ip]["info"]
		out.append({
			"ip": ip,
			"name": str(info.get("name", "萌兽峡谷房间")),
			"port": int(info.get("port", 47777)),
			"state": str(info.get("state", "")),
			"ver": int(info.get("ver", 0)),
		})
	return out


static func local_ips() -> Array:
	# 列出本机局域网 IPv4（过滤回环与链路本地），供手动 IP 抄写。
	var out: Array = []
	for ip in IP.get_local_addresses():
		if ip.contains(":"):
			continue
		if ip.begins_with("127.") or ip.begins_with("169.254."):
			continue
		out.append(ip)
	if out.is_empty():
		out.append("127.0.0.1")
	return out
