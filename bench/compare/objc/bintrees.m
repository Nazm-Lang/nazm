#import <Foundation/Foundation.h>

@interface Node : NSObject
@property(nonatomic, strong) Node *left;
@property(nonatomic, strong) Node *right;
+ (Node *)make:(int)depth;
- (long)check;
@end

@implementation Node
+ (Node *)make:(int)depth {
    Node *n = [[Node alloc] init];
    if (depth > 0) {
        n.left = [Node make:depth - 1];
        n.right = [Node make:depth - 1];
    }
    return n;
}
- (long)check {
    return self.left ? 1 + [self.left check] + [self.right check] : 1;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        int min_depth = 4;
        int max_depth = argc > 1 ? atoi(argv[1]) : 10;
        if (max_depth < min_depth + 2) max_depth = min_depth + 2;
        int stretch = max_depth + 1;
        printf("stretch tree of depth %d\t check: %ld\n", stretch, [[Node make:stretch] check]);
        Node *long_lived = [Node make:max_depth];
        for (int d = min_depth; d <= max_depth; d += 2) {
            long iterations = 1L << (max_depth - d + min_depth);
            long total = 0;
            for (long i = 0; i < iterations; i++) {
                @autoreleasepool {
                    total += [[Node make:d] check];
                }
            }
            printf("%ld\t trees of depth %d\t check: %ld\n", iterations, d, total);
        }
        printf("long lived tree of depth %d\t check: %ld\n", max_depth, [long_lived check]);
    }
    return 0;
}
