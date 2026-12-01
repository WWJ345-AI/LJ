#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Host-process keep-alive: while LC is in the background, loop a silent
/// audio track so the system keeps the multi-task windows alive. Nothing plays
/// in the foreground, and the run stops itself after the configured limit.
@interface LCOrbitKeepAlive : NSObject
+ (instancetype)shared;
@property(nonatomic,assign,readonly) BOOL running;
@property(nonatomic,readonly) NSTimeInterval elapsed;
/// Re-read the enable flag/minutes/watchdog switches after Settings changes.
- (void)refreshConfiguration;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
