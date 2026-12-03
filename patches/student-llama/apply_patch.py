#!/usr/bin/env python3
"""Apply a reviewed patch to the pinned MIT-licensed plugin in the pub cache."""
import hashlib
import os
from pathlib import Path
import shutil

root = Path(__file__).resolve().parents[2]
cache = Path(os.environ.get('PUB_CACHE', str(Path.home() / '.pub-cache')))
target = cache / 'hosted/pub.dev/llama_flutter_android-0.2.6/android/src/main/cpp/jni_wrapper.cpp'
patch = root / 'patches/student-llama/jni_wrapper.cpp'
expected = '91cf6413e5e39bf5e8d8803b65ad1b7afe60b294ad4b42a0bc389e35e23f0248'
if not target.is_file():
    raise SystemExit(f'Pinned plugin source missing: {target}')
actual = hashlib.sha256(target.read_bytes()).hexdigest()
patched = hashlib.sha256(patch.read_bytes()).hexdigest()
if actual != patched and actual != expected:
    raise SystemExit(f'Plugin source hash mismatch: {actual}')
if actual != patched:
    shutil.copyfile(patch, target)
print(f'Applied pinned llama UTF-8 fix: {patched}')
