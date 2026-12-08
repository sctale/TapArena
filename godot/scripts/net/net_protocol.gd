class_name NetProtocol
# 5.0 局域网合作：协议常量与二进制编解码。
# 所有消息以小端整数手写序列化，不使用 Variant 序列化（跨版本/跨端安全）。

const MAGIC := 0x54413131        # "TA11"
# 6：英雄 id 字段 8B → 16B（chameleon 等 9+ 字节 id 之前会被截断）。
# 7：新增 MSG_MODE（房间内切换 3v3/5v5 同步给队友）。
# 8：新增 MSG_DIFF（房间内切换难度同步给队友）。
const VER := 8
const DEFAULT_PORT := 47777
const DISCOVERY_PORT := 47778
const INPUT_DELAY_TICKS := 2     # 真机可调（2/3/4）
const HEARTBEAT_MS := 2000
const TIMEOUT_MS := 6000
const DIGEST_EVERY := 30
const FRAME_CACHE_MAX := 36000   # 覆盖 10 分钟对局

# 消息类型
const MSG_HELLO := 1       # client -> host: {ver u8, session u32, last_tick u32, hero 16B, hash u32} = 29B
const MSG_WELCOME := 2     # host -> client: {ok u8, reason u8, session u32}
const MSG_START := 3       # host -> client: {seed u32, difficulty u8, mode u8, p1_hero 16B, p2_hero 16B} = 38B
const MSG_MOVE := 4        # client -> host: {seq u32, mx i16, my i16} 不可靠通道
const MSG_SKILL := 5       # client -> host: {seq u32, skill u8} 可靠通道
const MSG_SKILL_ACK := 6   # host -> client: {seq u32}
const MSG_FRAME := 7       # host -> client: {count u8, frames...} 不可靠通道（冗余）
const MSG_FRAME_NACK := 8  # client -> host: {from_tick u32}
const MSG_HEARTBEAT := 9   # 双向
const MSG_PAUSE_REQ := 10  # client -> host
const MSG_PAUSE := 11      # host -> client: {paused u8, tick u32}
const MSG_DIGEST := 12     # host -> client: {tick u32, digest u32}
const MSG_DESYNC := 13     # client -> host: {tick u32}
const MSG_RESUME_REQ := 14 # client -> host: {last_tick u32, session u32}
const MSG_RESUME_BEGIN := 15 # host -> client: {from_tick u32, to_tick u32, resume_at u32}
const MSG_RESUME_DATA := 16  # host -> client: {count u16, frames...}
const MSG_RESUME_DONE := 17  # client -> host: {at_tick u32}
const MSG_BYE := 18
const MSG_HERO := 19    # 大厅换英雄同步：{hero 16B}（双向）
const MSG_MODE := 20    # 房间内切换模式：{mode u8}（房主 -> 队友）
const MSG_DIFF := 21    # 房间内切换难度：{diff u8}（房主 -> 队友）

# 英雄 id 字段宽度（HELLO / START / HERO 共用）
const HERO_BYTES := 16

# 帧头标志
const FLAG_P2_AI := 1
const FLAG_PAUSE := 2

# 帧格式：tick u32 | flags u8 | p1x i16 | p1y i16 | p2x i16 | p2y i16 | p1s u8 | p2s u8 = 15B
const FRAME_BYTES := 15

static func move_to_q(v: Vector2) -> Vector2i:
	return Vector2i(clampi(int(round(v.x * 10000.0)), -10000, 10000),
		clampi(int(round(v.y * 10000.0)), -10000, 10000))


static func q_to_move(qx: int, qy: int) -> Vector2:
	return Vector2(float(qx) / 10000.0, float(qy) / 10000.0)


static func encode_frame(tick: int, flags: int, p1m: Vector2, p2m: Vector2,
		p1s: int, p2s: int) -> PackedByteArray:
	var q1 := move_to_q(p1m)
	var q2 := move_to_q(p2m)
	var b := PackedByteArray()
	b.resize(FRAME_BYTES)
	b.encode_u32(0, tick & 0xFFFFFFFF)
	b.encode_u8(4, flags & 0xFF)
	b.encode_s16(5, q1.x)
	b.encode_s16(7, q1.y)
	b.encode_s16(9, q2.x)
	b.encode_s16(11, q2.y)
	b.encode_u8(13, p1s & 0xFF)
	b.encode_u8(14, p2s & 0xFF)
	return b


static func decode_frame(b: PackedByteArray, off: int) -> Dictionary:
	return {
		"tick": b.decode_u32(off),
		"flags": b.decode_u8(off + 4),
		"p1_move": q_to_move(b.decode_s16(off + 5), b.decode_s16(off + 7)),
		"p2_move": q_to_move(b.decode_s16(off + 9), b.decode_s16(off + 11)),
		"p1_skills": b.decode_u8(off + 13),
		"p2_skills": b.decode_u8(off + 14),
	}


static func pack_msg(type: int, payload := PackedByteArray()) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(5)
	b.encode_u8(0, type)
	b.encode_u32(1, payload.size())
	if payload.size() > 0:
		b.append_array(payload)
	return b


static func msg_type(b: PackedByteArray) -> int:
	if b.size() < 5:
		return -1
	return b.decode_u8(0)


static func msg_payload(b: PackedByteArray) -> PackedByteArray:
	if b.size() <= 5:
		return PackedByteArray()
	return b.slice(5)


static func u32(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_u32(0, v & 0xFFFFFFFF)
	return b


static func u32_u8(v: int, v2: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(5)
	b.encode_u32(0, v & 0xFFFFFFFF)
	b.encode_u8(4, v2 & 0xFF)
	return b


static func app_hash(heroes_text: String, rules_text: String) -> int:
	# 简易 FNV-1a：两端数据文件一致才允许联机（版本/数值不同直接拒绝）。
	var h: int = 0x811C9DC5
	for i in range(heroes_text.length()):
		h = h ^ (heroes_text.unicode_at(i) & 0xFF)
		h = (h * 16777619) & 0xFFFFFFFF
	for i in range(rules_text.length()):
		h = h ^ (rules_text.unicode_at(i) & 0xFF)
		h = (h * 16777619) & 0xFFFFFFFF
	return h
