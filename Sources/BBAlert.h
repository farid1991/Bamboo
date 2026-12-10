#import <UIKit/UIKit.h>

// Block-based wrapper over UIAlertView / UIActionSheet, which is what iOS 6 has
// (UIAlertController and UIPopoverPresentationController are iOS 8+).
// `index` is the position in `buttons`; Cancel never calls the handler.
typedef void (^BBAlertHandler)(NSInteger index, NSString *text);

@interface BBAlert : NSObject

// Alert. Pass non-nil `text` to show a plain text field pre-filled with it; the handler gets its contents.
+ (void)alertWithTitle:(NSString *)title
			   message:(NSString *)message
				  text:(NSString *)text
		   placeholder:(NSString *)placeholder
			   buttons:(NSArray<NSString *> *)buttons
				cancel:(NSString *)cancel
			   handler:(BBAlertHandler)handler;

// Action sheet. On iPad it is shown as a popover from `rect` in `view`; on iPhone it slides up.
+ (void)sheetWithTitle:(NSString *)title
				buttons:(NSArray<NSString *> *)buttons
			destructive:(NSInteger)destructiveIndex
				 cancel:(NSString *)cancel
			   fromView:(UIView *)view
				   rect:(CGRect)rect
				handler:(BBAlertHandler)handler;

@end
