#ifndef CMEDIAREMOTE_SHIM_H
#define CMEDIAREMOTE_SHIM_H

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

void KRRegisterForNowPlayingNotifications(dispatch_queue_t queue);
void KRGetNowPlayingInfo(dispatch_queue_t queue, void (^completion)(NSDictionary * _Nullable info));

NS_ASSUME_NONNULL_END

#endif
