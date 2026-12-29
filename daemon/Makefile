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
            -framework Foundation -Wl,-sectcreate,__TEXT,__info_plist,build/Info.plist
# One version for the whole project: the VERSION file at the top of the repo.
VERSION  := $(shell tr -d '[:space:]' < ../VERSION)

C_SRC    := main.c OutputFallback.c
CPP_SRC  := EqBridge.cpp
HEADERS  := EqBridge.hpp MicrophonePermission.h OutputFallback.h
# The C++ side is built from the header-only DSP library. Without this, a
# change to the profile reader or the filters would not rebuild the daemon.
DSP_HEADERS := $(wildcard ../dsp/include/honesteq/*.hpp)

C_OBJS   := $(patsubst %.c,build/%.o,$(C_SRC))
CPP_OBJS := $(patsubst %.cpp,build/%.o,$(CPP_SRC))
OBJS     := $(C_OBJS) $(CPP_OBJS) build/MicrophonePermission.o

.PHONY: all clean test
all: $(BUNDLE)/Contents/MacOS/honesteq-daemon

build/%.o: %.c $(HEADERS)
	@mkdir -p build
	$(CC) $(CFLAGS) -c $< -o $@

build/%.o: %.cpp $(HEADERS) $(DSP_HEADERS)
	@mkdir -p build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/MicrophonePermission.o: MicrophonePermission.m MicrophonePermission.h
	@mkdir -p build
	$(CC) $(CFLAGS) -fobjc-arc -c $< -o $@

# Info.plist with the project version written in. This copy is embedded in the
# executable and put in the bundle.
build/Info.plist: Info.plist ../VERSION
	@mkdir -p build
	cp Info.plist $@
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" $@

$(BIN): $(OBJS) build/Info.plist Makefile
	$(CXX) $(CXXFLAGS) $(LDFLAGS) $(OBJS) -o $(BIN)
	codesign --force --sign "$(CODESIGN_IDENTITY)" --identifier com.honesteq.audio $(BIN)
	codesign --verify --strict --all-architectures $(BIN)

# The app's icon, compiled into the helper's bundle too. actool needs full paths.
ICON       := $(abspath ../assets/HonestEQ.icon)
# Only icon.json as a dependency: the image names inside contain spaces,
# which make cannot use. After changing only an image, run "make -B".
ICON_FILES := $(ICON)/icon.json

$(BUNDLE)/Contents/MacOS/honesteq-daemon: $(BIN) build/Info.plist $(ICON_FILES)
	mkdir -p $(BUNDLE)/Contents/MacOS $(BUNDLE)/Contents/Resources
	cp $(BIN) $@
	cp build/Info.plist $(BUNDLE)/Contents/Info.plist
	xcrun actool "$(ICON)" --compile "$(abspath $(BUNDLE)/Contents/Resources)" \
	    --app-icon HonestEQ --platform macosx --minimum-deployment-target 11.0 \
	    --output-partial-info-plist "$(abspath build/icon-info.plist)" > /dev/null
	test -f $(BUNDLE)/Contents/Resources/Assets.car
	codesign --force --sign "$(CODESIGN_IDENTITY)" $(BUNDLE)
	codesign --verify --strict --all-architectures $(BUNDLE)

test: build/test-permission build/test-output-fallback build/test-eq-bridge
	./build/test-permission
	./build/test-output-fallback
	./build/test-eq-bridge

build/test-eq-bridge: tests/test_eq_bridge.cpp EqBridge.cpp EqBridge.hpp $(DSP_HEADERS)
	@mkdir -p build
	$(CXX) -std=c++17 -I../dsp/include -Wall -Wextra -Werror $< EqBridge.cpp -o $@

build/test-output-fallback: tests/test_output_fallback.c OutputFallback.c OutputFallback.h
	@mkdir -p build
	$(CC) -Wall -Wextra -Werror $< -o $@

build/test-permission: tests/test_permission.m MicrophonePermission.m MicrophonePermission.h
	@mkdir -p build
	$(CC) -Wall -Wextra -Werror -fobjc-arc -fblocks -framework AVFoundation -framework Foundation $< -o $@

clean:
	rm -rf build
