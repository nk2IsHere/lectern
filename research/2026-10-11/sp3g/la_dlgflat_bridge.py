"""Bone CRC64 -> name via bonenames' candidate table (and BONE_HASHDB when set)."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import la_bonenames as bonenames
def bone_names():
    return {int(k, 16): v for k, v in bonenames.table().items()}
