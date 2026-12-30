#!/bin/bash
set -eu
cd "$(dirname "$0")"
/usr/lib/qt6/moc ui.cpp -o ui.moc
g++ -fPIC -O2 -std=c++20 ui.cpp -o phoenix $(pkg-config --libs --cflags Qt6Quick)
