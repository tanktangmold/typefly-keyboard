#!/bin/zsh
# 编译 ask-screen.exe（要占屏幕的测试先问用户；输入法和屏幕向导共用）。用法见 askscreen.cpp 开头
cd "${0:A:h}"
x86_64-w64-mingw32-g++ -std=c++17 -O2 -s -static -municode -mwindows askscreen.cpp -o ${1:-ask-screen.exe} -lgdi32 -luser32 -lshell32
