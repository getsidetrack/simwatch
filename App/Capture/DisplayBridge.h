#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceObjC.h>

NS_ASSUME_NONNULL_BEGIN
@interface SWDisplay : NSObject
+ (nullable instancetype)openDevice:(NSString *)udid
                                set:(NSString *)path
                          developer:(NSString *)developer
                             screen:(uint32_t)screen;
- (nullable IOSurface *)surface;
@end
NS_ASSUME_NONNULL_END
