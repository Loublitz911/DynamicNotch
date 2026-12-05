// Liest "Jetzt läuft" (MediaRemote) aus und gibt JSON-Zeilen aus.
// Wird in /usr/bin/perl geladen, weil macOS MediaRemote nur Apple-Programmen erlaubt.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>

typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*RegisterFn)(dispatch_queue_t);
typedef void (*GetPIDFn)(dispatch_queue_t, void (^)(int));
typedef void (*GetPlayingFn)(dispatch_queue_t, void (^)(BOOL));
typedef Boolean (*SendCmdFn)(int, NSDictionary *);
typedef void (*SetElapsedFn)(double);

static GetInfoFn getInfo;
static GetPIDFn getPID;
static GetPlayingFn getPlaying;
static SendCmdFn sendCmd;
static SetElapsedFn setElapsed;
static NSString *lastArtKey = nil;

static id str(id v) { return [v isKindOfClass:NSString.class] ? v : @""; }
static id num(id v) { return [v isKindOfClass:NSNumber.class] ? v : @0; }

static void emit(void) {
    dispatch_queue_t q = dispatch_get_main_queue();
    getInfo(q, ^(NSDictionary *info) {
        getPID(q, ^(int pid) {
            getPlaying(q, ^(BOOL playing) {
                NSMutableDictionary *o = [NSMutableDictionary new];
                NSString *bundle = [NSRunningApplication runningApplicationWithProcessIdentifier:pid].bundleIdentifier;
                o[@"bundle"] = bundle ?: @"";
                o[@"playing"] = @(playing);
                o[@"title"] = str(info[@"kMRMediaRemoteNowPlayingInfoTitle"]);
                o[@"artist"] = str(info[@"kMRMediaRemoteNowPlayingInfoArtist"]);
                o[@"album"] = str(info[@"kMRMediaRemoteNowPlayingInfoAlbum"]);
                o[@"duration"] = num(info[@"kMRMediaRemoteNowPlayingInfoDuration"]);
                o[@"elapsed"] = num(info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"]);
                o[@"rate"] = num(info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"]);
                id ts = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
                o[@"timestamp"] = @([ts isKindOfClass:NSDate.class] ? [ts timeIntervalSince1970] : NSDate.date.timeIntervalSince1970);
                id art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                NSData *data = [art isKindOfClass:NSData.class] ? art : nil;
                NSString *key = [NSString stringWithFormat:@"%@|%@|%lu", o[@"title"], o[@"album"], (unsigned long)data.length];
                if (![key isEqualToString:lastArtKey]) {
                    lastArtKey = key;
                    o[@"artwork"] = data ? [data base64EncodedStringWithOptions:0] : @"";
                }
                NSData *json = [NSJSONSerialization dataWithJSONObject:o options:0 error:nil];
                if (json) {
                    fwrite(json.bytes, 1, json.length, stdout);
                    fputc('\n', stdout);
                    fflush(stdout);
                }
            });
        });
    });
}

static void readCommands(void) {
    char line[256];
    while (fgets(line, sizeof line, stdin)) {
        NSString *cmd = [[NSString stringWithUTF8String:line]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([cmd isEqualToString:@"toggle"]) sendCmd(2, nil);
        else if ([cmd isEqualToString:@"next"]) sendCmd(4, nil);
        else if ([cmd isEqualToString:@"prev"]) sendCmd(5, nil);
        else if ([cmd isEqualToString:@"skipf"]) sendCmd(17, nil);
        else if ([cmd isEqualToString:@"skipb"]) sendCmd(18, nil);
        else if ([cmd hasPrefix:@"seek "]) setElapsed([[cmd substringFromIndex:5] doubleValue]);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ emit(); });
    }
    exit(0); // Notch wurde beendet
}

void notch_stream(void) {
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!h) { fprintf(stderr, "MediaRemote fehlt\n"); exit(1); }
    getInfo = (GetInfoFn)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    getPID = (GetPIDFn)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationPID");
    getPlaying = (GetPlayingFn)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    sendCmd = (SendCmdFn)dlsym(h, "MRMediaRemoteSendCommand");
    setElapsed = (SetElapsedFn)dlsym(h, "MRMediaRemoteSetElapsedTime");
    RegisterFn reg = (RegisterFn)dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
    if (!getInfo || !getPID || !getPlaying || !sendCmd || !reg) { fprintf(stderr, "Symbole fehlen\n"); exit(1); }

    reg(dispatch_get_main_queue());
    for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                                                    usingBlock:^(NSNotification *n) { emit(); }];
    }
    [NSTimer scheduledTimerWithTimeInterval:5 repeats:YES block:^(NSTimer *t) { emit(); }];
    [NSThread detachNewThreadWithBlock:^{ readCommands(); }];
    emit();
    CFRunLoopRun();
}
