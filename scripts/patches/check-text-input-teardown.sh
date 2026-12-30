#!/bin/bash
# Test ARC lifetime ordering, without changing or rebuilding the SDK.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
d="$(mktemp -d "${TMPDIR:-/tmp}/reelnest-text-input.XXXXXXXX")"
trap 'rm -rf "$d"' EXIT
cd "$d"
src=engine/src/flutter/shell/platform/darwin/macos/framework/Source/FlutterTextInputPlugin.mm
mkdir -p "$(dirname "$src")"
cp "$root/.fvm/macos/$src" "$src"
cp "$src" original.mm
git apply "$root/scripts/patches/flutter-macos-text-input-teardown.patch"

for version in original.mm "$src"; do
  cat >guard.mm <<'EOF'
#import <Foundation/Foundation.h>
@protocol FlutterTextInputPluginDelegate @end
static int dead = 0, live = 0;

@interface Relay : NSObject
@property (weak) id parent;
@end
@implementation Relay
- (void)setMethodCallHandler:(id)handler {
  if (self.parent) {
    live++;
  } else {
    dead++;
  }
}
@end

@interface Plugin : NSObject {
 @public
  __weak id<FlutterTextInputPluginDelegate> _delegate;
  Relay *_channel;
}
@end
@implementation Plugin
EOF
  sed -n '/^- (void)dealloc {/,/^}/p' "$version" >>guard.mm
  cat >>guard.mm <<'EOF'
@end

@interface Engine : NSObject <FlutterTextInputPluginDelegate>
@property (strong) Plugin *plugin;
@end
@implementation Engine
- (instancetype)init {
  if ((self = [super init])) {
    _plugin = [Plugin new];
    _plugin->_delegate = self;
    _plugin->_channel = [Relay new];
    _plugin->_channel.parent = self;
  }
  return self;
}
@end

int main(int argc, char **argv) {
  @autoreleasepool {
    for (int i = 0; i < 100; i++) {
      __attribute__((objc_precise_lifetime)) Engine *engine = [Engine new];
      if (i % 2 == 0) engine.plugin = nil;
    }
  }
  printf("live=%d dead=%d\n", live, dead);
  return live != 50 || dead != atoi(argv[1]);
}
EOF
  xcrun clang++ -fobjc-arc -framework Foundation guard.mm -o guard
  if [ "$version" = original.mm ]; then
    ./guard 50
  else
    ./guard 0
  fi
done
