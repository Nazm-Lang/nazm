#import <Foundation/Foundation.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *text = [NSString stringWithContentsOfFile:@(argv[1])
                                                   encoding:NSUTF8StringEncoding
                                                      error:nil];
        NSMutableDictionary<NSString *, NSNumber *> *counts = [NSMutableDictionary dictionary];
        for (NSString *w in [text componentsSeparatedByCharactersInSet:
                                      [NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
            if (w.length == 0) continue;
            counts[w] = @(counts[w].longValue + 1);
        }

        NSArray<NSString *> *words = [counts.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            long ca = counts[a].longValue, cb = counts[b].longValue;
            if (ca != cb) return ca > cb ? NSOrderedAscending : NSOrderedDescending;
            return [a compare:b];
        }];
        printf("%lu\n", (unsigned long)words.count);
        for (NSUInteger i = 0; i < 10; i++)
            printf("%s %ld\n", words[i].UTF8String, counts[words[i]].longValue);
    }
    return 0;
}
