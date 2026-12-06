class_name NetSession
extends RefCounted
# 5.0 局域网合作：ENetConnection 薄封装（不经 SceneMultiplayer，避免场景复制）。
# 通道 0 = 可靠（控制/技能/补发），通道 1 = 不可靠（移动快照 + 帧流）。

signal peer_connected(peer)
signal peer_disconnected(peer)
signal message(peer, channel, data)

const CH_RELIABLE := 0
const CH_UNRELIABLE := 1

var enet: ENetConnection = null
var is_host := false
var clients: Array = []
var server_peer: ENetPacketPeer = null
var last_rx_ms: Dictionary = {}
var closed := false


func host(port: int) -> bool:
	enet = ENetConnection.new()
	var err: int = enet.create_host_bound("*", port, 4, 2)
	if err != OK:
		enet.destroy()
		enet = null
		return false
	is_host = true
	return true


func join(ip: String, port: int) -> bool:
	enet = ENetConnection.new()
	# Godot 4.7：客户端也必须先 create_host 激活实例（单 peer 容器），
	# 再 connect_to_host 才会返回 ENetPacketPeer。
	var err: int = enet.create_host(1, 2)
	if err != OK:
		enet.destroy()
		enet = null
		return false
	server_peer = enet.connect_to_host(ip, port, 2)
	if server_peer == null:
		enet.destroy()
		enet = null
		return false
	return true


func poll() -> void:
	if enet == null:
		return
	# Godot 4.7：service() 每次返回一个事件 [type, peer, channel, ...]（type=0 为无事件）。
	for _guard in range(256):
		var ev: Array = enet.service()
		if ev.size() < 2:
			break
		var t: int = int(ev[0])
		if t == ENetConnection.EVENT_NONE:
			break
		var p = ev[1]
		var ch: int = int(ev[2]) if ev.size() > 2 else 0
		if t == ENetConnection.EVENT_CONNECT:
			if p == null:
				continue
			last_rx_ms[p] = Time.get_ticks_msec()
			if is_host:
				if not clients.has(p):
					clients.append(p)
			else:
				server_peer = p
			peer_connected.emit(p)
		elif t == ENetConnection.EVENT_DISCONNECT:
			if p != null:
				clients.erase(p)
				last_rx_ms.erase(p)
			peer_disconnected.emit(p)
		elif t == ENetConnection.EVENT_RECEIVE:
			if p == null:
				continue
			last_rx_ms[p] = Time.get_ticks_msec()
			message.emit(p, ch, p.get_packet())


func send_to(peer, data: PackedByteArray, reliable := true) -> void:
	if peer == null:
		return
	if reliable:
		peer.put_packet(data)
	else:
		peer.send(CH_UNRELIABLE, data, 0)


func broadcast(data: PackedByteArray, reliable := true) -> void:
	for p in clients:
		send_to(p, data, reliable)


func close() -> void:
	if closed:
		return
	closed = true
	if enet != null:
		if is_host:
			for p in clients:
				p.peer_disconnect()
		elif server_peer != null:
			server_peer.peer_disconnect()
		enet.destroy()
		enet = null
	clients.clear()
	server_peer = null
