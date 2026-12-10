#import "BBAlert.h"

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// UIAlertView / UIActionSheet keep only an unretained delegate, so live instances are held here.
static NSMutableSet *LiveAlerts(void) {
	static NSMutableSet *s;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ s = [NSMutableSet set]; });
	return s;
}

@interface BBAlert () <UIAlertViewDelegate, UIActionSheetDelegate>
@property (nonatomic, copy) BBAlertHandler handler;
@property (nonatomic) BOOL hasText;
@property (nonatomic, copy) NSString *pendingText;
@end

@implementation BBAlert

- (void)finishWithIndex:(NSInteger)index text:(NSString *)text {
	BBAlertHandler h = self.handler;
	self.handler = nil;
	if (h && index >= 0) h(index, text);
	[LiveAlerts() removeObject:self];
}

#pragma mark - Alert

+ (void)alertWithTitle:(NSString *)title message:(NSString *)message text:(NSString *)text
		   placeholder:(NSString *)placeholder buttons:(NSArray<NSString *> *)buttons
				cancel:(NSString *)cancel handler:(BBAlertHandler)handler {
	BBAlert *b = [[BBAlert alloc] init];
	b.handler = handler;
	// Cancel is added first so that, as on iOS, it sits on the left in a two-button alert.
	UIAlertView *a = [[UIAlertView alloc] initWithTitle:title message:message delegate:b
									  cancelButtonTitle:cancel otherButtonTitles:nil];
	for (NSString *t in buttons) [a addButtonWithTitle:t];
	if (text) {
		a.alertViewStyle = UIAlertViewStylePlainTextInput;
		UITextField *tf = [a textFieldAtIndex:0];
		tf.text = text;
		tf.placeholder = placeholder;
		tf.autocapitalizationType = UITextAutocapitalizationTypeWords;
		b.hasText = YES;
	}
	[LiveAlerts() addObject:b];
	[a show];
}

- (void)alertView:(UIAlertView *)a clickedButtonAtIndex:(NSInteger)i {
	if (self.hasText) self.pendingText = [a textFieldAtIndex:0].text;
}

- (void)alertView:(UIAlertView *)a didDismissWithButtonIndex:(NSInteger)i {
	NSInteger offset = a.cancelButtonIndex >= 0 ? 1 : 0;
	NSInteger idx = (i == a.cancelButtonIndex || i < 0) ? -1 : i - offset;
	[self finishWithIndex:idx text:self.pendingText];
}

#pragma mark - Action sheet

+ (void)sheetWithTitle:(NSString *)title buttons:(NSArray<NSString *> *)buttons
			destructive:(NSInteger)destructiveIndex cancel:(NSString *)cancel
			   fromView:(UIView *)view rect:(CGRect)rect handler:(BBAlertHandler)handler {
	BBAlert *b = [[BBAlert alloc] init];
	b.handler = handler;
	UIActionSheet *s = [[UIActionSheet alloc] initWithTitle:title delegate:b cancelButtonTitle:nil
									 destructiveButtonTitle:nil otherButtonTitles:nil];
	for (NSString *t in buttons) [s addButtonWithTitle:t];
	if (destructiveIndex >= 0 && destructiveIndex < (NSInteger)buttons.count) s.destructiveButtonIndex = destructiveIndex;
	if (cancel) s.cancelButtonIndex = [s addButtonWithTitle:cancel];
	[LiveAlerts() addObject:b];
	if ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad && view) {
		[s showFromRect:rect inView:view animated:YES];
	} else {
		UIView *host = view.window ?: [UIApplication sharedApplication].keyWindow;
		[s showInView:host];
	}
}

- (void)actionSheet:(UIActionSheet *)s didDismissWithButtonIndex:(NSInteger)i {
	NSInteger idx = (i == s.cancelButtonIndex || i < 0) ? -1 : i;
	[self finishWithIndex:idx text:nil];
}

@end
