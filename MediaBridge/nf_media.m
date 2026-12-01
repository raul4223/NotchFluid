// Ponte "Tocando agora" do sistema (qualquer app: Spotify, Música, YouTube no navegador, etc.).
//
// Por quê assim: desde o macOS 15.4 o framework MediaRemote só responde a processos da Apple.
// Esta dylib é carregada dentro do /usr/bin/perl (binário da Apple) pelo NotchFluid, que lê a saída.
// Compilada pelo build.sh:  clang -dynamiclib -fobjc-arc -framework Foundation nf_media.m -o libnf_media.dylib
//
// Funções exportadas (assinatura de XSUB do perl; os argumentos são ignorados):
//   nf_stream  → loop infinito; imprime uma linha JSON no stdout sempre que algo muda (checa a cada 1 s)
//   nf_send    → envia o comando em $NF_CMD (toggle | play | pause | next | previous) e sai
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <libproc.h>

typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*GetPIDFn)(dispatch_queue_t, void (^)(int));
typedef void (*GetPlayingFn)(dispatch_queue_t, void (^)(BOOL));
typedef Boolean (*SendCmdFn)(int, NSDictionary *);

static void *mr(void) {
    static void *h = NULL;
    if (!h) h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    return h;
}

static NSString *appPathForPID(int pid) {
    if (pid <= 0) return @"";
    char buf[PROC_PIDPATHINFO_MAXSIZE];
    if (proc_pidpath(pid, buf, sizeof(buf)) <= 0) return @"";
    NSString *p = [NSString stringWithUTF8String:buf];
    NSRange r = [p rangeOfString:@".app/" options:0];          // primeiro .app = app principal (não o helper)
    return r.location == NSNotFound ? p : [p substringToIndex:r.location + 4];
}

void nf_stream(void *a, void *b) {
    GetInfoFn info = (GetInfoFn)dlsym(mr(), "MRMediaRemoteGetNowPlayingInfo");
    GetPIDFn pidFn = (GetPIDFn)dlsym(mr(), "MRMediaRemoteGetNowPlayingApplicationPID");
    GetPlayingFn playingFn = (GetPlayingFn)dlsym(mr(), "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    if (!info || !pidFn || !playingFn) { printf("{\"error\":\"mediaremote\"}\n"); fflush(stdout); return; }

    NSString *lastLine = nil;
    NSUInteger lastArtHash = 0;
    dispatch_queue_t q = dispatch_queue_create("nf.media", DISPATCH_QUEUE_SERIAL);
    for (;;) {
        @autoreleasepool {
            __block NSDictionary *d = nil; __block int pid = 0; __block BOOL playing = NO;
            dispatch_semaphore_t s = dispatch_semaphore_create(0);
            info(q, ^(NSDictionary *x) { d = x; dispatch_semaphore_signal(s); });
            dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));
            pidFn(q, ^(int p) { pid = p; dispatch_semaphore_signal(s); });
            dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));
            playingFn(q, ^(BOOL p) { playing = p; dispatch_semaphore_signal(s); });
            dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));

            NSMutableDictionary *o = [NSMutableDictionary dictionary];
            o[@"title"]    = [d[@"kMRMediaRemoteNowPlayingInfoTitle"] description] ?: @"";
            o[@"artist"]   = [d[@"kMRMediaRemoteNowPlayingInfoArtist"] description] ?: @"";
            o[@"album"]    = [d[@"kMRMediaRemoteNowPlayingInfoAlbum"] description] ?: @"";
            o[@"duration"] = d[@"kMRMediaRemoteNowPlayingInfoDuration"] ?: @0;
            o[@"playing"]  = @(playing);
            o[@"pid"]      = @(pid);
            o[@"app"]      = appPathForPID(pid);
            // posição (para letra sincronizada): instantâneo "elapsed no momento timestamp", com a taxa de reprodução
            o[@"elapsed"]  = d[@"kMRMediaRemoteNowPlayingInfoElapsedTime"] ?: @0;
            o[@"rate"]     = d[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] ?: @(playing ? 1 : 0);
            NSDate *ts = d[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
            o[@"ts"]       = @(ts ? ts.timeIntervalSince1970 : [NSDate date].timeIntervalSince1970);

            NSData *art = d[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
            NSUInteger h = art ? art.hash ^ art.length : 0;
            // linha sem a capa, para comparar mudanças sem custo
            NSData *j = [NSJSONSerialization dataWithJSONObject:o options:0 error:nil];
            NSString *line = [[NSString alloc] initWithData:j encoding:NSUTF8StringEncoding];
            if (h != lastArtHash) {                     // capa só vai quando muda (economiza pipe)
                o[@"artwork"] = art ? [art base64EncodedStringWithOptions:0] : @"";
                j = [NSJSONSerialization dataWithJSONObject:o options:0 error:nil];
                line = [[NSString alloc] initWithData:j encoding:NSUTF8StringEncoding];
            }
            if (h != lastArtHash || ![line isEqualToString:lastLine]) {
                printf("%s\n", line.UTF8String);
                fflush(stdout);
                lastLine = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:
                    ({ NSMutableDictionary *c = [o mutableCopy]; [c removeObjectForKey:@"artwork"]; c; })
                    options:0 error:nil] encoding:NSUTF8StringEncoding];
                lastArtHash = h;
            }
        }
        [NSThread sleepForTimeInterval:1.0];
        // pai morreu (NotchFluid fechou) → sair
        if (getppid() == 1) return;
    }
}

void nf_send(void *a, void *b) {
    SendCmdFn send = (SendCmdFn)dlsym(mr(), "MRMediaRemoteSendCommand");
    const char *c = getenv("NF_CMD");
    if (!send || !c) return;
    // kMRPlay=0, kMRPause=1, kMRTogglePlayPause=2, kMRNextTrack=4, kMRPreviousTrack=5
    int cmd = 2;
    if (!strcmp(c, "play")) cmd = 0;
    else if (!strcmp(c, "pause")) cmd = 1;
    else if (!strcmp(c, "next")) cmd = 4;
    else if (!strcmp(c, "previous")) cmd = 5;
    send(cmd, nil);
    [NSThread sleepForTimeInterval:0.15];
}
