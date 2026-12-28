#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

#pragma mark - Browser

@interface MuseBrowserViewController : UIViewController <WKNavigationDelegate, WKUIDelegate>
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *reloadButton;
@property (nonatomic, strong) UIButton *safariButton;
@end

@implementation MuseBrowserViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.allowsInlineMediaPlayback = YES;
    config.defaultWebpagePreferences.allowsContentJavaScript = YES;
    config.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;

    WKWebView *webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    webView.navigationDelegate = self;
    webView.uiDelegate = self;
    webView.allowsBackForwardNavigationGestures = YES;

    NSString *version = [[UIDevice currentDevice] systemVersion];
    NSString *osVersion = [version stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    webView.customUserAgent = [NSString stringWithFormat:
        @"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%@ Mobile/15E148 Safari/604.1",
        osVersion, version];

    [webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:NULL];
    [webView addObserver:self forKeyPath:@"title" options:NSKeyValueObservingOptionNew context:NULL];
    self.webView = webView;
    [self.view addSubview:webView];

    [self buildTopBar];

    [webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://meta.ai/"]]];
}

- (void)dealloc {
    [self.webView removeObserver:self forKeyPath:@"estimatedProgress"];
    [self.webView removeObserver:self forKeyPath:@"title"];
}

- (void)buildTopBar {
    UIView *bar = [[UIView alloc] init];
    bar.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.topBar = bar;
    [self.view addSubview:bar];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.tintColor = [UIColor labelColor];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    self.closeButton = close;
    [self.view addSubview:close];

    UIButton *reload = [UIButton buttonWithType:UIButtonTypeSystem];
    [reload setImage:[UIImage systemImageNamed:@"arrow.clockwise"] forState:UIControlStateNormal];
    reload.tintColor = [UIColor labelColor];
    [reload addTarget:self action:@selector(reloadTapped) forControlEvents:UIControlEventTouchUpInside];
    self.reloadButton = reload;
    [self.view addSubview:reload];

    UIButton *safari = [UIButton buttonWithType:UIButtonTypeSystem];
    [safari setImage:[UIImage systemImageNamed:@"safari"] forState:UIControlStateNormal];
    safari.tintColor = [UIColor labelColor];
    [safari addTarget:self action:@selector(safariTapped) forControlEvents:UIControlEventTouchUpInside];
    self.safariButton = safari;
    [self.view addSubview:safari];

    UILabel *label = [[UILabel alloc] init];
    label.text = @"Muse";
    label.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    label.textColor = [UIColor labelColor];
    label.textAlignment = NSTextAlignmentCenter;
    self.titleLabel = label;
    [self.view addSubview:label];

    UIProgressView *progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    progress.progressTintColor = [UIColor colorWithRed:0.03 green:0.42 blue:1.0 alpha:1.0];
    progress.hidden = YES;
    self.progressView = progress;
    [self.view addSubview:progress];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width;
    CGFloat height = bounds.size.height;
    CGFloat top = self.view.safeAreaInsets.top;
    CGFloat barHeight = 48.0;

    self.topBar.frame = CGRectMake(0, 0, width, top + barHeight);

    CGFloat y = top + (barHeight - 36.0) / 2.0;
    self.closeButton.frame = CGRectMake(8, y, 36, 36);
    self.safariButton.frame = CGRectMake(width - 44, y, 36, 36);
    self.reloadButton.frame = CGRectMake(width - 80, y, 36, 36);
    self.titleLabel.frame = CGRectMake(48, top, width - 48 - 88, barHeight);

    self.webView.frame = CGRectMake(0, top + barHeight, width, height - top - barHeight);
    self.progressView.frame = CGRectMake(0, top + barHeight - 2, width, 2);
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context {
    if ([keyPath isEqualToString:@"estimatedProgress"]) {
        float progress = (float)self.webView.estimatedProgress;
        self.progressView.progress = progress;
        self.progressView.hidden = (progress >= 1.0f);
    } else if ([keyPath isEqualToString:@"title"]) {
        NSString *title = self.webView.title;
        self.titleLabel.text = title.length > 0 ? title : @"Muse";
    }
}

- (void)closeTapped {
    [self.webView stopLoading];
    __weak typeof(self) weakSelf = self;
    [self dismissViewControllerAnimated:YES completion:^{
        if (weakSelf.onClose) {
            weakSelf.onClose();
        }
    }];
}

- (void)reloadTapped {
    [self.webView reload];
}

- (void)safariTapped {
    NSURL *url = self.webView.URL;
    if (!url) {
        url = [NSURL URLWithString:@"https://meta.ai/"];
    }
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

#pragma mark - WKUIDelegate

- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)navigationAction
                    windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (navigationAction.targetFrame == nil) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.progressView.hidden = YES;
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    self.progressView.hidden = YES;
}

@end

#pragma mark - Overlay

@interface MusePassthroughView : UIView
@end

@implementation MusePassthroughView

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}

@end

@interface MuseOverlayWindow : UIWindow
@end

@implementation MuseOverlayWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) {
        return nil;
    }
    return hit;
}

@end

@interface MuseOverlayRootController : UIViewController
@property (nonatomic, copy) void (^layoutBlock)(void);
@end

@implementation MuseOverlayRootController

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.layoutBlock) {
        self.layoutBlock();
    }
}

@end

@interface MuseOverlay : NSObject
+ (instancetype)shared;
- (void)install;
@end

@interface MuseOverlay ()
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, assign) CGPoint savedCenter;
@end

@implementation MuseOverlay

+ (instancetype)shared {
    static MuseOverlay *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MuseOverlay alloc] init];
    });
    return instance;
}

- (UIWindowScene *)activeScene {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
            return (UIWindowScene *)scene;
        }
    }
    return nil;
}

- (void)install {
    if (self.window) {
        self.window.hidden = NO;
        return;
    }

    UIWindowScene *scene = [self activeScene];
    if (!scene) {
        return;
    }

    MuseOverlayWindow *win = [[MuseOverlayWindow alloc] initWithWindowScene:scene];
    win.windowLevel = UIWindowLevelAlert - 100;
    win.backgroundColor = [UIColor clearColor];

    MuseOverlayRootController *root = [[MuseOverlayRootController alloc] init];
    root.view = [[MusePassthroughView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    root.view.backgroundColor = [UIColor clearColor];
    win.rootViewController = root;
    self.window = win;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.bounds = CGRectMake(0, 0, 56, 56);
    button.layer.cornerRadius = 28;
    button.layer.masksToBounds = YES;

    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.frame = button.bounds;
    gradient.cornerRadius = 28;
    gradient.colors = @[
        (id)[UIColor colorWithRed:0.03 green:0.42 blue:1.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.58 green:0.24 blue:0.98 alpha:1.0].CGColor
    ];
    gradient.startPoint = CGPointMake(0, 0);
    gradient.endPoint = CGPointMake(1, 1);
    [button.layer addSublayer:gradient];

    [button setImage:[UIImage systemImageNamed:@"sparkles"] forState:UIControlStateNormal];
    button.tintColor = [UIColor whiteColor];
    [button addTarget:self action:@selector(openMuse) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [button addGestureRecognizer:pan];

    [root.view addSubview:button];
    self.button = button;

    CGSize screen = [UIScreen mainScreen].bounds.size;
    self.savedCenter = CGPointMake(screen.width - 44.0, screen.height * 0.6);

    __weak typeof(self) weakSelf = self;
    root.layoutBlock = ^{
        [weakSelf layoutButton];
    };

    win.hidden = NO;
    [self layoutButton];
}

- (void)layoutButton {
    if (!self.button || !self.button.superview) {
        return;
    }
    UIView *container = self.button.superview;
    CGSize size = container.bounds.size;
    if (size.width < 1.0 || size.height < 1.0) {
        return;
    }

    CGFloat half = 28.0;
    CGFloat x = self.savedCenter.x;
    CGFloat y = self.savedCenter.y;
    x = MAX(half + 4.0, MIN(size.width - half - 4.0, x));
    y = MAX(half + 4.0, MIN(size.height - half - 4.0, y));
    self.savedCenter = CGPointMake(x, y);
    self.button.center = CGPointMake(x, y);
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *container = pan.view.superview;
    if (!container) {
        return;
    }

    CGPoint translation = [pan translationInView:container];
    CGPoint center = pan.view.center;
    center.x += translation.x;
    center.y += translation.y;
    pan.view.center = center;
    [pan setTranslation:CGPointZero inView:container];

    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGSize size = container.bounds.size;
        CGFloat half = 28.0;
        CGFloat x = pan.view.center.x;
        CGFloat y = pan.view.center.y;
        x = (x < size.width / 2.0) ? (half + 6.0) : (size.width - half - 6.0);
        y = MAX(half + 6.0, MIN(size.height - half - 6.0, y));

        __weak typeof(self) weakSelf = self;
        [UIView animateWithDuration:0.25 animations:^{
            pan.view.center = CGPointMake(x, y);
        } completion:^(BOOL finished) {
            weakSelf.savedCenter = CGPointMake(x, y);
        }];
    }
}

- (UIViewController *)topViewController {
    UIWindow *keyWindow = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) {
            keyWindow = w;
            break;
        }
    }
    if (!keyWindow) {
        return nil;
    }
    UIViewController *controller = keyWindow.rootViewController;
    while (controller.presentedViewController) {
        controller = controller.presentedViewController;
    }
    return controller;
}

- (void)openMuse {
    UIViewController *top = [self topViewController];
    if (!top) {
        return;
    }

    MuseBrowserViewController *controller = [[MuseBrowserViewController alloc] init];
    controller.modalPresentationStyle = UIModalPresentationFullScreen;
    __weak typeof(self) weakSelf = self;
    controller.onClose = ^{
        weakSelf.window.hidden = NO;
    };

    self.window.hidden = YES;
    [top presentViewController:controller animated:YES completion:nil];
}

@end

#pragma mark - Entry

__attribute__((constructor))
static void MusePluginInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[MuseOverlay shared] install];
            });
        }];
    });
}
