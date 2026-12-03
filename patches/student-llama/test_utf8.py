#!/usr/bin/env python3
"""Compile the exact JNI buffering lambda with a minimal fake JNI callback."""
from pathlib import Path
import subprocess, tempfile
p = Path(__file__).with_name('jni_wrapper.cpp')
s = p.read_text(encoding='utf-8-sig')
start = s.index('    std::string pending_utf8;')
end = s.index('    // Generation loop', start)
lambda_source = s[start:end]
source = r'''
#include <cassert>
#include <cstdint>
#include <string>
#include <vector>
#include <cstdio>
using jchar = char16_t;
using jsize = int;
using jstring = std::u16string*;
std::u16string received;
struct FakeEnv {
 jstring NewString(const jchar* data, jsize n) { return new std::u16string(data, data+n); }
 void CallObjectMethod(void*, int, jstring text) { received += *text; }
 void DeleteLocalRef(jstring text) { delete text; }
};
int main() {
 FakeEnv e; FakeEnv* env = &e; void* g_token_callback = nullptr; int invokeMethod = 0;
''' + lambda_source + r'''
 const std::string text = u8"理论力学 1+2−3×4÷5 √ ∫ 😀 中文测试";
 const std::u16string want = u"理论力学 1+2−3×4÷5 √ ∫ 😀 中文测试";
 for (int repeat=0; repeat<20; ++repeat) for (char c : text) {
   pending_utf8.push_back(c); emit_utf8(false);
 }
 emit_utf8(true);
 std::u16string expected; for (int i=0;i<20;++i) expected += want;
 assert(received == expected);
 assert(pending_utf8.empty());
 received.clear(); pending_utf8.assign("\xf0\x9f",2); emit_utf8(false);
 assert(received.empty() && pending_utf8.size()==2);
 emit_utf8(true); assert(!received.empty() && pending_utf8.empty());
 puts("UTF-8 one-byte token splits, emoji and truncated tail: passed");
}
'''
with tempfile.TemporaryDirectory() as td:
    cpp=Path(td)/'test.cpp'; exe=Path(td)/'test'; cpp.write_text(source,encoding='utf-8')
    subprocess.run(['g++','-std=c++17','-Wall','-Werror',str(cpp),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
