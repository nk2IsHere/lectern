#!/usr/bin/env python3
"""Lists the version, capabilities, extensions and instruction-set imports of SPIR-V modules.

Used on DXVK's shader dumps from the oracle (DXVK_SHADER_DUMP_PATH, `<stage>.<hash>.spv`) to see
what DXVK's DXBC translation (dxbc-spirv, DXVK 3.1.1) asks of a Vulkan driver, against what
Impeller's shader pipeline accepts. Opcode and capability numbers are from the SPIR-V
specification [SRC SPIR-V 1.6 spec].

Usage: spv_caps.py <file.spv | dir>…
"""
import collections
import glob
import os
import struct
import sys

CAPS = {0: 'Matrix', 1: 'Shader', 9: 'Float16', 10: 'Float64', 11: 'Int64', 22: 'Int16', 39: 'Int8',
        32: 'ImageGatherExtended', 37: 'StorageImageReadWithoutFormat', 38: 'StorageImageWriteWithoutFormat',
        43: 'SampledBuffer', 44: 'ImageBuffer', 45: 'ImageMSArray', 50: 'SampleRateShading',
        51: 'MinLod', 52: 'Sampled1D', 53: 'Image1D', 56: 'StorageImageExtendedFormats', 57: 'ImageQuery',
        58: 'DerivativeControl', 60: 'TransformFeedback', 63: 'InterpolationFunction',
        4427: 'DrawParameters', 4437: 'StorageBuffer16BitAccess', 4447: 'SignedZeroInfNanPreserve',
        4448: 'DenormPreserve', 4449: 'DenormFlushToZero', 4450: 'RoundingModeRTE',
        5301: 'RuntimeDescriptorArray', 5345: 'VulkanMemoryModel', 5347: 'PhysicalStorageBufferAddresses',
        5302: 'InputAttachmentArrayDynamicIndexing', 5303: 'UniformTexelBufferArrayDynamicIndexing',
        5306: 'UniformBufferArrayNonUniformIndexing', 5307: 'SampledImageArrayNonUniformIndexing',
        5309: 'StorageImageArrayNonUniformIndexing', 5311: 'UniformTexelBufferArrayNonUniformIndexing',
        4423: 'SubgroupBallotKHR', 61: 'GroupNonUniform',
        62: 'GroupNonUniformVote', 6029: 'FloatControls2', 4433: 'StorageUniformBufferBlock16'}


def read(path):
    b = open(path, 'rb').read()
    w = struct.unpack('<%dI' % (len(b) // 4), b)
    assert w[0] == 0x07230203, path
    ver = '%d.%d' % ((w[1] >> 16) & 0xff, (w[1] >> 8) & 0xff)
    caps, exts, imports, ops = [], [], [], collections.Counter()
    i = 5
    while i < len(w):
        n, op = w[i] >> 16, w[i] & 0xffff
        if op == 17:
            caps.append(CAPS.get(w[i + 1], str(w[i + 1])))
        elif op in (10, 11):
            s = b[4 * (i + (1 if op == 10 else 2)):4 * (i + n)].split(b'\0')[0].decode()
            (exts if op == 10 else imports).append(s)
        ops[op] += 1
        i += max(n, 1)
    return ver, caps, exts, imports, ops


def main():
    files = []
    for a in sys.argv[1:]:
        files += sorted(glob.glob(a + '/*.spv')) if os.path.isdir(a) else [a]
    total = collections.Counter()
    for f in files:
        ver, caps, exts, imports, _ = read(f)
        total.update(['v' + ver] + caps + ['ext:' + e for e in exts] + ['import:' + e for e in imports])
    for k, v in sorted(total.items(), key=lambda kv: -kv[1]):
        print('%5d %s' % (v, k))
    print('%d modules' % len(files))


if __name__ == '__main__':
    main()
