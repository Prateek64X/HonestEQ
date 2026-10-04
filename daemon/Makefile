BIN      := build/honesteq-daemon
BUNDLE   := build/HonestEQAudio.app
# Override with a certificate identity for consent continuity across updates.
CODESIGN_IDENTITY ?= -
CC       ?= cc
CXX      ?= c++
COMMON   := -arch arm64 -arch x86_64 -O2 -Wall -Wextra -Wno-unused-parameter \
            -mmacosx-version-min=11.0
CFLAGS   := $(COMMON)
CXXFLAGS := $(COMMON) -std=c++17 -I../dsp/include
LDFLAGS  := -framework CoreAudio -framework AudioUnit -framework AudioToolbox \
            -framework CoreFoundation -framework IOKit -framework AVFoundation \
            -framework Foundation -Wl,-sectcreate,__TEXT,__info_plist,Info.plist

C_SRC    := main.c OutputFallback.c
CPP_SRC  := EqBridge.cpp
HEADERS  := EqBridge.hpp MicrophonePermission.h OutputFallback.h

C_OBJS   := $(patsubst %.c,build/%.o,$(C_SRC))
CPP_OBJS := $(patsubst %.cpp,build/%.o,$(CPP_SRC))
OBJS     := $(C_OBJS) $(CPP_OBJS) build/MicrophonePermission.o

.PHONY: all clean test
all: $(BUNDLE)/Contents/MacOS/honesteq-daemon

build/%.o: %.c $(HEADERS)
	@mkdir -p build
	$(CC) $(CFLAGS) -c $< -o $@

build/%.o: %.cpp $(HEADERS)
	@mkdir -p build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/MicrophonePermission.o: MicrophonePermission.m MicrophonePermission.h
	@mkdir -p build
	$(CC) $(CFLAGS) -fobjc-arc -c $< -o $@

$(BIN): $(OBJS) Info.plist Makefile
	$(CXX) $(CXXFLAGS) $(LDFLAGS) $(OBJS) -o $(BIN)
	codesign --force --sign "$(CODESIGN_IDENTITY)" --identifier com.honesteq.audio $(BIN)
	codesign --verify --strict --all-architectures $(BIN)

$(BUNDLE)/Contents/MacOS/honesteq-daemon: $(BIN) Info.plist
	mkdir -p $(BUNDLE)/Contents/MacOS
	cp $(BIN) $@
	cp Info.plist $(BUNDLE)/Contents/Info.plist
	codesign --force --sign "$(CODESIGN_IDENTITY)" $(BUNDLE)
	codesign --verify --strict --all-architectures $(BUNDLE)

test: build/test-permission build/test-output-fallback
	./build/test-permission
	./build/test-output-fallback

build/test-output-fallback: tests/test_output_fallback.c OutputFallback.c OutputFallback.h
	@mkdir -p build
	$(CC) -Wall -Wextra -Werror $< -o $@

build/test-permission: tests/test_permission.m MicrophonePermission.m MicrophonePermission.h
	@mkdir -p build
	$(CC) -Wall -Wextra -Werror -fobjc-arc -fblocks -framework AVFoundation -framework Foundation $< -o $@

clean:
	rm -rf build
