#import "LyricsSources.h"
#import "LyricsWordMatch.h"

@class SGLyricsWalk;
BOOL SGLyricsNeedsWords(SGLyricsResult *result);
void SGLyricsFillWords(NSString *track, SGLyricsResult *result, SGLyricsWalk *walk);
void SGLyricsCancelWords(NSString *track);
void SGLyricsWordReply(NSString *track, NSString *key, SGLyricsResult *reply, BOOL failed);
id SGLyricsWordOffer(NSString *track, NSString *key, BOOL *pending);
void SGLyricsWaitForWords(NSString *track, SGLyricsResult *result, NSTimeInterval seconds, dispatch_block_t done);
void SGLyricsUseWords(NSString *track, SGLyricsResult *result);
void SGKaraokeTakeWords(NSString *track, NSArray *before, SGLyricsResult *result, BOOL save);
BOOL SGLyricsNeedsTranslation(SGLyricsResult *result);
NSArray<NSString *> *SGLyricsTranslationDonorOrder(void);
void SGLyricsSetTranslationDonorOrder(NSArray<NSString *> *order);
void SGLyricsFillTranslation(NSString *track, SGLyricsResult *result, SGLyricsWalk *walk);
void SGLyricsCancelTranslationFill(NSString *track);
void SGKaraokeTakeTranslations(NSString *track, NSArray *before, SGLyricsResult *result, BOOL save);
