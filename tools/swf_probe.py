# -*- coding: utf-8 -*-
"""Offline probe: find DefineEditText fields by instance name in a SWF.

Usage: python -I tools/swf_probe.py <file.swf> <name-substring>
Prints bounds, flags, font/layout parameters and the placement matrix for
every PlaceObject2 whose instance name matches the substring.
"""
import io
import struct
import sys
import zlib


class Reader:
    def __init__(self, data):
        self.data = data
        self.pos_bytes = 0
        self.bit = 0

    def bits(self, n):
        v = 0
        for _ in range(n):
            byte = self.data[self.pos_bytes]
            v = (v << 1) | ((byte >> (7 - self.bit)) & 1)
            self.bit += 1
            if self.bit == 8:
                self.bit = 0
                self.pos_bytes += 1
        return v

    def sbits(self, n):
        v = self.bits(n)
        if n and (v & (1 << (n - 1))):
            v -= 1 << n
        return v

    def align(self):
        if self.bit:
            self.bit = 0
            self.pos_bytes += 1

    def u8(self):
        self.align()
        v = self.data[self.pos_bytes]
        self.pos_bytes += 1
        return v

    def u16(self):
        self.align()
        v = struct.unpack_from('<H', self.data, self.pos_bytes)[0]
        self.pos_bytes += 2
        return v

    def u32(self):
        self.align()
        v = struct.unpack_from('<I', self.data, self.pos_bytes)[0]
        self.pos_bytes += 4
        return v

    def s16(self):
        self.align()
        v = struct.unpack_from('<h', self.data, self.pos_bytes)[0]
        self.pos_bytes += 2
        return v

    def rect(self):
        self.align()
        nbits = self.bits(5)
        vals = [self.sbits(nbits) for _ in range(4)]
        self.align()
        return tuple(v / 20.0 for v in vals)  # twips -> px

    def string(self):
        self.align()
        n = self.data[self.pos_bytes]
        self.pos_bytes += 1
        s = self.data[self.pos_bytes:self.pos_bytes + n]
        self.pos_bytes += n
        return s.decode('utf-8', 'replace')


def parse_matrix(r):
    r.align()
    has_scale = r.bits(1)
    sx = sy = 65536
    if has_scale:
        n = r.bits(5)
        sx = r.sbits(n)
        sy = r.sbits(n)
    nr = r.bits(5)  # rotate/skew bit count
    r.sbits(nr)
    r.sbits(nr)
    n = r.bits(5)
    tx = r.sbits(n)
    ty = r.sbits(n)
    r.align()
    return (sx / 65536.0, sy / 65536.0, tx / 20.0, ty / 20.0)


def parse_place_object2(body):
    r = Reader(body)
    flags = r.u8()
    depth = r.u16()
    has_char = flags & 0x02
    has_matrix = flags & 0x04
    has_cxform = flags & 0x08
    has_ratio = flags & 0x10
    has_name = flags & 0x20
    has_clip_depth = flags & 0x40
    chid = r.u16() if has_char else None
    matrix = None
    if has_matrix:
        matrix = parse_matrix(r)
    if has_cxform:
        r.align()
        has_add = r.bits(1)
        has_mult = r.bits(1)
        n = r.bits(4)
        for _ in range(4):
            if has_mult:
                r.sbits(n)
        for _ in range(4):
            if has_add:
                r.sbits(n)
        r.align()
    if has_ratio:
        r.u16()
    name = None
    if has_name:
        name = r.string()
    if has_clip_depth:
        r.u16()
    return dict(depth=depth, chid=chid, matrix=matrix, name=name)


def parse_edit_text(body):
    r = Reader(body)
    chid = r.u16()
    bounds = r.rect()
    flags = r.u16()
    has_text = flags & 0x8000
    word_wrap = bool(flags & 0x4000)
    multiline = bool(flags & 0x2000)
    password = bool(flags & 0x1000)
    readonly = bool(flags & 0x0800)
    has_color = flags & 0x0400
    has_maxlen = flags & 0x0200
    has_font = flags & 0x0100
    has_fontclass = flags & 0x0080
    autosize = (flags >> 4) & 0x3
    has_layout = flags & 0x0008
    html = bool(flags & 0x0002)
    font_height = font_id = None
    if has_font:
        font_id = r.u16()
        font_height = r.u16() / 20.0
        if has_fontclass:
            r.string()
        if has_text:
            r.string()
        if has_color:
            r.u32()
        if has_maxlen:
            r.u16()
    layout = None
    if has_layout:
        layout = dict(
            align=r.u8(), left_margin=r.u16() / 20.0, right_margin=r.u16() / 20.0,
            indent=r.u16() / 20.0, leading=r.s16() / 20.0)
    return dict(chid=chid, bounds=bounds, word_wrap=word_wrap, multiline=multiline,
                autosize=autosize, html=html, font_id=font_id,
                font_height=font_height, layout=layout)


def parse_jpeg4(body):
    # DefineFont4: id u16, flags u8, name string (ignored)
    r = Reader(body)
    return dict(font_id=r.u16())


def parse_define_font(body):
    r = Reader(body)
    return dict(font_id=r.u16())


def iter_tags(data, path, out):
    i = 0
    while i + 1 < len(data):
        code_len = struct.unpack_from('<H', data, i)[0]
        i += 2
        code = code_len >> 6
        length = code_len & 0x3f
        if length == 0x3f:
            length = struct.unpack_from('<I', data, i)[0]
            i += 4
        body = data[i:i + length]
        i += length
        out.append((path, code, body))
        if code == 39:  # DefineSprite
            sprite_id = struct.unpack_from('<H', body, 0)[0]
            iter_tags(body[4:], path + [sprite_id], out)
        if code == 0:
            break


def main():
    swf_path, needle = sys.argv[1], sys.argv[2]
    raw = open(swf_path, 'rb').read()
    sig = raw[:3]
    if sig == b'CWS':
        body = zlib.decompress(raw[8:])
        version = raw[3]
        header = raw[:8] + body
    elif sig == b'FWS':
        header = raw
    else:
        raise SystemExit('unsupported signature %r' % sig)
    r = Reader(header)
    r.pos_bytes = 8
    r.rect()
    r.align()
    frame_rate = r.u16()
    frame_count = r.u16()
    tags = []
    iter_tags(header[r.pos_bytes:], [], tags)

    edit_texts = {}
    fonts = {}
    places = []
    for path, code, body in tags:
        try:
            if code == 37:
                et = parse_edit_text(body)
                edit_texts[et['chid']] = et
            elif code == 10:
                fonts[parse_define_font(body)['font_id']] = 'DefineFont'
            elif code == 48:
                fonts[parse_define_font(body)['font_id']] = 'DefineFont2'
            elif code == 75:
                fonts[parse_define_font(body)['font_id']] = 'DefineFont3'
            elif code == 88:
                r4 = Reader(body)
                fonts[r4.u16()] = 'DefineFont4'
            elif code in (26, 70):
                po = parse_place_object2(body)
                if po['name']:
                    po['path'] = path
                    po['chid'] = po['chid'] if po['chid'] is not None else None
                    places.append(po)
        except Exception as exc:
            # keep going, malformed tag in this parser
            pass

    print('sprites:', len(set(tuple(p) for p in [t[0] for t in tags if t[0]])))
    for po in places:
        if needle.lower() in (po['name'] or '').lower():
            print('\nMATCH name=%r depth=%d chid=%d path=%s matrix=%s' % (
                po['name'], po['depth'], po['chid'] if po['chid'] is not None else -1,
                po['path'], po['matrix']))
            et = edit_texts.get(po['chid'])
            if et:
                print('  edittext:', et)
                print('  font:', fonts.get(et['font_id'], 'unknown'))
            else:
                print('  (no DefineEditText for this chid)')


if __name__ == '__main__':
    main()
