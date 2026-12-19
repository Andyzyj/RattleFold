#import "Activity.h"

int main(void) {
    @autoreleasepool {
        RFUnread *a = [RFUnread new], *b = [RFUnread new];
        [a sample:@"7" menu:nil banner:NO at:0];
        assert(![a activeAt:1 seconds:0]);
        [a sample:@"8" menu:nil banner:NO at:1];
        assert([a activeAt:10 seconds:10]);
        [a sample:@"8" menu:nil banner:NO at:7];
        assert(![a activeAt:11 seconds:10]);
        assert(![a activeAt:12 seconds:0]);
        [a sample:@"7" menu:nil banner:NO at:12];
        assert(![a activeAt:13 seconds:10]);
        [a sample:@"9" menu:nil banner:NO at:14];
        [a sample:@"10" menu:nil banner:NO at:22];
        [a sample:nil menu:nil banner:NO at:23];
        assert([a activeAt:31 seconds:10] && ![b activeAt:31 seconds:10]);
        [a sample:@"1" menu:nil banner:NO at:32];
        assert([a activeAt:40000 seconds:0]);
        [a sample:@"" menu:nil banner:NO at:40001];
        assert(![a activeAt:40002 seconds:0]);
        [b sample:nil menu:nil banner:YES at:1];
        [b sample:@"" menu:nil banner:NO at:2];
        assert([b activeAt:12 seconds:0]);
        [b dismiss];
        assert(![b activeAt:15 seconds:0]);
        [b sample:@"•" menu:nil banner:NO at:20];
        assert([b activeAt:40000 seconds:0]);
        [b dismiss];
        [b sample:@"•" menu:nil banner:NO at:40001];
        assert(![b activeAt:40001 seconds:0]);
        [b sample:@"" menu:nil banner:NO at:40002];
        [b sample:@"•" menu:nil banner:YES at:40003];
        assert([b activeAt:40004 seconds:0]);
        [b sample:@"" menu:nil banner:NO at:40005];
        assert(![b activeAt:40005 seconds:0]);
        RFUnread *c = [RFUnread new];
        [c sample:@"" menu:@"" banner:NO at:0];
        [c sample:@"5" menu:@"" banner:NO at:1];
        [c sample:nil menu:@"" banner:NO at:2];
        assert([c activeAt:3 seconds:0]);
        [c dismiss];
        [c sample:@"5" menu:@"" banner:NO at:4];
        assert(![c activeAt:5 seconds:0]);
        [c sample:@"5" menu:@"•" banner:NO at:6];
        assert([c activeAt:7 seconds:0]);
        [c sample:@"" menu:nil banner:NO at:8];
        assert([c activeAt:9 seconds:0]);
        [c sample:@"" menu:@"" banner:NO at:10];
        assert(![c activeAt:11 seconds:0]);
        puts("Unread transitions, independent apps, renewal, manual dismissal and timeout passed.");
    }
}
