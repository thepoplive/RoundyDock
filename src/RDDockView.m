//
//  RDDockView.m
//  RoundyDock
//
//  Copy of LegacyUI's CUIDockView, reduced to the iOS 6 path: no
//  UIVisualEffectView, no UIBlurEffect, just a translucent tint, a top
//  highlight, a hairline border and a soft shadow.
//

#import "RDDockView.h"
#import <QuartzCore/QuartzCore.h>

@interface RDDockView ()
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic, strong) UIView *tintView;
@property (nonatomic, strong) CAGradientLayer *highlightLayer;
@end

@implementation RDDockView

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];

        _contentView = [[UIView alloc] initWithFrame:CGRectZero];
        _contentView.layer.masksToBounds = YES;
        _contentView.backgroundColor = [UIColor clearColor];
        [self addSubview:_contentView];

        _tintView = [[UIView alloc] initWithFrame:CGRectZero];
        // iOS 6 has no blur, so the tint carries the glass look.
        _tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.42];
        [_contentView addSubview:_tintView];

        _highlightLayer = [CAGradientLayer layer];
        _highlightLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.50].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.05].CGColor
        ];
        _highlightLayer.locations = @[@0.0, @0.5];
        _highlightLayer.startPoint = CGPointMake(0.5, 0.0);
        _highlightLayer.endPoint = CGPointMake(0.5, 1.0);
        [_contentView.layer addSublayer:_highlightLayer];

        _contentView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;
        _contentView.layer.borderWidth = 1.0;

        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.22;
        self.layer.shadowOffset = CGSizeMake(0, 4);
        self.layer.shadowRadius = 7.0;
        self.layer.masksToBounds = NO;
    }
    return self;
}

- (void)layoutSubviews
{
    [super layoutSubviews];

    _contentView.frame = self.bounds;
    _tintView.frame = _contentView.bounds;

    // The rounded dock corners are gentle, not a pill: half the height at
    // most, capped at 12 pt the same way LegacyUI draws it.
    CGFloat radius = MIN(self.bounds.size.height / 2.0, 12.0);
    _contentView.layer.cornerRadius = radius;
    _highlightLayer.frame = CGRectMake(0, 0,
                                       _contentView.bounds.size.width,
                                       _contentView.bounds.size.height * 0.5);

    self.layer.shadowPath = [UIBezierPath
        bezierPathWithRoundedRect:self.bounds cornerRadius:radius].CGPath;
}

@end