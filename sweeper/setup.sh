#!/usr/bin/env bash

rm -rf build && mkdir build
cmake --preset release
cmake --build build/release 
ln -s build/release/sweeper sweeper
