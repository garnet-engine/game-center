#import <Foundation/Foundation.h>
#import <GameKit/GameKit.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

static void garnet_copy_string(NSString *source, char *out, int32_t capacity) {
    if (!out || capacity <= 0) return;
    if (!source) {
        out[0] = '\0';
        return;
    }
    const char *utf8 = [source UTF8String];
    if (!utf8) {
        out[0] = '\0';
        return;
    }
    strncpy(out, utf8, (size_t)(capacity - 1));
    out[capacity - 1] = '\0';
}

bool garnet_gc_is_authenticated(void) {
    @autoreleasepool {
        return [GKLocalPlayer localPlayer].isAuthenticated;
    }
}

bool garnet_gc_is_underage(void) {
    @autoreleasepool {
        return [GKLocalPlayer localPlayer].isUnderage;
    }
}

void garnet_gc_player_id(char *out, int32_t capacity) {
    @autoreleasepool {
        GKLocalPlayer *player = [GKLocalPlayer localPlayer];
        if (!player.isAuthenticated) {
            garnet_copy_string(nil, out, capacity);
            return;
        }
        garnet_copy_string(player.gamePlayerID, out, capacity);
    }
}

void garnet_gc_display_name(char *out, int32_t capacity) {
    @autoreleasepool {
        GKLocalPlayer *player = [GKLocalPlayer localPlayer];
        if (!player.isAuthenticated) {
            garnet_copy_string(nil, out, capacity);
            return;
        }
        garnet_copy_string(player.displayName, out, capacity);
    }
}

void garnet_gc_authenticate(void) {
    @autoreleasepool {
        GKLocalPlayer *player = [GKLocalPlayer localPlayer];
        player.authenticateHandler = ^(id viewController, NSError *error) {
            (void)viewController;
            (void)error;
        };
    }
}

bool garnet_gc_report_achievement(const char *identifier, double percent, bool banner) {
    if (!identifier) return false;
    @autoreleasepool {
        if (![GKLocalPlayer localPlayer].isAuthenticated) return false;
        NSString *achId = [NSString stringWithUTF8String:identifier];
        GKAchievement *ach = [[GKAchievement alloc] initWithIdentifier:achId];
        ach.percentComplete = percent;
        ach.showsCompletionBanner = banner;
        [GKAchievement reportAchievements:@[ach] withCompletionHandler:^(NSError *error) {
            (void)error;
        }];
        return true;
    }
}

bool garnet_gc_submit_score(const char *board_id, int64_t score, uint64_t context) {
    if (!board_id) return false;
    @autoreleasepool {
        if (![GKLocalPlayer localPlayer].isAuthenticated) return false;
        NSString *lbId = [NSString stringWithUTF8String:board_id];
        [GKLeaderboard submitScore:(NSInteger)score
                           context:(NSUInteger)context
                            player:[GKLocalPlayer localPlayer]
                    leaderboardIDs:@[lbId]
                 completionHandler:^(NSError *error) {
                     (void)error;
                 }];
        return true;
    }
}

void garnet_gc_set_access_point(bool active, int32_t location, bool show_highlights) {
    @autoreleasepool {
        GKAccessPoint *ap = [GKAccessPoint shared];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        if ([ap respondsToSelector:@selector(setShowHighlights:)]) {
            ap.showHighlights = show_highlights;
        }
#pragma clang diagnostic pop
        switch (location) {
            case 0: ap.location = GKAccessPointLocationTopLeading; break;
            case 1: ap.location = GKAccessPointLocationTopTrailing; break;
            case 2: ap.location = GKAccessPointLocationBottomLeading; break;
            default: ap.location = GKAccessPointLocationBottomTrailing; break;
        }
        ap.active = active;
    }
}

bool garnet_gc_icloud_write(const char *slot, const uint8_t *bytes, int32_t length) {
    if (!slot || (!bytes && length > 0) || length < 0) return false;
    @autoreleasepool {
        NSUbiquitousKeyValueStore *store = [NSUbiquitousKeyValueStore defaultStore];
        NSString *key = [NSString stringWithUTF8String:slot];
        NSData *data = [NSData dataWithBytes:bytes length:(NSUInteger)length];
        [store setData:data forKey:key];
        return [store synchronize];
    }
}

int32_t garnet_gc_icloud_read(const char *slot, uint8_t *out, int32_t capacity) {
    if (!slot) return -1;
    @autoreleasepool {
        NSUbiquitousKeyValueStore *store = [NSUbiquitousKeyValueStore defaultStore];
        NSString *key = [NSString stringWithUTF8String:slot];
        NSData *data = [store dataForKey:key];
        if (!data) return -1;
        int32_t len = (int32_t)data.length;
        if (out && capacity >= len) {
            memcpy(out, data.bytes, (size_t)len);
        }
        return len;
    }
}

bool garnet_gc_icloud_delete(const char *slot) {
    if (!slot) return false;
    @autoreleasepool {
        NSUbiquitousKeyValueStore *store = [NSUbiquitousKeyValueStore defaultStore];
        NSString *key = [NSString stringWithUTF8String:slot];
        if (![store objectForKey:key]) return false;
        [store removeObjectForKey:key];
        [store synchronize];
        return true;
    }
}
