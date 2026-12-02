//
//  RDDockController.h
//  RoundyDock
//

#import <Foundation/Foundation.h>

@interface RDDockController : NSObject

+ (instancetype)sharedInstance;

- (void)activate;
- (void)reload;

@end