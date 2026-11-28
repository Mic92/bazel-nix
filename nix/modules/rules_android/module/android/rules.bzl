"""Where projects load the Android rules from."""

load("//rules:rules.bzl", _aar_import = "aar_import", _android_binary = "android_binary", _android_library = "android_library")

aar_import = _aar_import
android_binary = _android_binary
android_library = _android_library
