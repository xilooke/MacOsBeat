#import "CMediaRemoteShim.h"
#import <dlfcn.h>

typedef void (*MRRegisterFn)(dispatch_queue_t queue);
typedef void (*MRGetInfoFn)(dispatch_queue_t queue, void (^completion)(CFDictionaryRef _Nullable info));

static void *KRMediaRemoteHandle(void) {
    static void *handle = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    });
    return handle;
}

void KRRegisterForNowPlayingNotifications(dispatch_queue_t queue) {
    void *handle = KRMediaRemoteHandle();
    if (!handle) return;
    MRRegisterFn fn = (MRRegisterFn)dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications");
    if (fn) {
        fn(queue);
    }
}

void KRGetNowPlayingInfo(dispatch_queue_t queue, void (^completion)(NSDictionary * _Nullable info)) {
    void *handle = KRMediaRemoteHandle();
    if (!handle) {
        dispatch_async(queue, ^{
            completion(nil);
        });
        return;
    }
    MRGetInfoFn fn = (MRGetInfoFn)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
    if (!fn) {
        dispatch_async(queue, ^{
            completion(nil);
        });
        return;
    }
    void (^copiedCompletion)(NSDictionary * _Nullable) = [completion copy];
    fn(queue, ^(CFDictionaryRef _Nullable cfInfo) {
        NSDictionary *dict = cfInfo ? (__bridge NSDictionary *)cfInfo : nil;
        copiedCompletion(dict);
    });
}
