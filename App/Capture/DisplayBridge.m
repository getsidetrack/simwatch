#import "DisplayBridge.h"
#import <dlfcn.h>

// The simulator's remote proxies forward Objective-C messages. Keep all
// private selectors and exception handling here. No input APIs are loaded.
@protocol SWContext
+ (id)sharedServiceContextForDeveloperDir:(NSString *)path error:(NSError **)error;
- (id)deviceSetWithPath:(NSString *)path error:(NSError **)error;
@end
@protocol SWDeviceSet
- (NSArray *)availableDevices;
@end
@protocol SWDevice
- (NSUUID *)UDID;
- (id)io;
@end
@protocol SWDeviceIO
- (NSArray *)ioPorts;
@end
@protocol SWPort
- (id)descriptor;
@end
@protocol SWDisplayPort
- (id)screenProperties;
- (IOSurface *)framebufferSurface;
@end
@protocol SWProperties
- (uint32_t)screenID;
@end

@implementation SWDisplay {
  id<SWDisplayPort> _display;
  NSArray *_owners;
}

+ (instancetype)openDevice:(NSString *)udid set:(NSString *)path
                 developer:(NSString *)developer screen:(uint32_t)screen {
  static Class<SWContext> service;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    if (dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", RTLD_LOCAL | RTLD_NOW)) {
      service = NSClassFromString(@"SimServiceContext");
    }
  });
  @try {
    id<SWContext> context = [service sharedServiceContextForDeveloperDir:developer error:NULL];
    id<SWDeviceSet> set = [context deviceSetWithPath:path error:NULL];
    for (id<SWDevice> device in set.availableDevices) {
      if (![device.UDID.UUIDString isEqualToString:udid]) continue;
      id<SWDeviceIO> io = device.io;
      for (id<SWPort> port in io.ioPorts) {
        id<SWDisplayPort> display = port.descriptor;
        if (![(id)display respondsToSelector:@selector(framebufferSurface)] ||
            ![(id)display respondsToSelector:@selector(screenProperties)]) continue;
        id<SWProperties> properties = display.screenProperties;
        if (properties.screenID != screen) continue;
        SWDisplay *result = [SWDisplay new];
        result->_owners = @[context, set, device, io, port];
        result->_display = display;
        return result;
      }
    }
  } @catch (NSException *exception) {
    return nil;
  }
  return nil;
}

- (IOSurface *)surface {
  @try {
    return _display.framebufferSurface;
  } @catch (NSException *exception) {
    return nil;
  }
}
@end
