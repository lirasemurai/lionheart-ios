#import <Foundation/Foundation.h>
#include <SDL.h>
#import "settings.h"
#include <unistd.h>
#include <stdio.h>
#include <sys/stat.h>
extern int lionheart_run(int argc, char **argv);

// Single-track USA discs. Prefer cues when both forms are present.
static NSString *discPath(NSArray<NSString *> *files, int disc) {
    for (NSString *ext in @[@"cue", @"bin"]) {
        for (NSString *name in files) {
            NSString *key = name.lowercaseString.stringByDeletingPathExtension;
            if (![name.pathExtension.lowercaseString isEqualToString:ext]) continue;
            if ([key containsString:[NSString stringWithFormat:@"disc %d",disc]] ||
                [key isEqualToString:[NSString stringWithFormat:@"disc%d",disc]] ||
                [key isEqualToString:[NSString stringWithFormat:@"cd%d",disc]])
                return [@"disc" stringByAppendingPathComponent:name];
        }
    }
    return nil;
}
static void backupCard(void) {
    NSData *card=[NSData dataWithContentsOfFile:@"card1.mcd"];
    if (card.length!=131072 || memcmp(card.bytes,"MC",2)) return;
    NSFileManager *fm=NSFileManager.defaultManager;
    [fm createDirectoryAtPath:@"Card backups" withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *target=nil; NSDate *oldest=nil;
    for (int i=0;i<5;i++) {
        NSString *path=[NSString stringWithFormat:@"Card backups/card-%d.mcd",i+1];
        NSDate *date=[[fm attributesOfItemAtPath:path error:nil] fileModificationDate];
        if (!date) { target=path; break; }
        if (!oldest || [date compare:oldest]==NSOrderedAscending) { oldest=date; target=path; }
    }
    if (target && ![card writeToFile:target atomically:YES]) fprintf(stderr,"Card backup failed\n");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *docs = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
        if (chdir(docs.fileSystemRepresentation)) return 1;
        mkdir("disc",0700); mkdir("states",0700);
        freopen("lionheart.log","w",stderr);
        setvbuf(stderr,NULL,_IOLBF,0);
        dup2(fileno(stderr),fileno(stdout));
        setvbuf(stdout,NULL,_IOLBF,0);
        BOOL analog=pref(@"Analog sticks").boolValue;
        backupCard();
        SDL_SetHint(SDL_HINT_ORIENTATIONS,"LandscapeLeft LandscapeRight");
        SDL_SetHint(SDL_HINT_IOS_HIDE_HOME_INDICATOR,"2");
        NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:@"disc" error:nil];
        BOOL soft = [pref(@"Renderer") isEqual:@"soft"] || access("software.txt",F_OK)==0 || access(".gpu-starting",F_OK)==0;
        NSMutableArray<NSString *> *args = [@[@"Lionheart",@"disc-executable",
            @"--renderer",soft?@"soft":@"vulkan",@"--internal-scale",soft ? @"1" : pref(@"Resolution"),
            @"--msaa",soft ? @"1" : pref(@"MSAA"),
            @"--pgxp",soft ? @"off" : pref(@"PGXP"),
            @"--crt",soft ? @"off" : pref(@"CRT"),
            @"--true-color",soft ? @"0" : pref(@"True color"),
            @"--smooth-motion",soft ? @"0" : pref(@"Smooth Motion"),
            @"--card1",@"card1.mcd",@"--pad",analog ? @"dualshock" : @"digital",@"--savestate-dir",analog ? @"states-analog" : @"states",
            @"--stall",@"0",@"--max-instructions",@"0"] mutableCopy];
        for (int d=1;d<=4;d++) {
            NSString *path = discPath(files,d);
            if (!path) break;
            [args addObjectsFromArray:@[@"--disc",path]];
        }
        if (![args containsObject:@"--disc"]) {
            SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_INFORMATION,"Lionheart",
              "In Files, open On My iPhone > Lionheart > disc. Add your USA Disc 1 CUE and BIN files (e.g. Final Fantasy VIII (USA) (Disc 1).cue) or a raw disc1.bin. Then reopen Lionheart.",NULL);
            return 0;
        }
        char **params = calloc(args.count+1,sizeof(*params));
        if (!params) return 1;
        for (NSUInteger i=0;i<args.count;i++) params[i]=strdup(args[i].UTF8String);
        fprintf(stderr, "Options: %s\n", [args componentsJoinedByString:@" "].UTF8String);
        if (!soft) [@"MoltenVK" writeToFile:@".gpu-starting" atomically:YES encoding:NSUTF8StringEncoding error:nil];
        fprintf(stderr,"Lionheart iOS: %s\n",soft?"software":"MoltenVK");
        int result = lionheart_run((int)args.count,params);
        if (result) SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR,"Lionheart",
           "Launch failed. Check lionheart.log in Files and your USA Disc 1 files. Reopen to try the software renderer.",NULL);
        return result;
    }
}
