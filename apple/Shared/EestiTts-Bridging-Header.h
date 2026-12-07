//
//  EestiTts-Bridging-Header.h
//  Bridging header of the EestiTts iOS and macOS speech extensions.
//
//  Exposes the ONNX Runtime C API (from the onnxruntime-c pod) to Swift.
//  The Objective-C wrapper has no setter for the CPU memory arena or the
//  memory pattern; OrtModel.swift switches both off through the C API
//  (see OrtModel.disableArenaAndMemPattern).

#include "onnxruntime_c_api.h"
