"""S2a probe: MSV6 class version CRCs from member lists, and the T3MeshLOD
member list behind version c73ac2d7 (obj_logoMinecraftSMJapan201).

A version CRC is CRC-32 over (blocked flag as u32 0 or 0xffffffff), then per
member its name, the CRC-64 of its lowercased type name and a blocked byte;
TelltaleToolKit's member lists reproduce S2's CRCs this way. The script
checks that against 7db8ec92, then tries every subset of the members a later
T3MeshLOD version (6e8c8850) adds, in that version's order.
python3 -I vcrc_solve.py
"""
import itertools
import struct
import zlib

POLY = 0x42F0E1EBA9EA3693
TABLE = []
for i in range(256):
    c = i << 56
    for _ in range(8):
        c = ((c << 1) ^ POLY) if c & (1 << 63) else (c << 1)
    TABLE.append(c & 0xFFFFFFFFFFFFFFFF)


def crc64(s):
    c = 0
    for b in s.lower().encode():
        c = TABLE[((c >> 56) ^ b) & 0xFF] ^ ((c << 8) & 0xFFFFFFFFFFFFFFFF)
    return c


UNBLOCKED = {'bool', 'Symbol', 'Flags', 'Vector2', 'Vector3', 'float', 'BoundingBox', 'uint32', 'int32', 'uint64'}


def vcrc(class_blocked, members):
    c = zlib.crc32(struct.pack('<I', 0xFFFFFFFF if class_blocked else 0), 0)
    for name, typ in members:
        c = zlib.crc32(name.encode(), c)
        c = zlib.crc32(struct.pack('<Q', crc64(typ)), c)
        c = zlib.crc32(bytes([0 if typ in UNBLOCKED else 1]), c)
    return c


S2 = [('mBatches[0]', 'DCArray<T3MeshBatch>'), ('mBatches[1]', 'DCArray<T3MeshBatch>'),
      ('mVertexStreams', 'BitSetBase<1>'), ('mBoundingBox', 'BoundingBox'), ('mBoundingSphere', 'Sphere'),
      ('mVertexStateIndex', 'uint32'), ('mNumPrimitives', 'uint32'), ('mNumBatches', 'uint32'),
      ('mPixelSize', 'float'), ('mBones', 'DCArray<Symbol>')]
LATER = [('mBatches[0]', 'DCArray<T3MeshBatch>'), ('mBatches[1]', 'DCArray<T3MeshBatch>'),
         ('mVertexStreams', 'BitSetBase<1>'), ('mBoundingBox', 'BoundingBox'), ('mBoundingSphere', 'Sphere'),
         ('mFlags', 'Flags'), ('mVertexStateIndex', 'uint32'), ('mNumPrimitives', 'uint32'),
         ('mNumBatches', 'uint32'), ('mVertexStart', 'uint32'), ('mVertexCount', 'uint32'),
         ('mTextureAtlasWidth', 'uint32'), ('mTextureAtlasHeight', 'uint32'), ('mPixelSize', 'float'),
         ('mDistance', 'float'), ('mBones', 'DCArray<Symbol>')]

print('7db8ec92 check:', hex(vcrc(True, S2)), '6e8c8850 check:', hex(vcrc(True, LATER)))
extra = [i for i, m in enumerate(LATER) if m not in S2]
for r in range(len(extra) + 1):
    for sub in itertools.combinations(extra, r):
        members = [m for i, m in enumerate(LATER) if m in S2 or i in sub]
        if vcrc(True, members) == 0xC73AC2D7:
            print('c73ac2d7:', [m[0] for m in members])
