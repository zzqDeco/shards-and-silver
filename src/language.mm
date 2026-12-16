#import <Foundation/Foundation.h>

// The in-game choice is local to this device. All other locales use English.
extern "C" int language_chinese() {
    @autoreleasepool {
        NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:@"ShardsLanguage"];
        if (saved) return [saved isEqualToString:@"zh"];
        NSString *first = [[NSLocale preferredLanguages] firstObject];
        return [[NSLocale localeWithLocaleIdentifier:first].languageCode isEqualToString:@"zh"];
    }
}

extern "C" void save_language(int chinese) {
#ifndef SHARDS_TEST
    @autoreleasepool {
        [[NSUserDefaults standardUserDefaults] setObject:(chinese ? @"zh" : @"en") forKey:@"ShardsLanguage"];
    }
#endif
}
