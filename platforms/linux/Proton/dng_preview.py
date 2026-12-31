"""Read Photo Camera thumbnails and attach a baseline JPEG to native Proton DNGs."""
import math
import struct
from pathlib import Path


def thumbnail(stream):
    if stream.read(4) != b'II*\0':
        raise ValueError('Unsupported DNG byte order')
    stream.seek(struct.unpack('<I', stream.read(4))[0])
    count, = struct.unpack('<H', stream.read(2))
    if count > 256:
        raise ValueError('Invalid thumbnail directory')
    tags, positions = {}, {}
    for _ in range(count):
        tag, kind, size, value = struct.unpack('<HHII', stream.read(12))
        if size == 1 and kind in (3, 4):
            tags[tag] = value
            positions[tag] = stream.tell() - 4
    width, height, start, length = (tags.get(i, 0) for i in (256, 257, 273, 279))
    if (tags.get(254) != 1 or not 1 <= width <= 768 or not 1 <= height <= 768
            or not start or not 4 <= length <= 4 * 1024 * 1024):
        raise ValueError('Invalid DNG preview')
    stream.seek(start)
    data = stream.read(length)
    if len(data) != length:
        raise ValueError('Truncated DNG preview')
    if tags.get(259) == 7 and data.startswith(b'\xff\xd8') and data.endswith(b'\xff\xd9'):
        return data, None
    if tags.get(259) != 1 or tags.get(262) != 2 or len(data) != width * height * 3:
        raise ValueError('Unsupported DNG preview')
    return encode_jpeg(data, width, height), positions


def read_preview(path):
    with Path(path).open('rb') as stream:
        return thumbnail(stream)[0]


def embed_preview(path):
    # The pinned native converter writes a single RGB thumbnail in IFD0.
    # Keep the RAW SubIFD and all its compressed strips at their original offsets.
    with Path(path).open('r+b') as stream:
        data, positions = thumbnail(stream)
        if positions is None:
            return
        stream.seek(0, 2)
        offset = stream.tell()
        stream.write(data)
        for tag, value in ((273, offset), (279, len(data)), (262, 6), (259, 7)):
            stream.seek(positions[tag])
            stream.write(struct.pack('<I', value))


def encode_jpeg(rgb, width, height):
    """Small baseline 4:4:4 encoder for thumbnails. No Pillow dependency."""
    # The optional faster path uses the distribution's JPEG codec.
    try:
        from PIL import Image
    except ImportError:
        pass
    else:
        import io
        out = io.BytesIO()
        Image.frombytes('RGB', (width, height), rgb).save(out, format='JPEG', quality=88, subsampling=0)
        return out.getvalue()

    def segment(marker, body):
        return b'\xff' + bytes([marker]) + struct.pack('>H', len(body) + 2) + body

    zigzag = sorted(range(64), key=lambda i: (i // 8 + i % 8,
                    i // 8 if (i // 8 + i % 8) % 2 else -(i // 8)))
    quant = [min(48, 4 + (i // 8 + i % 8) * 3) for i in range(64)]
    # Fixed, canonical Huffman codes for all baseline DC and AC symbols.
    ac = [0, 240] + [run * 16 + bits for run in range(16) for bits in range(1, 11)]
    codes = {value: code for code, value in enumerate(ac)}
    dc_table = bytes([0, 0, 0, 0, 12] + [0] * 12 + list(range(12)))
    ac_table = bytes([16] + [0] * 7 + [len(ac)] + [0] * 8 + ac)
    data = bytearray(b'\xff\xd8')
    data += segment(0xe0, b'JFIF\0\x01\x01\0\0\x01\0\x01\0\0')
    data += segment(0xdb, bytes([0] + [quant[i] for i in zigzag]))
    data += segment(0xc0, struct.pack('>BHHB', 8, height, width, 3) + bytes([1,17,0,2,17,0,3,17,0]))
    data += segment(0xc4, dc_table + ac_table)
    data += segment(0xda, bytes([3,1,0,2,0,3,0,0,63,0]))
    pending = count = 0

    def put(value, bits):
        nonlocal pending, count
        pending = (pending << bits) | value
        count += bits
        while count >= 8:
            count -= 8
            val = pending >> count
            data.append(val)
            if val == 255:
                data.append(0)
            pending &= (1 << count) - 1

    def amplitude(value):
        bits = abs(value).bit_length()
        return bits, value if value >= 0 else value + (1 << bits) - 1

    matrix = [[math.cos((2 * x + 1) * k * math.pi / 16) * (0.5 if k else math.sqrt(0.125))
               for x in range(8)] for k in range(8)]
    previous = [0, 0, 0]
    for top in range(0, height, 8):
        for left in range(0, width, 8):
            channels = [[], [], []]
            for y in range(top, top + 8):
                for x in range(left, left + 8):
                    pos = (min(y, height - 1) * width + min(x, width - 1)) * 3
                    red, green, blue = rgb[pos:pos + 3]
                    channels[0].append(.299 * red + .587 * green + .114 * blue - 128)
                    channels[1].append(-.168736 * red - .331264 * green + .5 * blue)
                    channels[2].append(.5 * red - .418688 * green - .081312 * blue)
            for channel, pixels in enumerate(channels):
                rows = [[sum(a*b for a,b in zip(pixels[i:i+8], row)) for row in matrix]
                        for i in range(0, 64, 8)]
                columns = list(zip(*rows))
                coefficients = [round(sum(a*b for a,b in zip(matrix[i//8], columns[i%8])) / quant[i])
                                for i in zigzag]
                bits, value = amplitude(coefficients[0] - previous[channel])
                previous[channel] = coefficients[0]
                put(bits, 4)
                put(value, bits)
                run = 0
                for value in coefficients[1:]:
                    if not value:
                        run += 1
                        continue
                    while run >= 16:
                        put(codes[240], 8)
                        run -= 16
                    bits, value = amplitude(value)
                    put(codes[run * 16 + bits], 8)
                    put(value, bits)
                    run = 0
                if run:
                    put(codes[0], 8)
    if count:
        put((1 << (8 - count)) - 1, 8 - count)
    return bytes(data) + b'\xff\xd9'
