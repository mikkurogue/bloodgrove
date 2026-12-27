#pragma once
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define _CRT_SECURE_NO_WARNINGS
#include <windows.h>
#include <io.h>
#endif
#include <stdio.h>
#include <time.h>
#include <SDL3/SDL.h>
#include <webgpu/webgpu.h>
#include <webgpu/wgpu.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
