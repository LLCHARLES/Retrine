#import "Shared/LikedSongs/FilterScan.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"

NSArray<NSString *> *SGAIListProviders(void) { return @[@"gemini", @"openai", @"anthropic"]; }
NSString *SGLikedService(void) { return nil; }
NSString *SGLikedServiceName(NSString *service) { return service; }
NSString *SGLikedServiceProblem(NSString *service) { return nil; }
void SGLikedForgetFilter(NSString *name) {}
