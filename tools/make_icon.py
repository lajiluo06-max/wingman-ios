import zlib, struct, math, os

S = 2
N = 1024
W = N * S

def lerp(a, b, t):
    return a + (b - a) * t

# 背景：青 -> 蓝 对角渐变 + 白色笑脸
px = [[None] * W for _ in range(W)]
cx = cy = W / 2.0
faceR = W * 0.30

for y in range(W):
    for x in range(W):
        t = (x / W) * 0.55 + (1 - y / W) * 0.45
        R = int(lerp(0, 46, t))
        G = int(lerp(214, 168, t))
        B = int(lerp(179, 255, t))
        d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
        # 白色脸盘
        if d < faceR:
            R = G = B = 255
        # 眼睛
        ey = cy - faceR * 0.28
        for sx in (-1, 1):
            ex = cx + sx * faceR * 0.38
            if math.hypot(x + 0.5 - ex, y + 0.5 - ey) < faceR * 0.16:
                R = int(lerp(R, 22, 0.85))
                G = int(lerp(G, 30, 0.85))
                B = int(lerp(B, 36, 0.85))
        # 微笑弧
        my = cy + faceR * 0.22
        md = math.hypot(x + 0.5 - cx, y + 0.5 - my)
        if abs(md - faceR * 0.52) < faceR * 0.09 and y + 0.5 > my + faceR * 0.10:
            R = int(lerp(R, 22, 0.85))
            G = int(lerp(G, 30, 0.85))
            B = int(lerp(B, 36, 0.85))
        px[y][x] = (R, G, B)

# 下采样到 1024，输出 RGB（无 alpha，App Store 图标不允许透明）
rows = []
for y in range(N):
    row = []
    for x in range(N):
        r = g = b = 0
        for yy in range(S):
            for xx in range(S):
                R, G, B = px[y * S + yy][x * S + xx]
                r += R; g += G; b += B
        n = S * S
        row.extend([r // n, g // n, b // n])
    rows.append(bytes(row))

raw = b"".join(b"\x00" + row for row in rows)

def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

png = b"\x89PNG\r\n\x1a\n"
png += chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(raw, 9))
png += chunk(b"IEND", b"")

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icon1024.png")
open(out, "wb").write(png)
print("wrote", out, len(png))
