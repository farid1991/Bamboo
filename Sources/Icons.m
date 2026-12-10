#import "Icons.h"

@implementation Icons

+ (UIImage *)render:(CGSize)size template:(BOOL)tmpl draw:(void (^)(CGContextRef c))draw {
	UIGraphicsBeginImageContextWithOptions(size, NO, 0);
	CGContextRef c = UIGraphicsGetCurrentContext();
	[[UIColor blackColor] setFill];
	[[UIColor blackColor] setStroke];
	draw(c);
	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (tmpl && [img respondsToSelector:@selector(imageWithRenderingMode:)]) { // iOS 7+
		return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
	}
	return img; // iOS 6 draws bar button images from their alpha channel
}

+ (UIImage *)gridIcon {
	return [self render:CGSizeMake(24, 24) template:YES draw:^(CGContextRef c) {
		CGFloat p[2] = { 2, 14 };
		for (int i = 0; i < 2; i++)
			for (int j = 0; j < 2; j++)
				[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(p[i], p[j], 8, 8) cornerRadius:1.8] fill];
	}];
}

+ (UIImage *)listIcon {
	return [self render:CGSizeMake(24, 24) template:YES draw:^(CGContextRef c) {
		CGFloat ys[3] = { 4, 10.5, 17 };
		for (int i = 0; i < 3; i++) {
			[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(2, ys[i], 3, 3) cornerRadius:1] fill];
			[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(8, ys[i], 14, 3) cornerRadius:1.5] fill];
		}
	}];
}

+ (UIImage *)moonIcon {
	return [self render:CGSizeMake(24, 24) template:YES draw:^(CGContextRef c) {
		CGContextFillEllipseInRect(c, CGRectMake(3, 3, 18, 18));
		CGContextSetBlendMode(c, kCGBlendModeClear);
		CGContextFillEllipseInRect(c, CGRectMake(9, 1, 15, 15));
	}];
}

+ (UIImage *)sunIcon {
	return [self render:CGSizeMake(24, 24) template:YES draw:^(CGContextRef c) {
		CGContextFillEllipseInRect(c, CGRectMake(12 - 4.5, 12 - 4.5, 9, 9));
		CGContextSetLineWidth(c, 2);
		CGContextSetLineCap(c, kCGLineCapRound);
		for (int i = 0; i < 8; i++) {
			CGFloat a = i * M_PI / 4.0;
			CGContextMoveToPoint(c, 12 + cos(a) * 7.5, 12 + sin(a) * 7.5);
			CGContextAddLineToPoint(c, 12 + cos(a) * 10.5, 12 + sin(a) * 10.5);
		}
		CGContextStrokePath(c);
	}];
}

+ (UIImage *)plusIcon {
	return [self render:CGSizeMake(24, 24) template:YES draw:^(CGContextRef c) {
		CGContextSetLineWidth(c, 2.2);
		CGContextSetLineCap(c, kCGLineCapRound);
		CGContextMoveToPoint(c, 12, 4);  CGContextAddLineToPoint(c, 12, 20);
		CGContextMoveToPoint(c, 4, 12);  CGContextAddLineToPoint(c, 20, 12);
		CGContextStrokePath(c);
	}];
}

+ (UIImage *)searchIcon {
	return [self render:CGSizeMake(24, 24) template:YES draw:^(CGContextRef c) {
		CGContextSetLineWidth(c, 2.2);
		CGContextSetLineCap(c, kCGLineCapRound);
		CGContextStrokeEllipseInRect(c, CGRectMake(3.5, 3.5, 12, 12));
		CGContextMoveToPoint(c, 14, 14);
		CGContextAddLineToPoint(c, 20.5, 20.5);
		CGContextStrokePath(c);
	}];
}

+ (UIImage *)folderImageWithColor:(UIColor *)color {
	return [self render:CGSizeMake(100, 80) template:NO draw:^(CGContextRef c) {
		[color setFill];
		[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 40, 22) cornerRadius:6] fill];
		[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 10, 100, 70) cornerRadius:9] fill];
	}];
}

@end
