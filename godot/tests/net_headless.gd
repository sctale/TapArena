extends SceneTree
# 5.0 局域网合作：单进程双端锁步回归（NET_OK）。
# 同一进程内起 host/client 两个 ENet 端点 + 两份 BattleSim，
# 验证握手、移动/技能同步、帧流消费与 600+ tick 摘要全等。
# 运行：godot --headless --path godot --script res://tests/net_headless.gd

const BattleSimScript = preload("res://scripts/core/battle_sim.gd")
const NetSessionScript = preload("res://scripts/net/net_session.gd")
const NetMatchScript = preload("res://scripts/net/net_match.gd")
const DT := 1.0 / 60.0
const PORT := 47821


func _init() -> void:
	var issues: Array = []
	var host_sim = BattleSimScript.new()
	host_sim.setup("tiger", 0, 20261203, false, "fox")
	var client_sim = BattleSimScript.new()
	client_sim.setup("tiger", 0, 20261203, false, "fox")
	client_sim.set_viewer(client_sim.player2)

	var host_session = NetSessionScript.new()
	if not host_session.host(PORT):
		print("NET_FAIL host bind")
		quit(1)
		return
	var client_session = NetSessionScript.new()
	if not client_session.join("127.0.0.1", PORT):
		print("NET_FAIL join")
		quit(1)
		return

	# 等连接建立
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 3000:
		host_session.poll()
		client_session.poll()
		if host_session.clients.size() > 0 and client_session.server_peer != null \
				and client_session.server_peer.get_state() == ENetPacketPeer.STATE_CONNECTED:
			break
		OS.delay_msec(5)
	if host_session.clients.is_empty():
		print("NET_FAIL connect timeout")
		quit(1)
		return

	var host_match = NetMatchScript.new()
	var client_match = NetMatchScript.new()
	var desync_msg := {"v": ""}
	host_match.fatal.connect(func(s): pass)
	client_match.fatal.connect(func(s): desync_msg["v"] = s)
	host_match.attach_host(host_session, host_sim)
	client_match.attach_client(client_session, client_sim)

	# 900 tick 驱动：host 每 tick 生成权威帧；client 消费并发送输入。
	var ticks := 900
	for t in range(ticks):
		# 输入脚本：双方绕圈走 + 周期性技能
		var ph := float(t) * 0.05
		host_match.net_input.move = Vector2(cos(ph), sin(ph * 0.8)) * 0.8
		client_match.net_input.move = Vector2(cos(ph + 1.1), sin(ph * 0.9 + 0.3)) * 0.7
		if t % 61 == 0:
			host_match.net_input.press(t % 3)
		if t % 73 == 0:
			client_match.net_input.press((t / 7) % 3)
		host_match.poll_session()
		client_match.poll_session()
		host_match.host_step()
		client_match.client_frame()
		client_match.client_input_tick()
		OS.delay_msec(1)

	# 等客户端追平
	var guard := 0
	while client_match.next_frame <= host_match.host_tick and guard < 20000:
		guard += 1
		host_match.poll_session()
		client_match.poll_session()
		client_match.client_frame()
		OS.delay_msec(1)
	if desync_msg["v"] != "":
		issues.append("客户端判定同步异常：" + str(desync_msg["v"]))
	if client_match.next_frame <= host_match.host_tick:
		issues.append("客户端未能追平：next=%d host=%d" % [client_match.next_frame, host_match.host_tick])
	var dh: int = host_sim.state_digest()
	var dc: int = client_sim.state_digest()
	if dh != dc:
		issues.append("双端摘要不一致 host=%d client=%d（host_tick=%d）" % [dh, dc, host_match.host_tick])
	print("  [NET] host_tick=%d client_tick=%d host=%d client=%d p2_alive=%s" % [
		host_match.host_tick, client_match.next_frame - 1, dh, dc, str(host_sim.player2.is_alive())])
	# 帧缓存覆盖整局：host 应缓存了 900 tick 的帧
	if host_match.host_frame_cache.size() < ticks - 5:
		issues.append("帧缓存不完整：%d" % host_match.host_frame_cache.size())

	host_match.close()
	client_match.close()
	if issues.is_empty():
		print("NET_OK handshake/move/skill/frames/digest/cache")
	else:
		for i in issues:
			print("NET_FAIL " + str(i))
	quit(0 if issues.is_empty() else 1)
