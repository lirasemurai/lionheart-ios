#pragma once
#import <Foundation/Foundation.h>

// The first value in each list is the launch default. Never pass unvalidated
// preferences to the engine, even when upgrading from a different build.
static inline NSArray<NSString *> *choices(NSString *key) {
    if ([key isEqual:@"Speed"]) return @[@"1",@"2",@"3"];
    if ([key isEqual:@"Renderer"]) return @[@"vulkan",@"soft"];
    if ([key isEqual:@"Resolution"]) return @[@"1",@"2",@"3",@"4",@"6",@"8"];
    if ([key isEqual:@"PGXP"]) return @[@"off",@"vertex",@"perspective"];
    if ([key isEqual:@"MSAA"]) return @[@"1",@"2",@"4",@"8"];
    if ([key isEqual:@"CRT"]) return @[@"off",@"pvm",@"tv",@"arcade"];
    if ([key isEqual:@"Touch size"]) return @[@"100",@"85",@"70"];
    if ([key isEqual:@"Opacity"]) return @[@"80",@"100",@"35",@"55"];
    if ([key isEqual:@"Stick dead zone"]) return @[@"36",@"45",@"55",@"20",@"28"];
    if ([key isEqual:@"Touch controls"]) return @[@"Auto",@"Always",@"Menu only"];
    return @[@"0",@"1"];
}
static inline NSString *prefKey(NSString *key) { return [@"LH." stringByAppendingString:key]; }
static inline NSString *pref(NSString *key) {
    NSString *v = [NSUserDefaults.standardUserDefaults stringForKey:prefKey(key)];
    NSArray *valid = choices(key);
    return v && [valid containsObject:v] ? v : valid.firstObject;
}
static inline void advancePref(NSString *key, NSInteger delta) {
    NSArray *values = choices(key);
    NSInteger n = values.count, i = [values indexOfObject:pref(key)];
    [NSUserDefaults.standardUserDefaults setObject:values[(i+n+delta)%n] forKey:prefKey(key)];
}
