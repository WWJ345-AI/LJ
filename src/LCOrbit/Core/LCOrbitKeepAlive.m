#import "LCOrbitKeepAlive.h"
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import "LCOrbitLog.h"
#import "LCOrbitStorage.h"

static NSString *const KAModule=@"LCFloatingMenu";

// The bead keeps its own keys on the LCFloatingMenu scope so they sit next to
// the rest of the settings and survive updates.
static BOOL KABool(NSString *key,BOOL fallback) {
    id value=[[LCOrbitStorage preferences] objectForKey:[LCOrbitStorage key:key forModule:KAModule]];
    return value?[value boolValue]:fallback;
}
static NSInteger KAInteger(NSString *key,NSInteger fallback) {
    id value=[[LCOrbitStorage preferences] objectForKey:[LCOrbitStorage key:key forModule:KAModule]];
    return value?[value integerValue]:fallback;
}

// 0.5 s of silent 16-bit mono PCM. Played on a loop, it tells the system the
// host is still producing audio, which is the only background mode LiveContainer
// declares; nothing can be heard.
static NSData *KASilentWAV(void) {
    static NSData *wav=nil;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        const NSUInteger frames=22050;
        uint32_t sampleRate=44100;
        uint32_t byteRate=sampleRate*2;
        uint32_t dataBytes=(uint32_t)(frames*2);
        uint32_t riffBytes=36+dataBytes;
        uint32_t fmtBytes=16;
        uint16_t format=1,channels=1,blockAlign=2,bits=16;
        NSMutableData *d=[NSMutableData dataWithCapacity:44+dataBytes];
        [d appendBytes:"RIFF" length:4];
        [d appendBytes:&riffBytes length:4];
        [d appendBytes:"WAVEfmt " length:8];
        [d appendBytes:&fmtBytes length:4];
        [d appendBytes:&format length:2];
        [d appendBytes:&channels length:2];
        [d appendBytes:&sampleRate length:4];
        [d appendBytes:&byteRate length:4];
        [d appendBytes:&blockAlign length:2];
        [d appendBytes:&bits length:2];
        [d appendBytes:"data" length:4];
        [d appendBytes:&dataBytes length:4];
        [d appendData:[NSMutableData dataWithLength:dataBytes]];
        wav=[d copy];
    });
    return wav;
}

@implementation LCOrbitKeepAlive {
    AVAudioPlayer *_player;
    NSTimer *_watchdog;
    NSDate *_startedAt;
    NSUInteger _tickCount;
}

+ (instancetype)shared {
    static LCOrbitKeepAlive *instance;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        instance=[LCOrbitKeepAlive new];
        [instance installObservers];
    });
    return instance;
}

- (BOOL)running {
    return _player.isPlaying;
}

- (NSTimeInterval)elapsed {
    return _startedAt?-[_startedAt timeIntervalSinceNow]:0;
}

- (void)installObservers {
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(didEnterBackground:)
                   name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(willEnterForeground:)
                   name:UIApplicationWillEnterForegroundNotification object:nil];
    [center addObserver:self selector:@selector(audioInterrupted:)
                   name:AVAudioSessionInterruptionNotification object:nil];
    [center addObserver:self selector:@selector(mediaServicesReset:)
                   name:AVAudioSessionMediaServicesWereResetNotification object:nil];
}

- (BOOL)enabled {
    return KABool(@"keepAliveEnabled",NO);
}
- (NSInteger)limitMinutes {
    return MAX(5,KAInteger(@"keepAliveMinutes",30));
}

- (void)refreshConfiguration {
    if(![self enabled]) { [self stop]; return; }
    if(UIApplication.sharedApplication.applicationState!=UIApplicationStateBackground) {
        [self stop];
        return;
    }
    if(![self running]) {
        if(!_startedAt) _startedAt=[NSDate date];
        [self startPlayback];
    }
    [self armWatchdog];
}

- (void)didEnterBackground:(NSNotification *)note {
    if(![self enabled]) return;
    _startedAt=[NSDate date];
    _tickCount=0;
    BOOL playing=[self startPlayback];
    [self armWatchdog];
    [LCOrbitLog appendEvent:@"keepalive-start"
                     details:@{@"playing":@(playing),@"minutes":@([self limitMinutes])}
                        kind:@"runtime"];
}

- (void)willEnterForeground:(NSNotification *)note {
    if(_watchdog) [LCOrbitLog appendEvent:@"keepalive-stop" details:@{@"reason":@"foreground"} kind:@"runtime"];
    [self stop];
}

- (void)audioInterrupted:(NSNotification *)note {
    NSNumber *type=note.userInfo[AVAudioSessionInterruptionTypeKey];
    if(type.integerValue!=AVAudioSessionInterruptionTypeEnded) return;
    // A phone call or another app taking the session must not end the run:
    // reacquire it once the system says the interruption is over.
    if([self enabled] && UIApplication.sharedApplication.applicationState==UIApplicationStateBackground) {
        [self startPlayback];
        [self armWatchdog];
    }
}

- (void)mediaServicesReset:(NSNotification *)note {
    // The audio server restarted: drop the dead player and build a new one.
    _player=nil;
    if([self enabled] && UIApplication.sharedApplication.applicationState==UIApplicationStateBackground)
        [self startPlayback];
}

- (BOOL)startPlayback {
    if(!_player) {
        NSError *error=nil;
        _player=[[AVAudioPlayer alloc] initWithData:KASilentWAV() error:&error];
        if(!_player) {
            [LCOrbitLog appendEvent:@"keepalive-player-failed"
                             details:error.localizedDescription kind:@"runtime"];
            return NO;
        }
        _player.numberOfLoops=-1;
        _player.volume=0;
        [_player prepareToPlay];
    }
    AVAudioSession *session=AVAudioSession.sharedInstance;
    NSError *sessionError=nil;
    // Mixing keeps music playing: the keep-alive track must never take the
    // audio route away from the guest.
    [session setCategory:AVAudioSessionCategoryPlayback
             withOptions:AVAudioSessionCategoryOptionMixWithOthers error:&sessionError];
    [session setActive:YES error:&sessionError];
    if(sessionError) {
        [LCOrbitLog appendEvent:@"keepalive-session-failed"
                         details:sessionError.localizedDescription kind:@"runtime"];
    }
    return [_player play];
}

- (void)stop {
    if(_watchdog) { [_watchdog invalidate]; _watchdog=nil; }
    if(_player.isPlaying) [_player stop];
    _player=nil;
    // Leaving the session active would keep the audio route pinned. Deactivate
    // without notifying: telling other sessions to "resume" here is what made
    // the guest's music pause the moment LC returned to the foreground.
    [AVAudioSession.sharedInstance setActive:NO withOptions:0 error:nil];
    _startedAt=nil;
}

- (void)armWatchdog {
    if(_watchdog) return;
    // 1.1.7: always on while keep-alive runs. A 30–60 s timer costs nothing
    // measurable, and without it one interruption (call, route change, memory
    // pressure) would silently end the run. The old keepAliveWatchdog
    // preference is ignored.
    _watchdog=[NSTimer scheduledTimerWithTimeInterval:30 target:self
                                            selector:@selector(tick:) userInfo:nil repeats:YES];
    _watchdog.tolerance=5;
}

- (void)tick:(NSTimer *)timer {
    if(![self enabled] || UIApplication.sharedApplication.applicationState!=UIApplicationStateBackground) {
        [self stop];
        return;
    }
    NSTimeInterval elapsed=self.elapsed;
    if(elapsed>=self.limitMinutes*60) {
        [LCOrbitLog appendEvent:@"keepalive-limit"
                         details:@{@"elapsed":@((NSInteger)elapsed),@"minutes":@([self limitMinutes])}
                            kind:@"runtime"];
        [self stop];
        return;
    }
    if(!self.running) {
        // The system took the player down (interruption, route change, memory
        // pressure). Build a fresh one and put it back.
        _player=nil;
        [self startPlayback];
        [LCOrbitLog appendEvent:@"keepalive-revive" details:@{@"elapsed":@((NSInteger)elapsed)} kind:@"runtime"];
    }
    // Adaptive cadence: 30 s for the first five minutes, 45 s up to ten, then
    // 60 s. Re-arming replaces the interval the run loop already holds.
    NSTimeInterval interval=elapsed<300?30:(elapsed<600?45:60);
    if(fabs(timer.timeInterval-interval)>.5) {
        [timer invalidate];
        _watchdog=[NSTimer scheduledTimerWithTimeInterval:interval target:self
                                               selector:@selector(tick:) userInfo:nil repeats:YES];
        _watchdog.tolerance=5;
    }
    _tickCount++;
}

@end
