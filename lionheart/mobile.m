#import <UIKit/UIKit.h>
#import <CoreHaptics/CoreHaptics.h>
#import <GameController/GameController.h>
#import <QuartzCore/QuartzCore.h>
#include "mobile_pad.h"
#include <math.h>
#include <stdio.h>

static UIColor *ink(void) { return [UIColor colorWithRed:.045 green:.08 blue:.14 alpha:.72]; }
static UIColor *aqua(void) { return [UIColor colorWithRed:.38 green:.94 blue:.86 alpha:1]; }
#import "settings.h"
enum { HomePage, VideoPage, EffectsPage, ControlsPage, StatesPage, DiscPage, PlayPage, RowCount=7 };
extern unsigned host_states_slot(void);
extern void host_states_slot_step(int direction);
extern int host_states_slot_available(unsigned slot,char *date,size_t capacity);
static unsigned presented;
void mobile_presented(void) { __atomic_fetch_add(&presented,1,__ATOMIC_RELAXED); }
static uint16_t word = UINT16_MAX;
uint16_t mobile_buttons(void) { return word; }

static int speed=1, noEncounters, autoDisc, analog, rumble;
static uint8_t sticks[4]={128,128,128,128};
int mobile_speed(void) { return speed; }
int mobile_no_encounters(void) { return noEncounters; }
int mobile_auto_disc(void) { return autoDisc; }
int mobile_analog(void) { return analog; }
void mobile_axes(uint8_t *axes) { memcpy(axes,sticks,4); }
@interface MobileDeck : UIView
@property(nonatomic,strong) NSMutableDictionary<NSNumber *,UILabel *> *keys;
@property(nonatomic,strong) NSMapTable<UITouch *,NSNumber *> *fingers;
@property(nonatomic,strong) UIButton *menu, *prevDisc, *nextDisc;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UILabel *heading;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) NSMutableArray<UIButton *> *rows;
@property(nonatomic,copy) NSString *deviceName;
@property(nonatomic) CGPoint centerPad;
@property(nonatomic) CGFloat unit, opacity, sizeFactor;
@property(nonatomic) float deadZone;
@property(nonatomic) BOOL connected, autoHide, showFPS, swap, invert;
@property(nonatomic) CFTimeInterval revealUntil;
@property(nonatomic) NSInteger page;
@property(nonatomic,copy) NSArray<NSString *> *items;
@property(nonatomic,strong) UIButton *back;
@property(nonatomic,strong) UILabel *fps;
- (void)readPreferences;
- (void)visibility;
@property(nonatomic) BOOL paused, hideKeys, suppress;
@property(nonatomic) NSInteger selection, confirm, disc, count, mounted, action;
@property(nonatomic) uint16_t previous, latched, highlighted;
- (void)refresh;
- (void)tick:(uint16_t)pad;
@end

@implementation MobileDeck
- (UILabel *)label:(NSString *)title size:(CGFloat)size {
    UILabel *v = [[UILabel alloc] init];
    v.text = title;
    v.font = [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
    v.textColor = UIColor.whiteColor;
    v.textAlignment = NSTextAlignmentCenter;
    v.adjustsFontSizeToFitWidth = YES;
    v.minimumScaleFactor = .65;
    v.clipsToBounds = YES;
    return v;
}
- (UIButton *)button:(NSString *)title {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [b setTitle:title forState:UIControlStateNormal];
    b.backgroundColor = ink();
    b.layer.cornerRadius = 13;
    [b addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.multipleTouchEnabled = YES;
    _keys = [NSMutableDictionary dictionary];
    _fingers = [NSMapTable weakToStrongObjectsMapTable];

    NSArray *names = @[@"SELECT",@"L3",@"R3",@"START",@"▲",@"▶",@"▼",@"◀",
                       @"L2",@"R2",@"L1",@"R1",@"△",@"○",@"×",@"□"];
    for (int i=0; i<16; ++i) {
        UILabel *key = [self label:names[i] size:i>=12 ? 32 : i<4 ? 12 : 17];
        key.backgroundColor = ink();
        key.layer.borderWidth = 1;
        key.layer.borderColor = [UIColor colorWithWhite:1 alpha:.36].CGColor;
        key.hidden = _hideKeys;
        key.alpha = .80;
        if (i>=12) key.textColor = @[aqua(), UIColor.systemRedColor,
            UIColor.systemTealColor, UIColor.systemPinkColor][i-12];
        _keys[@(1<<i)] = key;
        [self addSubview:key];
    }
    _fps = [self label:@"– FPS" size:14];
    _fps.backgroundColor = ink();
    _fps.layer.cornerRadius = 9;
    [self addSubview:_fps];
    _menu = [self button:@"Menu"];
    [self addSubview:_menu];
    _panel = [[UIView alloc] init];
    _panel.backgroundColor = [UIColor colorWithRed:.04 green:.075 blue:.13 alpha:.97];
    _panel.layer.cornerRadius = 23;
    _panel.hidden = YES;
    [self addSubview:_panel];
    _heading = [self label:@"Paused" size:21];
    [_panel addSubview:_heading];
    _status = [self label:@"" size:13];
    _status.textColor = aqua();
    [_panel addSubview:_status];
    _back = [self button:@"Close"];
    [_panel addSubview:_back];
    _rows = [NSMutableArray array];
    for (int i=0; i<RowCount; ++i) {
        UIButton *b = [self button:@""];
        b.tag = i;
        [_panel addSubview:b];
        [_rows addObject:b];
    }
    _prevDisc = [self button:@"‹"];
    _nextDisc = [self button:@"›"];
    [_panel addSubview:_prevDisc];
    [_panel addSubview:_nextDisc];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(inactive:)
        name:UIApplicationWillResignActiveNotification object:nil];
    [self readPreferences];
    [self visibility];
    return self;
}
- (void)place:(int)bit x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w h:(CGFloat)h {
    UILabel *key = _keys[@(bit)];
    key.frame = CGRectMake(x-w/2,y-h/2,w,h);
    key.layer.cornerRadius = bit>=TriangleBit ? h/2 : h*.32;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect area = UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets);
    CGFloat left = CGRectGetMinX(area)+8, right = CGRectGetMaxX(area)-8;
    CGFloat top = CGRectGetMinY(area)+5, bottom = CGRectGetMaxY(area)-7;
    CGFloat u = _sizeFactor * MIN(62,MIN((bottom-top)/6.7,(right-left)/10.8));
    _unit = u;
    CGFloat y = bottom-1.6*u, x = left+1.6*u, r = right-1.6*u;
    _centerPad = CGPointMake(x,y);
    int dirs[] = {UpBit,RightBit,DownBit,LeftBit};
    int face[] = {TriangleBit,CircleBit,CrossBit,SquareBit};
    for (int i=0;i<4;i++) {
        CGFloat dx = (i==1)-(i==3), dy = (i==2)-(i==0);
        [self place:dirs[i] x:x+dx*u y:y+dy*u w:.94*u h:.94*u];
        [self place:face[i] x:r+dx*u y:y+dy*u w:1.04*u h:1.04*u];
    }
    for (int i=0;i<2;++i) {
        CGFloat side = i ? right : left, d = i ? -1 : 1;
        [self place:i?R1Bit:L1Bit x:side+d*.78*u y:top+.5*u w:1.50*u h:.92*u];
        [self place:i?R2Bit:L2Bit x:side+d*2.39*u y:top+.5*u w:1.50*u h:.92*u];
        [self place:i?R3Bit:L3Bit x:side+d*3.62*u y:bottom-.5*u w:.95*u h:.9*u];
        [self place:i?StartBit:SelectBit x:CGRectGetMidX(area)+d*.96*u y:bottom-.5*u w:1.78*u h:.88*u];
    }
    _menu.frame = CGRectMake(CGRectGetMidX(area)-40,top,80,44);
    _fps.frame = CGRectMake(CGRectGetMidX(area)+48,top+6,86,32);
    CGFloat w=MIN(400,area.size.width-20), h=MIN(382,area.size.height-8);
    _panel.frame = CGRectMake(CGRectGetMidX(area)-w/2,CGRectGetMidY(area)-h/2,w,h);
    _back.frame = CGRectMake(8,5,72,38);
    _heading.frame = CGRectMake(80,7,w-160,30);
    _status.frame = CGRectMake(10,42,w-20,20);
    CGFloat step=(h-74)/MAX(1,_items.count);
    for (NSUInteger i=0;i<_items.count;++i)
        _rows[i].frame = CGRectMake(14,66+i*step,w-28,step-5);
    _prevDisc.frame = CGRectMake(14,66,50,step-5);
    _nextDisc.frame = CGRectMake(w-64,66,50,step-5);
    if (_page==StatesPage || _page==DiscPage) _rows[0].frame=CGRectMake(68,66,w-136,step-5);
}
- (void)visibility {
    BOOL hidden = _paused || (_connected && _autoHide && _revealUntil<=CACurrentMediaTime());
    _menu.hidden = hidden;
    _fps.hidden = _paused || !_showFPS;
    for (UILabel *v in _keys.allValues) v.hidden = hidden || _hideKeys;
}
- (void)readPreferences {
    speed=pref(@"Speed").intValue;
    noEncounters=pref(@"No random encounters").boolValue;
    autoDisc=pref(@"Auto disc change").boolValue;
    rumble=pref(@"Rumble").boolValue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ analog=pref(@"Analog sticks").boolValue; });
    _hideKeys = [pref(@"Touch controls") isEqual:@"Menu only"];
    _autoHide = [pref(@"Touch controls") isEqual:@"Auto"];
    _showFPS = pref(@"FPS counter").boolValue;
    _opacity = pref(@"Opacity").doubleValue/100.;
    _sizeFactor = pref(@"Touch size").doubleValue/100.;
    _swap = pref(@"Swap Cross / Circle").boolValue;
    _invert = pref(@"Invert stick Y").boolValue;
    _deadZone = pref(@"Stick dead zone").floatValue/100.f;
    for (UILabel *v in _keys.allValues) v.alpha = _opacity;
    [self setNeedsLayout];
}
- (NSString *)settingTitle:(NSString *)key {
    NSString *v=pref(key);
    if ([key isEqual:@"Renderer"]) v=[v isEqual:@"soft"] ? @"Software" : @"MoltenVK";
    else if ([key isEqual:@"Speed"] || [key isEqual:@"Resolution"] || [key isEqual:@"MSAA"])
        v=[v stringByAppendingString:@"×"];
    else if ([key isEqual:@"CRT"]) v=v.uppercaseString;
    else if ([key isEqual:@"PGXP"]) v=v.capitalizedString;
    else if ([key isEqual:@"Opacity"] || [key isEqual:@"Touch size"] || [key isEqual:@"Stick dead zone"])
        v=[v stringByAppendingString:@"%"];
    else if ([key isEqual:@"Touch controls"]) {}
    else v=v.boolValue ? @"On" : @"Off";
    return [NSString stringWithFormat:@"%@    ·    %@",key,v];
}
- (void)refresh {
    _panel.hidden = !_paused;
    [self visibility];
    [self setNeedsLayout];
    if (!_paused) { self.backgroundColor = UIColor.clearColor; return; }
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:.45];
    _prevDisc.hidden = _nextDisc.hidden = (_page!=StatesPage && _page!=DiscPage);
    [_back setTitle:_page==HomePage ? @"Close" : @"‹ Back" forState:UIControlStateNormal];
    _heading.text = @[@"Paused",@"Video",@"Effects",@"Controls",@"Save states",@"Disc tray",@"Gameplay"][_page];
    _status.text = _deviceName.length ? _deviceName : @"Touch input";
    BOOL settings = (_page>=VideoPage && _page<=ControlsPage) || _page==PlayPage;
    switch (_page) {
        case HomePage:
            _items=@[@"Resume",@"Video  ›",@"Effects  ›",@"Controls  ›",@"Save states  ›",@"Change disc  ›",@"Gameplay  ›"];
            break;
        case PlayPage:
            _items=@[@"Speed",@"No random encounters",@"Auto disc change",@"Analog sticks",@"Rumble",@"Resume last save"];
            _status.text=@"Restart for analog + rumble. Separate slots.";
            break;
        case VideoPage:
            _items=@[@"Renderer",@"Resolution",@"PGXP",@"MSAA",@"True color"];
            _status.text = [pref(@"Renderer") isEqual:@"soft"] ? @"Software uses 1×. Reopen to apply." :
                @"Reopen to apply. High settings need more memory.";
            break;
        case EffectsPage:
            _items=@[@"CRT",@"Smooth Motion",@"FPS counter"];
            _status.text=@"CRT & experimental smoothing need Vulkan and restart.";
            break;
        case ControlsPage:
            _items=@[@"Touch controls",@"Opacity",@"Touch size",@"Stick dead zone",@"Swap Cross / Circle",@"Invert stick Y"];
            _status.text=@"Auto hides with a controller. Tap to reveal.";
            break;
        case StatesPage: {
            unsigned slot=host_states_slot();
            char date[48]={0};
            BOOL exists=host_states_slot_available(slot,date,sizeof date);
            _status.text=exists ? [NSString stringWithUTF8String:date] : @"Empty slot";
            if (exists) {
                NSString *path=[NSString stringWithFormat:@"%@/slot-%u.ff8s.txt",analog ? @"states-analog" : @"states",slot];
                NSString *info=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
                if (info.length) _status.text=[NSString stringWithFormat:@"%@ · %@",info,_status.text];
            }
            _items=@[[NSString stringWithFormat:@"Slot %u of 10",slot+1],
                     _confirm==1 ? (exists ? @"Confirm overwrite" : @"Confirm save") : @"Save state",
                     _confirm==2 ? @"Confirm load" : @"Load state"];
            break;
        }
        case DiscPage:
            _status.text=[NSString stringWithFormat:@"Currently inserted    ·    Disc %ld",(long)_mounted];
            _items=@[[NSString stringWithFormat:@"Disc %ld of %ld",(long)_disc,(long)_count],
                     _confirm==1 ? @"Confirm disc change" : @"Insert selected disc"];
            break;
    }
    for (NSInteger i=0;i<RowCount;++i) {
        UIButton *b = _rows[i];
        b.hidden = i>=(NSInteger)_items.count;
        if (b.hidden) continue;
        NSString *key = _items[i];
        NSString *title=settings ? [self settingTitle:key] : key;
        BOOL disabled = [pref(@"Renderer") isEqual:@"soft"] &&
            ((_page==VideoPage && i!=0) || (_page==EffectsPage && i<2));
        if (_page==StatesPage && i==2 && !host_states_slot_available(host_states_slot(),NULL,0)) disabled=YES;
        b.enabled=!disabled;
        b.alpha=disabled?.45:1;
        [b setTitle:title forState:UIControlStateNormal];
        b.backgroundColor = i==_selection ? aqua() : [UIColor colorWithWhite:1 alpha:.10];
        [b setTitleColor:i==_selection ? ink() : UIColor.whiteColor forState:UIControlStateNormal];
    }
}
- (void)pause:(BOOL)value {
    _paused = value;
    _suppress = YES;
    _page = HomePage;
    _selection = 0;
    _confirm = -1;
    _latched = 0;
    _revealUntil = 0;
    [_fingers removeAllObjects];
    word = UINT16_MAX;
    [self refresh];
}
- (void)inactive:(NSNotification *)note { [self pause:YES]; }
- (void)goBack {
    if (_confirm>=0) _confirm=-1;
    else if (_page==HomePage) { [self pause:NO]; return; }
    else { _selection=_page; _page=HomePage; }
    [self refresh];
}
- (void)adjust:(NSInteger)delta {
    _confirm=-1;
    if (_page==StatesPage) host_states_slot_step((int)delta);
    else if (_page==DiscPage) {
        NSInteger n=MAX(1,_count);
        _disc=(_disc-1+n+delta)%n+1;
    } else if (_page!=HomePage && _rows[_selection].enabled) {
        advancePref(_items[_selection],delta);
        [self readPreferences];
    }
    [self refresh];
}
- (void)activate:(NSInteger)row {
    if (row<0 || row>=(NSInteger)_items.count || !_rows[row].enabled) return;
    _selection=row;
    if (_page==HomePage) {
        if (!row) { [self pause:NO]; return; }
        _page=row;
        _selection=0;
        _disc=MAX(1,_mounted);
    } else if (_page==StatesPage || _page==DiscPage) {
        if (!row) { [self adjust:1]; return; }
        if (_confirm==row) {
            _action=_page==DiscPage ? 10+_disc : row+1;
            _confirm=-1;
        } else _confirm=row;
    } else { [self adjust:1]; return; }
    [self refresh];
}
- (void)tap:(UIButton *)b {
    if (b==_menu) { [self pause:YES]; return; }
    if (b==_back) { [self goBack]; return; }
    if (b==_prevDisc || b==_nextDisc) { [self adjust:b==_prevDisc?-1:1]; return; }
    [self activate:b.tag];
}
- (uint16_t)maskForPoint:(CGPoint)p {
    CGFloat dx=(p.x-_centerPad.x)/_unit, dy=(p.y-_centerPad.y)/_unit;
    if (fabs(dx)<1.56 && fabs(dy)<1.56) return mobile_direction(dx,dy);
    for (NSNumber *n in _keys) {
        if (n.intValue>=UpBit && n.intValue<=LeftBit) continue;
        if (CGRectContainsPoint(CGRectInset(_keys[n].frame,-2,-2),p)) return n.unsignedShortValue;
    }
    return 0;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_paused) return;
    if (_connected && _autoHide) {
        BOOL revealOnly = _menu.hidden;
        _revealUntil = CACurrentMediaTime()+5;
        [self visibility];
        if (revealOnly) return; // A wake-up tap never presses a game button.
    }
    if (_hideKeys) return;
    for (UITouch *t in touches) {
        uint16_t mask = [self maskForPoint:[t locationInView:self]];
        [_fingers setObject:@(mask) forKey:t];
        _latched |= mask;
    }
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) if ([_fingers objectForKey:t])
        [_fingers setObject:@([self maskForPoint:[t locationInView:self]]) forKey:t];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) [_fingers removeObjectForKey:t];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self touchesEnded:touches withEvent:event];
    _latched = 0;
}
- (void)tick:(uint16_t)pad {
    uint16_t edge = pad & ~_previous;
    const int chord = L3Bit | R3Bit;
    BOOL toggle = (pad & chord)==chord && (_previous & chord)!=chord;
    _previous = pad;
    if (toggle) [self pause:!_paused];
    else if (_paused) {
        if (edge & CircleBit) [self goBack];
        else if (edge & (UpBit|DownBit)) {
            NSInteger n=_items.count;
            do { _selection=(_selection+n+((edge&UpBit)?-1:1))%n; }
            while (!_rows[_selection].enabled);
            _confirm=-1;
            [self refresh];
        } else if (edge & (LeftBit|RightBit)) {
            [self adjust:(edge&LeftBit)?-1:1];
        } else if (edge & CrossBit) [self activate:_selection];
    }
    if (!_paused && _connected && _autoHide && _revealUntil>0) {
        if (_fingers.count) _revealUntil=CACurrentMediaTime()+5;
        else if (CACurrentMediaTime()>=_revealUntil) {
            _revealUntil=0;
            [self visibility];
        }
    }
    if (_swap && !_paused) {
        uint16_t face=pad & (CrossBit|CircleBit);
        pad &= ~(CrossBit|CircleBit);
        if (face & CrossBit) pad |= CircleBit;
        if (face & CircleBit) pad |= CrossBit;
    }
    if (!pad) _suppress = NO;
    uint16_t held = _latched;
    _latched = 0;
    for (NSNumber *n in _fingers.objectEnumerator) held |= n.unsignedShortValue;
    word = mobile_word(held,pad,_paused || _suppress);
    uint16_t lit = (uint16_t)~word;
    if (lit!=_highlighted) {
        for (NSNumber *n in _keys) {
            BOOL down = (lit & n.intValue)!=0;
            _keys[n].backgroundColor = down ? [UIColor colorWithRed:.14 green:.42 blue:.55 alpha:.98] : ink();
            _keys[n].alpha = down ? 1 : _opacity;
        }
        _highlighted = lit;
    }
}
@end

static MobileDeck *deck;
static __weak GCController *padOwner;
static CHHapticEngine *motor;
static id<CHHapticPatternPlayer> pulse;
void mobile_rumble(unsigned small,unsigned large) {
    static double next;
    double now=CACurrentMediaTime();
    if (!rumble || !analog || deck.paused || (!large && !small)) {
        [pulse stopAtTime:0 error:nil];
        pulse=nil; next=0; return;
    }
    if (now<next || !padOwner.haptics) return;
    next=now+0.09;
    if (!motor) motor=[padOwner.haptics createEngineWithLocality:GCHapticsLocalityDefault];
    if (!motor || ![motor startAndReturnError:nil]) return;
    CHHapticEventParameter *level=[[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:MAX(large/255.f,small?.38f:0.f)];
    CHHapticEvent *event=[[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous parameters:@[level] relativeTime:0 duration:0.1];
    CHHapticPattern *pattern=[[CHHapticPattern alloc] initWithEvents:@[event] parameters:@[] error:nil];
    if (!pattern) return;
    pulse=[motor createPlayerWithPattern:pattern error:nil];
    [pulse startAtTime:0 error:nil];
}
static uint16_t readPad(GCExtendedGamepad *p) {
    memset(sticks,128,4);
    if (!p) return 0;
    float x=p.leftThumbstick.xAxis.value, y=p.leftThumbstick.yAxis.value;
    if (!deck.invert || deck.paused) y=-y;
    float dz=deck.deadZone;
    if (analog && !deck.paused && !deck.suppress) {
        sticks[0]=mobile_axis(p.rightThumbstick.xAxis.value,dz);
        sticks[1]=mobile_axis(-p.rightThumbstick.yAxis.value,dz);
        sticks[2]=mobile_axis(x,dz);
        sticks[3]=mobile_axis(y,dz);
        x=y=0;
    }
    uint16_t b=(x < -dz ? LeftBit : x > dz ? RightBit : 0) |
               (y < -dz ? UpBit : y > dz ? DownBit : 0);
    if (p.dpad.up.pressed) b |= UpBit;
    if (p.dpad.down.pressed) b |= DownBit;
    if (p.dpad.left.pressed) b |= LeftBit;
    if (p.dpad.right.pressed) b |= RightBit;
    if (p.buttonA.pressed) b |= CrossBit;
    if (p.buttonB.pressed) b |= CircleBit;
    if (p.buttonX.pressed) b |= SquareBit;
    if (p.buttonY.pressed) b |= TriangleBit;
    if (p.leftShoulder.pressed) b |= L1Bit;
    if (p.rightShoulder.pressed) b |= R1Bit;
    if (p.leftTrigger.pressed) b |= L2Bit;
    if (p.rightTrigger.pressed) b |= R2Bit;
    if (p.leftThumbstickButton.pressed) b |= L3Bit;
    if (p.rightThumbstickButton.pressed) b |= R3Bit;
    if (p.buttonMenu.pressed) b |= StartBit;
    if (p.buttonOptions.pressed) b |= SelectBit;
    if ([p isKindOfClass:GCDualSenseGamepad.class] && ((GCDualSenseGamepad *)p).touchpadButton.pressed)
        b |= SelectBit;
    return b;
}
int mobile_tick(void *window, int currentDisc, int count) {
    @autoreleasepool {
        UIWindow *win = (__bridge UIWindow *)window;
        if (!win) return 0;
        if (!deck || deck.superview!=win) {
            [deck removeFromSuperview];
            deck = [[MobileDeck alloc] initWithFrame:win.bounds];
            [win addSubview:deck];
            [deck layoutIfNeeded];
            fprintf(stderr, "Mobile controls attached\n");
        }
        deck.mounted = currentDisc;
        deck.count = count;
        NSArray<GCController *> *pads = GCController.controllers;
        GCController *controller = GCController.current;
        if (!controller.extendedGamepad || ![pads containsObject:controller]) {
            controller = nil;
            for (GCController *c in pads) if (c.extendedGamepad) { controller=c; break; }
        }
        if (controller!=padOwner || !controller) {
            if (motor) { mobile_rumble(0,0); [motor stopWithCompletionHandler:nil]; motor=nil; }
            padOwner=controller;
        }
        BOOL connected = controller != nil;
        if (connected != deck.connected) {
            deck.connected = connected;
            deck.revealUntil = 0;
            deck.previous = 0;
            deck.latched = 0;
            [deck.fingers removeAllObjects];
            [deck visibility];
        }
        NSString *name = controller.extendedGamepad ? (controller.vendorName ?: @"Gamepad") : @"";
        if (![name isEqualToString:deck.deviceName]) {
            deck.deviceName = name;
            fprintf(stderr, "Player 1: %s\n", name.length ? name.UTF8String : "touch only");
            [deck refresh];
        }
        static CFTimeInterval start, logStart, last, worst;
        static unsigned samples;
        CFTimeInterval now = CACurrentMediaTime();
        if (!start || deck.paused) {
            start=logStart=last=now; worst=0; samples=0;
            __atomic_store_n(&presented,0,__ATOMIC_RELAXED);
        } else {
            worst=MAX(worst,now-last); last=now; ++samples;
            if (now-start>=1) {
                unsigned n=__atomic_exchange_n(&presented,0,__ATOMIC_RELAXED);
                if (deck.showFPS) deck.fps.text=[NSString stringWithFormat:@"%.1f FPS",n/(now-start)];
                start=now;
            }
            if (now-logStart>=10) {
                fprintf(stderr,"Mobile: %.1f guest VBlanks/s\n",samples/(now-logStart));
                fprintf(stderr,"Timing: peak gap %.1f ms, thermal %ld, target %dx\n",worst*1000,(long)NSProcessInfo.processInfo.thermalState,speed);
                worst=0; logStart=now; samples=0;
            }
        }
        [deck tick:readPad(controller.extendedGamepad)];
        int action = (int)deck.action;
        deck.action = 0;
        return action ?: (deck.paused ? 1 : 0);
    }
}
void mobile_result(int ok) {
    if (ok) [deck pause:NO];
    else deck.status.text = @"Unavailable. Check your save or disc files.";
}

// A one-shot launch ticket avoids repeatedly loading a bad or stale state.
static NSString *ticket(void) {
    return analog ? @"LH.resume.analog" : @"LH.resume.digital";
}
void mobile_saved(const char *path,unsigned slot,unsigned disc,unsigned seconds,unsigned mode) {
    @autoreleasepool {
        NSString *scene=(@{@1:@"Field",@2:@"World",@3:@"Battle",@6:@"Menu",@8:@"Cards"})[@(mode)] ?: @"Game";
        NSString *info=[NSString stringWithFormat:@"D%u · %@ · %u:%02u",disc,scene,seconds/3600,(seconds/60)%60];
        NSString *file=[[NSString stringWithUTF8String:path] stringByAppendingString:@".txt"];
        [info writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [NSUserDefaults.standardUserDefaults setInteger:slot+1 forKey:ticket()];
    }
}
int mobile_resume_slot(void) {
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    NSInteger value=[defaults integerForKey:ticket()];
    [defaults removeObjectForKey:ticket()];
    return pref(@"Resume last save").boolValue && value>=1 && value<=10 ? (int)value-1 : -1;
}
