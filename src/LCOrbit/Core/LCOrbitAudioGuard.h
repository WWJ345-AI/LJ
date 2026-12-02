#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Keeps guest audio running across LiveContainer's own foreground transitions.
// Two keep-alives are involved: LC's built-in CZFHostKeepAlive (host process)
// and the fork's CZFKeepAlive.dylib, which TweakLoader also injects into every
// Guest. In the host the guard keeps the session from deactivating while other
// audio plays (or at least strips NotifyOthersOnDeactivation) and records every
// audio/scene transition to the runtime log. In a Guest the keep-alive's
// deactivation of the Guest's own session is dropped, because that is what
// silences a playing Guest the moment LC returns to the foreground.
@interface LCOrbitAudioGuard : NSObject
+ (void)install;                   // idempotent and retryable; host hooks in LC, guest guard inside Guests
+ (BOOL)installGuestGuard;         // always on inside Guests, no configuration needed; YES once hooked
+ (BOOL)deactivationGuardEnabled;  // key audioGuardEnabled, default YES (host only)
+ (BOOL)sceneGuardEnabled;         // key audioSceneGuardEnabled, default NO (host only, observe only)
@end
NS_ASSUME_NONNULL_END
